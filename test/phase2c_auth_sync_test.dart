import 'dart:convert';
import 'package:biz_manager/core/config/sync_config.dart';
import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/repositories/accounting_repository.dart';
import 'package:biz_manager/data/repositories/backup_repository.dart';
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
import 'package:biz_manager/domain/models/backup_snapshot.dart';
import 'package:biz_manager/domain/models/productivity.dart';
import 'package:biz_manager/firebase_options.dart';
import 'package:biz_manager/ui/providers/auth_provider.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
  bool configured = true;
  bool activeSession = true;
  RemoteGoogleProfile? nextProfile;
  Object? nextError;
  String? refreshedToken;
  int signOutCalls = 0;

  @override
  bool get isConfigured => configured;

  @override
  Future<void> initialize() async {}

  @override
  Future<RemoteGoogleProfile?> signInWithGoogle() async {
    if (nextError != null) throw nextError!;
    return nextProfile;
  }

  @override
  Future<String?> refreshIdToken({bool forceRefresh = false}) async =>
      refreshedToken;

  @override
  Future<bool> hasActiveRemoteSession() async => activeSession;

  @override
  Future<void> signOut() async => signOutCalls++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late _InMemorySecureStore secureStore;
  late SecureTokenService tokenService;
  late _FakeAuthAdapter authAdapter;
  late AuthService authService;
  late BusinessRepository bizRepo;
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
        singleInstance: false,
        version: DatabaseHelper.schemaVersion,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseHelper.createSchema,
        onUpgrade: DatabaseHelper.upgradeSchema,
      ),
    );
    DatabaseHelper.instance.setTestDatabase(db);
    secureStore = _InMemorySecureStore();
    tokenService = SecureTokenService(store: secureStore);
    authAdapter = _FakeAuthAdapter();
    authService = AuthService(
      adapter: authAdapter,
      tokenService: tokenService,
    );
    bizRepo = BusinessRepository();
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
    expect((dr - cr).abs() < 0.005, isTrue, reason: 'TB DR=$dr CR=$cr');
    final bs = await accRepo.getBalanceSheet(businessId);
    expect((bs.totalAssets - (bs.totalLiabilities + bs.totalEquity)).abs() < 0.005, isTrue);
  }

  group('Auth & Guest-to-Google Linking', () {
    test('Google sign-in success, cancel, network error, expired token & unconfigured', () async {
      // Unconfigured Firebase
      authAdapter.configured = false;
      final unconf = await authService.signInWithGoogle();
      expect(unconf.firebaseNotConfigured, isTrue);
      expect(unconf.failureKind, AuthFailureKind.firebaseNotConfigured);

      // Cancelled
      authAdapter.configured = true;
      authAdapter.nextError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
      final cancel = await authService.signInWithGoogle();
      expect(cancel.cancelled, isTrue);
      expect(cancel.failureKind, AuthFailureKind.cancelled);

      // Network error
      authAdapter.nextError = FirebaseAuthException(code: 'network-request-failed');
      final net = await authService.signInWithGoogle();
      expect(net.failureKind, AuthFailureKind.networkError);

      // Expired session
      authAdapter.nextError = FirebaseAuthException(code: 'user-token-expired');
      final exp = await authService.signInWithGoogle();
      expect(exp.failureKind, AuthFailureKind.sessionExpired);

      // Success stores token in SecureTokenService (not SharedPreferences)
      authAdapter.nextError = null;
      authAdapter.nextProfile = const RemoteGoogleProfile(
        uid: 'fb-uid-1',
        displayName: 'Sita Sharma',
        email: 'sita@example.com',
        idToken: 'id-token-secret',
      );
      final ok = await authService.signInWithGoogle();
      expect(ok.isSuccess, isTrue);
      expect(ok.user!.firebaseUid, 'fb-uid-1');
      expect(await tokenService.readAuthToken(), 'id-token-secret');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().any((k) => k.contains('token')), isFalse);

      // Sign-out clears auth token while keeping local user record intact
      await authService.signOut();
      expect(await tokenService.readAuthToken(), isNull);
      expect(await authService.getUserById(ok.user!.id), isNotNull);
    });

    test('Guest mode works offline and linking preserves all business records & IDs', () async {
      final guest = await authService.signInAsGuest();
      expect(guest.isGuest, isTrue);

      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: guest.id,
        name: 'Himalaya Mart',
        businessType: 'Grocery Store',
        currency: 'NPR',
        openingCash: 5000,
      );
      final p = await invRepo.addProduct(
        businessId: biz.id,
        name: 'Dal',
        unit: 'kg',
        purchaseCost: 100,
        sellingPrice: 150,
        openingQty: 20,
      );
      final cust = await partyRepo.saveCustomer(businessId: biz.id, name: 'Ram');
      final sale = await txRepo.recordSale(
        businessId: biz.id,
        customerId: cust.id,
        customerName: cust.name,
        saleDate: DateTime(2026, 12, 28),
        items: [
          SaleLineDraft(
            productId: p.id,
            productName: p.name,
            quantity: 2,
            unit: 'kg',
            unitPrice: 150,
            unitCost: 100,
          ),
        ],
        paidAmount: 200,
        paymentMethod: 'cash',
      );
      await prodRepo.saveNote(NoteItem(
        id: 'note-1',
        businessId: biz.id,
        title: 'Reorder',
        content: 'Buy more dal',
        createdAt: DateTime(2026, 12, 28),
        updatedAt: DateTime(2026, 12, 28),
      ));

      authAdapter.nextProfile = const RemoteGoogleProfile(
        uid: 'fb-linked-1',
        displayName: 'Ram Owner',
        email: 'ram@example.com',
        idToken: 'tok-linked',
      );
      final linked = await authService.signInWithGoogle(linkFromGuest: guest);
      expect(linked.isSuccess, isTrue);
      expect(linked.user!.isGuest, isFalse);
      expect(linked.user!.id, guest.id);

      // Every business record & ID stays intact
      final reloadedBiz = await bizRepo.getPrimaryBusinessForUser(linked.user!.id);
      expect(reloadedBiz!.id, biz.id);
      expect(reloadedBiz.currency, 'NPR');
      expect((await txRepo.getSales(biz.id)).single.id, sale.id);
      expect((await prodRepo.getNotes(biz.id)).single.id, 'note-1');
      await assertBooksBalanced(biz.id);
    });

    test('Guest linking conflict detects both datasets and resolves safely without overwriting', () async {
      // Existing Google user with a business
      authAdapter.nextProfile = const RemoteGoogleProfile(
        uid: 'fb-existing',
        displayName: 'Existing Owner',
        email: 'existing@example.com',
      );
      final existingUser = (await authService.signInWithGoogle()).user!;
      final existingBiz = await bizRepo.createBusinessProfile(
        ownerUserId: existingUser.id,
        name: 'Existing Shop',
        businessType: 'Retail Shop',
      );

      // Separate guest user with another business
      final guest = await authService.signInAsGuest();
      final guestBiz = await bizRepo.createBusinessProfile(
        ownerUserId: guest.id,
        name: 'Guest Shop',
        businessType: 'Grocery Store',
      );

      final conflictRes = await authService.signInWithGoogle(linkFromGuest: guest);
      expect(conflictRes.hasConflict, isTrue);
      expect(conflictRes.conflict!.guestBusinessNames, ['Guest Shop']);
      expect(conflictRes.conflict!.existingBusinessNames, ['Existing Shop']);

      // keepExistingOnly leaves guest data completely untouched
      final keepRes = await authService.resolveGuestLinkConflict(
        conflict: conflictRes.conflict!,
        resolution: GuestLinkResolution.keepExistingOnly,
      );
      expect(keepRes.isSuccess, isTrue);
      expect((await bizRepo.getPrimaryBusinessForUser(guest.id))?.id, guestBiz.id);
      expect((await bizRepo.getPrimaryBusinessForUser(existingUser.id))?.id, existingBiz.id);

      // mergeKeepBoth moves guest business under Google user while preserving both
      final mergeRes = await authService.resolveGuestLinkConflict(
        conflict: conflictRes.conflict!,
        resolution: GuestLinkResolution.mergeKeepBoth,
      );
      expect(mergeRes.isSuccess, isTrue);
      final allBiz = await db.query(
        'business_profiles',
        where: 'owner_user_id = ?',
        whereArgs: [existingUser.id],
      );
      expect(allBiz.length, 2);
      expect(allBiz.map((r) => r['id']), containsAll([existingBiz.id, guestBiz.id]));
    });

    test('DefaultFirebaseOptions matches Android project config and guards unconfigured platforms', () {
      final android = DefaultFirebaseOptions.android;
      expect(android.projectId, 'biz-man-76211');
      expect(android.messagingSenderId, '1031736126942');
      expect(android.appId, '1:1031736126942:android:e573b884c2fb0678c1414f');
      expect(android.storageBucket, 'biz-man-76211.firebasestorage.app');
      expect(android.apiKey, isNotEmpty);
      expect(
        DefaultFirebaseOptions.androidWebClientId,
        endsWith('.apps.googleusercontent.com'),
      );

      final prev = debugDefaultTargetPlatformOverride;
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        expect(DefaultFirebaseOptions.currentPlatform.appId, android.appId);

        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        expect(
          () => DefaultFirebaseOptions.currentPlatform,
          throwsA(isA<UnsupportedError>()),
        );

        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        expect(
          () => DefaultFirebaseOptions.currentPlatform,
          throwsA(isA<UnsupportedError>()),
        );
      } finally {
        debugDefaultTargetPlatformOverride = prev;
      }
    });

    test('AuthProvider preserves offline guest session, flags expired Google session, and forwards Firebase ID token to backend', () async {
      // Guest session works with Firebase disabled/unavailable.
      authAdapter.configured = false;
      final guestAuth = AuthProvider(authService: authService);
      await guestAuth.initialize();
      expect(guestAuth.initialized, isTrue);
      expect(guestAuth.isFirebaseConfigured, isFalse);
      expect(await guestAuth.continueAsGuest(), isTrue);
      expect(guestAuth.isGuest, isTrue);
      expect(guestAuth.sessionExpired, isFalse);

      // Google user with expired remote session keeps local data visible.
      authAdapter.configured = true;
      authAdapter.nextProfile = const RemoteGoogleProfile(
        uid: 'fb-backend-1',
        displayName: 'Backend Owner',
        email: 'owner@example.com',
        idToken: 'firebase-id-token-initial',
      );
      final signedIn = await guestAuth.signInWithGoogle();
      expect(signedIn.isSuccess, isTrue);
      expect(await tokenService.readAuthToken(), 'firebase-id-token-initial');

      authAdapter.activeSession = false;
      final restored = AuthProvider(authService: authService);
      await restored.initialize();
      expect(restored.isAuthenticated, isTrue);
      expect(restored.sessionExpired, isTrue);
      expect(restored.user!.firebaseUid, 'fb-backend-1');

      // Refreshed Firebase ID token is persisted securely and sent as Bearer token to backend.
      authAdapter.refreshedToken = 'firebase-id-token-refreshed';
      expect(
        await restored.refreshAuthToken(forceRefresh: true),
        'firebase-id-token-refreshed',
      );
      expect(await tokenService.readAuthToken(), 'firebase-id-token-refreshed');

      await PreferencesService.instance.setSyncBaseUrl('https://api.example.com');
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: restored.user!.id,
        name: 'Token Shop',
        businessType: 'Retail Shop',
      );
      String? capturedAuthHeader;
      final client = SyncApiClient(
        client: MockClient((req) async {
          capturedAuthHeader = req.headers['authorization'] ?? req.headers['Authorization'];
          return http.Response(
            jsonEncode({'synced_ids': [], 'errors': {}, 'changes': [], 'next_cursor': 'c1'}),
            200,
          );
        }),
      );
      final syncRepo = SyncRepository(
        apiClient: client,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );
      await syncRepo.syncNow(biz.id);
      expect(capturedAuthHeader, 'Bearer firebase-id-token-refreshed');
    });

    test('Google Sign-In error mapping distinguishes genuine cancel from reauth, config, network, platform, and redacts tokens', () async {
      // Genuine user cancel
      final genuineCancel = AuthService.mapGoogleSignInException(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
          description: 'User canceled the sign-in flow.',
        ),
      );
      expect(genuineCancel.cancelled, isTrue);
      expect(genuineCancel.failureKind, AuthFailureKind.cancelled);

      // Android Credential Manager [16] Account reauth failed disguised as canceled
      final reauthCancel = AuthService.mapGoogleSignInException(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
          description: '[16] Account reauth failed.',
        ),
      );
      expect(reauthCancel.cancelled, isFalse);
      expect(reauthCancel.failureKind, AuthFailureKind.configurationError);
      expect(reauthCancel.error, contains('SHA-1/SHA-256'));

      // [28444] Developer console error disguised as canceled
      final devConsole = AuthService.mapGoogleSignInException(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
          description: '[28444] Developer console is not set up correctly.',
        ),
      );
      expect(devConsole.cancelled, isFalse);
      expect(devConsole.failureKind, AuthFailureKind.configurationError);

      // Network error disguised as canceled
      final netCancel = AuthService.mapGoogleSignInException(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
          description: 'Network connection timed out',
        ),
      );
      expect(netCancel.cancelled, isFalse);
      expect(netCancel.failureKind, AuthFailureKind.networkError);

      // Config / UI / interrupted errors
      expect(
        AuthService.mapGoogleSignInException(
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.clientConfigurationError,
            description: 'serverClientId must be provided on Android',
          ),
        ).failureKind,
        AuthFailureKind.configurationError,
      );
      expect(
        AuthService.mapGoogleSignInException(
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.uiUnavailable,
          ),
        ).failureKind,
        AuthFailureKind.platformError,
      );
      expect(
        AuthService.mapGoogleSignInException(
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.interrupted,
          ),
        ).failureKind,
        AuthFailureKind.platformError,
      );

      // PlatformException & StateError through AuthService.signInWithGoogle()
      authAdapter.configured = true;
      authAdapter.nextError = PlatformException(
        code: 'sign_in_failed',
        message: 'Unexpected Android error',
      );
      final platRes = await authService.signInWithGoogle();
      expect(platRes.cancelled, isFalse);
      expect(platRes.failureKind, AuthFailureKind.platformError);
      expect(platRes.error, contains('sign_in_failed'));

      authAdapter.nextError = StateError('Google Sign-In did not return an ID token.');
      final stateRes = await authService.signInWithGoogle();
      expect(stateRes.cancelled, isFalse);
      expect(stateRes.failureKind, AuthFailureKind.configurationError);
      expect(stateRes.error, contains('did not return an ID token'));

      // Firebase config error
      expect(
        AuthService.mapFirebaseAuthException(
          FirebaseAuthException(code: 'operation-not-allowed'),
        ).failureKind,
        AuthFailureKind.configurationError,
      );

      // Token redaction prevents leaking JWTs or token values
      final sanitized = AuthService.sanitizeDiagnostic(
        'Failed id_token=secret123 eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig',
      );
      expect(sanitized, isNot(contains('secret123')));
      expect(sanitized, isNot(contains('eyJhbGci')));
      expect(sanitized, contains('[REDACTED]'));
    });
  });

  group('Database v2 -> v3 Migration', () {
    test('upgradeSchema adds sync_state, sync_conflicts, and next_retry_at idempotently', () async {
      final v2Db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          singleInstance: false,
          version: 2,
          onCreate: (d, _) async {
            await d.execute('CREATE TABLE sync_queue (id TEXT PRIMARY KEY, status TEXT)');
            await d.insert('sync_queue', {'id': 'sq-1', 'status': 'pending'});
          },
        ),
      );
      await DatabaseHelper.upgradeSchema(v2Db, 2, 3);
      await DatabaseHelper.upgradeSchema(v2Db, 2, 3);

      final cols = (await v2Db.rawQuery('PRAGMA table_info(sync_queue)')).map((e) => e['name']);
      expect(cols, contains('next_retry_at'));
      expect((await v2Db.query('sync_queue')).single['id'], 'sq-1');
      final tables = (await v2Db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ))
          .map((e) => e['name'])
          .toList();
      expect(tables, containsAll(['sync_state', 'sync_conflicts']));
      await v2Db.close();
    });
  });

  group('Cloud Backup & Restore', () {
    test('Checksummed snapshot restores atomically and rejects tampering, wrong business & newer local data', () async {
      final backupRepo = BackupRepository(tokenService: tokenService);
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Backup Store',
        businessType: 'Retail Shop',
        openingCash: 2000,
      );
      final p = await invRepo.addProduct(
        businessId: biz.id,
        name: 'Notebook',
        unit: 'pcs',
        purchaseCost: 20,
        sellingPrice: 50,
        openingQty: 15,
      );
      await txRepo.recordSale(
        businessId: biz.id,
        saleDate: DateTime(2026, 12, 20),
        items: [
          SaleLineDraft(
            productId: p.id,
            productName: p.name,
            quantity: 3,
            unit: 'pcs',
            unitPrice: 50,
            unitCost: 20,
          ),
        ],
        paidAmount: 150,
        paymentMethod: 'cash',
      );

      final snap = await backupRepo.createSnapshot(biz.id, ownerUid: 'fb-1');
      expect(snap.verifyChecksum(), isTrue);
      expect(snap.schemaVersion, DatabaseHelper.schemaVersion);

      // Tampered checksum rejected
      final tampered = BackupSnapshot(
        backupId: snap.backupId,
        businessId: snap.businessId,
        ownerUid: snap.ownerUid,
        schemaVersion: snap.schemaVersion,
        appVersion: snap.appVersion,
        createdAt: snap.createdAt,
        businessUpdatedAt: snap.businessUpdatedAt,
        tables: snap.tables,
        recordCounts: snap.recordCounts,
        checksum: 'deadbeef',
      );
      expect((await backupRepo.restoreSnapshot(tampered)).success, isFalse);

      // Wrong business rejected
      expect(
        (await backupRepo.restoreSnapshot(snap, expectedBusinessId: 'other-biz')).success,
        isFalse,
      );

      // Newer local data requires explicit confirmation
      await bizRepo.updateBusinessProfile(biz.copyWith(name: 'Newer Local Name'));
      final guard = await backupRepo.restoreSnapshot(snap, expectedBusinessId: biz.id);
      expect(guard.success, isFalse);
      expect(guard.needsConfirmation, isTrue);

      // Confirmed restore rolls back name & keeps ledger balanced
      final ok = await backupRepo.restoreSnapshot(
        snap,
        expectedBusinessId: biz.id,
        allowOverwriteNewerLocal: true,
      );
      expect(ok.success, isTrue);
      final restoredBiz = await bizRepo.getPrimaryBusinessForUser('u1');
      expect(restoredBiz!.name, 'Backup Store');
      expect((await txRepo.getSales(biz.id)).length, 1);
      await assertBooksBalanced(biz.id);
    });
  });

  group('Multi-Device Bidirectional Sync & Conflict Protection', () {
    test('Push + incremental pull + tombstone + tenant isolation + duplicate prevention', () async {
      await PreferencesService.instance.setSyncBaseUrl('https://sync.example.com');
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Sync Store',
        businessType: 'Retail Shop',
        openingCash: 1000,
      );
      final c = await partyRepo.saveCustomer(businessId: biz.id, name: 'Local Cust');
      final pushKeys = <String>[];

      final client = SyncApiClient(
        client: MockClient((req) async {
          if (req.url.path == '/sync/batch') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final ops = body['operations'] as List<dynamic>;
            final ids = <String>[];
            for (final o in ops) {
              pushKeys.add(o['idempotency_key'] as String);
              ids.add(o['id'] as String);
            }
            return http.Response(jsonEncode({'synced_ids': ids, 'errors': {}}), 200);
          }
          if (req.url.path == '/sync/pull') {
            return http.Response(
              jsonEncode({
                'next_cursor': 'cursor-2',
                'changes': [
                  // Valid remote note insert
                  {
                    'id': 'ch-1',
                    'business_id': biz.id,
                    'entity_type': 'note',
                    'entity_id': 'rem-note-1',
                    'operation': 'insert',
                    'version': 1,
                    'updated_at': '2026-12-28T10:00:00.000Z',
                    'payload': {
                      'title': 'From Phone B',
                      'content': 'Synced note',
                      'category': 'General',
                      'is_pinned': 0,
                      'created_at': '2026-12-28T10:00:00.000Z',
                      'updated_at': '2026-12-28T10:00:00.000Z',
                    },
                  },
                  // Cross-business leak attempt MUST be ignored!
                  {
                    'id': 'ch-evil',
                    'business_id': 'OTHER-TENANT',
                    'entity_type': 'note',
                    'entity_id': 'evil-note',
                    'operation': 'insert',
                    'version': 1,
                    'updated_at': '2026-12-28T10:00:00.000Z',
                    'payload': {
                      'title': 'Leak',
                      'content': 'Should never appear',
                      'category': 'General',
                      'is_pinned': 0,
                      'created_at': '2026-12-28T10:00:00.000Z',
                      'updated_at': '2026-12-28T10:00:00.000Z',
                    },
                  },
                  // Metadata tombstone for synced customer
                  {
                    'id': 'ch-del',
                    'business_id': biz.id,
                    'entity_type': 'customer',
                    'entity_id': c.id,
                    'operation': 'delete',
                    'version': 2,
                    'updated_at': '2026-12-28T10:05:00.000Z',
                    'payload': {},
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        }),
      );

      final syncRepo = SyncRepository(
        apiClient: client,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );

      final summary = await syncRepo.syncNow(biz.id);
      expect(summary.success, isTrue);
      expect(pushKeys.length, greaterThanOrEqualTo(2));
      expect(summary.pulledCount, 2); // note insert + customer tombstone
      final notes = await prodRepo.getNotes(biz.id);
      expect(notes.map((n) => n.id), ['rem-note-1']); // evil-note blocked!
      expect(await partyRepo.getCustomers(biz.id), isEmpty);
      expect(await syncRepo.getLastPullCursor(biz.id), 'cursor-2');
    });

    test('Expired auth (401) preserves local records & pending queue', () async {
      await PreferencesService.instance.setSyncBaseUrl('https://sync.example.com');
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Auth Store',
        businessType: 'Retail Shop',
      );
      final client = SyncApiClient(
        client: MockClient((_) async => http.Response('Unauthorized', 401)),
      );
      final syncRepo = SyncRepository(
        apiClient: client,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );

      final summary = await syncRepo.syncNow(biz.id);
      expect(summary.authExpired, isTrue);
      expect(await syncRepo.getPendingCount(biz.id), greaterThan(0));
      expect((await bizRepo.getPrimaryBusinessForUser('u1'))?.name, 'Auth Store');
    });

    test('Simultaneous financial record conflict is never silently overwritten and resolves cleanly', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Conflict Store',
        businessType: 'Retail Shop',
        openingCash: 1000,
      );
      final exp = await txRepo.recordExpense(
        businessId: biz.id,
        category: 'Rent',
        amount: 200,
        expenseDate: DateTime(2026, 12, 28),
        paymentMethod: 'cash',
        description: 'Local note',
      );
      final syncRepo = SyncRepository(tokenService: tokenService);

      final applied = await syncRepo.applyRemoteChanges(
        businessId: biz.id,
        changes: [
          RemoteSyncChange(
            id: 'rc-exp',
            businessId: biz.id,
            entityType: 'expense',
            entityId: exp.id,
            operation: 'update',
            version: 2,
            updatedAt: DateTime(2026, 12, 28, 12, 0),
            payload: {
              ...exp.toMap(),
              'description': 'Remote edited note',
              'version': 2,
            },
          ),
        ],
      );
      expect(applied.conflictsCreated, 1);
      expect(applied.appliedCount, 0);

      // Local expense was NOT overwritten!
      final localRow = (await db.query('expenses', where: 'id = ?', whereArgs: [exp.id])).first;
      expect(localRow['description'], 'Local note');

      final conflicts = await syncRepo.getOpenConflicts(biz.id);
      expect(conflicts.single.isFinancial, isTrue);

      await syncRepo.resolveConflict(
        conflictId: conflicts.single.id,
        resolution: 'keep_local',
      );
      expect(await syncRepo.getOpenConflictCount(biz.id), 0);
      await assertBooksBalanced(biz.id);
    });

    test('Backoff schedule grows exponentially and caps cleanly', () {
      expect(SyncRepository.computeBackoffDuration(1), const Duration(seconds: 30));
      expect(SyncRepository.computeBackoffDuration(2), const Duration(minutes: 2));
      expect(SyncRepository.computeBackoffDuration(3), const Duration(minutes: 10));
      expect(SyncRepository.computeBackoffDuration(4), const Duration(minutes: 30));
      expect(SyncRepository.computeBackoffDuration(8), const Duration(hours: 2));
    });

    test('Production Cloud Sync auto-attaches Firebase ID token, refreshes on 401 and retries once', () async {
      await PreferencesService.instance.setSyncBaseUrl('https://sync.example.com');
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Auto Token Store',
        businessType: 'Retail Shop',
      );
      final receivedHeaders = <String?>[];
      var refreshCalls = 0;

      final client = SyncApiClient(
        client: MockClient((req) async {
          final authHeader = req.headers['authorization'] ?? req.headers['Authorization'];
          receivedHeaders.add(authHeader);
          if (authHeader == 'Bearer expired-fb-token') {
            return http.Response('Unauthorized', 401);
          }
          if (req.url.path == '/sync/batch') {
            final ops = (jsonDecode(req.body)['operations'] as List<dynamic>);
            return http.Response(
              jsonEncode({'synced_ids': ops.map((o) => o['id']).toList(), 'errors': {}}),
              200,
            );
          }
          return http.Response(
            jsonEncode({'changes': [], 'next_cursor': 'c-after-refresh'}),
            200,
          );
        }),
      );

      final syncRepo = SyncRepository(
        apiClient: client,
        tokenService: tokenService,
        connectivityCheck: () async => true,
        tokenProvider: ({bool forceRefresh = false}) async {
          if (forceRefresh) {
            refreshCalls++;
            return 'fresh-fb-token';
          }
          return 'expired-fb-token';
        },
      );

      final summary = await syncRepo.syncNow(biz.id);
      expect(summary.success, isTrue);
      expect(summary.authExpired, isFalse);
      expect(refreshCalls, 1);
      expect(receivedHeaders.first, 'Bearer expired-fb-token');
      expect(receivedHeaders, contains('Bearer fresh-fb-token'));
    });

    test('Guest offline sync makes zero network requests and disabled sync / network failure preserve queue', () async {
      await PreferencesService.instance.setSyncBaseUrl('https://sync.example.com');
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Guest Local Store',
        businessType: 'Grocery Store',
      );
      var httpCalls = 0;
      var failNetwork = true;
      final client = SyncApiClient(
        client: MockClient((_) async {
          httpCalls++;
          if (failNetwork) throw Exception('Connection reset');
          return http.Response('Server Error', 500);
        }),
      );
      final syncRepo = SyncRepository(
        apiClient: client,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );

      // Guest mode -> zero network calls, zero auth error
      final guestRes = await syncRepo.syncNow(biz.id, isGuest: true);
      expect(guestRes.authExpired, isFalse);
      expect(guestRes.pendingCount, greaterThan(0));
      expect(httpCalls, 0);

      // Disabled toggle -> zero network calls, records kept safe locally
      await PreferencesService.instance.setCloudSyncEnabled(false);
      final disabledRes = await syncRepo.syncNow(biz.id);
      expect(disabledRes.authExpired, isFalse);
      expect(disabledRes.message, contains('turned off'));
      expect(httpCalls, 0);

      // Network failure with sync enabled -> retains pending queue & records backoff
      await PreferencesService.instance.setCloudSyncEnabled(true);
      final failRes = await syncRepo.syncNow(biz.id);
      expect(failRes.success, isFalse);
      expect(failRes.authExpired, isFalse);
      expect(httpCalls, greaterThan(0));
      expect(await syncRepo.getPendingCount(biz.id), greaterThan(0));

      // HTTP 500 failure -> preserves queue without losing data
      failNetwork = false;
      final srvFail = await syncRepo.syncNow(biz.id);
      expect(srvFail.success, isFalse);
      expect(srvFail.authExpired, isFalse);
      expect(await syncRepo.getPendingCount(biz.id), greaterThan(0));
    });

    test('SyncConfig resolves compile-time BIZMANAGER_API_URL and defaults safely to empty', () {
      const configured = String.fromEnvironment('BIZMANAGER_API_URL');
      expect(SyncConfig.defaultApiBaseUrl, configured);
      expect(SyncConfig.resolveBaseUrl(''), configured);
      if (configured.isEmpty) {
        expect(SyncConfig.resolveBaseUrl(''), isEmpty);
      } else {
        expect(SyncConfig.resolveBaseUrl(''), startsWith('https://'));
      }
    });
  });
}
