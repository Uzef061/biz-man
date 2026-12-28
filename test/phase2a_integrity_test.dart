import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/database/seed_accounts.dart';
import 'package:biz_manager/data/repositories/accounting_repository.dart';
import 'package:biz_manager/data/repositories/business_repository.dart';
import 'package:biz_manager/data/repositories/inventory_repository.dart';
import 'package:biz_manager/data/repositories/party_repository.dart';
import 'package:biz_manager/data/repositories/sync_repository.dart';
import 'package:biz_manager/data/repositories/transaction_repository.dart';
import 'package:biz_manager/ui/providers/business_provider.dart';
import 'package:biz_manager/ui/providers/inventory_provider.dart';
import 'package:biz_manager/ui/providers/operations_provider.dart';
import 'package:biz_manager/ui/providers/party_provider.dart';
import 'package:biz_manager/ui/providers/productivity_provider.dart';
import 'package:biz_manager/ui/providers/sync_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseHelper.createSchema,
        onUpgrade: DatabaseHelper.upgradeSchema,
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

  Future<void> assertBooksBalanced(String businessId) async {
    final tb = await accRepo.getTrialBalance(businessId);
    final dr = tb.fold<double>(0, (s, r) => s + r.debit);
    final cr = tb.fold<double>(0, (s, r) => s + r.credit);
    expect(
      (dr - cr).abs() < 0.005,
      isTrue,
      reason: 'Trial Balance mismatch: DR=$dr CR=$cr',
    );
    final bs = await accRepo.getBalanceSheet(businessId);
    expect(
      (bs.totalAssets - (bs.totalLiabilities + bs.totalEquity)).abs() < 0.005,
      isTrue,
      reason: 'Balance Sheet mismatch: A=${bs.totalAssets} L+E=${bs.totalLiabilities + bs.totalEquity}',
    );
  }

  test('Sales return with bill discount only allocates discount proportionally', () async {
    final biz = await businessRepo.createBusinessProfile(
      ownerUserId: 'u1',
      name: 'Disc Shop',
      businessType: 'Retail Shop',
      openingCash: 5000,
    );
    final p = await invRepo.addProduct(
      businessId: biz.id,
      name: 'Shirt',
      unit: 'pcs',
      purchaseCost: 50,
      sellingPrice: 100,
      openingQty: 10,
    );
    final sale = await txRepo.recordSale(
      businessId: biz.id,
      saleDate: DateTime.now(),
      items: [
        SaleLineDraft(
          productId: p.id,
          productName: p.name,
          quantity: 2,
          unit: 'pcs',
          unitPrice: 100,
          unitCost: 50,
        ),
      ],
      discountAmount: 20, // 10% discount -> net 180
      taxAmount: 0,
      paidAmount: 180,
      paymentMethod: 'cash',
    );
    final ret = await txRepo.recordSalesReturn(
      businessId: biz.id,
      originalSale: sale,
      items: [
        SalesReturnLineDraft(
          saleItemId: sale.items.first.id,
          productId: p.id,
          productName: p.name,
          quantity: 1,
          unitPrice: 100,
          unitCost: 50,
        ),
      ],
      refundMethod: 'cash',
    );
    expect(ret.totalAmount, 90.0); // 100 - 10 pro-rata discount
    await assertBooksBalanced(biz.id);
  });

  test('Sales return with tax only reverses Tax Payable proportionally', () async {
    final biz = await businessRepo.createBusinessProfile(
      ownerUserId: 'u1',
      name: 'Tax Shop',
      businessType: 'Retail Shop',
      openingCash: 5000,
    );
    final p = await invRepo.addProduct(
      businessId: biz.id,
      name: 'Lamp',
      unit: 'pcs',
      purchaseCost: 40,
      sellingPrice: 100,
      openingQty: 10,
    );
    final sale = await txRepo.recordSale(
      businessId: biz.id,
      saleDate: DateTime.now(),
      items: [
        SaleLineDraft(
          productId: p.id,
          productName: p.name,
          quantity: 2,
          unit: 'pcs',
          unitPrice: 100,
          unitCost: 40,
        ),
      ],
      discountAmount: 0,
      taxAmount: 36, // 18% GST on 200
      paidAmount: 236,
      paymentMethod: 'bank',
    );
    final ret = await txRepo.recordSalesReturn(
      businessId: biz.id,
      originalSale: sale,
      items: [
        SalesReturnLineDraft(
          saleItemId: sale.items.first.id,
          productId: p.id,
          productName: p.name,
          quantity: 1,
          unitPrice: 100,
          unitCost: 40,
        ),
      ],
      refundMethod: 'bank',
    );
    expect(ret.totalAmount, 118.0);
    final taxBal = await accRepo.getAccountBalance(biz.id, SeedAccounts.taxPayable);
    expect(taxBal, 18.0);
    await assertBooksBalanced(biz.id);
  });

  test('Multiple partial sales returns with discount + tax + rounding reconcile exactly', () async {
    final biz = await businessRepo.createBusinessProfile(
      ownerUserId: 'u1',
      name: 'Rounding Mart',
      businessType: 'Grocery Store',
      openingCash: 10000,
    );
    final p = await invRepo.addProduct(
      businessId: biz.id,
      name: 'Coffee',
      unit: 'pack',
      purchaseCost: 60,
      sellingPrice: 100,
      openingQty: 10,
    );
    // Subtotal 300, Discount 10 -> Net 290, Tax 52.20 (18% of 290), Total 342.20
    final sale = await txRepo.recordSale(
      businessId: biz.id,
      saleDate: DateTime.now(),
      items: [
        SaleLineDraft(
          productId: p.id,
          productName: p.name,
          quantity: 3,
          unit: 'pack',
          unitPrice: 100,
          unitCost: 60,
        ),
      ],
      discountAmount: 10,
      taxAmount: 52.20,
      paidAmount: 342.20,
      paymentMethod: 'cash',
    );

    final r1 = await txRepo.recordSalesReturn(
      businessId: biz.id,
      originalSale: sale,
      items: [
        SalesReturnLineDraft(
          saleItemId: sale.items.first.id,
          productId: p.id,
          productName: p.name,
          quantity: 1,
          unitPrice: 100,
          unitCost: 60,
        ),
      ],
      refundMethod: 'cash',
      idempotencyKey: 'sr-idem-1',
    );
    // Duplicate retry with same idempotencyKey must return same credit note!
    final r1Dup = await txRepo.recordSalesReturn(
      businessId: biz.id,
      originalSale: sale,
      items: [
        SalesReturnLineDraft(
          saleItemId: sale.items.first.id,
          productId: p.id,
          productName: p.name,
          quantity: 1,
          unitPrice: 100,
          unitCost: 60,
        ),
      ],
      refundMethod: 'cash',
      idempotencyKey: 'sr-idem-1',
    );
    expect(r1Dup.creditNoteNumber, r1.creditNoteNumber);

    final r2 = await txRepo.recordSalesReturn(
      businessId: biz.id,
      originalSale: sale,
      items: [
        SalesReturnLineDraft(
          saleItemId: sale.items.first.id,
          productId: p.id,
          productName: p.name,
          quantity: 1,
          unitPrice: 100,
          unitCost: 60,
        ),
      ],
      refundMethod: 'cash',
    );

    // Final partial return absorbs rounding residual so sum == 342.20 exactly!
    final r3 = await txRepo.recordSalesReturn(
      businessId: biz.id,
      originalSale: sale,
      items: [
        SalesReturnLineDraft(
          saleItemId: sale.items.first.id,
          productId: p.id,
          productName: p.name,
          quantity: 1,
          unitPrice: 100,
          unitCost: 60,
        ),
      ],
      refundMethod: 'cash',
    );

    final totalRefunded = r1.totalAmount + r2.totalAmount + r3.totalAmount;
    expect((totalRefunded - 342.20).abs() < 0.001, isTrue);

    final taxBal = await accRepo.getAccountBalance(biz.id, SeedAccounts.taxPayable);
    final revBal = await accRepo.getAccountBalance(biz.id, SeedAccounts.salesRevenue);
    final retBal = await accRepo.getAccountBalance(biz.id, SeedAccounts.salesReturns);
    expect(taxBal.abs() < 0.001, isTrue);
    // Sales Returns (4100) is a contra-revenue account (credit-normal type='revenue'),
    // so full return gives revBal = +290 and retBal = -290 (net = 0).
    expect((revBal + retBal).abs() < 0.001, isTrue);

    // Attempted over-return after 100% returned must throw cleanly.
    await expectLater(
      () => txRepo.recordSalesReturn(
        businessId: biz.id,
        originalSale: sale,
        items: [
          SalesReturnLineDraft(
            saleItemId: sale.items.first.id,
            productId: p.id,
            productName: p.name,
            quantity: 1,
            unitPrice: 100,
            unitCost: 60,
          ),
        ],
        refundMethod: 'cash',
      ),
      throwsStateError,
    );

    await assertBooksBalanced(biz.id);
  });

  test('Purchase return with discount + tax reverses inventory and Tax Payable accurately', () async {
    final biz = await businessRepo.createBusinessProfile(
      ownerUserId: 'u1',
      name: 'Supply Store',
      businessType: 'Wholesale / Distribution',
      openingCash: 10000,
    );
    final p = await invRepo.addProduct(
      businessId: biz.id,
      name: 'Oil Tin',
      unit: 'tin',
      purchaseCost: 100,
      sellingPrice: 150,
      openingQty: 0,
    );
    final sup = await partyRepo.saveSupplier(businessId: biz.id, name: 'BulkCo');

    // Subtotal 400, Discount 40 -> Net 360, Tax 36 (10% of 360), Total 396
    final pur = await txRepo.recordPurchase(
      businessId: biz.id,
      supplierId: sup.id,
      supplierName: sup.name,
      purchaseDate: DateTime.now(),
      items: [
        PurchaseLineDraft(
          productId: p.id,
          productName: p.name,
          quantity: 4,
          unit: 'tin',
          unitCost: 100,
        ),
      ],
      discountAmount: 40,
      taxAmount: 36,
      paidAmount: 0,
      paymentMethod: 'credit',
    );

    final pr = await txRepo.recordPurchaseReturn(
      businessId: biz.id,
      originalPurchase: pur,
      items: [
        PurchaseReturnLineDraft(
          purchaseItemId: pur.items.first.id,
          productId: p.id,
          productName: p.name,
          quantity: 2,
          unitCost: 100,
        ),
      ],
      refundMethod: 'due_adjustment',
      idempotencyKey: 'pr-idem-1',
    );
    final prDup = await txRepo.recordPurchaseReturn(
      businessId: biz.id,
      originalPurchase: pur,
      items: [
        PurchaseReturnLineDraft(
          purchaseItemId: pur.items.first.id,
          productId: p.id,
          productName: p.name,
          quantity: 2,
          unitCost: 100,
        ),
      ],
      refundMethod: 'due_adjustment',
      idempotencyKey: 'pr-idem-1',
    );
    expect(prDup.debitNoteNumber, pr.debitNoteNumber);
    expect(pr.totalAmount, 198.0); // half of 396

    final supAfter = (await partyRepo.getSuppliers(biz.id)).first;
    expect(supAfter.balanceDue, 198.0);
    await assertBooksBalanced(biz.id);
  });

  test('Manual journal entry idempotency prevents duplicate postings & queues sync', () async {
    final biz = await businessRepo.createBusinessProfile(
      ownerUserId: 'u1',
      name: 'Ledger Shop',
      businessType: 'Retail Shop',
      openingCash: 1000,
    );
    final syncBefore = await syncRepo.getPendingCount(biz.id);
    await accRepo.postManualJournalEntry(
      businessId: biz.id,
      entryDate: DateTime.now(),
      description: 'Petty expense adjustment',
      debitAccountCode: SeedAccounts.otherExpense,
      creditAccountCode: SeedAccounts.cash,
      amount: 100,
      idempotencyKey: 'jrn-idem-1',
    );
    await accRepo.postManualJournalEntry(
      businessId: biz.id,
      entryDate: DateTime.now(),
      description: 'Petty expense adjustment',
      debitAccountCode: SeedAccounts.otherExpense,
      creditAccountCode: SeedAccounts.cash,
      amount: 100,
      idempotencyKey: 'jrn-idem-1',
    );
    expect(await syncRepo.getPendingCount(biz.id), syncBefore + 1);
    expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.cash), 900.0);
    await assertBooksBalanced(biz.id);
  });

  test('Account switching clears all providers and isolates in-memory state', () async {
    final bizA = await businessRepo.createBusinessProfile(
      ownerUserId: 'account-a',
      name: 'Account A Shop',
      businessType: 'Retail Shop',
      openingCash: 500,
    );
    await invRepo.addProduct(
      businessId: bizA.id,
      name: 'A-Product',
      purchaseCost: 10,
      sellingPrice: 20,
      openingQty: 5,
    );
    await partyRepo.saveCustomer(businessId: bizA.id, name: 'A-Customer');

    final bizProv = BusinessProvider();
    final invProv = InventoryProvider();
    final partyProv = PartyProvider();
    final opsProv = OperationsProvider();
    final prodProv = ProductivityProvider();
    final syncProv = SyncProvider();

    await bizProv.loadForUser('account-a');
    await invProv.load(bizA.id);
    await partyProv.load(bizA.id);
    await opsProv.loadAll(bizA.id);
    await prodProv.load(bizA.id);
    await syncProv.refresh(bizA.id);

    expect(bizProv.profile?.name, 'Account A Shop');
    expect(invProv.products.length, 1);
    expect(partyProv.customers.length, 1);
    expect(syncProv.pendingCount, greaterThan(0));

    // Clear on sign-out / switch
    bizProv.clear();
    invProv.clear();
    partyProv.clear();
    opsProv.clear();
    prodProv.clear();
    syncProv.clear();

    expect(bizProv.profile, isNull);
    expect(bizProv.checked, isFalse);
    expect(invProv.products, isEmpty);
    expect(partyProv.customers, isEmpty);
    expect(opsProv.sales, isEmpty);
    expect(prodProv.reminders, isEmpty);
    expect(syncProv.pendingCount, 0);

    // Loading account-b (which has no business) must stay empty
    await bizProv.loadForUser('account-b');
    expect(bizProv.hasBusiness, isFalse);
    expect(bizProv.profile, isNull);
  });
}
