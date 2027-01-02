import '../../core/utils/id_generator.dart';
import '../../domain/models/product.dart';
import '../database/database_helper.dart';
import '../database/seed_accounts.dart';

class InventoryRepository {
  InventoryRepository({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  /// Weighted Average Cost (WAC) formula:
  ///   newAvg = (currentQty * currentAvgCost + incomingQty * incomingUnitCost)
  ///            / (currentQty + incomingQty)
  /// Guards against negative or zero existing quantities.
  static double calculateWeightedAverageCost({
    required double currentQty,
    required double currentAvgCost,
    required double incomingQty,
    required double incomingUnitCost,
  }) {
    final safeCurrentQty = currentQty < 0 ? 0.0 : currentQty;
    final totalQty = safeCurrentQty + incomingQty;
    if (totalQty <= 0) return incomingUnitCost;
    final totalValue = (safeCurrentQty * currentAvgCost) + (incomingQty * incomingUnitCost);
    return (totalValue / totalQty * 100).roundToDouble() / 100;
  }

  Future<List<Product>> getProducts(
    String businessId, {
    String? query,
    String? category,
    bool lowStockOnly = false,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];

    if (query != null && query.trim().isNotEmpty) {
      final q = '%${query.trim()}%';
      where.add('(name LIKE ? OR sku LIKE ? OR barcode LIKE ?)');
      args.addAll([q, q, q]);
    }
    if (category != null && category.isNotEmpty && category != 'All') {
      where.add('category = ?');
      args.add(category);
    }
    if (lowStockOnly) {
      where.add('saleable_qty <= min_stock_level');
    }

    final rows = await db.query(
      'products',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'name ASC',
    );
    return rows.map(Product.fromMap).toList();
  }

  Future<Product?> getProductById(String id) async {
    final db = await _dbHelper.database;
    final rows = await db.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  Future<Product?> findByBarcode(String businessId, String barcode) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'products',
      where: 'business_id = ? AND barcode = ?',
      whereArgs: [businessId, barcode.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  Future<Product> addProduct({
    required String businessId,
    required String name,
    String sku = '',
    String barcode = '',
    String category = 'General',
    String unit = 'pcs',
    String? imagePath,
    required double purchaseCost,
    required double sellingPrice,
    double openingQty = 0,
    double damagedQty = 0,
    double minStockLevel = 5,
    String notes = '',
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();
    final product = Product(
      id: IdGenerator.newId(),
      businessId: businessId,
      name: name.trim(),
      sku: sku.trim(),
      barcode: barcode.trim(),
      category: category,
      unit: unit,
      imagePath: imagePath,
      purchaseCost: purchaseCost,
      sellingPrice: sellingPrice,
      saleableQty: openingQty,
      damagedQty: damagedQty,
      minStockLevel: minStockLevel,
      notes: notes.trim(),
      createdAt: now,
      updatedAt: now,
    );

    await db.transaction((txn) async {
      await txn.insert('products', product.toMap());
      if (openingQty > 0) {
        await txn.insert('inventory_movements', {
          'id': IdGenerator.newId(),
          'business_id': businessId,
          'product_id': product.id,
          'movement_type': 'opening',
          'stock_bucket': 'saleable',
          'quantity_change': openingQty,
          'unit_cost': purchaseCost,
          'balance_after': openingQty,
          'reference_type': 'product',
          'reference_id': product.id,
          'notes': 'Opening saleable stock',
          'created_at': now.toIso8601String(),
        });
        final value = openingQty * purchaseCost;
        if (value > 0) {
          await _dbHelper.createJournalEntry(
            txn,
            businessId: businessId,
            referenceNumber: 'STK-${now.millisecondsSinceEpoch}',
            entryDate: now,
            sourceType: 'opening_stock',
            sourceId: product.id,
            description: 'Opening stock: ${product.name}',
            lines: [
              JournalLineInput(accountCode: SeedAccounts.inventory, debit: value),
              JournalLineInput(accountCode: SeedAccounts.ownerCapital, credit: value),
            ],
          );
        }
      }
      if (damagedQty > 0) {
        await txn.insert('inventory_movements', {
          'id': IdGenerator.newId(),
          'business_id': businessId,
          'product_id': product.id,
          'movement_type': 'opening',
          'stock_bucket': 'damaged',
          'quantity_change': damagedQty,
          'unit_cost': purchaseCost,
          'balance_after': damagedQty,
          'reference_type': 'product',
          'reference_id': product.id,
          'notes': 'Opening damaged/inspection stock',
          'created_at': now.toIso8601String(),
        });
      }
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'product',
        entityId: product.id,
        operation: 'insert',
        payload: product.toMap(),
      );
    });
    _dbHelper.notifySyncCommitted(businessId);
    return product;
  }

  Future<Product> updateProduct(Product product) async {
    final db = await _dbHelper.database;
    final updated = product.copyWith(
      version: product.version + 1,
      syncStatus: 'pending',
      updatedAt: DateTime.now(),
    );
    await db.transaction((txn) async {
      await txn.update(
        'products',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await _dbHelper.enqueueSync(
        txn,
        businessId: updated.businessId,
        entityType: 'product',
        entityId: updated.id,
        operation: 'update',
        payload: updated.toMap(),
        version: updated.version,
      );
    });
    _dbHelper.notifySyncCommitted(updated.businessId);
    return updated;
  }

  /// Adjusts saleable or damaged stock atomically and records both an
  /// inventory movement and a balanced accounting journal entry.
  Future<void> adjustStock({
    required String businessId,
    required String productId,
    required double quantityChange,
    required String stockBucket, // saleable | damaged
    required String reason,
    bool moveFromSaleableToDamaged = false,
  }) async {
    if (quantityChange == 0) return;
    final db = await _dbHelper.database;
    final now = DateTime.now();

    await db.transaction((txn) async {
      final rows = await txn.query(
        'products',
        where: 'id = ? AND business_id = ?',
        whereArgs: [productId, businessId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Product not found');
      final p = Product.fromMap(rows.first);

      if (moveFromSaleableToDamaged) {
        final qty = quantityChange.abs();
        if (qty > p.saleableQty) {
          throw StateError('Not enough saleable stock to move to damaged.');
        }
        final newSaleable = p.saleableQty - qty;
        final newDamaged = p.damagedQty + qty;
        final updated = p.copyWith(
          saleableQty: newSaleable,
          damagedQty: newDamaged,
          version: p.version + 1,
          syncStatus: 'pending',
          updatedAt: now,
        );
        await txn.update('products', updated.toMap(), where: 'id = ?', whereArgs: [p.id]);
        await txn.insert('inventory_movements', {
          'id': IdGenerator.newId(),
          'business_id': businessId,
          'product_id': p.id,
          'movement_type': 'damage',
          'stock_bucket': 'saleable',
          'quantity_change': -qty,
          'unit_cost': p.purchaseCost,
          'balance_after': newSaleable,
          'reference_type': 'adjustment',
          'reference_id': p.id,
          'notes': reason,
          'created_at': now.toIso8601String(),
        });
        await txn.insert('inventory_movements', {
          'id': IdGenerator.newId(),
          'business_id': businessId,
          'product_id': p.id,
          'movement_type': 'damage',
          'stock_bucket': 'damaged',
          'quantity_change': qty,
          'unit_cost': p.purchaseCost,
          'balance_after': newDamaged,
          'reference_type': 'adjustment',
          'reference_id': p.id,
          'notes': reason,
          'created_at': now.toIso8601String(),
        });
        final value = qty * p.purchaseCost;
        if (value > 0) {
          await _dbHelper.createJournalEntry(
            txn,
            businessId: businessId,
            referenceNumber: 'DMG-${now.millisecondsSinceEpoch}',
            entryDate: now,
            sourceType: 'stock_adjustment',
            sourceId: p.id,
            description: 'Moved to damaged: ${p.name} ($reason)',
            lines: [
              JournalLineInput(accountCode: SeedAccounts.damagedStock, debit: value),
              JournalLineInput(accountCode: SeedAccounts.inventory, credit: value),
            ],
          );
        }
        await _dbHelper.enqueueSync(
          txn,
          businessId: businessId,
          entityType: 'product',
          entityId: p.id,
          operation: 'update',
          payload: updated.toMap(),
          version: updated.version,
        );
        return;
      }

      double newSaleable = p.saleableQty;
      double newDamaged = p.damagedQty;
      double balanceAfter;

      if (stockBucket == 'damaged') {
        if (quantityChange < 0 && p.damagedQty + quantityChange < -0.0001) {
          throw StateError(
            'Cannot remove ${quantityChange.abs()} ${p.unit}; only ${p.damagedQty} in damaged stock.',
          );
        }
        newDamaged = (p.damagedQty + quantityChange).clamp(0, double.infinity);
        balanceAfter = newDamaged;
      } else {
        if (quantityChange < 0 && p.saleableQty + quantityChange < -0.0001) {
          throw StateError(
            'Cannot remove ${quantityChange.abs()} ${p.unit}; only ${p.saleableQty} in saleable stock.',
          );
        }
        newSaleable = (p.saleableQty + quantityChange).clamp(0, double.infinity);
        balanceAfter = newSaleable;
      }

      final updated = p.copyWith(
        saleableQty: newSaleable,
        damagedQty: newDamaged,
        version: p.version + 1,
        syncStatus: 'pending',
        updatedAt: now,
      );
      await txn.update('products', updated.toMap(), where: 'id = ?', whereArgs: [p.id]);
      await txn.insert('inventory_movements', {
        'id': IdGenerator.newId(),
        'business_id': businessId,
        'product_id': p.id,
        'movement_type': 'adjustment',
        'stock_bucket': stockBucket,
        'quantity_change': quantityChange,
        'unit_cost': p.purchaseCost,
        'balance_after': balanceAfter,
        'reference_type': 'adjustment',
        'reference_id': p.id,
        'notes': reason,
        'created_at': now.toIso8601String(),
      });

      final value = quantityChange.abs() * p.purchaseCost;
      if (value > 0) {
        final targetAcc = stockBucket == 'damaged'
            ? SeedAccounts.damagedStock
            : SeedAccounts.inventory;
        await _dbHelper.createJournalEntry(
          txn,
          businessId: businessId,
          referenceNumber: 'ADJ-${now.millisecondsSinceEpoch}',
          entryDate: now,
          sourceType: 'stock_adjustment',
          sourceId: p.id,
          description: 'Stock adjustment: ${p.name} ($reason)',
          lines: quantityChange > 0
              ? [
                  JournalLineInput(accountCode: targetAcc, debit: value),
                  JournalLineInput(accountCode: SeedAccounts.otherIncome, credit: value),
                ]
              : [
                  JournalLineInput(accountCode: SeedAccounts.inventoryLoss, debit: value),
                  JournalLineInput(accountCode: targetAcc, credit: value),
                ],
        );
      }

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'product',
        entityId: p.id,
        operation: 'update',
        payload: updated.toMap(),
        version: updated.version,
      );
    });
    _dbHelper.notifySyncCommitted(businessId);
  }

  Future<List<InventoryMovement>> getMovements(
    String businessId, {
    String? productId,
    int limit = 200,
  }) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'inventory_movements',
      where: productId != null
          ? 'business_id = ? AND product_id = ?'
          : 'business_id = ?',
      whereArgs: productId != null ? [businessId, productId] : [businessId],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(InventoryMovement.fromMap).toList();
  }

  Future<double> getTotalInventoryValue(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(saleable_qty * purchase_cost), 0) AS total FROM products WHERE business_id = ?',
      [businessId],
    );
    return (rows.first['total'] as num? ?? 0).toDouble();
  }

  Future<List<Product>> getLowStockProducts(String businessId) async =>
      getProducts(businessId, lowStockOnly: true);
}
