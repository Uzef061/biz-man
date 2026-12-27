import 'dart:io';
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
import 'package:biz_manager/data/services/export_service.dart';
import 'package:biz_manager/domain/models/productivity.dart';
import 'package:biz_manager/ui/providers/auth_provider.dart';
import 'package:biz_manager/ui/providers/business_provider.dart';
import 'package:biz_manager/ui/providers/inventory_provider.dart';
import 'package:biz_manager/ui/providers/operations_provider.dart';
import 'package:biz_manager/ui/providers/party_provider.dart';
import 'package:biz_manager/ui/providers/productivity_provider.dart';
import 'package:biz_manager/ui/providers/sync_provider.dart';
import 'package:biz_manager/ui/providers/theme_provider.dart';
import 'package:biz_manager/ui/screens/auth/welcome_screen.dart';
import 'package:biz_manager/ui/screens/setup/business_setup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('Persistence across database close & reopen + full workflow + PDF generation', () async {
    final tempDir = await Directory.systemTemp.createTemp('bizmanager_persist_');
    final dbFile = p.join(tempDir.path, 'biz_persist.db');

    Future<Database> openFileDb() => databaseFactoryFfi.openDatabase(
          dbFile,
          options: OpenDatabaseOptions(
            version: 1,
            onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
            onCreate: DatabaseHelper.createSchema,
            onUpgrade: DatabaseHelper.upgradeSchema,
          ),
        );

    var db = await openFileDb();
    DatabaseHelper.instance.setTestDatabase(db);

    final bizRepo = BusinessRepository();
    final invRepo = InventoryRepository();
    final partyRepo = PartyRepository();
    final txRepo = TransactionRepository();
    final accRepo = AccountingRepository();
    final prodRepo = ProductivityRepository();

    final biz = await bizRepo.createBusinessProfile(
      ownerUserId: 'guest-persist',
      name: 'Sunrise Mart',
      businessType: 'Grocery Store',
      openingCash: 5000,
      openingBank: 10000,
    );

    final rice = await invRepo.addProduct(
      businessId: biz.id,
      name: 'Basmati Rice',
      unit: 'kg',
      purchaseCost: 60,
      sellingPrice: 90,
      openingQty: 20,
      minStockLevel: 5,
    );

    final cust = await partyRepo.saveCustomer(businessId: biz.id, name: 'Riya');
    final sup = await partyRepo.saveSupplier(businessId: biz.id, name: 'FreshSupply');

    // Bulk purchase: 10kg @ 75 => WAC = (20*60 + 10*75) / 30 = 65
    await txRepo.recordPurchase(
      businessId: biz.id,
      supplierId: sup.id,
      supplierName: sup.name,
      purchaseDate: DateTime.now(),
      items: [
        PurchaseLineDraft(
          productId: rice.id,
          productName: rice.name,
          quantity: 10,
          unit: 'kg',
          unitCost: 75,
        ),
      ],
      paidAmount: 250,
      paymentMethod: 'cash',
    );

    // Sale of 10kg @ 90 = 900, paid 400 UPI, due 500
    final sale = await txRepo.recordSale(
      businessId: biz.id,
      customerId: cust.id,
      customerName: cust.name,
      saleDate: DateTime.now(),
      items: [
        SaleLineDraft(
          productId: rice.id,
          productName: rice.name,
          quantity: 10,
          unit: 'kg',
          unitPrice: 90,
          unitCost: 65,
        ),
      ],
      paidAmount: 400,
      paymentMethod: 'upi',
    );

    // Partial settlement from customer (200) and to supplier (300)
    await partyRepo.receiveCustomerPayment(
      businessId: biz.id,
      customerId: cust.id,
      amount: 200,
      paymentMethod: 'cash',
      paymentDate: DateTime.now(),
    );
    await partyRepo.makeSupplierPayment(
      businessId: biz.id,
      supplierId: sup.id,
      amount: 300,
      paymentMethod: 'bank',
      paymentDate: DateTime.now(),
    );

    // Expense (150)
    await txRepo.recordExpense(
      businessId: biz.id,
      category: 'Packaging',
      amount: 150,
      expenseDate: DateTime.now(),
      paymentMethod: 'cash',
    );

    // Productivity records
    final now = DateTime.now();
    await prodRepo.saveReminder(ReminderItem(
      id: IdGenerator.newId(),
      businessId: biz.id,
      title: 'Collect Riya due',
      dueAt: now.add(const Duration(days: 1)),
      createdAt: now,
      updatedAt: now,
    ));
    await prodRepo.saveNote(NoteItem(
      id: IdGenerator.newId(),
      businessId: biz.id,
      title: 'Wholesale discount',
      content: '5% off on orders over 50kg',
      isPinned: true,
      createdAt: now,
      updatedAt: now,
    ));
    await prodRepo.addTask(biz.id, 'Restock rice bags');

    // Notification deduplication check
    await prodRepo.addNotification(
      businessId: biz.id,
      title: 'Low stock',
      body: 'Check stock',
      type: 'low_stock',
      referenceId: rice.id,
    );
    await prodRepo.addNotification(
      businessId: biz.id,
      title: 'Low stock',
      body: 'Check stock',
      type: 'low_stock',
      referenceId: rice.id,
    );

    // Real PDF generation test
    final pdfBytes = await ExportService.buildInvoicePdf(business: biz, sale: sale);
    expect(pdfBytes.length, greaterThan(500));
    expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');

    // Simulate app close & cold reopen
    await db.close();
    db = await openFileDb();
    DatabaseHelper.instance.setTestDatabase(db);

    final reopenedBiz = await bizRepo.getPrimaryBusinessForUser('guest-persist');
    expect(reopenedBiz, isNotNull);
    expect(reopenedBiz!.name, 'Sunrise Mart');

    final reopenedProduct = await invRepo.getProductById(rice.id);
    expect(reopenedProduct!.saleableQty, 20);
    expect(reopenedProduct.purchaseCost, 65);

    final reopenedCust = (await partyRepo.getCustomers(biz.id)).first;
    final reopenedSup = (await partyRepo.getSuppliers(biz.id)).first;
    expect(reopenedCust.balanceDue, 300); // 500 due - 200 paid
    expect(reopenedSup.balanceDue, 200); // 750 - 250 - 300

    final ar = await accRepo.getAccountBalance(biz.id, SeedAccounts.accountsReceivable);
    final ap = await accRepo.getAccountBalance(biz.id, SeedAccounts.accountsPayable);
    expect(ar, 300);
    expect(ap, 200);

    final reminders = await prodRepo.getReminders(biz.id);
    final notes = await prodRepo.getNotes(biz.id);
    final tasks = await prodRepo.getTasks(biz.id);
    final notifs = await prodRepo.getNotifications(biz.id);
    expect(reminders.length, 1);
    expect(notes.length, 1);
    expect(notes.first.isPinned, isTrue);
    expect(tasks.length, 1);
    expect(notifs.length, 1); // deduped!

    final tb = await accRepo.getTrialBalance(biz.id);
    final dr = tb.fold<double>(0, (s, r) => s + r.debit);
    final cr = tb.fold<double>(0, (s, r) => s + r.credit);
    expect((dr - cr).abs() < 0.001, isTrue);

    await db.close();
    await tempDir.delete(recursive: true);
  });

  testWidgets('WelcomeScreen & BusinessSetupScreen render cleanly on 360x800 (light & dark)',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget wrap(Widget child, {bool dark = false}) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => BusinessProvider()),
          ChangeNotifierProvider(create: (_) => InventoryProvider()),
          ChangeNotifierProvider(create: (_) => PartyProvider()),
          ChangeNotifierProvider(create: (_) => OperationsProvider()),
          ChangeNotifierProvider(create: (_) => ProductivityProvider()),
          ChangeNotifierProvider(create: (_) => SyncProvider()),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: child,
        ),
      );
    }

    // Light & Dark WelcomeScreen
    await tester.pumpWidget(wrap(const WelcomeScreen()));
    expect(find.text('BizManager'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue as Guest'), findsOneWidget);
    // Verify Google Sign-In shows honest config message when Firebase is unconfigured
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Firebase is not configured'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(wrap(const WelcomeScreen(), dark: true));
    expect(find.text('BizManager'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Light & Dark BusinessSetupScreen + scroll + validation check
    await tester.pumpWidget(wrap(const BusinessSetupScreen()));
    expect(find.text('Set Up Your Business'), findsOneWidget);
    await tester.ensureVisible(find.text('Complete Setup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete Setup'));
    await tester.pump();
    expect(find.text('Business name is required'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(wrap(const BusinessSetupScreen(), dark: true));
    expect(tester.takeException(), isNull);
  });
}
