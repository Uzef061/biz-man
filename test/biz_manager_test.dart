import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/database/seed_accounts.dart';
import 'package:biz_manager/data/repositories/accounting_repository.dart';
import 'package:biz_manager/data/repositories/business_repository.dart';
import 'package:biz_manager/data/repositories/inventory_repository.dart';
import 'package:biz_manager/data/repositories/party_repository.dart';
import 'package:biz_manager/data/repositories/sync_repository.dart';
import 'package:biz_manager/data/repositories/transaction_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late BusinessRepository businessRepo;
  late InventoryRepository invRepo;
  late PartyRepository partyRepo;
  late TransactionRepository txRepo;
  late AccountingRepository accRepo;
  late SyncRepository syncRepo;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseHelper.createSchema,
      ),
    );
    DatabaseHelper.instance.setTestDatabase(db);
    businessRepo = BusinessRepository();
    invRepo = InventoryRepository();
    partyRepo = PartyRepository();
    txRepo = TransactionRepository();
    accRepo = AccountingRepository();
    syncRepo = SyncRepository();
  });

  tearDown(() async {
    await db.close();
  });

  test('Weighted Average Cost calculation is accurate', () {
    final wac = InventoryRepository.calculateWeightedAverageCost(
      currentQty: 10,
      currentAvgCost: 100,
      incomingQty: 10,
      incomingUnitCost: 150,
    );
    expect(wac, 125.0);

    final wacZero = InventoryRepository.calculateWeightedAverageCost(
      currentQty: 0,
      currentAvgCost: 0,
      incomingQty: 5,
      incomingUnitCost: 80,
    );
    expect(wacZero, 80.0);
  });

  test('End-to-end atomic accounting, inventory, returns, and balance check', () async {
    final biz = await businessRepo.createBusinessProfile(
      ownerUserId: 'guest-1',
      name: 'Test Grocery',
      businessType: 'Grocery Store',
      openingCash: 10000,
      openingBank: 20000,
    );

    final product = await invRepo.addProduct(
      businessId: biz.id,
      name: 'Rice Bag',
      sku: 'R-001',
      category: 'Grains & Staples',
      unit: 'bag',
      purchaseCost: 100,
      sellingPrice: 150,
      openingQty: 10,
    );

    final customer = await partyRepo.saveCustomer(
      businessId: biz.id,
      name: 'Aarav',
      phone: '9999999999',
    );
    final supplier = await partyRepo.saveSupplier(
      businessId: biz.id,
      name: 'Metro Wholesale',
      phone: '8888888888',
    );

    // 1. Bulk Purchase: 10 bags @ 140 => WAC = (10*100 + 10*140)/20 = 120
    final purchase = await txRepo.recordPurchase(
      businessId: biz.id,
      supplierId: supplier.id,
      supplierName: supplier.name,
      purchaseDate: DateTime.now(),
      items: [
        PurchaseLineDraft(
          productId: product.id,
          productName: product.name,
          quantity: 10,
          unit: product.unit,
          unitCost: 140,
        ),
      ],
      paidAmount: 400,
      paymentMethod: 'cash',
    );
    expect(purchase.dueAmount, 1000);

    final afterPurchase = await invRepo.getProductById(product.id);
    expect(afterPurchase!.saleableQty, 20);
    expect(afterPurchase.purchaseCost, 120);

    // 2. Partial credit sale with idempotency key
    final sale1 = await txRepo.recordSale(
      businessId: biz.id,
      customerId: customer.id,
      customerName: customer.name,
      saleDate: DateTime.now(),
      items: [
        SaleLineDraft(
          productId: product.id,
          productName: product.name,
          quantity: 5,
          unit: product.unit,
          unitPrice: 150,
          unitCost: afterPurchase.purchaseCost,
        ),
      ],
      paidAmount: 500,
      paymentMethod: 'cash',
      idempotencyKey: 'idem-sale-1',
    );
    // Duplicate submission must return the same invoice without deducting stock twice
    final dupSale = await txRepo.recordSale(
      businessId: biz.id,
      customerId: customer.id,
      customerName: customer.name,
      saleDate: DateTime.now(),
      items: [
        SaleLineDraft(
          productId: product.id,
          productName: product.name,
          quantity: 5,
          unit: product.unit,
          unitPrice: 150,
          unitCost: afterPurchase.purchaseCost,
        ),
      ],
      paidAmount: 500,
      paymentMethod: 'cash',
      idempotencyKey: 'idem-sale-1',
    );
    expect(dupSale.invoiceNumber, sale1.invoiceNumber);
    expect(sale1.totalAmount, 750);
    expect(sale1.dueAmount, 250);
    expect(sale1.cogsTotal, 600); // 5 * 120

    final afterSale = await invRepo.getProductById(product.id);
    expect(afterSale!.saleableQty, 15);

    // 3. Sales Return: 1 damaged item — must go to damagedQty, NOT saleableQty!
    await txRepo.recordSalesReturn(
      businessId: biz.id,
      originalSale: sale1,
      items: [
        SalesReturnLineDraft(
          saleItemId: sale1.items.first.id,
          productId: product.id,
          productName: product.name,
          quantity: 1,
          unitPrice: 150,
          unitCost: 120,
          isDamaged: true,
          reason: 'Torn bag',
        ),
      ],
      refundMethod: 'due_adjustment',
    );
    final afterReturn = await invRepo.getProductById(product.id);
    expect(afterReturn!.saleableQty, 15);
    expect(afterReturn.damagedQty, 1);

    // 4. Record Expense + Cash->Bank transfer
    await txRepo.recordExpense(
      businessId: biz.id,
      category: 'Rent',
      amount: 1000,
      expenseDate: DateTime.now(),
      paymentMethod: 'bank',
    );
    await txRepo.recordCashFlowEntry(
      businessId: biz.id,
      type: 'transfer',
      amount: 500,
      date: DateTime.now(),
      fromAccountCode: SeedAccounts.cash,
      toAccountCode: SeedAccounts.bank,
      cashFlowCategory: 'operating',
    );

    // 5. Verify Trial Balance is strictly balanced!
    final tb = await accRepo.getTrialBalance(biz.id);
    final totalDr = tb.fold<double>(0, (s, r) => s + r.debit);
    final totalCr = tb.fold<double>(0, (s, r) => s + r.credit);
    expect((totalDr - totalCr).abs() < 0.01, isTrue, reason: 'DR $totalDr != CR $totalCr');

    // 6. Verify Balance Sheet fundamental equation: Assets == Liabilities + Equity
    final bs = await accRepo.getBalanceSheet(biz.id);
    expect(
      (bs.totalAssets - (bs.totalLiabilities + bs.totalEquity)).abs() < 0.01,
      isTrue,
      reason: 'Assets ${bs.totalAssets} != L+E ${bs.totalLiabilities + bs.totalEquity}',
    );

    // 7. Verify sync queue captured pending offline operations
    final pendingCount = await syncRepo.getPendingCount(biz.id);
    expect(pendingCount, greaterThan(0));
  });

  test('Audit regressions: isolation, return splits, stock guards, idempotency, rounding', () async {
    final bizA = await businessRepo.createBusinessProfile(
      ownerUserId: 'user-a',
      name: 'Shop A',
      businessType: 'Retail Shop',
      openingCash: 5000,
    );
    // User B must NOT see User A's business
    final bizB = await businessRepo.getPrimaryBusinessForUser('user-b');
    expect(bizB, isNull);

    final product = await invRepo.addProduct(
      businessId: bizA.id,
      name: 'Widget',
      unit: 'pcs',
      purchaseCost: 50,
      sellingPrice: 100,
      openingQty: 5,
    );
    final customer = await partyRepo.saveCustomer(businessId: bizA.id, name: 'Bob');
    final supplier = await partyRepo.saveSupplier(businessId: bizA.id, name: 'SupCo');

    // Sale of 3 units for 300: paid 200, due 100
    final sale = await txRepo.recordSale(
      businessId: bizA.id,
      customerId: customer.id,
      customerName: customer.name,
      saleDate: DateTime.now(),
      items: [
        SaleLineDraft(
          productId: product.id,
          productName: product.name,
          quantity: 3,
          unit: 'pcs',
          unitPrice: 100,
          unitCost: 50,
        ),
      ],
      paidAmount: 200,
      paymentMethod: 'cash',
    );

    // Return 2 units (200) via due_adjustment when customer only owes 100:
    // Must reduce AR/balance_due by 100 and add 100 to store_credit!
    await txRepo.recordSalesReturn(
      businessId: bizA.id,
      originalSale: sale,
      items: [
        SalesReturnLineDraft(
          saleItemId: sale.items.first.id,
          productId: product.id,
          productName: product.name,
          quantity: 2,
          unitPrice: 100,
          unitCost: 50,
        ),
      ],
      refundMethod: 'due_adjustment',
    );
    final updatedCust = (await partyRepo.getCustomers(bizA.id)).first;
    expect(updatedCust.balanceDue, 0);
    expect(updatedCust.storeCredit, 100);
    final arBal = await accRepo.getAccountBalance(bizA.id, SeedAccounts.accountsReceivable);
    final scBal = await accRepo.getAccountBalance(bizA.id, SeedAccounts.storeCredit);
    expect(arBal, 0);
    expect(scBal, 100);

    // Idempotent purchase, expense, cash flow, and supplier payment
    final pur = await txRepo.recordPurchase(
      businessId: bizA.id,
      supplierId: supplier.id,
      supplierName: supplier.name,
      purchaseDate: DateTime.now(),
      items: [
        PurchaseLineDraft(
          productId: product.id,
          productName: product.name,
          quantity: 2,
          unit: 'pcs',
          unitCost: 50,
        ),
      ],
      paidAmount: 0,
      paymentMethod: 'credit',
      idempotencyKey: 'idem-pur-1',
    );
    final purDup = await txRepo.recordPurchase(
      businessId: bizA.id,
      supplierId: supplier.id,
      supplierName: supplier.name,
      purchaseDate: DateTime.now(),
      items: [
        PurchaseLineDraft(
          productId: product.id,
          productName: product.name,
          quantity: 2,
          unit: 'pcs',
          unitCost: 50,
        ),
      ],
      paidAmount: 0,
      paymentMethod: 'credit',
      idempotencyKey: 'idem-pur-1',
    );
    expect(purDup.referenceNumber, pur.referenceNumber);

    // Purchase return exceeding supplier due must fail cleanly
    await expectLater(
      () => partyRepo.makeSupplierPayment(
        businessId: bizA.id,
        supplierId: supplier.id,
        amount: 500,
        paymentMethod: 'cash',
        paymentDate: DateTime.now(),
      ),
      throwsStateError,
    );

    // Duplicate expense with same idempotencyKey must NOT double-post
    final exp1 = await txRepo.recordExpense(
      businessId: bizA.id,
      category: 'Internet',
      amount: 100,
      expenseDate: DateTime.now(),
      paymentMethod: 'cash',
      idempotencyKey: 'idem-exp-1',
    );
    final exp2 = await txRepo.recordExpense(
      businessId: bizA.id,
      category: 'Internet',
      amount: 100,
      expenseDate: DateTime.now(),
      paymentMethod: 'cash',
      idempotencyKey: 'idem-exp-1',
    );
    expect(exp2.referenceNumber, exp1.referenceNumber);

    // Trial balance & exact ledger rounding check
    final tb = await accRepo.getTrialBalance(bizA.id);
    final dr = tb.fold<double>(0, (s, r) => s + r.debit);
    final cr = tb.fold<double>(0, (s, r) => s + r.credit);
    expect((dr - cr).abs() < 0.001, isTrue);

    // Cash flow summary reflects investing + financing separately from operating
    await txRepo.recordCashFlowEntry(
      businessId: bizA.id,
      type: 'financing',
      amount: 2000,
      date: DateTime.now(),
      fromAccountCode: SeedAccounts.ownerCapital,
      toAccountCode: SeedAccounts.bank,
      cashFlowCategory: 'financing',
      paymentMethod: 'bank',
      idempotencyKey: 'idem-cf-1',
    );
    await txRepo.recordCashFlowEntry(
      businessId: bizA.id,
      type: 'investing',
      amount: 800,
      date: DateTime.now(),
      fromAccountCode: SeedAccounts.bank,
      toAccountCode: SeedAccounts.fixedAssets,
      cashFlowCategory: 'investing',
      paymentMethod: 'bank',
    );
    final cf = await accRepo.getCashFlowSummary(bizA.id);
    expect(cf.financingNet, 2000);
    expect(cf.investingNet, -800);
    expect(cf.operatingNet, 100); // +200 sale receipt - 100 internet expense

    // Phase 2 integrity checks:
    // 1. Over-removal in adjustStock must throw instead of desyncing GL vs physical stock
    await expectLater(
      () => invRepo.adjustStock(
        businessId: bizA.id,
        productId: product.id,
        quantityChange: -999,
        stockBucket: 'saleable',
        reason: 'Over-removal test',
      ),
      throwsStateError,
    );

    // 2. moveFromSaleableToDamaged & manual journal entry must enqueue sync_queue entries
    final beforeSync = await syncRepo.getPendingCount(bizA.id);
    await invRepo.adjustStock(
      businessId: bizA.id,
      productId: product.id,
      quantityChange: 1,
      stockBucket: 'saleable',
      reason: 'Shelf damage',
      moveFromSaleableToDamaged: true,
    );
    await accRepo.postManualJournalEntry(
      businessId: bizA.id,
      entryDate: DateTime.now(),
      description: 'Manual audit adjustment',
      debitAccountCode: SeedAccounts.otherExpense,
      creditAccountCode: SeedAccounts.cash,
      amount: 50,
    );
    final afterSync = await syncRepo.getPendingCount(bizA.id);
    expect(afterSync, beforeSync + 2);
  });
}
