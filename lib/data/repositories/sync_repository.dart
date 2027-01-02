import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/config/sync_config.dart';
import '../../core/utils/id_generator.dart';
import '../../domain/models/sync_conflict.dart';
import '../../domain/models/sync_item.dart';
import '../database/database_helper.dart';
import '../services/preferences_service.dart';
import '../services/secure_token_service.dart';
import '../services/sync_api_client.dart';

class SyncRunSummary {
  const SyncRunSummary({
    required this.success,
    required this.syncedCount,
    required this.pulledCount,
    required this.pendingCount,
    required this.conflictCount,
    required this.message,
    this.offline = false,
    this.authExpired = false,
  });

  final bool success;
  final int syncedCount;
  final int pulledCount;
  final int pendingCount;
  final int conflictCount;
  final String message;
  final bool offline;
  final bool authExpired;
}

class SyncRepository {
  SyncRepository({
    DatabaseHelper? dbHelper,
    SyncApiClient? apiClient,
    PreferencesService? prefs,
    SecureTokenService? tokenService,
    this.connectivityCheck,
    this._tokenProvider,
  })  : _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _apiClient = apiClient ?? SyncApiClient(),
        _prefs = prefs ?? PreferencesService.instance,
        _tokenService = tokenService ?? SecureTokenService.instance;

  final DatabaseHelper _dbHelper;
  final SyncApiClient _apiClient;
  final PreferencesService _prefs;
  final SecureTokenService _tokenService;
  Future<String?> Function({bool forceRefresh})? _tokenProvider;
  final Future<bool> Function()? connectivityCheck;

  /// Attaches a live Firebase ID token provider (never logs or exposes tokens).
  void setTokenProvider(
    Future<String?> Function({bool forceRefresh})? provider,
  ) {
    _tokenProvider = provider;
  }

  static const Map<String, String> entityTableMap = {
    'business_profile': 'business_profiles',
    'category': 'categories',
    'unit': 'units',
    'product': 'products',
    'customer': 'customers',
    'supplier': 'suppliers',
    'sale': 'sales',
    'purchase': 'purchases',
    'sales_return': 'sales_returns',
    'purchase_return': 'purchase_returns',
    'expense': 'expenses',
    'payment': 'payments',
    'journal_entry': 'journal_entries',
    'ledger_entry': 'ledger_entries',
    'reminder': 'reminders',
    'note': 'notes',
    'task': 'tasks',
  };

  /// Financial entities must NEVER be silently overwritten or deleted during
  /// bidirectional multi-device sync.
  static const Set<String> financialEntities = {
    'sale',
    'purchase',
    'sales_return',
    'purchase_return',
    'expense',
    'payment',
    'journal_entry',
    'ledger_entry',
  };

  /// Capped exponential backoff schedule: 30s, 2m, 10m, 30m, 2h.
  static Duration computeBackoffDuration(int retryCount) {
    switch (retryCount) {
      case 0:
      case 1:
        return const Duration(seconds: 30);
      case 2:
        return const Duration(minutes: 2);
      case 3:
        return const Duration(minutes: 10);
      case 4:
        return const Duration(minutes: 30);
      default:
        return const Duration(hours: 2);
    }
  }

  Future<String> getOrCreateDeviceId() async {
    final existing = await _prefs.getDeviceId();
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = IdGenerator.newId();
    await _prefs.setDeviceId(generated);
    return generated;
  }

