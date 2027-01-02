import '../../core/utils/id_generator.dart';
import '../../domain/models/business_profile.dart';
import '../../domain/models/category_unit.dart';
import '../../domain/models/product.dart';
import '../../domain/models/party.dart';
import '../database/database_helper.dart';
import '../database/seed_accounts.dart';
import 'transaction_repository.dart';

class BusinessRepository {
  BusinessRepository({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<BusinessProfile?> getPrimaryBusinessForUser(String userId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'business_profiles',
      where: 'owner_user_id = ?',
      whereArgs: [userId],
      orderBy: 'created_at ASC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return BusinessProfile.fromMap(rows.first);
  }

  Future<BusinessProfile> createBusinessProfile({
    required String ownerUserId,
    required String name,
    required String businessType,
    String ownerName = '',
    String phone = '',
    String address = '',
    String currency = 'INR',
    String financialYear = '2026-27',
    double openingCash = 0,
    double openingBank = 0,
    double defaultTaxPercent = 0,
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();
    final id = IdGenerator.newId();
    final profile = BusinessProfile(
      id: id,
      ownerUserId: ownerUserId,
      name: name.trim(),
      businessType: businessType,
      ownerName: ownerName.trim(),
      phone: phone.trim(),
      address: address.trim(),
      currency: currency,
      financialYear: financialYear,
      openingCash: openingCash,
      openingBank: openingBank,
      defaultTaxPercent: defaultTaxPercent,
      createdAt: now,
      updatedAt: now,
    );

    await db.transaction((txn) async {
      await txn.insert('business_profiles', profile.toMap());

      // Seed double-entry Chart of Accounts
      for (final acc in SeedAccounts.defaultAccounts(id)) {
        await txn.insert('accounts', acc);
      }

      // Seed configurable categories & units based on business type
      for (final cat in SeedAccounts.defaultProductCategoriesFor(businessType)) {
        await txn.insert('categories', {
          'id': IdGenerator.newId(),
          'business_id': id,
          'name': cat,
          'created_at': now.toIso8601String(),
        });
      }
      for (final unit in SeedAccounts.defaultUnitsFor(businessType)) {
        await txn.insert('units', {
          'id': IdGenerator.newId(),
          'business_id': id,
          'name': unit,
          'created_at': now.toIso8601String(),
        });
      }

      // Create opening balance journal entry if cash/bank > 0
      final lines = <JournalLineInput>[];
      if (openingCash > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.cash,
          debit: openingCash,
          paymentMethod: 'cash',
          description: 'Opening cash balance',
        ));
      }
      if (openingBank > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.bank,
          debit: openingBank,
          paymentMethod: 'bank',
          description: 'Opening bank balance',
        ));
      }
      final totalOpening = openingCash + openingBank;
      if (totalOpening > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.ownerCapital,
          credit: totalOpening,
          description: "Opening owner's capital",
        ));
        await _dbHelper.createJournalEntry(
          txn,
          businessId: id,
          referenceNumber: 'OPEN-${now.year}-0001',
          entryDate: now,
          sourceType: 'opening_balance',
          sourceId: id,
          description: 'Opening cash and bank balances',
          lines: lines,
        );
      }

