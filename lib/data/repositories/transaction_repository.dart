import '../../core/utils/id_generator.dart';
import '../../domain/models/expense.dart';
import '../../domain/models/payment_record.dart';
import '../../domain/models/product.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/return_record.dart';
import '../../domain/models/sale.dart';
import '../database/database_helper.dart';
import '../database/seed_accounts.dart';
import 'inventory_repository.dart';

class SaleLineDraft {
  const SaleLineDraft({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unit,
    required this.unitPrice,
    required this.unitCost,
    this.discount = 0,
  });

  final String productId;
  final String productName;
  final double quantity;
  final String unit;
  final double unitPrice;
  final double unitCost;
  final double discount;

  double get lineTotal => (quantity * unitPrice - discount).clamp(0, double.infinity);
}

class PurchaseLineDraft {
  const PurchaseLineDraft({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unit,
    required this.unitCost,
    this.discount = 0,
  });

  final String productId;
  final String productName;
  final double quantity;
  final String unit;
  final double unitCost;
  final double discount;

  double get lineTotal => (quantity * unitCost - discount).clamp(0, double.infinity);
}

class SalesReturnLineDraft {
  const SalesReturnLineDraft({
    required this.saleItemId,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    required this.unitCost,
    this.isDamaged = false,
    this.reason = '',
  });

  final String saleItemId;
  final String productId;
  final String productName;
  final double quantity;
  final double unitPrice;
  final double unitCost;
  final bool isDamaged;
  final String reason;

  double get lineTotal => quantity * unitPrice;
}

class PurchaseReturnLineDraft {
  const PurchaseReturnLineDraft({
    required this.purchaseItemId,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitCost,
    this.reason = '',
  });

  final String purchaseItemId;
  final String productId;
  final String productName;
  final double quantity;
  final double unitCost;
  final String reason;

  double get lineTotal => quantity * unitCost;
}

class ReturnAllocation {
  const ReturnAllocation({
    required this.grossAmount,
    required this.discountShare,
    required this.netAmount,
    required this.taxAmount,
    required this.totalRefund,
  });

  final double grossAmount;
  final double discountShare;
  final double netAmount;
  final double taxAmount;
  final double totalRefund;

  static double _round2(double v) => (v * 100).roundToDouble() / 100;

  /// Computes exact proportional discount and tax allocation against the
  /// original invoice. When [isFinalReturn] is true (all remaining returnable
  /// items are returned), residual cents are reconciled so cumulative returns
  /// equal the original invoice total exactly.
  static ReturnAllocation compute({
    required double invoiceSubtotal,
    required double invoiceDiscount,
    required double invoiceTax,
    required double selectedGross,
    required double alreadyReturnedNet,
    required double alreadyReturnedTax,
    required bool isFinalReturn,
  }) {
    final netInvoice = _round2((invoiceSubtotal - invoiceDiscount).clamp(0.0, double.infinity));
    final remainingNet = _round2((netInvoice - alreadyReturnedNet).clamp(0.0, netInvoice));
    final remainingTax = _round2((invoiceTax - alreadyReturnedTax).clamp(0.0, invoiceTax));

    if (isFinalReturn) {
      final net = remainingNet;
      final tax = remainingTax;
      final total = _round2(net + tax);
      final disc = _round2((selectedGross - net).clamp(0.0, invoiceDiscount));
      return ReturnAllocation(
        grossAmount: _round2(selectedGross),
        discountShare: disc,
        netAmount: net,
        taxAmount: tax,
        totalRefund: total,
      );
    }

    final discountRatio = invoiceSubtotal > 0 ? (selectedGross / invoiceSubtotal) : 0.0;
    final discountShare = _round2((invoiceDiscount * discountRatio).clamp(0.0, selectedGross));
    final rawNet = _round2((selectedGross - discountShare).clamp(0.0, remainingNet));
    final taxRatio = netInvoice > 0 ? (invoiceTax / netInvoice) : 0.0;
    final rawTax = _round2((rawNet * taxRatio).clamp(0.0, remainingTax));
    return ReturnAllocation(
      grossAmount: _round2(selectedGross),
      discountShare: discountShare,
      netAmount: rawNet,
      taxAmount: rawTax,
      totalRefund: _round2(rawNet + rawTax),
    );
  }
}