  Future<List<SyncItem>> getPendingItems(
    String businessId, {
    bool respectBackoff = false,
  }) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'sync_queue',
      where: respectBackoff
          ? "business_id = ? AND status IN ('pending', 'failed') AND (next_retry_at IS NULL OR next_retry_at <= ?)"
          : "business_id = ? AND status IN ('pending', 'failed')",
      whereArgs: respectBackoff
          ? [businessId, DateTime.now().toIso8601String()]
          : [businessId],
      orderBy: 'created_at ASC',
      limit: 200,
    );
    return rows.map(SyncItem.fromMap).toList();
  }

  Future<int> getPendingCount(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_queue WHERE business_id = ? AND status IN ('pending', 'failed')",
      [businessId],
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  Future<List<SyncConflict>> getOpenConflicts(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'sync_conflicts',
      where: "business_id = ? AND status = 'open'",
      whereArgs: [businessId],
      orderBy: 'created_at DESC',
    );
    return rows.map(SyncConflict.fromMap).toList();
  }

  Future<int> getOpenConflictCount(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_conflicts WHERE business_id = ? AND status = 'open'",
      [businessId],
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  Future<String?> getLastPullCursor(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'sync_state',
      columns: ['last_pull_cursor'],
      where: 'business_id = ?',
      whereArgs: [businessId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['last_pull_cursor'] as String?;
  }

  Future<String?> getLastBackupAt(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'sync_state',
      columns: ['last_backup_at'],
      where: 'business_id = ?',
      whereArgs: [businessId],
      limit: 1,
    );
    if (rows.isNotEmpty && rows.first['last_backup_at'] != null) {
      return rows.first['last_backup_at'] as String;
    }
    return _prefs.getLastBackupAt();
  }

  Future<bool> hasConnectivity() async {
    if (connectivityCheck != null) return connectivityCheck!();
    try {
      final result = await Connectivity().checkConnectivity();
      return result.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return false;
    }
  }

  Future<String?> _resolveToken(
    String? explicit, {
    bool forceRefresh = false,
  }) async {
    if (explicit != null && explicit.isNotEmpty && !forceRefresh) {
      return explicit;
    }
    // When Firebase auth is attached, it is the source of truth. Never
    // prefer an old manually saved bearer token over the active Firebase user.
    if (_tokenProvider != null) {
      try {
        final live = await _tokenProvider!(forceRefresh: forceRefresh);
        if (live != null && live.isNotEmpty) return live;
      } catch (_) {
        return null;
      }
      return null;
    }
    if (forceRefresh) return null;
    try {
      final syncToken = await _tokenService.readSyncBearerToken();
      if (syncToken != null && syncToken.isNotEmpty) return syncToken;
      return await _tokenService.readAuthToken();
    } catch (_) {
      return null;
    }
  }

  /// Runs bidirectional incremental sync (push pending batch + pull remote changes).
  /// Never deletes local records or blocks offline usage on failures/auth expiry.
  Future<SyncRunSummary> syncNow(
    String businessId, {
    String? bearerToken,
    bool force = true,
    bool isGuest = false,
  }) async {
    final pending = await getPendingItems(
      businessId,
      respectBackoff: !force,
    );
    final totalPending = await getPendingCount(businessId);

    if (isGuest) {
      return SyncRunSummary(
        success: false,
        syncedCount: 0,
        pulledCount: 0,
        pendingCount: totalPending,
        conflictCount: await getOpenConflictCount(businessId),
        message:
            'Guest mode keeps all data safely on this device. Connect a Google account to enable Cloud Sync.',
      );
    }

    final syncEnabled = await _prefs.getCloudSyncEnabled();
    if (!syncEnabled) {
      return SyncRunSummary(
        success: false,
        syncedCount: 0,
        pulledCount: 0,
        pendingCount: totalPending,
        conflictCount: await getOpenConflictCount(businessId),
        message: 'Cloud Sync is turned off. All changes stay saved locally.',
      );
    }

    final baseUrl = SyncConfig.resolveBaseUrl(await _prefs.getSyncBaseUrl());

    if (baseUrl.trim().isEmpty) {
      return SyncRunSummary(
        success: false,
        syncedCount: 0,
        pulledCount: 0,
        pendingCount: totalPending,
        conflictCount: await getOpenConflictCount(businessId),
        message:
            'Cloud Sync is not configured in this build yet. All changes remain safely stored locally.',
      );
    }

    final online = await hasConnectivity();
    if (!online) {
      return SyncRunSummary(
        success: false,
        offline: true,
        syncedCount: 0,
        pulledCount: 0,
        pendingCount: totalPending,
        conflictCount: await getOpenConflictCount(businessId),
        message: 'Offline mode: $totalPending change(s) queued safely.',
      );
    }

    var token = await _resolveToken(bearerToken);
    if ((token == null || token.isEmpty) && _tokenProvider != null) {
      token = await _resolveToken(null, forceRefresh: true);
    }
    final deviceId = await getOrCreateDeviceId();
    final db = await _dbHelper.database;
    final now = DateTime.now();
    final nowIso = now.toIso8601String();

    var syncedCount = 0;
    String? pushError;
    String? firstRecordError;

    // 1. Push phase (with single automatic token-refresh retry on 401/403)
    if (pending.isNotEmpty) {
      var pushRes = await _apiClient.pushBatch(
        baseUrl: baseUrl,
        items: pending,
        bearerToken: token,
        deviceId: deviceId,
      );

      if (pushRes.authExpired && _tokenProvider != null) {
        final refreshed = await _resolveToken(null, forceRefresh: true);
        if (refreshed != null && refreshed.isNotEmpty && refreshed != token) {
          token = refreshed;
          pushRes = await _apiClient.pushBatch(
            baseUrl: baseUrl,
            items: pending,
            bearerToken: token,
            deviceId: deviceId,
          );
        }
      }

      if (pushRes.authExpired) {
        return SyncRunSummary(
          success: false,
          authExpired: true,
          syncedCount: 0,
          pulledCount: 0,
          pendingCount: totalPending,
          conflictCount: await getOpenConflictCount(businessId),
          message:
              'Session expired. Please sign in again — all local data and queued changes are safe.',
        );
      }

      if (pushRes.generalError != null) {
        await db.transaction((txn) async {
          for (final item in pending) {
            final nextRetry = item.retryCount + 1;
            final nextAt = now.add(computeBackoffDuration(nextRetry)).toIso8601String();
            await txn.update(
              'sync_queue',
              {
                'status': 'failed',
                'retry_count': nextRetry,
                'last_error': pushRes.generalError,
                'next_retry_at': nextAt,
                'updated_at': nowIso,
              },
              where: 'id = ?',
              whereArgs: [item.id],
            );
          }
        });
        pushError = pushRes.generalError;
      } else {
        await db.transaction((txn) async {
          for (final id in pushRes.syncedIds) {
            await txn.update(
              'sync_queue',
              {
                'status': 'synced',
                'last_error': null,
                'next_retry_at': null,
                'updated_at': nowIso,
              },
              where: 'id = ?',
              whereArgs: [id],
            );
          }
          for (final entry in pushRes.errorsById.entries) {
            final item = pending.where((p) => p.id == entry.key).firstOrNull;
            final nextRetry = (item?.retryCount ?? 0) + 1;
            final nextAt = now.add(computeBackoffDuration(nextRetry)).toIso8601String();
            await txn.update(
              'sync_queue',
              {
                'status': 'failed',
                'retry_count': nextRetry,
                'last_error': entry.value,
                'next_retry_at': nextAt,
                'updated_at': nowIso,
              },
              where: 'id = ?',
              whereArgs: [entry.key],
            );
          }
        });
        syncedCount = pushRes.syncedIds.length;
        if (pushRes.errorsById.isNotEmpty) {
          firstRecordError = pushRes.errorsById.values.first;
        }
      }
    }

    // 2. Pull phase (incremental multi-device sync with single token-refresh retry)
    var pulledCount = 0;
    var conflictsCreated = 0;
    String? pullError;
    if (pushError == null) {
      final sinceCursor = await getLastPullCursor(businessId);
      var pullRes = await _apiClient.pullChanges(
        baseUrl: baseUrl,
        businessId: businessId,
        sinceCursor: sinceCursor,
        bearerToken: token,
        deviceId: deviceId,
      );

      if (pullRes.authExpired && _tokenProvider != null) {
        final refreshed = await _resolveToken(null, forceRefresh: true);
        if (refreshed != null && refreshed.isNotEmpty && refreshed != token) {
          token = refreshed;
          pullRes = await _apiClient.pullChanges(
            baseUrl: baseUrl,
            businessId: businessId,
            sinceCursor: sinceCursor,
            bearerToken: token,
            deviceId: deviceId,
          );
        }
      }

      if (pullRes.authExpired) {
        return SyncRunSummary(
          success: false,
          authExpired: true,
          syncedCount: syncedCount,
          pulledCount: 0,
          pendingCount: await getPendingCount(businessId),
          conflictCount: await getOpenConflictCount(businessId),
          message:
              'Session expired during sync. Please sign in again — local data is safe.',
        );
      }

      if (pullRes.generalError != null) {
        pullError = pullRes.generalError;
      } else {
        final applyResult = await applyRemoteChanges(
          businessId: businessId,
          changes: pullRes.changes,
          nextCursor: pullRes.nextCursor,
        );
        pulledCount = applyResult.appliedCount;
        conflictsCreated = applyResult.conflictsCreated;
      }
    }

    final remaining = await getPendingCount(businessId);
    final openConflicts = await getOpenConflictCount(businessId);
    final hadProgress = syncedCount > 0 || pulledCount > 0;
    if (hadProgress || (pushError == null && pullError == null && remaining == 0)) {
      await _prefs.setLastSyncedAt(nowIso);
      await db.rawInsert(
        '''
        INSERT INTO sync_state (business_id, last_push_at, device_id)
        VALUES (?, ?, ?)
        ON CONFLICT(business_id) DO UPDATE SET
          last_push_at = excluded.last_push_at,
          device_id = excluded.device_id
        ''',
        [businessId, nowIso, deviceId],
      );
    }

    if (pushError != null) {
      return SyncRunSummary(
        success: false,
        syncedCount: syncedCount,
        pulledCount: pulledCount,
        pendingCount: remaining,
        conflictCount: openConflicts,
        message: pushError,
      );
    }
    if (pullError != null) {
      return SyncRunSummary(
        success: false,
        syncedCount: syncedCount,
        pulledCount: pulledCount,
        pendingCount: remaining,
        conflictCount: openConflicts,
        message: syncedCount > 0
            ? 'Pushed $syncedCount, but pull failed: $pullError'
            : pullError,
      );
    }
    if (conflictsCreated > 0 || openConflicts > 0) {
      return SyncRunSummary(
        success: remaining == 0,
        syncedCount: syncedCount,
        pulledCount: pulledCount,
        pendingCount: remaining,
        conflictCount: openConflicts,
        message:
            'Synced $syncedCount out / $pulledCount in. $openConflicts conflict(s) need review.',
      );
    }
    if (remaining > 0) {
      final recordError = firstRecordError;
      return SyncRunSummary(
        success: false,
        syncedCount: syncedCount,
        pulledCount: pulledCount,
        pendingCount: remaining,
        conflictCount: openConflicts,
        message: recordError == null
            ? 'Synced $syncedCount record(s); $remaining still pending.'
            : 'Synced $syncedCount record(s); $remaining still pending. Server rejection: $recordError',
      );
    }
    return SyncRunSummary(
      success: true,
      syncedCount: syncedCount,
      pulledCount: pulledCount,
      pendingCount: 0,
      conflictCount: 0,
      message: hadProgress
          ? 'Synced $syncedCount sent, $pulledCount received.'
          : 'Everything is up to date.',
    );
  }

  /// Applies pulled remote changes atomically with strict business isolation,
  /// financial-record conflict protection, and tombstone handling.
  Future<({int appliedCount, int conflictsCreated})> applyRemoteChanges({
    required String businessId,
    required List<RemoteSyncChange> changes,
    String? nextCursor,
  }) async {
    final db = await _dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();
    var applied = 0;
    var conflicts = 0;

    await db.transaction((txn) async {
      for (final change in changes) {
        // Strict tenant/business isolation guard: never apply cross-business data.
        if (change.businessId != businessId) continue;
        final table = entityTableMap[change.entityType];
        if (table == null) continue;

        final isFinancial = financialEntities.contains(change.entityType);
        final pkRows = await txn.query(
          table,
          where: 'id = ?',
          whereArgs: [change.entityId],
          limit: 1,
        );
        final pendingLocal = await txn.query(
          'sync_queue',
          columns: ['id'],
          where:
              "business_id = ? AND entity_type = ? AND entity_id = ? AND status IN ('pending', 'failed')",
          whereArgs: [businessId, change.entityType, change.entityId],
          limit: 1,
        );
        final hasLocalPending = pendingLocal.isNotEmpty;

        // Tombstone (delete)
        if (change.operation == 'delete') {
          if (pkRows.isEmpty) continue;
          if (isFinancial || hasLocalPending) {
            conflicts += await _recordConflict(
              txn,
              businessId: businessId,
              change: change,
              localRow: pkRows.first,
              isFinancial: isFinancial,
              nowIso: nowIso,
            );
          } else {
            await txn.delete(table, where: 'id = ?', whereArgs: [change.entityId]);
            applied++;
          }
          continue;
        }

        // Insert when record does not exist locally (idempotent across retries)
        if (pkRows.isEmpty) {
          final insertPayload = _filterColumnsForTable(
            change.entityType,
            Map<String, dynamic>.from(change.payload),
          );
          if (insertPayload.isEmpty) continue;
          insertPayload['id'] = change.entityId;
          if (table == 'business_profiles') {
            insertPayload.putIfAbsent('owner_user_id', () => '');
          } else {
            insertPayload['business_id'] = businessId;
          }
          if (await _tableHasColumn(txn, table, 'sync_status')) {
            insertPayload['sync_status'] = 'synced';
          }
          await txn.insert(
            table,
            insertPayload,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          applied++;
          continue;
        }

        final localRow = pkRows.first;
        final localVersion = (localRow['version'] as int? ?? 1);
        final localUpdatedAt = DateTime.tryParse(
              localRow['updated_at'] as String? ?? '',
            ) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final remoteJson = jsonEncode(change.payload);
        final localJson = jsonEncode(localRow);

        // Identical content / older remote replay -> idempotent no-op
        if (remoteJson == localJson ||
            (change.version < localVersion && !hasLocalPending)) {
          continue;
        }

        // Simultaneous edit conflict detection
        if (isFinancial || hasLocalPending) {
          conflicts += await _recordConflict(
            txn,
            businessId: businessId,
            change: change,
            localRow: localRow,
            isFinancial: isFinancial,
            nowIso: nowIso,
          );
          continue;
        }

        // Safe metadata update (no pending local edit, remote is same/newer)
        if (change.version > localVersion ||
            !change.updatedAt.isBefore(localUpdatedAt)) {
          final updatePayload = _filterColumnsForTable(
            change.entityType,
            Map<String, dynamic>.from(change.payload),
          );
          if (await _tableHasColumn(txn, table, 'sync_status')) {
            updatePayload['sync_status'] = 'synced';
          }
          await txn.update(
            table,
            updatePayload,
            where: 'id = ?',
            whereArgs: [change.entityId],
          );
          applied++;
        }
      }

      if (nextCursor != null && nextCursor.isNotEmpty) {
        await txn.rawInsert(
          '''
          INSERT INTO sync_state (business_id, last_pull_cursor)
          VALUES (?, ?)
          ON CONFLICT(business_id) DO UPDATE SET
            last_pull_cursor = excluded.last_pull_cursor
          ''',
          [businessId, nextCursor],
        );
      }
    });

    return (appliedCount: applied, conflictsCreated: conflicts);
  }

  Future<int> _recordConflict(
    Transaction txn, {
    required String businessId,
    required RemoteSyncChange change,
    required Map<String, Object?> localRow,
    required bool isFinancial,
    required String nowIso,
  }) async {
    final existing = await txn.query(
      'sync_conflicts',
      columns: ['id'],
      where:
          "business_id = ? AND entity_type = ? AND entity_id = ? AND status = 'open'",
      whereArgs: [businessId, change.entityType, change.entityId],
      limit: 1,
    );
    if (existing.isNotEmpty) return 0;

    final localVersion = localRow['version'] as int? ?? 1;
    final localUpdated = localRow['updated_at'] as String? ?? nowIso;
    await txn.insert('sync_conflicts', {
      'id': IdGenerator.newId(),
      'business_id': businessId,
      'entity_type': change.entityType,
      'entity_id': change.entityId,
      'is_financial': isFinancial ? 1 : 0,
      'local_version': localVersion,
      'remote_version': change.version,
      'local_updated_at': localUpdated,
      'remote_updated_at': change.updatedAt.toIso8601String(),
      'local_payload_json': jsonEncode(localRow),
      'remote_payload_json': jsonEncode({
        ...change.payload,
        '_operation': change.operation,
      }),
      'status': 'open',
      'created_at': nowIso,
    });
    return 1;
  }

  /// Resolves a conflict explicitly selected by the user.
  Future<void> resolveConflict({
    required String conflictId,
    required String resolution, // keep_local | accept_remote
  }) async {
    if (resolution != 'keep_local' && resolution != 'accept_remote') {
      throw ArgumentError('Invalid conflict resolution: $resolution');
    }
    final db = await _dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      final rows = await txn.query(
        'sync_conflicts',
        where: 'id = ?',
        whereArgs: [conflictId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Conflict record not found.');
      final conflict = SyncConflict.fromMap(rows.first);
      if (conflict.status != 'open') return;

      final table = entityTableMap[conflict.entityType];
      if (table == null) throw StateError('Unsupported conflict entity type.');

      if (resolution == 'accept_remote') {
        final remote = jsonDecode(conflict.remotePayloadJson) as Map<String, dynamic>;
        final op = remote.remove('_operation') as String? ?? 'update';
        if (op == 'delete') {
          await txn.delete(table, where: 'id = ?', whereArgs: [conflict.entityId]);
        } else {
          final cleaned = _filterColumnsForTable(conflict.entityType, remote);
          if (await _tableHasColumn(txn, table, 'sync_status')) {
            cleaned['sync_status'] = 'synced';
          }
          await txn.update(
            table,
            cleaned,
            where: 'id = ?',
            whereArgs: [conflict.entityId],
          );
        }
        await txn.update(
          'sync_queue',
          {'status': 'synced', 'last_error': null, 'updated_at': nowIso},
          where:
              "business_id = ? AND entity_type = ? AND entity_id = ? AND status IN ('pending', 'failed')",
          whereArgs: [conflict.businessId, conflict.entityType, conflict.entityId],
        );
      } else {
        // keep_local: bump version above remote and re-queue local snapshot for push
        final local = Map<String, dynamic>.from(
          jsonDecode(conflict.localPayloadJson) as Map,
        );
        final nextVer = (conflict.localVersion > conflict.remoteVersion
                ? conflict.localVersion
                : conflict.remoteVersion) +
            1;
        local['version'] = nextVer;
        local['updated_at'] = nowIso;
        if (await _tableHasColumn(txn, table, 'version')) {
          await txn.update(
            table,
            {'version': nextVer, 'sync_status': 'pending', 'updated_at': nowIso},
            where: 'id = ?',
            whereArgs: [conflict.entityId],
          );
        }
        await _dbHelper.enqueueSync(
          txn,
          businessId: conflict.businessId,
          entityType: conflict.entityType,
          entityId: conflict.entityId,
          operation: 'update',
          payload: local,
          version: nextVer,
        );
      }

      await txn.update(
        'sync_conflicts',
        {
          'status': 'resolved',
          'resolution': resolution,
          'resolved_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [conflictId],
      );
    });
  }

  Future<bool> _tableHasColumn(
    Transaction txn,
    String table,
    String column,
  ) async {
    final info = await txn.rawQuery('PRAGMA table_info($table)');
    return info.any((r) => r['name'] == column);
  }

  Map<String, dynamic> _filterColumnsForTable(
    String entityType,
    Map<String, dynamic> payload,
  ) {
    // Strip nested child arrays (e.g. sale `items`) that live in child tables.
    final cleaned = <String, dynamic>{};
    for (final entry in payload.entries) {
      if (entry.key == 'items') continue;
      if (entry.value is List || entry.value is Map) continue;
      cleaned[entry.key] = entry.value;
    }
    return cleaned;
  }
}