      await _dbHelper.enqueueSync(
        txn,
        businessId: id,
        entityType: 'business_profile',
        entityId: id,
        operation: 'insert',
        payload: profile.toMap(),
      );
    });

    _dbHelper.notifySyncCommitted(id);
    return profile;
  }

  Future<BusinessProfile> updateBusinessProfile(BusinessProfile profile) async {
    final db = await _dbHelper.database;
    final updated = profile.copyWith(
      version: profile.version + 1,
      syncStatus: 'pending',
      updatedAt: DateTime.now(),
    );
    await db.transaction((txn) async {
      await txn.update(
        'business_profiles',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await _dbHelper.enqueueSync(
        txn,
        businessId: updated.id,
        entityType: 'business_profile',
        entityId: updated.id,
        operation: 'update',
        payload: updated.toMap(),
        version: updated.version,
      );
    });
    _dbHelper.notifySyncCommitted(updated.id);
    return updated;
  }

  Future<List<ProductCategory>> getCategories(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'categories',
      where: 'business_id = ?',
      whereArgs: [businessId],
      orderBy: 'name ASC',
    );
    return rows.map(ProductCategory.fromMap).toList();
  }

  Future<void> addCategory(String businessId, String name) async {
    final db = await _dbHelper.database;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await db.rawInsert(
      'INSERT OR IGNORE INTO categories (id, business_id, name, created_at) VALUES (?, ?, ?, ?)',
      [IdGenerator.newId(), businessId, trimmed, DateTime.now().toIso8601String()],
    );
  }

  Future<List<MeasurementUnit>> getUnits(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'units',
      where: 'business_id = ?',
      whereArgs: [businessId],
      orderBy: 'name ASC',
    );
    return rows.map(MeasurementUnit.fromMap).toList();
  }

  Future<void> addUnit(String businessId, String name) async {
    final db = await _dbHelper.database;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await db.rawInsert(
      'INSERT OR IGNORE INTO units (id, business_id, name, created_at) VALUES (?, ?, ?, ?)',
      [IdGenerator.newId(), businessId, trimmed, DateTime.now().toIso8601String()],
    );
  }

  /// Optional demo-data loader triggered explicitly by the user from Settings
  /// or Dashboard empty state. Never runs automatically.
  Future<void> loadOptionalDemoData(String businessId) async {
    final db = await _dbHelper.database;
    final existingProducts = await db.query(
      'products',
      where: 'business_id = ?',
      whereArgs: [businessId],
      limit: 1,
    );
    if (existingProducts.isNotEmpty) {
      throw StateError('Business already has products. Demo data is only for empty setups.');
    }

    final now = DateTime.now();
    final txRepo = TransactionRepository(dbHelper: _dbHelper);

    final demoProducts = [
      Product(
        id: IdGenerator.newId(),
        businessId: businessId,
        name: 'Premium Rice (5kg)',
        sku: 'SKU-101',
        barcode: '890123456001',
        category: 'Grains & Staples',
        unit: 'pack',
        purchaseCost: 260,
        sellingPrice: 340,
        saleableQty: 40,
        minStockLevel: 10,
        createdAt: now,
        updatedAt: now,
      ),
      Product(
        id: IdGenerator.newId(),
        businessId: businessId,
        name: 'Organic Cooking Oil (1L)',
        sku: 'SKU-102',
        barcode: '890123456002',
        category: 'Grains & Staples',
        unit: 'ltr',
        purchaseCost: 145,
        sellingPrice: 190,
        saleableQty: 6,
        minStockLevel: 10,
        createdAt: now,
        updatedAt: now,
      ),
      Product(
        id: IdGenerator.newId(),
        businessId: businessId,
        name: 'Fresh Roast Coffee (250g)',
        sku: 'SKU-103',
        barcode: '890123456003',
        category: 'Beverages',
        unit: 'pack',
        purchaseCost: 180,
        sellingPrice: 270,
        saleableQty: 25,
        minStockLevel: 8,
        createdAt: now,
        updatedAt: now,
      ),
      Product(
        id: IdGenerator.newId(),
        businessId: businessId,
        name: 'Everyday Hand Wash (500ml)',
        sku: 'SKU-104',
        barcode: '890123456004',
        category: 'Household',
        unit: 'pcs',
        purchaseCost: 65,
        sellingPrice: 99,
        saleableQty: 4,
        minStockLevel: 12,
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final customer = Customer(
      id: IdGenerator.newId(),
      businessId: businessId,
      name: 'Aarav Traders',
      phone: '9876543210',
      address: 'Market Road, Sector 4',
      createdAt: now,
      updatedAt: now,
    );
    final supplier = Supplier(
      id: IdGenerator.newId(),
      businessId: businessId,
      name: 'Metro Wholesale Distributors',
      phone: '9123456780',
      address: 'Industrial Area, Phase 2',
      createdAt: now,
      updatedAt: now,
    );

    await db.transaction((txn) async {
      await txn.insert('customers', customer.toMap());
      await txn.insert('suppliers', supplier.toMap());
      for (final p in demoProducts) {
        await txn.insert('products', p.toMap());
        await txn.insert('inventory_movements', {
          'id': IdGenerator.newId(),
          'business_id': businessId,
          'product_id': p.id,
          'movement_type': 'opening',
          'stock_bucket': 'saleable',
          'quantity_change': p.saleableQty,
          'unit_cost': p.purchaseCost,
          'balance_after': p.saleableQty,
          'reference_type': 'demo',
          'reference_id': p.id,
          'notes': 'Optional demo opening stock',
          'created_at': now.toIso8601String(),
        });
      }
      final invVal = demoProducts.fold<double>(0, (s, p) => s + p.stockValue);
      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: 'DEMO-OPEN-1',
        entryDate: now.subtract(const Duration(days: 5)),
        sourceType: 'opening_stock',
        sourceId: businessId,
        description: 'Demo opening inventory valuation',
        lines: [
          JournalLineInput(accountCode: SeedAccounts.inventory, debit: invVal),
          JournalLineInput(accountCode: SeedAccounts.ownerCapital, credit: invVal),
        ],
      );
    });

    // Record sample transactions through real atomic repository methods
    await txRepo.recordSale(
      businessId: businessId,
      invoicePrefix: 'INV',
      customerId: customer.id,
      customerName: customer.name,
      saleDate: now.subtract(const Duration(days: 2)),
      items: [
        SaleLineDraft(
          productId: demoProducts[0].id,
          productName: demoProducts[0].name,
          quantity: 5,
          unit: demoProducts[0].unit,
          unitPrice: demoProducts[0].sellingPrice,
          unitCost: demoProducts[0].purchaseCost,
        ),
        SaleLineDraft(
          productId: demoProducts[2].id,
          productName: demoProducts[2].name,
          quantity: 3,
          unit: demoProducts[2].unit,
          unitPrice: demoProducts[2].sellingPrice,
          unitCost: demoProducts[2].purchaseCost,
        ),
      ],
      discountAmount: 50,
      taxAmount: 0,
      paidAmount: 1500,
      paymentMethod: 'upi',
    );

    await txRepo.recordSale(
      businessId: businessId,
      invoicePrefix: 'INV',
      customerName: 'Walk-in Customer',
      saleDate: now,
      items: [
        SaleLineDraft(
          productId: demoProducts[1].id,
          productName: demoProducts[1].name,
          quantity: 2,
          unit: demoProducts[1].unit,
          unitPrice: demoProducts[1].sellingPrice,
          unitCost: demoProducts[1].purchaseCost,
        ),
      ],
      discountAmount: 0,
      taxAmount: 0,
      paidAmount: 380,
      paymentMethod: 'cash',
    );

    await txRepo.recordExpense(
      businessId: businessId,
      category: 'Electricity',
      amount: 450,
      expenseDate: now,
      paymentMethod: 'cash',
      description: 'Monthly shop electricity bill',
    );
  }
}
