import 'package:biz_manager/core/theme/app_theme.dart';
import 'package:biz_manager/core/utils/id_generator.dart';
import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/database/seed_accounts.dart';
import 'package:biz_manager/data/repositories/accounting_repository.dart';
import 'package:biz_manager/data/repositories/business_repository.dart';
import 'package:biz_manager/data/repositories/inventory_repository.dart';
import 'package:biz_manager/data/repositories/party_repository.dart';
import 'package:biz_manager/data/repositories/productivity_repository.dart';
import 'package:biz_manager/data/repositories/transaction_repository.dart';
import 'package:biz_manager/data/services/secure_token_service.dart';
import 'package:biz_manager/data/services/sync_api_client.dart';
import 'package:biz_manager/domain/models/productivity.dart';
import 'package:biz_manager/domain/models/purchase.dart';
import 'package:biz_manager/domain/models/sale.dart';
import 'package:biz_manager/ui/providers/auth_provider.dart';
import 'package:biz_manager/ui/providers/business_provider.dart';
import 'package:biz_manager/ui/providers/inventory_provider.dart';
import 'package:biz_manager/ui/providers/operations_provider.dart';
import 'package:biz_manager/ui/providers/party_provider.dart';
import 'package:biz_manager/ui/providers/productivity_provider.dart';
import 'package:biz_manager/ui/providers/sync_provider.dart';
import 'package:biz_manager/ui/providers/theme_provider.dart';
import 'package:biz_manager/ui/screens/reports/reports_screen.dart';
import 'package:biz_manager/ui/screens/shell/main_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> _data = {};

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> delete(String key) async => _data.remove(key);
}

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
  late ProductivityRepository prodRepo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 2,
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
    prodRepo = ProductivityRepository();
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> assertBooksBalanced(String businessId) async {
    final tb = await accRepo.getTrialBalance(businessId);
    final dr = tb.fold<double>(0, (s, r) => s + r.debit);
    final cr = tb.fold<double>(0, (s, r) => s + r.credit);
    expect((dr - cr).abs() < 0.005, isTrue, reason: 'TB mismatch: DR=$dr CR=$cr');

    final bs = await accRepo.getBalanceSheet(businessId);
    final liabAndEq = bs.totalLiabilities + bs.totalEquity;
    expect((bs.totalAssets - liabAndEq).abs() < 0.005, isTrue,
        reason: 'BS mismatch: A=${bs.totalAssets} L+E=$liabAndEq');
  }

  group('Task 1 — Security', () {
    test('HTTPS enforcement rejects insecure remote URLs and allows debug loopback', () {
      expect(
        SyncApiClient.validateEndpointUrl('https://api.example.com/v1', allowLocalHttp: false).isValid,
        isTrue,
      );
      expect(
        SyncApiClient.validateEndpointUrl('http://api.example.com/v1', allowLocalHttp: false).isValid,
        isFalse,
      );
      expect(
        SyncApiClient.validateEndpointUrl('http://api.example.com/v1', allowLocalHttp: true).isValid,
        isFalse,
      );
      expect(
        SyncApiClient.validateEndpointUrl('http://localhost:8080', allowLocalHttp: false).isValid,
        isFalse,
      );
      expect(
        SyncApiClient.validateEndpointUrl('http://localhost:8080', allowLocalHttp: true).isValid,
        isTrue,
      );
      expect(
        SyncApiClient.validateEndpointUrl('http://127.0.0.1:3000/api', allowLocalHttp: true).isValid,
        isTrue,
      );
      expect(
        SyncApiClient.validateEndpointUrl('http://10.0.2.2:8000', allowLocalHttp: true).isValid,
        isTrue,
      );
      expect(
        SyncApiClient.validateEndpointUrl('ftp://api.example.com', allowLocalHttp: true).isValid,
        isFalse,
      );
      expect(
        SyncApiClient.validateEndpointUrl('https://user:pass@api.example.com', allowLocalHttp: false).isValid,
        isFalse,
      );
      expect(
        SyncApiClient.validateEndpointUrl('not a url', allowLocalHttp: false).isValid,
        isFalse,
      );
    });

    test('SecureTokenService persists, reads, deletes and clears tokens safely', () async {
      final store = _InMemorySecureStore();
      final service = SecureTokenService(store: store);

      expect(await service.readSyncBearerToken(), isNull);
      await service.saveSyncBearerToken('  tok_abc_123  ');
      expect(await service.readSyncBearerToken(), 'tok_abc_123');

      await service.saveAuthToken('auth_xyz');
      expect(await service.readAuthToken(), 'auth_xyz');

      await service.deleteSyncBearerToken();
      expect(await service.readSyncBearerToken(), isNull);
      expect(await service.readAuthToken(), 'auth_xyz');

      await service.clearAllTokens();
      expect(await service.readAuthToken(), isNull);
    });

    test('SyncProvider validates URL before saving and tracks bearer token securely', () async {
      final store = _InMemorySecureStore();
      final tokenSvc = SecureTokenService(store: store);
      final prov = SyncProvider(tokenService: tokenSvc);

      await expectLater(
        () => prov.setBaseUrl('http://prod.example.com', allowLocalHttp: false),
        throwsA(isA<FormatException>()),
      );
      expect(prov.baseUrl, isEmpty);

      await prov.setBaseUrl('https://sync.example.com', allowLocalHttp: false);
      expect(prov.baseUrl, 'https://sync.example.com');

      await prov.saveBearerToken('secret_token_value');
      expect(prov.hasBearerToken, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().any((k) => k.contains('token')), isFalse);

      await prov.clearBearerToken();
      expect(prov.hasBearerToken, isFalse);
    });
  });

  group('Database v1 -> v2 Migration', () {
    test('upgradeSchema adds Phase 2B columns idempotently without losing rows', () async {
      final v1Db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          singleInstance: false,
          version: 1,
          onCreate: (d, _) async {
            await d.execute('CREATE TABLE customers (id TEXT PRIMARY KEY, name TEXT NOT NULL)');
            await d.execute('CREATE TABLE suppliers (id TEXT PRIMARY KEY, name TEXT NOT NULL)');
            await d.execute('CREATE TABLE sales (id TEXT PRIMARY KEY, paid_amount REAL NOT NULL DEFAULT 0)');
            await d.execute('CREATE TABLE expenses (id TEXT PRIMARY KEY, amount REAL NOT NULL)');
            await d.insert('customers', {'id': 'c1', 'name': 'Legacy Cust'});
          },
        ),
      );
      await DatabaseHelper.upgradeSchema(v1Db, 1, 2);
      // Run twice to ensure idempotency
      await DatabaseHelper.upgradeSchema(v1Db, 1, 2);

      final cust = (await v1Db.query('customers', where: 'id = ?', whereArgs: ['c1'])).first;
      expect(cust['name'], 'Legacy Cust');
      expect(cust['notes'], '');

      final supCols = (await v1Db.rawQuery('PRAGMA table_info(suppliers)')).map((e) => e['name']);
      expect(supCols, contains('notes'));

      final saleCols = (await v1Db.rawQuery('PRAGMA table_info(sales)')).map((e) => e['name']);
      expect(saleCols, contains('store_credit_applied'));

      final expCols = (await v1Db.rawQuery('PRAGMA table_info(expenses)')).map((e) => e['name']);
      expect(expCols, containsAll(['is_voided', 'void_reason']));
      await v1Db.close();
    });
  });

  group('Task 2 — Store Credit Redemption', () {
    test('Partial & full store credit redemption reduces GL 2200 and keeps books balanced', () async {
      final biz = await businessRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Credit Shop',
        businessType: 'Retail Shop',
        openingCash: 1000,
      );
      final prod = await invRepo.addProduct(
        businessId: biz.id,
        name: 'Mug',
        unit: 'pcs',
        purchaseCost: 40,
        sellingPrice: 100,
        openingQty: 10,
      );
      final cust = await partyRepo.saveCustomer(businessId: biz.id, name: 'Asha');

      // Initial sale of 2 mugs = 200 cash
      final sale1 = await txRepo.recordSale(
        businessId: biz.id,
        customerId: cust.id,
        customerName: cust.name,
        saleDate: DateTime.now(),
        items: [
          SaleLineDraft(
            productId: prod.id,
            productName: prod.name,
            quantity: 2,
            unit: 'pcs',
            unitPrice: 100,
            unitCost: 40,
          ),
        ],
        paidAmount: 200,
        paymentMethod: 'cash',
      );
      // Return 1 mug for store credit => store credit = 100, GL 2200 = +100
      await txRepo.recordSalesReturn(
        businessId: biz.id,
        originalSale: sale1,
        items: [
          SalesReturnLineDraft(
            saleItemId: sale1.items.first.id,
            productId: prod.id,
            productName: prod.name,
            quantity: 1,
            unitPrice: 100,
            unitCost: 40,
          ),
        ],
        refundMethod: 'store_credit',
      );

      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.storeCredit), closeTo(100, 0.01));

      // Attempt over-redemption (>100) fails
      await expectLater(
        () => txRepo.recordSale(
          businessId: biz.id,
          customerId: cust.id,
          customerName: cust.name,
          saleDate: DateTime.now(),
          items: [
            SaleLineDraft(
              productId: prod.id,
              productName: prod.name,
              quantity: 2,
              unit: 'pcs',
              unitPrice: 100,
              unitCost: 40,
            ),
          ],
          storeCreditApplied: 150,
          paidAmount: 50,
          paymentMethod: 'cash',
        ),
        throwsA(isA<StateError>()),
      );

      // Walk-in store credit fails
      await expectLater(
        () => txRepo.recordSale(
          businessId: biz.id,
          saleDate: DateTime.now(),
          items: [
            SaleLineDraft(
              productId: prod.id,
              productName: prod.name,
              quantity: 1,
              unit: 'pcs',
              unitPrice: 100,
              unitCost: 40,
            ),
          ],
          storeCreditApplied: 20,
          paidAmount: 80,
          paymentMethod: 'cash',
        ),
        throwsA(isA<StateError>()),
      );

      // Mixed payment: total 200 = 60 store credit + 100 cash + 40 due
      final idemKey = IdGenerator.newId();
      final mixed = await txRepo.recordSale(
        businessId: biz.id,
        customerId: cust.id,
        customerName: cust.name,
        saleDate: DateTime.now(),
        items: [
          SaleLineDraft(
            productId: prod.id,
            productName: prod.name,
            quantity: 2,
            unit: 'pcs',
            unitPrice: 100,
            unitCost: 40,
          ),
        ],
        storeCreditApplied: 60,
        paidAmount: 100,
        paymentMethod: 'cash',
        idempotencyKey: idemKey,
      );
      expect(mixed.storeCreditApplied, closeTo(60, 0.01));
      expect(mixed.paidAmount, closeTo(100, 0.01));
      expect(mixed.dueAmount, closeTo(40, 0.01));
      expect(mixed.paymentStatus, 'partial');

      // Retry with same idempotency key does NOT double-redeem
      await txRepo.recordSale(
        businessId: biz.id,
        customerId: cust.id,
        customerName: cust.name,
        saleDate: DateTime.now(),
        items: [
          SaleLineDraft(
            productId: prod.id,
            productName: prod.name,
            quantity: 2,
            unit: 'pcs',
            unitPrice: 100,
            unitCost: 40,
          ),
        ],
        storeCreditApplied: 60,
        paidAmount: 100,
        paymentMethod: 'cash',
        idempotencyKey: idemKey,
      );

      final custAfter = (await partyRepo.getCustomers(biz.id)).first;
      expect(custAfter.storeCredit, closeTo(40, 0.01));
      expect(custAfter.balanceDue, closeTo(40, 0.01));
      // GL 2200 reduced from 100 to 40
      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.storeCredit), closeTo(40, 0.01));
      // Revenue is NOT reduced by store credit (200 + 200 = 400)
      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.salesRevenue), closeTo(400, 0.01));

      await assertBooksBalanced(biz.id);
    });
  });

  group('Task 3 — Expense Edit/Void & Party Profile Edit/Delete', () {
    test('Expense edit reclassifies GL account and void reverses cleanly', () async {
      final biz = await businessRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Expense Shop',
        businessType: 'Retail Shop',
        openingCash: 5000,
      );
      final exp = await txRepo.recordExpense(
        businessId: biz.id,
        category: 'Electricity',
        amount: 300,
        expenseDate: DateTime.now(),
        paymentMethod: 'cash',
        description: 'Monthly power',
      );
      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.cash), closeTo(4700, 0.01));
      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.electricityExpense), closeTo(300, 0.01));

      // Edit category to Rent -> reclass journal entry moves 300 to Rent
      final edited = await txRepo.updateExpenseMetadata(
        businessId: biz.id,
        expenseId: exp.id,
        category: 'Rent',
        expenseDate: exp.expenseDate,
        description: 'Actually shop rent',
      );
      expect(edited.referenceNumber, exp.referenceNumber);
      expect(edited.amount, exp.amount);
      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.electricityExpense), closeTo(0, 0.01));
      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.rentExpense), closeTo(300, 0.01));
      await assertBooksBalanced(biz.id);

      // Void expense -> cash restored to 5000, rent expense back to 0
      final voided = await txRepo.voidExpense(
        businessId: biz.id,
        expenseId: exp.id,
        reason: 'Entered in error',
      );
      expect(voided.isVoided, isTrue);
      expect(voided.voidReason, 'Entered in error');
      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.cash), closeTo(5000, 0.01));
      expect(await accRepo.getAccountBalance(biz.id, SeedAccounts.rentExpense), closeTo(0, 0.01));

      // Double void rejected
      await expectLater(
        () => txRepo.voidExpense(businessId: biz.id, expenseId: exp.id),
        throwsA(isA<StateError>()),
      );

      // OperationsProvider excludes voided expense from todayExpenses
      final ops = OperationsProvider();
      await ops.loadAll(biz.id);
      expect(ops.todayExpenses, closeTo(0, 0.01));
      await assertBooksBalanced(biz.id);
    });

    test('Party edit preserves historical balances and deletion is restricted when used', () async {
      final biz = await businessRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Party Shop',
        businessType: 'Retail Shop',
        openingCash: 1000,
      );
      final p = await invRepo.addProduct(
        businessId: biz.id,
        name: 'Pen',
        unit: 'pcs',
        purchaseCost: 5,
        sellingPrice: 10,
        openingQty: 50,
      );

      final unusedCust = await partyRepo.saveCustomer(businessId: biz.id, name: 'Unused');
      await partyRepo.deleteCustomerIfUnused(biz.id, unusedCust.id);
      expect(await partyRepo.getCustomers(biz.id), isEmpty);

      final usedCust = await partyRepo.saveCustomer(
        businessId: biz.id,
        name: 'Ravi',
        notes: 'VIP',
      );
      await txRepo.recordSale(
        businessId: biz.id,
        customerId: usedCust.id,
        customerName: usedCust.name,
        saleDate: DateTime.now(),
        items: [
          SaleLineDraft(
            productId: p.id,
            productName: p.name,
            quantity: 5,
            unit: 'pcs',
            unitPrice: 10,
            unitCost: 5,
          ),
        ],
        paidAmount: 20,
        paymentMethod: 'cash',
      );

      final edited = await partyRepo.saveCustomer(
        id: usedCust.id,
        businessId: biz.id,
        name: 'Ravi Kumar',
        phone: '9999999999',
        notes: 'Updated note',
      );
      expect(edited.notes, 'Updated note');
      expect(edited.balanceDue, closeTo(30, 0.01));
      expect(edited.totalPurchases, closeTo(50, 0.01));

      await expectLater(
        () => partyRepo.deleteCustomerIfUnused(biz.id, usedCust.id),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('Task 4 — Due Dates & Overdue Tracking', () {
    test('Overdue logic handles day boundaries, partial payments, and settled balances', () {
      final today = DateTime(2026, 6, 15, 12, 0);
      final yesterday = DateTime(2026, 6, 14, 23, 59);
      final tomorrow = DateTime(2026, 6, 16, 0, 1);

      expect(Sale.isOverdueBalance(dueAmount: 100, dueDate: yesterday, asOf: today), isTrue);
      expect(Sale.isOverdueBalance(dueAmount: 100, dueDate: today, asOf: today), isFalse);
      expect(Sale.isOverdueBalance(dueAmount: 100, dueDate: tomorrow, asOf: today), isFalse);
      expect(Sale.isOverdueBalance(dueAmount: 0, dueDate: yesterday, asOf: today), isFalse);
      expect(Sale.isOverdueBalance(dueAmount: 100, dueDate: null, asOf: today), isFalse);

      final pur = Purchase(
        id: 'p1',
        businessId: 'b1',
        referenceNumber: 'PUR-1',
        supplierName: 'Sup',
        purchaseDate: DateTime(2026, 6, 1),
        subtotal: 500,
        discountAmount: 0,
        taxAmount: 0,
        totalAmount: 500,
        paidAmount: 200,
        dueAmount: 300,
        paymentMethod: 'credit',
        paymentStatus: 'partial',
        dueDate: yesterday,
        createdAt: DateTime(2026, 6, 1),
        updatedAt: DateTime(2026, 6, 1),
      );
      expect(pur.isOverdueAsOf(today), isTrue);
    });
  });

  group('Task 5 — Automatic Repeating Reminders', () {
    test('nextOccurrence handles daily, weekly, monthly month-end, and leap-year yearly', () {
      final base = DateTime(2026, 1, 31, 9, 30);
      expect(ReminderItem.nextOccurrence(base, 'none'), isNull);
      expect(ReminderItem.nextOccurrence(base, 'daily'), DateTime(2026, 2, 1, 9, 30));
      expect(ReminderItem.nextOccurrence(base, 'weekly'), DateTime(2026, 2, 7, 9, 30));
      expect(ReminderItem.nextOccurrence(base, 'monthly'), DateTime(2026, 2, 28, 9, 30));

      final leapJan31 = DateTime(2024, 1, 31, 14, 15);
      expect(ReminderItem.nextOccurrence(leapJan31, 'monthly'), DateTime(2024, 2, 29, 14, 15));

      final leapDay = DateTime(2024, 2, 29, 10, 0);
      expect(ReminderItem.nextOccurrence(leapDay, 'yearly'), DateTime(2025, 2, 28, 10, 0));
    });

    test('Completing a repeating reminder preserves history and avoids duplicate next row', () async {
      final biz = await businessRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Reminder Shop',
        businessType: 'Retail Shop',
      );
      final now = DateTime(2026, 3, 1, 9, 0);
      final r = ReminderItem(
        id: IdGenerator.newId(),
        businessId: biz.id,
        title: 'Pay Rent',
        dueAt: now,
        repeatFrequency: 'monthly',
        createdAt: now,
        updatedAt: now,
      );
      await prodRepo.saveReminder(r);

      final next1 = await prodRepo.completeAndRescheduleReminder(r);
      expect(next1, isNotNull);
      expect(next1!.dueAt, DateTime(2026, 4, 1, 9, 0));
      expect(next1.isCompleted, isFalse);

      // Re-completing same row does not insert a duplicate occurrence
      final next2 = await prodRepo.completeAndRescheduleReminder(r);
      expect(next2, isNull);

      final all = await prodRepo.getReminders(biz.id);
      expect(all.length, 2);
      expect(all.where((e) => e.isCompleted).length, 1);
      expect(all.where((e) => !e.isCompleted).length, 1);
    });
  });

  group('Task 6 & Task 7 — Reports Financial Statements & Navigation Active State', () {
    test('Financial statement engines reconcile accurately after credit sale & cash expense', () async {
      final biz = await businessRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Statement Co',
        businessType: 'Retail Shop',
        openingCash: 1000,
      );
      final p = await invRepo.addProduct(
        businessId: biz.id,
        name: 'Widget',
        unit: 'pcs',
        purchaseCost: 50,
        sellingPrice: 120,
        openingQty: 10,
      );
      final cust = await partyRepo.saveCustomer(businessId: biz.id, name: 'Kiran');
      // Credit sale: 200 rev (total 240), COGS 100 -> gross profit 140, cash received 0
      await txRepo.recordSale(
        businessId: biz.id,
        customerId: cust.id,
        customerName: cust.name,
        saleDate: DateTime.now(),
        items: [
          SaleLineDraft(
            productId: p.id,
            productName: p.name,
            quantity: 2,
            unit: 'pcs',
            unitPrice: 120,
            unitCost: 50,
          ),
        ],
        paidAmount: 0,
        paymentMethod: 'credit',
      );
      // Cash expense 40 -> net profit = 100, cash balance = 960
      await txRepo.recordExpense(
        businessId: biz.id,
        category: 'Packaging',
        amount: 40,
        expenseDate: DateTime.now(),
        paymentMethod: 'cash',
      );

      final pnl = await accRepo.getProfitAndLoss(biz.id);
      expect(pnl.netRevenue, closeTo(240, 0.01));
      expect(pnl.grossProfit, closeTo(140, 0.01));
      expect(pnl.netProfit, closeTo(100, 0.01));

      final cf = await accRepo.getCashFlowSummary(biz.id);
      // Operating inflow excludes unpaid credit sale!
      expect(cf.operatingIn, closeTo(0, 0.01));
      expect(cf.operatingOut, closeTo(40, 0.01));
      expect(cf.cashInHand, closeTo(960, 0.01));

      await assertBooksBalanced(biz.id);
    });

    testWidgets('MainShell drawer navigation clears Home active highlight and Reports shows 4 statements', (tester) async {
      final bizProv = BusinessProvider();
      await tester.runAsync(() async {
        await businessRepo.createBusinessProfile(
          ownerUserId: 'guest-nav',
          name: 'Nav Test Biz',
          businessType: 'Retail Shop',
        );
        await bizProv.loadForUser('guest-nav');
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider.value(value: bizProv),
            ChangeNotifierProvider(create: (_) => InventoryProvider()),
            ChangeNotifierProvider(create: (_) => PartyProvider()),
            ChangeNotifierProvider(create: (_) => OperationsProvider()),
            ChangeNotifierProvider(create: (_) => ProductivityProvider()),
            ChangeNotifierProvider(
              create: (_) => SyncProvider(
                tokenService: SecureTokenService(store: _InMemorySecureStore()),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const MainShell(),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 300));

      // Open drawer and navigate to Reports (index 8)
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final reportsTile = find.text('Reports');
      await tester.ensureVisible(reportsTile);
      await tester.tap(reportsTile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(ReportsScreen), findsOneWidget);

      // Verify bottom NavigationBar has transparent indicator when drawer section 8 is open
      final navBarTheme = tester.widget<NavigationBarTheme>(find.byType(NavigationBarTheme).first);
      expect(navBarTheme.data.indicatorColor, Colors.transparent);

      // Verify all 4 financial statement report chips are accessible in ReportsScreen
      expect(find.widgetWithText(ChoiceChip, 'Profit & Loss'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Balance Sheet'), findsOneWidget);
      final chipList = find.byWidgetPredicate(
        (w) => w is ListView && w.scrollDirection == Axis.horizontal,
      );
      await tester.drag(chipList, const Offset(-300, 0));
      await tester.pump();
      expect(find.widgetWithText(ChoiceChip, 'Trial Balance'), findsOneWidget);
      await tester.drag(chipList, const Offset(-200, 0));
      await tester.pump();
      expect(find.widgetWithText(ChoiceChip, 'Cash Flow'), findsOneWidget);

      // Switch back to Dashboard (index 0) and confirm bottom nav returns to normal theme
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Dashboard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 0);
      // Dispose tree and advance past sqflite's internal FakeAsync txn timer if any.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 11));
    });
  });
}
