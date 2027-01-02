import 'dart:async';
import 'dart:convert';
import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/repositories/business_repository.dart';
import 'package:biz_manager/data/repositories/sync_repository.dart';
import 'package:biz_manager/data/services/preferences_service.dart';
import 'package:biz_manager/data/services/secure_token_service.dart';
import 'package:biz_manager/data/services/sync_api_client.dart';
import 'package:biz_manager/ui/providers/sync_provider.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late SecureTokenService tokenService;
  late BusinessRepository bizRepo;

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
    tokenService = SecureTokenService(store: _InMemorySecureStore());
    bizRepo = BusinessRepository();
    await PreferencesService.instance.setSyncBaseUrl('https://sync.example.com');
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertPendingSyncRow(
    String businessId,
    String id, {
    String status = 'pending',
    int retryCount = 0,
    String? nextRetryAt,
    String? createdAt,
  }) async {
    final ts = createdAt ?? DateTime(2027, 1, 1).toIso8601String();
    await db.insert('sync_queue', {
      'id': id,
      'business_id': businessId,
      'entity_type': 'note',
      'entity_id': 'note-$id',
      'operation': 'insert',
      'payload_json': jsonEncode({
        'title': 'Note $id',
        'content': 'Body',
        'category': 'General',
        'is_pinned': 0,
        'created_at': ts,
        'updated_at': ts,
      }),
      'version': 1,
      'status': status,
      'retry_count': retryCount,
      'last_error': null,
      'next_retry_at': nextRetryAt,
      'created_at': ts,
      'updated_at': ts,
    });
  }

  group('Phase 1 Auto Sync — Repository Pagination, Batching & Isolation', () {
    test('Bounded multi-page pull drains pages and caps strictly at 10 pages', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Pull Shop',
        businessType: 'Retail Shop',
      );
      await db.delete('sync_queue', where: 'business_id = ?', whereArgs: [biz.id]);

      // Case A: 3-page pull with has_more=true -> true -> false
      var pullCalls = 0;
      final client3 = SyncApiClient(
        client: MockClient((req) async {
          pullCalls++;
          final page = pullCalls;
          return http.Response(
            jsonEncode({
              'next_cursor': '$page',
              'has_more': page < 3,
              'changes': [
                {
                  'id': 'ch-$page',
                  'business_id': biz.id,
                  'entity_type': 'note',
                  'entity_id': 'n-$page',
                  'operation': 'insert',
                  'version': 1,
                  'updated_at': '2027-01-01T10:00:00.000Z',
                  'payload': {
                    'title': 'Page $page',
                    'content': 'C$page',
                    'category': 'General',
                    'is_pinned': 0,
                    'created_at': '2027-01-01T10:00:00.000Z',
                    'updated_at': '2027-01-01T10:00:00.000Z',
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      final repo3 = SyncRepository(
        apiClient: client3,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );
      final res3 = await repo3.syncNow(biz.id);
      expect(res3.success, isTrue);
      expect(pullCalls, 3);
      expect(res3.pulledCount, 3);
      expect(await repo3.getLastPullCursor(biz.id), '3');

      // Case B: Endless has_more=true stops strictly at maxPullPagesPerRun (10)
      var endlessCalls = 0;
      final endlessClient = SyncApiClient(
        client: MockClient((req) async {
          endlessCalls++;
          return http.Response(
            jsonEncode({
              'next_cursor': '${100 + endlessCalls}',
              'has_more': true,
              'changes': [],
            }),
            200,
          );
        }),
      );
      final repoEndless = SyncRepository(
        apiClient: endlessClient,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );
      await repoEndless.syncNow(biz.id);
      expect(endlessCalls, SyncRepository.maxPullPagesPerRun);
      expect(SyncRepository.maxPullPagesPerRun, 10);
    });

    test('Bounded push batching drains 450 items in 3 batches preserving idempotency keys', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Batch Shop',
        businessType: 'Retail Shop',
      );
      await db.delete('sync_queue', where: 'business_id = ?', whereArgs: [biz.id]);

      for (var i = 0; i < 450; i++) {
        await insertPendingSyncRow(
          biz.id,
          'op-${i.toString().padLeft(4, '0')}',
          createdAt: DateTime(2027, 1, 1).add(Duration(seconds: i)).toIso8601String(),
        );
      }

      final batchSizes = <int>[];
      final seenKeys = <String>{};
      final client = SyncApiClient(
        client: MockClient((req) async {
          if (req.url.path == '/sync/batch') {
            final ops = (jsonDecode(req.body)['operations'] as List<dynamic>);
            batchSizes.add(ops.length);
            final ids = <String>[];
            for (final op in ops) {
              final key = op['idempotency_key'] as String;
              expect(key, op['id']);
              expect(seenKeys.add(key), isTrue);
              ids.add(op['id'] as String);
            }
            // Include an unrelated spoofed ID that must NOT be trusted.
            return http.Response(
              jsonEncode({'synced_ids': [...ids, 'unrelated-id'], 'errors': {}}),
              200,
            );
          }
          return http.Response(
            jsonEncode({'next_cursor': '1', 'has_more': false, 'changes': []}),
            200,
          );
        }),
      );
      final repo = SyncRepository(
        apiClient: client,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );

      final summary = await repo.syncNow(biz.id);
      expect(summary.success, isTrue);
      expect(batchSizes, [200, 200, 50]);
      expect(summary.syncedCount, 450);
      expect(await repo.getPendingCount(biz.id), 0);
    });

    test('last_synced_at is scoped per business in sync_state and not global SharedPreferences', () async {
      final bizA = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Shop A',
        businessType: 'Retail Shop',
      );
      final bizB = await bizRepo.createBusinessProfile(
        ownerUserId: 'u2',
        name: 'Shop B',
        businessType: 'Retail Shop',
      );

      final client = SyncApiClient(
        client: MockClient((req) async {
          if (req.url.path == '/sync/batch') {
            final ops = (jsonDecode(req.body)['operations'] as List<dynamic>);
            return http.Response(
              jsonEncode({'synced_ids': ops.map((o) => o['id']).toList(), 'errors': {}}),
              200,
            );
          }
          return http.Response(
            jsonEncode({'next_cursor': '1', 'has_more': false, 'changes': []}),
            200,
          );
        }),
      );
      final repo = SyncRepository(
        apiClient: client,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );

      expect((await repo.syncNow(bizA.id)).success, isTrue);
      expect(await repo.getLastSyncedAt(bizA.id), isNotNull);
      expect(await repo.getLastSyncedAt(bizB.id), isNull);
      expect(await PreferencesService.instance.getLastSyncedAt(), isNull);
    });

    test('Exponential backoff is respected when force=false and bypassed by manual force=true', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Backoff Shop',
        businessType: 'Retail Shop',
      );
      await db.delete('sync_queue', where: 'business_id = ?', whereArgs: [biz.id]);
      await insertPendingSyncRow(
        biz.id,
        'retry-op-1',
        status: 'failed',
        retryCount: 1,
        nextRetryAt: DateTime.now().add(const Duration(minutes: 10)).toIso8601String(),
      );

      var pushCalls = 0;
      final client = SyncApiClient(
        client: MockClient((req) async {
          if (req.url.path == '/sync/batch') {
            pushCalls++;
            final ops = (jsonDecode(req.body)['operations'] as List<dynamic>);
            return http.Response(
              jsonEncode({'synced_ids': ops.map((o) => o['id']).toList(), 'errors': {}}),
              200,
            );
          }
          return http.Response(
            jsonEncode({'next_cursor': '1', 'has_more': false, 'changes': []}),
            200,
          );
        }),
      );
      final repo = SyncRepository(
        apiClient: client,
        tokenService: tokenService,
        connectivityCheck: () async => true,
      );

      // Automatic sync (force: false) respects next_retry_at backoff.
      await repo.syncNow(biz.id, force: false);
      expect(pushCalls, 0);
      expect(await repo.getPendingCount(biz.id), 1);

      // Manual Sync Now (force: true) retries immediately and clears queue.
      final manual = await repo.syncNow(biz.id, force: true);
      expect(manual.success, isTrue);
      expect(pushCalls, 1);
      expect(await repo.getPendingCount(biz.id), 0);
    });
  });

  group('Phase 1 Auto Sync — SyncProvider Triggers, Concurrency, Switching & Disposal', () {
    test('Reconnect with zero pending uploads pulls remote changes and fires callback', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Pull On Reconnect',
        businessType: 'Retail Shop',
      );
      await db.delete('sync_queue', where: 'business_id = ?', whereArgs: [biz.id]);

      final connCtrl = StreamController<List<ConnectivityResult>>.broadcast();
      var pullCalls = 0;
      var notifiedCount = 0;

      final client = SyncApiClient(
        client: MockClient((req) async {
          pullCalls++;
          return http.Response(
            jsonEncode({
              'next_cursor': 'c1',
              'has_more': false,
              'changes': [
                {
                  'id': 'rc-1',
                  'business_id': biz.id,
                  'entity_type': 'note',
                  'entity_id': 'remote-note-1',
                  'operation': 'insert',
                  'version': 1,
                  'updated_at': '2027-01-01T10:00:00.000Z',
                  'payload': {
                    'title': 'Synced Note',
                    'content': 'From phone B',
                    'category': 'General',
                    'is_pinned': 0,
                    'created_at': '2027-01-01T10:00:00.000Z',
                    'updated_at': '2027-01-01T10:00:00.000Z',
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      final provider = SyncProvider(
        repository: SyncRepository(
          apiClient: client,
          tokenService: tokenService,
          connectivityCheck: () async => true,
        ),
        connectivityStream: connCtrl.stream,
      );
      provider.onRemoteChangesApplied = (_, count) => notifiedCount += count;

      await provider.refresh(biz.id);
      expect(provider.pendingCount, 0);
      provider.startConnectivityMonitor(biz.id);

      connCtrl.add([ConnectivityResult.none]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      connCtrl.add([ConnectivityResult.wifi]);
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(pullCalls, 1);
      expect(notifiedCount, 1);

      provider.dispose();
      await connCtrl.close();
    });

    test('Debounced sync coalesces rapid calls and concurrent syncNow prevents duplicates', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Debounce Shop',
        businessType: 'Retail Shop',
      );
      final gate = Completer<void>();
      var batchCalls = 0;

      final client = SyncApiClient(
        client: MockClient((req) async {
          if (req.url.path == '/sync/batch') {
            batchCalls++;
            await gate.future;
            final ops = (jsonDecode(req.body)['operations'] as List<dynamic>);
            return http.Response(
              jsonEncode({'synced_ids': ops.map((o) => o['id']).toList(), 'errors': {}}),
              200,
            );
          }
          return http.Response(
            jsonEncode({'next_cursor': '1', 'has_more': false, 'changes': []}),
            200,
          );
        }),
      );
      final provider = SyncProvider(
        repository: SyncRepository(
          apiClient: client,
          tokenService: tokenService,
          connectivityCheck: () async => true,
        ),
        debounceDuration: const Duration(milliseconds: 80),
      );
      await provider.refresh(biz.id);

      // Rapidly schedule 3 debounced syncs -> coalesces into 1 run.
      provider.scheduleDebouncedSync(biz.id);
      provider.scheduleDebouncedSync(biz.id);
      provider.scheduleDebouncedSync(biz.id);
      expect(provider.hasPendingDebounceTimer, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(batchCalls, 1);

      // Concurrent manual call while first run is in-flight is rejected cleanly.
      final overlap = await provider.syncNow(biz.id, force: true);
      expect(overlap.success, isFalse);
      expect(overlap.message, contains('already in progress'));
      expect(batchCalls, 1);

      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(provider.pendingCount, 0);
      provider.dispose();
    });

    test('Account switch / clear invalidates in-flight sync so old state cannot leak', () async {
      final bizA = await bizRepo.createBusinessProfile(
        ownerUserId: 'uA',
        name: 'Biz A',
        businessType: 'Retail Shop',
      );
      final bizB = await bizRepo.createBusinessProfile(
        ownerUserId: 'uB',
        name: 'Biz B',
        businessType: 'Retail Shop',
      );
      await db.delete('sync_queue', where: 'business_id = ?', whereArgs: [bizB.id]);

      final gate = Completer<void>();
      final client = SyncApiClient(
        client: MockClient((req) async {
          if (req.url.path == '/sync/batch') {
            await gate.future;
            final ops = (jsonDecode(req.body)['operations'] as List<dynamic>);
            return http.Response(
              jsonEncode({'synced_ids': ops.map((o) => o['id']).toList(), 'errors': {}}),
              200,
            );
          }
          return http.Response(
            jsonEncode({'next_cursor': '1', 'has_more': false, 'changes': []}),
            200,
          );
        }),
      );
      final provider = SyncProvider(
        repository: SyncRepository(
          apiClient: client,
          tokenService: tokenService,
          connectivityCheck: () async => true,
        ),
      );
      await provider.refresh(bizA.id);
      final inflight = provider.syncNow(bizA.id, force: true);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Switch account to bizB while bizA sync is still in flight.
      provider.clear();
      await provider.refresh(bizB.id);
      expect(provider.pendingCount, 0);
      expect(provider.lastSyncedAt, isNull);

      // Now finish bizA's request -> must NOT pollute bizB's UI state.
      gate.complete();
      await inflight;
      expect(provider.pendingCount, 0);
      expect(provider.lastSyncedAt, isNull);
      expect(provider.lastMessage, isNull);
      provider.dispose();
    });

    test('Retry timer schedules from earliest next_retry_at and clear/dispose cancel timers', () async {
      final biz = await bizRepo.createBusinessProfile(
        ownerUserId: 'u1',
        name: 'Timer Shop',
        businessType: 'Retail Shop',
      );
      await db.delete('sync_queue', where: 'business_id = ?', whereArgs: [biz.id]);
      await insertPendingSyncRow(
        biz.id,
        'later-retry',
        status: 'failed',
        retryCount: 1,
        nextRetryAt: DateTime.now().add(const Duration(minutes: 5)).toIso8601String(),
      );

      final client = SyncApiClient(
        client: MockClient((_) async => http.Response('{"changes":[],"has_more":false}', 200)),
      );
      final provider = SyncProvider(
        repository: SyncRepository(
          apiClient: client,
          tokenService: tokenService,
          connectivityCheck: () async => true,
        ),
        debounceDuration: const Duration(seconds: 3),
      );
      await provider.refresh(biz.id);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      provider.scheduleDebouncedSync(biz.id);

      expect(provider.hasPendingRetryTimer, isTrue);
      expect(provider.hasPendingDebounceTimer, isTrue);

      provider.clear();
      expect(provider.hasPendingRetryTimer, isFalse);
      expect(provider.hasPendingDebounceTimer, isFalse);

      await provider.refresh(biz.id);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(provider.hasPendingRetryTimer, isTrue);
      provider.dispose();
      expect(provider.hasPendingRetryTimer, isFalse);
    });
  });
}
