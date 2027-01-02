import 'dart:async';
import 'dart:convert';
import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/repositories/accounting_repository.dart';
import 'package:biz_manager/data/repositories/business_repository.dart';
import 'package:biz_manager/data/repositories/inventory_repository.dart';
import 'package:biz_manager/data/repositories/party_repository.dart';
import 'package:biz_manager/data/repositories/productivity_repository.dart';
import 'package:biz_manager/data/repositories/sync_repository.dart';
import 'package:biz_manager/data/repositories/transaction_repository.dart';
import 'package:biz_manager/data/services/auth_service.dart';
import 'package:biz_manager/data/services/preferences_service.dart';
import 'package:biz_manager/data/services/secure_token_service.dart';
import 'package:biz_manager/data/services/sync_api_client.dart';
import 'package:biz_manager/domain/models/productivity.dart';
import 'package:biz_manager/ui/providers/auth_provider.dart';
import 'package:biz_manager/ui/providers/business_provider.dart';
import 'package:biz_manager/ui/providers/inventory_provider.dart';
import 'package:biz_manager/ui/providers/operations_provider.dart';
import 'package:biz_manager/ui/providers/party_provider.dart';
import 'package:biz_manager/ui/providers/productivity_provider.dart';
import 'package:biz_manager/ui/providers/sync_provider.dart';
import 'package:biz_manager/ui/providers/theme_provider.dart';
import 'package:biz_manager/ui/screens/shell/main_shell.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

