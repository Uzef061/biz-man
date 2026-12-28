import 'package:connectivity_plus/connectivity_plus.dart';
import '../../domain/models/sync_item.dart';
import '../database/database_helper.dart';
import '../services/preferences_service.dart';
import '../services/secure_token_service.dart';
import '../services/sync_api_client.dart';

class SyncRunSummary {
  const SyncRunSummary({
    required this.success,
    required this.syncedCount,
    required this.pendingCount,
    required this.message,
  });

  final bool success;
  final int syncedCount;
  final int pendingCount;
  final String message;
}

class SyncRepository {
  SyncRepository({
    DatabaseHelper? dbHelper,
    SyncApiClient? apiClient,
    PreferencesService? prefs,
    SecureTokenService? tokenService,
  })  : _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _apiClient = apiClient ?? SyncApiClient(),
        _prefs = prefs ?? PreferencesService.instance,
        _tokenService = tokenService ?? SecureTokenService.instance;

  final DatabaseHelper _dbHelper;
  final SyncApiClient _apiClient;
  final PreferencesService _prefs;
  final SecureTokenService _tokenService;

  Future<List<SyncItem>> getPendingItems(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'sync_queue',
      where: "business_id = ? AND status IN ('pending', 'failed')",
      whereArgs: [businessId],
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

  Future<bool> hasConnectivity() async {
    try {
      final result = await Connectivity().checkConnectivity();
      return result.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return false;
    }
  }

  Future<SyncRunSummary> syncNow(
    String businessId, {
    String? bearerToken,
  }) async {
    final pending = await getPendingItems(businessId);
    if (pending.isEmpty) {
      return const SyncRunSummary(
        success: true,
        syncedCount: 0,
        pendingCount: 0,
        message: 'Everything is already up to date locally.',
      );
    }

    final online = await hasConnectivity();
    if (!online) {
      return SyncRunSummary(
        success: false,
        syncedCount: 0,
        pendingCount: pending.length,
        message: 'Offline mode: ${pending.length} change(s) queued safely.',
      );
    }

    final baseUrl = await _prefs.getSyncBaseUrl();
    final token = bearerToken ?? await _tokenService.readSyncBearerToken();
    final result = await _apiClient.pushBatch(
      baseUrl: baseUrl,
      items: pending,
      bearerToken: token,
    );

    final db = await _dbHelper.database;
    final now = DateTime.now().toIso8601String();

    if (result.generalError != null) {
      await db.transaction((txn) async {
        for (final item in pending) {
          await txn.update(
            'sync_queue',
            {
              'status': 'failed',
              'retry_count': item.retryCount + 1,
              'last_error': result.generalError,
              'updated_at': now,
            },
            where: 'id = ?',
            whereArgs: [item.id],
          );
        }
      });
      return SyncRunSummary(
        success: false,
        syncedCount: 0,
        pendingCount: pending.length,
        message: result.generalError!,
      );
    }

    await db.transaction((txn) async {
      for (final id in result.syncedIds) {
        await txn.update(
          'sync_queue',
          {'status': 'synced', 'last_error': null, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      for (final entry in result.errorsById.entries) {
        await txn.rawUpdate(
          "UPDATE sync_queue SET status = 'failed', retry_count = retry_count + 1, last_error = ?, updated_at = ? WHERE id = ?",
          [entry.value, now, entry.key],
        );
      }
    });

    final remaining = await getPendingCount(businessId);
    if (result.syncedIds.isNotEmpty) {
      await _prefs.setLastSyncedAt(now);
    }

    return SyncRunSummary(
      success: result.errorsById.isEmpty,
      syncedCount: result.syncedIds.length,
      pendingCount: remaining,
      message: result.errorsById.isEmpty
          ? 'Synced ${result.syncedIds.length} record(s) successfully.'
          : 'Synced ${result.syncedIds.length}, $remaining still pending.',
    );
  }
}