class TransactionRepository {
  TransactionRepository({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  /// Records a sale atomically:
  /// 1. Validates items & generates unique invoice number
  /// 2. Deducts saleable inventory & logs movements
  /// 3. Updates customer balance if credit/partial
  /// 4. Inserts receipt payment record for paid portion
  /// 5. Posts strictly balanced double-entry accounting (revenue, tax, COGS, inventory)
  /// 6. Queues sync item
  Future<Sale> recordSale({
    required String businessId,
    String invoicePrefix = 'INV',
    String? customerId,
    String customerName = 'Walk-in Customer',
    required DateTime saleDate,
    required List<SaleLineDraft> items,
    double discountAmount = 0,
    double taxAmount = 0,
    double storeCreditApplied = 0,
    required double paidAmount,
    required String paymentMethod, // cash, bank, upi, credit
    String notes = '',
    DateTime? dueDate,
    String? idempotencyKey,
  }) async {
    if (items.isEmpty) throw ArgumentError('Sale must contain at least one item.');
    if (storeCreditApplied < 0) {
      throw ArgumentError('Store credit applied cannot be negative.');
    }
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final result = await db.transaction((txn) async {
      // Guard against accidental duplicate invoice creation
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'sales',
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) {
          final existingItems = await txn.query(
            'sale_items',
            where: 'sale_id = ?',
            whereArgs: [idempotencyKey],
          );
          return Sale.fromMap(
            dup.first,
            items: existingItems.map(SaleItem.fromMap).toList(),
          );
        }
      }

      final seq = await _dbHelper.nextSequence(txn, businessId, invoicePrefix);
      final invoiceNumber = IdGenerator.reference(invoicePrefix, seq);
      final saleId = idempotencyKey ?? IdGenerator.newId();

      final subtotal = items.fold<double>(0, (s, i) => s + i.lineTotal);
      final clampedDiscount = discountAmount.clamp(0.0, subtotal);
      final netRevenue = subtotal - clampedDiscount;
      final totalAmount = netRevenue + taxAmount;

      if (storeCreditApplied > totalAmount + 0.005) {
        throw StateError('Store credit applied cannot exceed the invoice total.');
      }
      final effectiveStoreCredit = storeCreditApplied.clamp(0.0, totalAmount);
      if (effectiveStoreCredit > 0.005) {
        if (customerId == null) {
          throw StateError('Please select a customer to redeem store credit.');
        }
        final custRows = await txn.query(
          'customers',
          columns: ['store_credit'],
          where: 'id = ? AND business_id = ?',
          whereArgs: [customerId, businessId],
          limit: 1,
        );
        if (custRows.isEmpty) {
          throw StateError('Customer not found.');
        }
        final availableCredit =
            (custRows.first['store_credit'] as num? ?? 0).toDouble();
        if (effectiveStoreCredit > availableCredit + 0.005) {
          throw StateError(
            'Insufficient store credit. Available: ${availableCredit.toStringAsFixed(2)}.',
          );
        }
      }

      final payableAfterCredit = (totalAmount - effectiveStoreCredit).clamp(0.0, totalAmount);
      final effectivePaid = paidAmount.clamp(0.0, payableAfterCredit);
      final dueAmount = (payableAfterCredit - effectivePaid).clamp(0.0, payableAfterCredit);

      if (dueAmount > 0.005 && customerId == null) {
        throw StateError('Please select a customer for credit or partial sales.');
      }

      final status = dueAmount <= 0.005
          ? 'paid'
          : (effectivePaid > 0 || effectiveStoreCredit > 0)
              ? 'partial'
              : 'unpaid';

      double cogsTotal = 0;
      final saleItems = <SaleItem>[];

      for (final draft in items) {
        if (draft.quantity <= 0) {
          throw ArgumentError('Quantity must be positive for "${draft.productName}".');
        }
        final prodRows = await txn.query(
          'products',
          where: 'id = ? AND business_id = ?',
          whereArgs: [draft.productId, businessId],
          limit: 1,
        );
        if (prodRows.isEmpty) {
          throw StateError('Product "${draft.productName}" not found.');
        }
        final product = Product.fromMap(prodRows.first);
        if (product.saleableQty < draft.quantity) {
          throw StateError(
            'Insufficient stock for ${product.name}. Available: ${product.saleableQty} ${product.unit}.',
          );
        }
        final unitCost = product.purchaseCost;
        cogsTotal += unitCost * draft.quantity;

        final newQty = product.saleableQty - draft.quantity;
        await txn.update(
          'products',
          {
            'saleable_qty': newQty,
            'version': product.version + 1,
            'sync_status': 'pending',
            'updated_at': now.toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [product.id],
        );

        await txn.insert('inventory_movements', {
          'id': IdGenerator.newId(),
          'business_id': businessId,
          'product_id': product.id,
          'movement_type': 'sale',
          'stock_bucket': 'saleable',
          'quantity_change': -draft.quantity,
          'unit_cost': unitCost,
          'balance_after': newQty,
          'reference_type': 'sale',
          'reference_id': saleId,
          'notes': 'Sale $invoiceNumber',
          'created_at': saleDate.toIso8601String(),
        });

        final si = SaleItem(
          id: IdGenerator.newId(),
          saleId: saleId,
          productId: draft.productId,
          productName: draft.productName,
          quantity: draft.quantity,
          unit: draft.unit,
          unitPrice: draft.unitPrice,
          unitCost: unitCost,
          discount: draft.discount,
          lineTotal: draft.lineTotal,
        );
        saleItems.add(si);
      }

      final sale = Sale(
        id: saleId,
        businessId: businessId,
        invoiceNumber: invoiceNumber,
        customerId: customerId,
        customerName: customerName,
        saleDate: saleDate,
        subtotal: subtotal,
        discountAmount: clampedDiscount,
        taxAmount: taxAmount,
        totalAmount: totalAmount,
        paidAmount: effectivePaid,
        storeCreditApplied: effectiveStoreCredit,
        dueAmount: dueAmount,
        cogsTotal: cogsTotal,
        paymentMethod: paymentMethod,
        paymentStatus: status,
        notes: notes,
        dueDate: dueDate,
        createdAt: now,
        updatedAt: now,
        items: saleItems,
      );

      await txn.insert('sales', sale.toMap());
      for (final si in saleItems) {
        await txn.insert('sale_items', si.toMap());
      }

      // Update customer running totals if a registered customer was selected
      if (customerId != null) {
        await txn.rawUpdate(
          '''
          UPDATE customers
          SET total_purchases = total_purchases + ?,
              total_paid = total_paid + ?,
              balance_due = balance_due + ?,
              store_credit = MAX(0, store_credit - ?),
              version = version + 1,
              sync_status = 'pending',
              updated_at = ?
          WHERE id = ?
          ''',
          [
            totalAmount,
            effectivePaid,
            dueAmount,
            effectiveStoreCredit,
            now.toIso8601String(),
            customerId,
          ],
        );
      }

      // Record cash/bank inflow record for paid portion (cash flow tracking)
      if (effectivePaid > 0) {
        final paySeq = await _dbHelper.nextSequence(txn, businessId, 'RCT');
        final payRef = IdGenerator.reference('RCT', paySeq);
        final payAcc = SeedAccounts.paymentAccountCode(paymentMethod);
        await txn.insert(
          'payments',
          PaymentRecord(
            id: IdGenerator.newId(),
            businessId: businessId,
            referenceNumber: payRef,
            type: 'receipt',
            amount: effectivePaid,
            paymentDate: saleDate,
            paymentMethod: paymentMethod == 'credit' ? 'cash' : paymentMethod,
            toAccountCode: payAcc,
            partyType: customerId != null ? 'customer' : null,
            partyId: customerId,
            partyName: customerName,
            cashFlowCategory: 'operating',
            description: 'Sale receipt ($invoiceNumber)',
            sourceType: 'sale',
            sourceId: saleId,
            createdAt: now,
          ).toMap(),
        );
      }

      // Post balanced double-entry accounting
      final lines = <JournalLineInput>[];
      if (effectiveStoreCredit > 0) {
        // Store credit settles a liability (2200) — never treated as discount or revenue reduction.
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.storeCredit,
          debit: effectiveStoreCredit,
          partyType: 'customer',
          partyId: customerId,
        ));
      }
      if (effectivePaid > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.paymentAccountCode(paymentMethod),
          debit: effectivePaid,
          paymentMethod: paymentMethod == 'credit' ? 'cash' : paymentMethod,
          partyType: customerId != null ? 'customer' : null,
          partyId: customerId,
        ));
      }
      if (dueAmount > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.accountsReceivable,
          debit: dueAmount,
          partyType: 'customer',
          partyId: customerId,
        ));
      }
      lines.add(JournalLineInput(
        accountCode: SeedAccounts.salesRevenue,
        credit: netRevenue,
      ));
      if (taxAmount > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.taxPayable,
          credit: taxAmount,
        ));
      }
      if (cogsTotal > 0) {
        lines.add(JournalLineInput(accountCode: SeedAccounts.cogs, debit: cogsTotal));
        lines.add(JournalLineInput(accountCode: SeedAccounts.inventory, credit: cogsTotal));
      }

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: invoiceNumber,
        entryDate: saleDate,
        sourceType: 'sale',
        sourceId: saleId,
        description: 'Sale $invoiceNumber to $customerName',
        lines: lines,
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'sale',
        entityId: saleId,
        operation: 'insert',
        payload: {
          ...sale.toMap(),
          'items': saleItems.map((i) => i.toMap()).toList(),
        },
      );

      return sale;
    });
    _dbHelper.notifySyncCommitted(businessId);
    return result;
  }

  /// Records a bulk purchase atomically with Weighted Average Cost recalculation.
  Future<Purchase> recordPurchase({
    required String businessId,
    String? supplierId,
    String supplierName = 'General Supplier',
    String? customReference,
    required DateTime purchaseDate,
    required List<PurchaseLineDraft> items,
    double discountAmount = 0,
    double taxAmount = 0,
    required double paidAmount,
    required String paymentMethod,
    String notes = '',
    DateTime? dueDate,
    String? idempotencyKey,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('Purchase must contain at least one item.');
    }
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final result = await db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'purchases',
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) {
          final existingItems = await txn.query(
            'purchase_items',
            where: 'purchase_id = ?',
            whereArgs: [idempotencyKey],
          );
          return Purchase.fromMap(
            dup.first,
            items: existingItems.map(PurchaseItem.fromMap).toList(),
          );
        }
      }

      final seq = await _dbHelper.nextSequence(txn, businessId, 'PUR');
      final ref = (customReference != null && customReference.trim().isNotEmpty)
          ? customReference.trim()
          : IdGenerator.reference('PUR', seq);
      if (customReference != null && customReference.trim().isNotEmpty) {
        final dupRef = await txn.query(
          'purchases',
          columns: ['id'],
          where: 'reference_number = ?',
          whereArgs: [ref],
          limit: 1,
        );
        if (dupRef.isNotEmpty) {
          throw StateError('Purchase reference "$ref" already exists.');
        }
      }
      final purchaseId = idempotencyKey ?? IdGenerator.newId();

      final subtotal = items.fold<double>(0, (s, i) => s + i.lineTotal);
      final clampedDiscount = discountAmount.clamp(0.0, subtotal);
      final netPurchase = subtotal - clampedDiscount;
      final totalAmount = netPurchase + taxAmount;
      final effectivePaid = paidAmount.clamp(0.0, totalAmount);
      final dueAmount = (totalAmount - effectivePaid).clamp(0.0, totalAmount);

      if (dueAmount > 0 && supplierId == null) {
        throw StateError('Please select a supplier for credit or partial purchases.');
      }

      final status = dueAmount <= 0.005
          ? 'paid'
          : effectivePaid > 0
              ? 'partial'
              : 'unpaid';

      final purchaseItems = <PurchaseItem>[];
      final discountRatio = subtotal > 0 ? (netPurchase / subtotal) : 1.0;

      for (final draft in items) {
        if (draft.quantity <= 0) {
          throw ArgumentError('Quantity must be positive for "${draft.productName}".');
        }
        final prodRows = await txn.query(
          'products',
          where: 'id = ? AND business_id = ?',
          whereArgs: [draft.productId, businessId],
          limit: 1,
        );
        if (prodRows.isEmpty) {
          throw StateError('Product "${draft.productName}" not found.');
        }
        final product = Product.fromMap(prodRows.first);
        final effectiveUnitCost =
            (draft.lineTotal * discountRatio) / draft.quantity;

        // Weighted Average Cost update
        final newAvgCost = InventoryRepository.calculateWeightedAverageCost(
          currentQty: product.saleableQty,
          currentAvgCost: product.purchaseCost,
          incomingQty: draft.quantity,
          incomingUnitCost: effectiveUnitCost,
        );
        final newQty = product.saleableQty + draft.quantity;

        await txn.update(
          'products',
          {
            'saleable_qty': newQty,
            'purchase_cost': newAvgCost,
            'version': product.version + 1,
            'sync_status': 'pending',
            'updated_at': now.toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [product.id],
        );

        await txn.insert('inventory_movements', {
          'id': IdGenerator.newId(),
          'business_id': businessId,
          'product_id': product.id,
          'movement_type': 'purchase',
          'stock_bucket': 'saleable',
          'quantity_change': draft.quantity,
          'unit_cost': effectiveUnitCost,
          'balance_after': newQty,
          'reference_type': 'purchase',
          'reference_id': purchaseId,
          'notes': 'Purchase $ref',
          'created_at': purchaseDate.toIso8601String(),
        });

        purchaseItems.add(PurchaseItem(
          id: IdGenerator.newId(),
          purchaseId: purchaseId,
          productId: draft.productId,
          productName: draft.productName,
          quantity: draft.quantity,
          unit: draft.unit,
          unitCost: draft.unitCost,
          discount: draft.discount,
          lineTotal: draft.lineTotal,
        ));
      }

      final purchase = Purchase(
        id: purchaseId,
        businessId: businessId,
        referenceNumber: ref,
        supplierId: supplierId,
        supplierName: supplierName,
        purchaseDate: purchaseDate,
        subtotal: subtotal,
        discountAmount: clampedDiscount,
        taxAmount: taxAmount,
        totalAmount: totalAmount,
        paidAmount: effectivePaid,
        dueAmount: dueAmount,
        paymentMethod: paymentMethod,
        paymentStatus: status,
        notes: notes,
        dueDate: dueDate,
        createdAt: now,
        updatedAt: now,
        items: purchaseItems,
      );

      await txn.insert('purchases', purchase.toMap());
      for (final pi in purchaseItems) {
        await txn.insert('purchase_items', pi.toMap());
      }

      if (supplierId != null) {
        await txn.rawUpdate(
          '''
          UPDATE suppliers
          SET total_purchases = total_purchases + ?,
              total_paid = total_paid + ?,
              balance_due = balance_due + ?,
              version = version + 1,
              sync_status = 'pending',
              updated_at = ?
          WHERE id = ?
          ''',
          [totalAmount, effectivePaid, dueAmount, now.toIso8601String(), supplierId],
        );
      }

      if (effectivePaid > 0) {
        final paySeq = await _dbHelper.nextSequence(txn, businessId, 'PAY');
        final payRef = IdGenerator.reference('PAY', paySeq);
        await txn.insert(
          'payments',
          PaymentRecord(
            id: IdGenerator.newId(),
            businessId: businessId,
            referenceNumber: payRef,
            type: 'payment',
            amount: effectivePaid,
            paymentDate: purchaseDate,
            paymentMethod: paymentMethod == 'credit' ? 'cash' : paymentMethod,
            fromAccountCode: SeedAccounts.paymentAccountCode(paymentMethod),
            partyType: supplierId != null ? 'supplier' : null,
            partyId: supplierId,
            partyName: supplierName,
            cashFlowCategory: 'operating',
            description: 'Purchase payment ($ref)',
            sourceType: 'purchase',
            sourceId: purchaseId,
            createdAt: now,
          ).toMap(),
        );
      }

      final lines = <JournalLineInput>[
        JournalLineInput(accountCode: SeedAccounts.inventory, debit: netPurchase),
      ];
      if (taxAmount > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.taxPayable,
          debit: taxAmount,
        ));
      }
      if (effectivePaid > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.paymentAccountCode(paymentMethod),
          credit: effectivePaid,
          paymentMethod: paymentMethod == 'credit' ? 'cash' : paymentMethod,
          partyType: supplierId != null ? 'supplier' : null,
          partyId: supplierId,
        ));
      }
      if (dueAmount > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.accountsPayable,
          credit: dueAmount,
          partyType: 'supplier',
          partyId: supplierId,
        ));
      }

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: ref,
        entryDate: purchaseDate,
        sourceType: 'purchase',
        sourceId: purchaseId,
        description: 'Purchase $ref from $supplierName',
        lines: lines,
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'purchase',
        entityId: purchaseId,
        operation: 'insert',
        payload: {
          ...purchase.toMap(),
          'items': purchaseItems.map((i) => i.toMap()).toList(),
        },
      );

      return purchase;
    });
    _dbHelper.notifySyncCommitted(businessId);
    return result;
  }

  /// Records a separate linked Sales Return / Credit Note without deleting
  /// or overwriting the original sale.
  Future<SalesReturn> recordSalesReturn({
    required String businessId,
    required Sale originalSale,
    required List<SalesReturnLineDraft> items,
    required String refundMethod, // cash, bank, store_credit, due_adjustment
    String reason = '',
    DateTime? returnDate,
    String? idempotencyKey,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('Select at least one item to return.');
    }
    final db = await _dbHelper.database;
    final now = DateTime.now();
    final date = returnDate ?? now;

    final result = await db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'sales_returns',
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) {
          final dupItems = await txn.query(
            'sales_return_items',
            where: 'sales_return_id = ?',
            whereArgs: [idempotencyKey],
          );
          return SalesReturn.fromMap(
            dup.first,
            items: dupItems.map(SalesReturnItem.fromMap).toList(),
          );
        }
      }

      // Always read the original sale from the database as the source of truth.
      final saleRows = await txn.query(
        'sales',
        where: 'id = ? AND business_id = ?',
        whereArgs: [originalSale.id, businessId],
        limit: 1,
      );
      if (saleRows.isEmpty) throw StateError('Original sale invoice not found.');
      final dbSale = Sale.fromMap(saleRows.first);

      final allSaleItemRows = await txn.query(
        'sale_items',
        where: 'sale_id = ?',
        whereArgs: [dbSale.id],
      );
      final allOrigItems = {
        for (final r in allSaleItemRows) r['id'] as String: SaleItem.fromMap(r),
      };

      // Validate quantities and compute gross selected value using original line totals.
      double selectedGross = 0;
      final qtyByOrigId = <String, double>{};
      for (final draft in items) {
        if (draft.quantity <= 0) {
          throw ArgumentError('Return quantity must be positive for "${draft.productName}".');
        }
        final origItem = allOrigItems[draft.saleItemId];
        if (origItem == null) throw StateError('Original sale item not found.');
        final prev = qtyByOrigId[draft.saleItemId] ?? 0;
        final combined = prev + draft.quantity;
        if (combined > origItem.returnableQty + 0.0001) {
          throw StateError(
            'Return qty exceeds returnable qty (${origItem.returnableQty}) for ${origItem.productName}.',
          );
        }
        qtyByOrigId[draft.saleItemId] = combined;
        final effectiveLineUnit =
            origItem.quantity > 0 ? origItem.lineTotal / origItem.quantity : draft.unitPrice;
        selectedGross += draft.quantity * effectiveLineUnit;
      }

      // Check whether this return exhausts all remaining returnable quantities.
      final isFinalReturn = allOrigItems.values.every((orig) {
        final returningNow = qtyByOrigId[orig.id] ?? 0;
        return (orig.returnableQty - returningNow) <= 0.0001;
      });

      // Read cumulative prior returned net & tax straight from the ledger.
      final priorRows = await txn.rawQuery(
        '''
        SELECT le.account_code, COALESCE(SUM(le.debit), 0) AS dr
        FROM ledger_entries le
        INNER JOIN sales_returns sr ON sr.id = le.source_id
        WHERE le.business_id = ?
          AND le.source_type = 'sales_return'
          AND sr.sale_id = ?
          AND le.account_code IN (?, ?)
        GROUP BY le.account_code
        ''',
        [businessId, dbSale.id, SeedAccounts.salesReturns, SeedAccounts.taxPayable],
      );
      double alreadyReturnedNet = 0;
      double alreadyReturnedTax = 0;
      for (final r in priorRows) {
        final code = r['account_code'] as String;
        final dr = (r['dr'] as num? ?? 0).toDouble();
        if (code == SeedAccounts.salesReturns) alreadyReturnedNet = dr;
        if (code == SeedAccounts.taxPayable) alreadyReturnedTax = dr;
      }

      final allocation = ReturnAllocation.compute(
        invoiceSubtotal: dbSale.subtotal,
        invoiceDiscount: dbSale.discountAmount,
        invoiceTax: dbSale.taxAmount,
        selectedGross: selectedGross,
        alreadyReturnedNet: alreadyReturnedNet,
        alreadyReturnedTax: alreadyReturnedTax,
        isFinalReturn: isFinalReturn,
      );
      final totalAmount = allocation.totalRefund;
      final alreadyTotal = alreadyReturnedNet + alreadyReturnedTax;
      if (totalAmount > (dbSale.totalAmount - alreadyTotal) + 0.01) {
        throw StateError('Return value exceeds remaining refundable invoice amount.');
      }

      final seq = await _dbHelper.nextSequence(txn, businessId, 'SRN');
      final creditNoteNo = IdGenerator.reference('SRN', seq);
      final returnId = idempotencyKey ?? IdGenerator.newId();

      double saleableCogs = 0;
      double damagedCogs = 0;
      final savedItems = <SalesReturnItem>[];
      final updatedReturnedById = <String, double>{};

      for (final draft in items) {
        final origItem = allOrigItems[draft.saleItemId]!;
        final effectiveLineUnit =
            origItem.quantity > 0 ? origItem.lineTotal / origItem.quantity : draft.unitPrice;
        final cogs = draft.quantity * origItem.unitCost;

        final prevReturned = updatedReturnedById[origItem.id] ?? origItem.returnedQty;
        final newReturned = prevReturned + draft.quantity;
        updatedReturnedById[origItem.id] = newReturned;

        // Track returned qty on the original line without changing sale totals.
        await txn.update(
          'sale_items',
          {'returned_qty': newReturned},
          where: 'id = ?',
          whereArgs: [origItem.id],
        );

        final prodRows = await txn.query(
          'products',
          where: 'id = ?',
          whereArgs: [draft.productId],
          limit: 1,
        );
        if (prodRows.isNotEmpty) {
          final p = Product.fromMap(prodRows.first);
          if (draft.isDamaged) {
            damagedCogs += cogs;
            final newDamaged = p.damagedQty + draft.quantity;
            await txn.update(
              'products',
              {
                'damaged_qty': newDamaged,
                'version': p.version + 1,
                'sync_status': 'pending',
                'updated_at': now.toIso8601String(),
              },
              where: 'id = ?',
              whereArgs: [p.id],
            );
            await txn.insert('inventory_movements', {
              'id': IdGenerator.newId(),
              'business_id': businessId,
              'product_id': p.id,
              'movement_type': 'sales_return',
              'stock_bucket': 'damaged',
              'quantity_change': draft.quantity,
              'unit_cost': origItem.unitCost,
              'balance_after': newDamaged,
              'reference_type': 'sales_return',
              'reference_id': returnId,
              'notes': 'Damaged return $creditNoteNo: ${draft.reason}',
              'created_at': date.toIso8601String(),
            });
          } else {
            saleableCogs += cogs;
            final newSaleable = p.saleableQty + draft.quantity;
            await txn.update(
              'products',
              {
                'saleable_qty': newSaleable,
                'version': p.version + 1,
                'sync_status': 'pending',
                'updated_at': now.toIso8601String(),
              },
              where: 'id = ?',
              whereArgs: [p.id],
            );
            await txn.insert('inventory_movements', {
              'id': IdGenerator.newId(),
              'business_id': businessId,
              'product_id': p.id,
              'movement_type': 'sales_return',
              'stock_bucket': 'saleable',
              'quantity_change': draft.quantity,
              'unit_cost': origItem.unitCost,
              'balance_after': newSaleable,
              'reference_type': 'sales_return',
              'reference_id': returnId,
              'notes': 'Return $creditNoteNo: ${draft.reason}',
              'created_at': date.toIso8601String(),
            });
          }
        }

        savedItems.add(SalesReturnItem(
          id: IdGenerator.newId(),
          salesReturnId: returnId,
          saleItemId: draft.saleItemId,
          productId: draft.productId,
          productName: draft.productName,
          quantity: draft.quantity,
          unitPrice: effectiveLineUnit,
          unitCost: origItem.unitCost,
          lineTotal: draft.quantity * effectiveLineUnit,
          isDamaged: draft.isDamaged,
          reason: draft.reason,
        ));
      }

      final record = SalesReturn(
        id: returnId,
        businessId: businessId,
        creditNoteNumber: creditNoteNo,
        saleId: dbSale.id,
        invoiceNumber: dbSale.invoiceNumber,
        customerId: dbSale.customerId,
        customerName: dbSale.customerName,
        returnDate: date,
        totalAmount: totalAmount,
        refundMethod: refundMethod,
        reason: reason,
        createdAt: now,
        items: savedItems,
      );

      await txn.insert('sales_returns', record.toMap());
      for (final si in savedItems) {
        await txn.insert('sales_return_items', si.toMap());
      }

      String creditAccount = SeedAccounts.cash;
      double arReduction = 0;
      double excessStoreCredit = 0;

      if (refundMethod == 'bank') {
        creditAccount = SeedAccounts.bank;
      } else if (refundMethod == 'store_credit') {
        creditAccount = SeedAccounts.storeCredit;
        if (originalSale.customerId != null) {
          await txn.rawUpdate(
            'UPDATE customers SET store_credit = store_credit + ?, version = version + 1, sync_status = ? WHERE id = ?',
            [totalAmount, 'pending', originalSale.customerId],
          );
        }
      } else if (refundMethod == 'due_adjustment') {
        creditAccount = SeedAccounts.accountsReceivable;
        if (originalSale.customerId != null) {
          final custRows = await txn.query(
            'customers',
            columns: ['balance_due'],
            where: 'id = ?',
            whereArgs: [originalSale.customerId],
            limit: 1,
          );
          final currentDue = custRows.isNotEmpty
              ? (custRows.first['balance_due'] as num? ?? 0).toDouble()
              : 0.0;
          arReduction = totalAmount <= currentDue ? totalAmount : currentDue;
          excessStoreCredit = (totalAmount - arReduction).clamp(0.0, totalAmount);
          await txn.rawUpdate(
            'UPDATE customers SET balance_due = balance_due - ?, store_credit = store_credit + ?, version = version + 1, sync_status = ? WHERE id = ?',
            [arReduction, excessStoreCredit, 'pending', originalSale.customerId],
          );
        } else {
          arReduction = totalAmount;
        }
      }

      if (refundMethod == 'cash' || refundMethod == 'bank') {
        final paySeq = await _dbHelper.nextSequence(txn, businessId, 'PAY');
        await txn.insert(
          'payments',
          PaymentRecord(
            id: IdGenerator.newId(),
            businessId: businessId,
            referenceNumber: IdGenerator.reference('PAY', paySeq),
            type: 'payment',
            amount: totalAmount,
            paymentDate: date,
            paymentMethod: refundMethod,
            fromAccountCode: creditAccount,
            partyType: originalSale.customerId != null ? 'customer' : null,
            partyId: originalSale.customerId,
            partyName: originalSale.customerName,
            cashFlowCategory: 'operating',
            description: 'Refund for $creditNoteNo (${originalSale.invoiceNumber})',
            sourceType: 'sales_return',
            sourceId: returnId,
            createdAt: now,
          ).toMap(),
        );
      }

      final lines = <JournalLineInput>[
        JournalLineInput(
          accountCode: SeedAccounts.salesReturns,
          debit: allocation.netAmount,
        ),
      ];
      if (allocation.taxAmount > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.taxPayable,
          debit: allocation.taxAmount,
        ));
      }
      if (refundMethod == 'due_adjustment') {
        if (arReduction > 0) {
          lines.add(JournalLineInput(
            accountCode: SeedAccounts.accountsReceivable,
            credit: arReduction,
            partyType: originalSale.customerId != null ? 'customer' : null,
            partyId: originalSale.customerId,
          ));
        }
        if (excessStoreCredit > 0) {
          lines.add(JournalLineInput(
            accountCode: SeedAccounts.storeCredit,
            credit: excessStoreCredit,
            partyType: originalSale.customerId != null ? 'customer' : null,
            partyId: originalSale.customerId,
          ));
        }
      } else {
        lines.add(JournalLineInput(
          accountCode: creditAccount,
          credit: totalAmount,
          paymentMethod: (refundMethod == 'cash' || refundMethod == 'bank')
              ? refundMethod
              : null,
          partyType: originalSale.customerId != null ? 'customer' : null,
          partyId: originalSale.customerId,
        ));
      }
      if (saleableCogs > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.inventory,
          debit: saleableCogs,
        ));
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.cogs,
          credit: saleableCogs,
        ));
      }
      if (damagedCogs > 0) {
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.damagedStock,
          debit: damagedCogs,
        ));
        lines.add(JournalLineInput(
          accountCode: SeedAccounts.cogs,
          credit: damagedCogs,
        ));
      }

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: creditNoteNo,
        entryDate: date,
        sourceType: 'sales_return',
        sourceId: returnId,
        description: 'Sales return $creditNoteNo for ${originalSale.invoiceNumber}',
        lines: lines,
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'sales_return',
        entityId: returnId,
        operation: 'insert',
        payload: {
          ...record.toMap(),
          'items': savedItems.map((e) => e.toMap()).toList(),
        },
      );

      return record;
    });
    _dbHelper.notifySyncCommitted(businessId);
    return result;
  }

  /// Records a separate linked Purchase Return / Debit Note.
  Future<PurchaseReturn> recordPurchaseReturn({
    required String businessId,
    required Purchase originalPurchase,
    required List<PurchaseReturnLineDraft> items,
    required String refundMethod, // due_adjustment, cash, bank
    String reason = '',
    DateTime? returnDate,
    String? idempotencyKey,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('Select at least one item to return.');
    }
    final db = await _dbHelper.database;
    final now = DateTime.now();
    final date = returnDate ?? now;

    final result = await db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'purchase_returns',
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) {
          final dupItems = await txn.query(
            'purchase_return_items',
            where: 'purchase_return_id = ?',
            whereArgs: [idempotencyKey],
          );
          return PurchaseReturn.fromMap(
            dup.first,
            items: dupItems.map(PurchaseReturnItem.fromMap).toList(),
          );
        }
      }

      // Always read the original purchase from DB as the source of truth.
      final purRows = await txn.query(
        'purchases',
        where: 'id = ? AND business_id = ?',
        whereArgs: [originalPurchase.id, businessId],
        limit: 1,
      );
      if (purRows.isEmpty) throw StateError('Original purchase not found.');
      final dbPurchase = Purchase.fromMap(purRows.first);

      final allPurItemRows = await txn.query(
        'purchase_items',
        where: 'purchase_id = ?',
        whereArgs: [dbPurchase.id],
      );
      final allOrigItems = {
        for (final r in allPurItemRows) r['id'] as String: PurchaseItem.fromMap(r),
      };

      double selectedGross = 0;
      final qtyByOrigId = <String, double>{};
      for (final draft in items) {
        if (draft.quantity <= 0) {
          throw ArgumentError('Return quantity must be positive for "${draft.productName}".');
        }
        final origItem = allOrigItems[draft.purchaseItemId];
        if (origItem == null) throw StateError('Original purchase item not found.');
        final prev = qtyByOrigId[draft.purchaseItemId] ?? 0;
        final combined = prev + draft.quantity;
        if (combined > origItem.returnableQty + 0.0001) {
          throw StateError(
            'Return qty exceeds returnable qty (${origItem.returnableQty}) for ${origItem.productName}.',
          );
        }
        qtyByOrigId[draft.purchaseItemId] = combined;
        final effectiveLineUnit =
            origItem.quantity > 0 ? origItem.lineTotal / origItem.quantity : draft.unitCost;
        selectedGross += draft.quantity * effectiveLineUnit;
      }

      final isFinalReturn = allOrigItems.values.every((orig) {
        final returningNow = qtyByOrigId[orig.id] ?? 0;
        return (orig.returnableQty - returningNow) <= 0.0001;
      });

      final priorRows = await txn.rawQuery(
        '''
        SELECT le.account_code, COALESCE(SUM(le.credit), 0) AS cr
        FROM ledger_entries le
        INNER JOIN purchase_returns pr ON pr.id = le.source_id
        WHERE le.business_id = ?
          AND le.source_type = 'purchase_return'
          AND pr.purchase_id = ?
          AND le.account_code IN (?, ?)
        GROUP BY le.account_code
        ''',
        [businessId, dbPurchase.id, SeedAccounts.inventory, SeedAccounts.taxPayable],
      );
      double alreadyReturnedNet = 0;
      double alreadyReturnedTax = 0;
      for (final r in priorRows) {
        final code = r['account_code'] as String;
        final cr = (r['cr'] as num? ?? 0).toDouble();
        if (code == SeedAccounts.inventory) alreadyReturnedNet = cr;
        if (code == SeedAccounts.taxPayable) alreadyReturnedTax = cr;
      }

      final allocation = ReturnAllocation.compute(
        invoiceSubtotal: dbPurchase.subtotal,
        invoiceDiscount: dbPurchase.discountAmount,
        invoiceTax: dbPurchase.taxAmount,
        selectedGross: selectedGross,
        alreadyReturnedNet: alreadyReturnedNet,
        alreadyReturnedTax: alreadyReturnedTax,
        isFinalReturn: isFinalReturn,
      );
      final totalAmount = allocation.totalRefund;
      final alreadyTotal = alreadyReturnedNet + alreadyReturnedTax;
      if (totalAmount > (dbPurchase.totalAmount - alreadyTotal) + 0.01) {
        throw StateError('Return value exceeds remaining refundable purchase amount.');
      }

      final seq = await _dbHelper.nextSequence(txn, businessId, 'PRN');
      final debitNoteNo = IdGenerator.reference('PRN', seq);
      final returnId = idempotencyKey ?? IdGenerator.newId();
      final savedItems = <PurchaseReturnItem>[];
      final updatedReturnedById = <String, double>{};

      for (final draft in items) {
        final origItem = allOrigItems[draft.purchaseItemId]!;
        final prevReturned = updatedReturnedById[origItem.id] ?? origItem.returnedQty;
        final newReturned = prevReturned + draft.quantity;
        updatedReturnedById[origItem.id] = newReturned;

        await txn.update(
          'purchase_items',
          {'returned_qty': newReturned},
          where: 'id = ?',
          whereArgs: [origItem.id],
        );

        final prodRows = await txn.query(
          'products',
          where: 'id = ?',
          whereArgs: [draft.productId],
          limit: 1,
        );
        if (prodRows.isNotEmpty) {
          final p = Product.fromMap(prodRows.first);
          if (p.saleableQty + 0.0001 < draft.quantity) {
            throw StateError(
              'Cannot return ${draft.quantity} ${p.unit} of ${p.name}; only ${p.saleableQty} in saleable stock.',
            );
          }
          final newQty = (p.saleableQty - draft.quantity).clamp(0.0, double.infinity);
          await txn.update(
            'products',
            {
              'saleable_qty': newQty,
              'version': p.version + 1,
              'sync_status': 'pending',
              'updated_at': now.toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [p.id],
          );
          await txn.insert('inventory_movements', {
            'id': IdGenerator.newId(),
            'business_id': businessId,
            'product_id': p.id,
            'movement_type': 'purchase_return',
            'stock_bucket': 'saleable',
            'quantity_change': -draft.quantity,
            'unit_cost': draft.unitCost,
            'balance_after': newQty,
            'reference_type': 'purchase_return',
            'reference_id': returnId,
            'notes': 'Purchase return $debitNoteNo: ${draft.reason}',
            'created_at': date.toIso8601String(),
          });
        }

        savedItems.add(PurchaseReturnItem(
          id: IdGenerator.newId(),
          purchaseReturnId: returnId,
          purchaseItemId: draft.purchaseItemId,
          productId: draft.productId,
          productName: draft.productName,
          quantity: draft.quantity,
          unitCost: draft.unitCost,
          lineTotal: draft.lineTotal,
          reason: draft.reason,
        ));
      }

      final record = PurchaseReturn(
        id: returnId,
        businessId: businessId,
        debitNoteNumber: debitNoteNo,
        purchaseId: originalPurchase.id,
        referenceNumber: originalPurchase.referenceNumber,
        supplierId: originalPurchase.supplierId,
        supplierName: originalPurchase.supplierName,
        returnDate: date,
        totalAmount: totalAmount,
        refundMethod: refundMethod,
        reason: reason,
        createdAt: now,
        items: savedItems,
      );

      await txn.insert('purchase_returns', record.toMap());
      for (final pi in savedItems) {
        await txn.insert('purchase_return_items', pi.toMap());
      }

      String debitAccount = SeedAccounts.accountsPayable;
      if (refundMethod == 'cash') {
        debitAccount = SeedAccounts.cash;
      } else if (refundMethod == 'bank') {
        debitAccount = SeedAccounts.bank;
      } else if (originalPurchase.supplierId != null) {
        final supRows = await txn.query(
          'suppliers',
          columns: ['balance_due'],
          where: 'id = ?',
          whereArgs: [originalPurchase.supplierId],
          limit: 1,
        );
        final currentDue = supRows.isNotEmpty
            ? (supRows.first['balance_due'] as num? ?? 0).toDouble()
            : 0.0;
        if (totalAmount > currentDue + 0.01) {
          throw StateError(
            'Return amount exceeds supplier payable due (${currentDue.toStringAsFixed(2)}). Choose Cash or Bank refund instead.',
          );
        }
        await txn.rawUpdate(
          'UPDATE suppliers SET balance_due = MAX(0, balance_due - ?), version = version + 1, sync_status = ? WHERE id = ?',
          [totalAmount, 'pending', originalPurchase.supplierId],
        );
      }

      if (refundMethod == 'cash' || refundMethod == 'bank') {
        final rctSeq = await _dbHelper.nextSequence(txn, businessId, 'RCT');
        await txn.insert(
          'payments',
          PaymentRecord(
            id: IdGenerator.newId(),
            businessId: businessId,
            referenceNumber: IdGenerator.reference('RCT', rctSeq),
            type: 'receipt',
            amount: totalAmount,
            paymentDate: date,
            paymentMethod: refundMethod,
            toAccountCode: debitAccount,
            partyType: originalPurchase.supplierId != null ? 'supplier' : null,
            partyId: originalPurchase.supplierId,
            partyName: originalPurchase.supplierName,
            cashFlowCategory: 'operating',
            description: 'Supplier refund ($debitNoteNo)',
            sourceType: 'purchase_return',
            sourceId: returnId,
            createdAt: now,
          ).toMap(),
        );
      }

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: debitNoteNo,
        entryDate: date,
        sourceType: 'purchase_return',
        sourceId: returnId,
        description: 'Purchase return $debitNoteNo (${dbPurchase.referenceNumber})',
        lines: [
          JournalLineInput(
            accountCode: debitAccount,
            debit: totalAmount,
            paymentMethod: (refundMethod == 'cash' || refundMethod == 'bank')
                ? refundMethod
                : null,
            partyType: dbPurchase.supplierId != null ? 'supplier' : null,
            partyId: dbPurchase.supplierId,
          ),
          JournalLineInput(
            accountCode: SeedAccounts.inventory,
            credit: allocation.netAmount,
          ),
          if (allocation.taxAmount > 0)
            JournalLineInput(
              accountCode: SeedAccounts.taxPayable,
              credit: allocation.taxAmount,
            ),
        ],
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'purchase_return',
        entityId: returnId,
        operation: 'insert',
        payload: {
          ...record.toMap(),
          'items': savedItems.map((e) => e.toMap()).toList(),
        },
      );

      return record;
    });
    _dbHelper.notifySyncCommitted(businessId);
    return result;
  }

  Future<Expense> recordExpense({
    required String businessId,
    required String category,
    required double amount,
    required DateTime expenseDate,
    required String paymentMethod,
    String description = '',
    String? idempotencyKey,
  }) async {
    if (amount <= 0) throw ArgumentError('Expense amount must be greater than zero.');
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final result = await db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'expenses',
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) return Expense.fromMap(dup.first);
      }
      final seq = await _dbHelper.nextSequence(txn, businessId, 'EXP');
      final ref = IdGenerator.reference('EXP', seq);
      final expense = Expense(
        id: idempotencyKey ?? IdGenerator.newId(),
        businessId: businessId,
        referenceNumber: ref,
        category: category,
        amount: amount,
        expenseDate: expenseDate,
        paymentMethod: paymentMethod,
        description: description.trim(),
        createdAt: now,
        updatedAt: now,
      );

      await txn.insert('expenses', expense.toMap());

      final paySeq = await _dbHelper.nextSequence(txn, businessId, 'PAY');
      final payAcc = SeedAccounts.paymentAccountCode(paymentMethod);
      await txn.insert(
        'payments',
        PaymentRecord(
          id: IdGenerator.newId(),
          businessId: businessId,
          referenceNumber: IdGenerator.reference('PAY', paySeq),
          type: 'payment',
          amount: amount,
          paymentDate: expenseDate,
          paymentMethod: paymentMethod,
          fromAccountCode: payAcc,
          cashFlowCategory: 'operating',
          description: '$category: ${description.isEmpty ? ref : description}',
          sourceType: 'expense',
          sourceId: expense.id,
          createdAt: now,
        ).toMap(),
      );

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: ref,
        entryDate: expenseDate,
        sourceType: 'expense',
        sourceId: expense.id,
        description: '$category expense ($ref)',
        lines: [
          JournalLineInput(
            accountCode: SeedAccounts.expenseAccountCode(category),
            debit: amount,
          ),
          JournalLineInput(
            accountCode: payAcc,
            credit: amount,
            paymentMethod: paymentMethod,
          ),
        ],
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'expense',
        entityId: expense.id,
        operation: 'insert',
        payload: expense.toMap(),
      );
      return expense;
    });
    _dbHelper.notifySyncCommitted(businessId);
    return result;
  }

  /// Edits safe metadata on an existing (non-voided) expense while preserving
  /// its reference number, amount, and payment method. If the expense category
  /// maps to a different GL expense account, posts a balanced reclassification
  /// journal entry instead of mutating historical ledger rows.
  Future<Expense> updateExpenseMetadata({
    required String businessId,
    required String expenseId,
    required String category,
    required DateTime expenseDate,
    String description = '',
    String? idempotencyKey,
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final result = await db.transaction((txn) async {
      final rows = await txn.query(
        'expenses',
        where: 'id = ? AND business_id = ?',
        whereArgs: [expenseId, businessId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Expense not found.');
      final existing = Expense.fromMap(rows.first);
      if (existing.isVoided) {
        throw StateError('Voided expenses cannot be edited.');
      }

      final oldAcc = SeedAccounts.expenseAccountCode(existing.category);
      final newAcc = SeedAccounts.expenseAccountCode(category);
      if (oldAcc != newAcc) {
        final adjSeq = await _dbHelper.nextSequence(txn, businessId, 'ADJ');
        final adjRef = IdGenerator.reference('ADJ', adjSeq);
        await _dbHelper.createJournalEntry(
          txn,
          businessId: businessId,
          referenceNumber: adjRef,
          entryDate: expenseDate,
          sourceType: 'expense_reclass',
          sourceId: idempotencyKey ?? existing.id,
          description:
              'Reclassify ${existing.referenceNumber}: ${existing.category} → $category',
          lines: [
            JournalLineInput(accountCode: newAcc, debit: existing.amount),
            JournalLineInput(accountCode: oldAcc, credit: existing.amount),
          ],
        );
      }

      final updated = existing.copyWith(
        category: category,
        expenseDate: expenseDate,
        description: description.trim(),
        version: existing.version + 1,
        syncStatus: 'pending',
        updatedAt: now,
      );

      await txn.update(
        'expenses',
        updated.toMap(),
        where: 'id = ? AND business_id = ?',
        whereArgs: [existing.id, businessId],
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'expense',
        entityId: updated.id,
        operation: 'update',
        payload: updated.toMap(),
        version: updated.version,
      );
      return updated;
    });
    _dbHelper.notifySyncCommitted(businessId);
    return result;
  }

  /// Voids a posted expense using an accounting-safe reversal entry.
  /// Original ledger entries and expense audit history are never deleted.
  Future<Expense> voidExpense({
    required String businessId,
    required String expenseId,
    String reason = '',
    String? idempotencyKey,
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final result = await db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'payments',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) {
          final rows = await txn.query(
            'expenses',
            where: 'id = ? AND business_id = ?',
            whereArgs: [expenseId, businessId],
            limit: 1,
          );
          if (rows.isNotEmpty) return Expense.fromMap(rows.first);
        }
      }

      final rows = await txn.query(
        'expenses',
        where: 'id = ? AND business_id = ?',
        whereArgs: [expenseId, businessId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Expense not found.');
      final existing = Expense.fromMap(rows.first);
      if (existing.isVoided) {
        throw StateError('Expense ${existing.referenceNumber} is already voided.');
      }

      final updated = existing.copyWith(
        isVoided: true,
        voidReason: reason.trim(),
        version: existing.version + 1,
        syncStatus: 'pending',
        updatedAt: now,
      );

      await txn.update(
        'expenses',
        updated.toMap(),
        where: 'id = ? AND business_id = ?',
        whereArgs: [existing.id, businessId],
      );

      final payAcc = SeedAccounts.paymentAccountCode(existing.paymentMethod);
      final rctSeq = await _dbHelper.nextSequence(txn, businessId, 'RCT');
      final rctRef = IdGenerator.reference('RCT', rctSeq);
      await txn.insert(
        'payments',
        PaymentRecord(
          id: idempotencyKey ?? IdGenerator.newId(),
          businessId: businessId,
          referenceNumber: rctRef,
          type: 'receipt',
          amount: existing.amount,
          paymentDate: now,
          paymentMethod: existing.paymentMethod,
          toAccountCode: payAcc,
          cashFlowCategory: 'operating',
          description: reason.trim().isEmpty
              ? 'Voided expense ${existing.referenceNumber}'
              : 'Voided ${existing.referenceNumber}: ${reason.trim()}',
          sourceType: 'expense_void',
          sourceId: existing.id,
          createdAt: now,
        ).toMap(),
      );

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: '${existing.referenceNumber}-REV',
        entryDate: now,
        sourceType: 'expense_void',
        sourceId: existing.id,
        description: reason.trim().isEmpty
            ? 'Reversal of voided expense ${existing.referenceNumber}'
            : 'Reversal of ${existing.referenceNumber}: ${reason.trim()}',
        lines: [
          JournalLineInput(
            accountCode: payAcc,
            debit: existing.amount,
            paymentMethod: existing.paymentMethod,
          ),
          JournalLineInput(
            accountCode: SeedAccounts.expenseAccountCode(existing.category),
            credit: existing.amount,
          ),
        ],
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'expense',
        entityId: updated.id,
        operation: 'update',
        payload: updated.toMap(),
        version: updated.version,
      );
      return updated;
    });
    _dbHelper.notifySyncCommitted(businessId);
    return result;
  }

  /// Cash ↔ Bank transfer, Investing (fixed assets), or Financing (loan/capital/drawings).
  Future<PaymentRecord> recordCashFlowEntry({
    required String businessId,
    required String type, // transfer, investing, financing
    required double amount,
    required DateTime date,
    required String fromAccountCode,
    required String toAccountCode,
    required String cashFlowCategory, // operating, investing, financing
    String paymentMethod = 'cash',
    String description = '',
    String? idempotencyKey,
  }) async {
    if (amount <= 0) throw ArgumentError('Amount must be greater than zero.');
    if (fromAccountCode == toAccountCode) {
      throw ArgumentError('Source and destination accounts must differ.');
    }
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final result = await db.transaction((txn) async {
      if (idempotencyKey != null && idempotencyKey.isNotEmpty) {
        final dup = await txn.query(
          'payments',
          where: 'id = ?',
          whereArgs: [idempotencyKey],
          limit: 1,
        );
        if (dup.isNotEmpty) return PaymentRecord.fromMap(dup.first);
      }
      final seq = await _dbHelper.nextSequence(txn, businessId, 'TRF');
      final ref = IdGenerator.reference('TRF', seq);
      final record = PaymentRecord(
        id: idempotencyKey ?? IdGenerator.newId(),
        businessId: businessId,
        referenceNumber: ref,
        type: type,
        amount: amount,
        paymentDate: date,
        paymentMethod: paymentMethod,
        fromAccountCode: fromAccountCode,
        toAccountCode: toAccountCode,
        cashFlowCategory: cashFlowCategory,
        description: description.trim().isEmpty ? '$type entry ($ref)' : description.trim(),
        sourceType: type,
        sourceId: ref,
        createdAt: now,
      );
      await txn.insert('payments', record.toMap());

      await _dbHelper.createJournalEntry(
        txn,
        businessId: businessId,
        referenceNumber: ref,
        entryDate: date,
        sourceType: type,
        sourceId: record.id,
        description: record.description,
        lines: [
          JournalLineInput(
            accountCode: toAccountCode,
            debit: amount,
            paymentMethod: toAccountCode == SeedAccounts.cash ? 'cash' : 'bank',
          ),
          JournalLineInput(
            accountCode: fromAccountCode,
            credit: amount,
            paymentMethod: fromAccountCode == SeedAccounts.cash ? 'cash' : 'bank',
          ),
        ],
      );

      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'payment',
        entityId: record.id,
        operation: 'insert',
        payload: record.toMap(),
      );
      return record;
    });
    _dbHelper.notifySyncCommitted(businessId);
    return result;
  }

  // Queries
  Future<List<Sale>> getSales(
    String businessId, {
    String? query,
    DateTime? from,
    DateTime? to,
    String? customerId,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (query != null && query.trim().isNotEmpty) {
      where.add('(invoice_number LIKE ? OR customer_name LIKE ?)');
      args.addAll(['%${query.trim()}%', '%${query.trim()}%']);
    }
    if (from != null) {
      where.add('sale_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('sale_date <= ?');
      args.add(to.toIso8601String());
    }
    if (customerId != null) {
      where.add('customer_id = ?');
      args.add(customerId);
    }

    final rows = await db.query(
      'sales',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'sale_date DESC, created_at DESC',
    );
    final results = <Sale>[];
    for (final r in rows) {
      final itemRows = await db.query(
        'sale_items',
        where: 'sale_id = ?',
        whereArgs: [r['id']],
      );
      results.add(Sale.fromMap(r, items: itemRows.map(SaleItem.fromMap).toList()));
    }
    return results;
  }

  Future<List<Purchase>> getPurchases(
    String businessId, {
    String? query,
    DateTime? from,
    DateTime? to,
    String? supplierId,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (query != null && query.trim().isNotEmpty) {
      where.add('(reference_number LIKE ? OR supplier_name LIKE ?)');
      args.addAll(['%${query.trim()}%', '%${query.trim()}%']);
    }
    if (from != null) {
      where.add('purchase_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('purchase_date <= ?');
      args.add(to.toIso8601String());
    }
    if (supplierId != null) {
      where.add('supplier_id = ?');
      args.add(supplierId);
    }
    final rows = await db.query(
      'purchases',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'purchase_date DESC, created_at DESC',
    );
    final results = <Purchase>[];
    for (final r in rows) {
      final itemRows = await db.query(
        'purchase_items',
        where: 'purchase_id = ?',
        whereArgs: [r['id']],
      );
      results.add(Purchase.fromMap(
        r,
        items: itemRows.map(PurchaseItem.fromMap).toList(),
      ));
    }
    return results;
  }

  Future<List<SalesReturn>> getSalesReturns(String businessId,
      {DateTime? from, DateTime? to}) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (from != null) {
      where.add('return_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('return_date <= ?');
      args.add(to.toIso8601String());
    }
    final rows = await db.query(
      'sales_returns',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'return_date DESC',
    );
    final results = <SalesReturn>[];
    for (final r in rows) {
      final items = await db.query(
        'sales_return_items',
        where: 'sales_return_id = ?',
        whereArgs: [r['id']],
      );
      results.add(SalesReturn.fromMap(
        r,
        items: items.map(SalesReturnItem.fromMap).toList(),
      ));
    }
    return results;
  }

  Future<List<PurchaseReturn>> getPurchaseReturns(String businessId,
      {DateTime? from, DateTime? to}) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (from != null) {
      where.add('return_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('return_date <= ?');
      args.add(to.toIso8601String());
    }
    final rows = await db.query(
      'purchase_returns',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'return_date DESC',
    );
    final results = <PurchaseReturn>[];
    for (final r in rows) {
      final items = await db.query(
        'purchase_return_items',
        where: 'purchase_return_id = ?',
        whereArgs: [r['id']],
      );
      results.add(PurchaseReturn.fromMap(
        r,
        items: items.map(PurchaseReturnItem.fromMap).toList(),
      ));
    }
    return results;
  }

  Future<List<Expense>> getExpenses(
    String businessId, {
    String? category,
    DateTime? from,
    DateTime? to,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (category != null && category.isNotEmpty && category != 'All') {
      where.add('category = ?');
      args.add(category);
    }
    if (from != null) {
      where.add('expense_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('expense_date <= ?');
      args.add(to.toIso8601String());
    }
    final rows = await db.query(
      'expenses',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'expense_date DESC, created_at DESC',
    );
    return rows.map(Expense.fromMap).toList();
  }

  Future<List<PaymentRecord>> getPayments(
    String businessId, {
    DateTime? from,
    DateTime? to,
    String? cashFlowCategory,
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['business_id = ?'];
    final args = <Object?>[businessId];
    if (from != null) {
      where.add('payment_date >= ?');
      args.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('payment_date <= ?');
      args.add(to.toIso8601String());
    }
    if (cashFlowCategory != null &&
        cashFlowCategory.isNotEmpty &&
        cashFlowCategory != 'All') {
      where.add('cash_flow_category = ?');
      args.add(cashFlowCategory);
    }
    final rows = await db.query(
      'payments',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'payment_date DESC, created_at DESC',
    );
    return rows.map(PaymentRecord.fromMap).toList();
  }
}