class _FakeAuthAdapter implements AuthPlatformAdapter {
  RemoteGoogleProfile? nextProfile;
  @override
  bool get isConfigured => true;
  @override
  Future<void> initialize() async {}
  @override
  Future<RemoteGoogleProfile?> signInWithGoogle() async => nextProfile;
  @override
  Future<String?> refreshIdToken({bool forceRefresh = false}) async => 'tok-123';
  @override
  Future<bool> hasActiveRemoteSession() async => nextProfile != null;
  @override
  Future<void> signOut() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late SecureTokenService tokenService;
  late BusinessRepository bizRepo;
  late PartyRepository partyRepo;
  late InventoryRepository invRepo;
  late TransactionRepository txRepo;
  late AccountingRepository accRepo;
  late ProductivityRepository prodRepo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DatabaseHelper.instance.onSyncCommitted = null;
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        singleInstance: false,
        version: DatabaseHelper.schemaVersion,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseHelper.createSchema,
        onUpgrade: DatabaseHelper.upgradeSchema,
      ),
    );
    DatabaseHelper.instance.setTestDatabase(db);
    tokenService = SecureTokenService(store: _InMemorySecureStore());
    bizRepo = BusinessRepository();
    partyRepo = PartyRepository();
    invRepo = InventoryRepository();
    txRepo = TransactionRepository();
    accRepo = AccountingRepository();
    prodRepo = ProductivityRepository();
    await PreferencesService.instance.setSyncBaseUrl('https://sync.example.com');
  });

  tearDown(() async {
    DatabaseHelper.instance.onSyncCommitted = null;
    await db.close();
  });

  group('Phase 2 Auto Sync — Post-Commit Local Write Triggers & Productivity Enqueue', () {
    test('All repositories notify only AFTER commit and productivity entities enqueue properly', () async {
      final notified = <String>[];
      DatabaseHelper.instance.onSyncCommitted = notified.add;

      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Hook Shop',
        businessType: 'Retail Shop',
        openingCash: 5000,
      );
      expect(notified.length, 1);

      // Failed transaction must NOT notify sync listener!
      await expectLater(
        () => partyRepo.saveCustomer(businessId: biz.id, name: ''),
        throwsArgumentError,
      );
      expect(notified.length, 1);

      final cust = await partyRepo.saveCustomer(businessId: biz.id, name: 'Sita');
      expect(notified.length, 2);

      final prod = await invRepo.addProduct(
        businessId: biz.id,
        name: 'Sugar',
        unit: 'kg',
        purchaseCost: 60,
        sellingPrice: 80,
        openingQty: 10,
      );
      expect(notified.length, 3);

      await txRepo.recordExpense(
        businessId: biz.id,
        category: 'Rent',
        amount: 500,
        expenseDate: DateTime(2027, 1, 2),
        paymentMethod: 'cash',
      );
      expect(notified.length, 4);

      await accRepo.postManualJournalEntry(
        businessId: biz.id,
        entryDate: DateTime(2027, 1, 2),
        debitAccountCode: '1010',
        creditAccountCode: '1000',
        amount: 200,
        description: 'Cash deposit',
      );
      expect(notified.length, 5);

      // Productivity writes (reminder, note, task) enqueue and notify post-commit.
      final rem = ReminderItem(
        id: 'rem-1',
        businessId: biz.id,
        title: 'Call supplier',
        dueAt: DateTime(2027, 1, 5, 10),
        createdAt: DateTime(2027, 1, 2),
        updatedAt: DateTime(2027, 1, 2),
      );
      await prodRepo.saveReminder(rem);
      await prodRepo.saveNote(NoteItem(
        id: 'note-1',
        businessId: biz.id,
        title: 'Stock note',
        content: 'Buy more sugar',
        createdAt: DateTime(2027, 1, 2),
        updatedAt: DateTime(2027, 1, 2),
      ));
      await prodRepo.addTask(biz.id, 'Clean counter');
      expect(notified.length, 8);
      expect(notified.every((id) => id == biz.id), isTrue);

      final queuedTypes = (await db.query(
        'sync_queue',
        columns: ['entity_type'],
        where: 'business_id = ?',
        whereArgs: [biz.id],
      ))
          .map((r) => r['entity_type'])
          .toSet();
      expect(
        queuedTypes,
        containsAll(['business_profile', 'customer', 'product', 'expense', 'journal_entry', 'reminder', 'note', 'task']),
      );

      // Keep variables referenced cleanly.
      expect(cust.name, 'Sita');
      expect(prod.name, 'Sugar');
    });
  });

  group('Phase 2 Auto Sync — MainShell Lifecycle, Guest Exclusion, Reload & Disposal', () {
    Widget buildShell({
      required AuthProvider auth,
      required BusinessProvider biz,
      required SyncProvider sync,
      required InventoryProvider inv,
      required PartyProvider party,
      required OperationsProvider ops,
      required ProductivityProvider prod,
      required Key shellKey,
    }) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: biz),
          ChangeNotifierProvider.value(value: sync),
          ChangeNotifierProvider.value(value: inv),
          ChangeNotifierProvider.value(value: party),
          ChangeNotifierProvider.value(value: ops),
          ChangeNotifierProvider.value(value: prod),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ],
        child: MaterialApp(home: MainShell(key: shellKey)),
      );
    }

    testWidgets('Signed-in launch triggers one auto-sync, pull refreshes providers, resume debounces, pause cancels, dispose cleans up', (tester) async {
      final adapter = _FakeAuthAdapter()
        ..nextProfile = const RemoteGoogleProfile(
          uid: 'fb-p2',
          displayName: 'Owner',
          email: 'o@example.com',
          idToken: 'tok-p2',
        );
      final auth = AuthProvider(
        authService: AuthService(adapter: adapter, tokenService: tokenService),
      );
      final bizProv = BusinessProvider();
      late String bizId;
      await tester.runAsync(() async {
        await auth.initialize();
        await auth.signInWithGoogle();
        await bizProv.setupBusiness(
          ownerUserId: auth.user!.id,
          name: 'Lifecycle Shop',
          businessType: 'Retail Shop',
        );
        bizId = bizProv.businessId!;
      });

      final connCtrl = StreamController<List<ConnectivityResult>>.broadcast();
      var syncBatchCalls = 0;
      var syncPullCalls = 0;
      final client = SyncApiClient(
        client: MockClient((req) async {
          if (req.url.path == '/sync/batch') {
            syncBatchCalls++;
            final ops = (jsonDecode(req.body)['operations'] as List<dynamic>);
            return http.Response(
              jsonEncode({'synced_ids': ops.map((o) => o['id']).toList(), 'errors': {}}),
              200,
            );
          }
          syncPullCalls++;
          return http.Response(
            jsonEncode({
              'next_cursor': 'c$syncPullCalls',
              'has_more': false,
              'changes': syncPullCalls == 1
                  ? [
                      {
                        'id': 'ch-remote-note',
                        'business_id': bizId,
                        'entity_type': 'note',
                        'entity_id': 'pulled-note-1',
                        'operation': 'insert',
                        'version': 1,
                        'updated_at': '2027-01-02T10:00:00.000Z',
                        'payload': {
                          'title': 'Pulled Remote Note',
                          'content': 'Hello from device B',
                          'category': 'General',
                          'is_pinned': 0,
                          'created_at': '2027-01-02T10:00:00.000Z',
                          'updated_at': '2027-01-02T10:00:00.000Z',
                        },
                      },
                    ]
                  : [],
            }),
            200,
          );
        }),
      );
      final sync = SyncProvider(
        repository: SyncRepository(
          apiClient: client,
          tokenService: tokenService,
          connectivityCheck: () async => true,
        ),
        tokenService: tokenService,
        debounceDuration: const Duration(milliseconds: 120),
        connectivityStream: connCtrl.stream,
      );
      final inv = InventoryProvider();
      final party = PartyProvider();
      final ops = OperationsProvider();
      final prod = ProductivityProvider();

      await tester.pumpWidget(
        buildShell(
          auth: auth,
          biz: bizProv,
          sync: sync,
          inv: inv,
          party: party,
          ops: ops,
          prod: prod,
          shellKey: ValueKey('shell_$bizId'),
        ),
      );
      Future<void> pumpRealAsyncUntil(bool Function() done, {int maxSteps = 50}) async {
        for (var i = 0; i < maxSteps; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await tester.pump();
          if (done()) return;
        }
      }

      await tester.pump();
      await pumpRealAsyncUntil(() => syncPullCalls >= 1 && !sync.isSyncing && prod.notes.isNotEmpty);

      // 1. Initial launch triggered exactly ONE non-blocking auto-sync and refreshed ProductivityProvider!
      expect(sync.hasConfiguredEndpoint, isTrue, reason: 'eff=${sync.effectiveBaseUrl}');
      expect(syncPullCalls, 1);
      expect(syncBatchCalls, 1);
      expect(prod.notes.map((n) => n.id), contains('pulled-note-1'));
      expect(DatabaseHelper.instance.onSyncCommitted, isNotNull);

      // 2. AppLifecycleState.resumed schedules debounced sync; paused cancels it before firing.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(sync.hasPendingDebounceTimer, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(sync.hasPendingDebounceTimer, isFalse);

      // 3. Resuming and advancing FakeAsync fires debounced sync once (no duplicate triggers).
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(sync.hasPendingDebounceTimer, isTrue);
      await tester.pump(const Duration(milliseconds: 180));
      await pumpRealAsyncUntil(() => syncPullCalls >= 2 && !sync.isSyncing);
      expect(syncPullCalls, 2);

      // 4. Switching to a new MainShell key does NOT clobber the new shell's listener.
      await tester.pumpWidget(
        buildShell(
          auth: auth,
          biz: bizProv,
          sync: sync,
          inv: inv,
          party: party,
          ops: ops,
          prod: prod,
          shellKey: const ValueKey('shell_switched'),
        ),
      );
      await tester.pump();
      await pumpRealAsyncUntil(() => !ops.isLoading && !sync.isSyncing, maxSteps: 40);
      expect(DatabaseHelper.instance.onSyncCommitted, isNotNull);

      // 5. Removing MainShell unregisters listener and cancels timers.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(seconds: 12));
      expect(DatabaseHelper.instance.onSyncCommitted, isNull);
      expect(sync.onRemoteChangesApplied, isNull);
      expect(sync.hasPendingDebounceTimer, isFalse);
      expect(sync.hasPendingRetryTimer, isFalse);

      sync.dispose();
      await connCtrl.close();
    });

    testWidgets('Guest mode never triggers cloud sync on launch, resume, or local writes', (tester) async {
      final auth = AuthProvider(
        authService: AuthService(adapter: _FakeAuthAdapter(), tokenService: tokenService),
      );
      final bizProv = BusinessProvider();
      late String bizId;
      await tester.runAsync(() async {
        await auth.initialize();
        await auth.continueAsGuest();
        await bizProv.setupBusiness(
          ownerUserId: auth.user!.id,
          name: 'Guest Shop',
          businessType: 'Retail Shop',
        );
        bizId = bizProv.businessId!;
      });

      var httpCalls = 0;
      final sync = SyncProvider(
        repository: SyncRepository(
          apiClient: SyncApiClient(client: MockClient((_) async {
            httpCalls++;
            return http.Response('{}', 200);
          })),
          tokenService: tokenService,
          connectivityCheck: () async => true,
        ),
        tokenService: tokenService,
        debounceDuration: const Duration(milliseconds: 50),
      );

      await tester.pumpWidget(
        buildShell(
          auth: auth,
          biz: bizProv,
          sync: sync,
          inv: InventoryProvider(),
          party: PartyProvider(),
          ops: OperationsProvider(),
          prod: ProductivityProvider(),
          shellKey: ValueKey('guest_$bizId'),
        ),
      );
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await partyRepo.saveCustomer(businessId: bizId, name: 'Offline Cust');
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();

      expect(httpCalls, 0);
      expect(sync.authExpired, isFalse);
      expect(sync.hasPendingDebounceTimer, isFalse);

      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(seconds: 12));
      sync.dispose();
    });
  });
}
