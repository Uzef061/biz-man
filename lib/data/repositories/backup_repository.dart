import 'package:sqflite/sqflite.dart';
import '../../core/config/sync_config.dart';
import '../../core/utils/id_generator.dart';
import '../../domain/models/backup_snapshot.dart';
import '../database/database_helper.dart';
import '../services/preferences_service.dart';
import '../services/secure_token_service.dart';
import '../services/sync_api_client.dart';

class BackupValidationResult {
  const BackupValidationResult({
    required this.isValid,
    this.error,
    this.hasNewerLocalData = false,
  });

  final bool isValid;
  final String? error;
  final bool hasNewerLocalData;
}

class BackupOperationResult {
  const BackupOperationResult({
    required this.success,
    required this.message,
    this.metadata,
    this.needsConfirmation = false,
    this.authExpired = false,
  });

  final bool success;
  final String message;
  final BackupMetadata? metadata;
  final bool needsConfirmation;
  final bool authExpired;
}

/// Handles checksummed, atomic full-business SQLite backup & restore.
class BackupRepository {
  BackupRepository({
    DatabaseHelper? dbHelper,
    SyncApiClient? apiClient,
    PreferencesService? prefs,
    SecureTokenService? tokenService,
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

  /// Attaches a live Firebase ID token provider (never logs or exposes tokens).
  void setTokenProvider(
    Future<String?> Function({bool forceRefresh})? provider,
  ) {
    _tokenProvider = provider;
  }

  static const String appVersion = '1.0.0+1';

  /// Ordered in FK-safe parent-before-child insertion order.
  static const List<String> backupTables = [
    'business_profiles',
    'counters',
    'categories',
    'units',
    'products',
    'inventory_movements',
    'customers',
    'suppliers',
    'sales',
    'sale_items',
    'purchases',
    'purchase_items',
    'sales_returns',
    'sales_return_items',
    'purchase_returns',
    'purchase_return_items',
    'expenses',
    'payments',
    'accounts',
    'journal_entries',
    'ledger_entries',
    'reminders',
    'notes',
    'tasks',
    'notifications',
  ];

  static const Map<String, ({String parentTable, String fkColumn})>
      _childTableLinks = {
    'sale_items': (parentTable: 'sales', fkColumn: 'sale_id'),
    'purchase_items': (parentTable: 'purchases', fkColumn: 'purchase_id'),
    'sales_return_items': (
      parentTable: 'sales_returns',
      fkColumn: 'sales_return_id',
    ),
    'purchase_return_items': (
      parentTable: 'purchase_returns',
      fkColumn: 'purchase_return_id',
    ),
  };

  Future<BackupSnapshot> createSnapshot(
    String businessId, {
    String ownerUid = '',
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    return db.transaction((txn) async {
      final tables = <String, List<Map<String, dynamic>>>{};
      final counts = <String, int>{};

      for (final table in backupTables) {
        List<Map<String, dynamic>> rows;
        if (table == 'business_profiles') {
          rows = await txn.query(
            table,
            where: 'id = ?',
            whereArgs: [businessId],
          );
        } else if (_childTableLinks.containsKey(table)) {
          final link = _childTableLinks[table]!;
          final parentIds = (tables[link.parentTable] ?? const [])
              .map((r) => r['id'] as String)
              .toList();
          if (parentIds.isEmpty) {
            rows = const [];
          } else {
            final placeholders = List.filled(parentIds.length, '?').join(',');
            rows = await txn.rawQuery(
              'SELECT * FROM $table WHERE ${link.fkColumn} IN ($placeholders)',
              parentIds,
            );
          }
        } else {
          rows = await txn.query(
            table,
            where: 'business_id = ?',
            whereArgs: [businessId],
          );
        }
        final copied = rows.map((r) => Map<String, dynamic>.from(r)).toList();
        tables[table] = copied;
        counts[table] = copied.length;
      }

      final bizRows = tables['business_profiles'] ?? const [];
      if (bizRows.isEmpty) {
        throw StateError('Business profile not found for backup.');
      }
      final bizUpdatedAt = DateTime.tryParse(
            bizRows.first['updated_at'] as String? ?? '',
          ) ??
          now;

      final checksum = BackupSnapshot.computeChecksum(tables);
      return BackupSnapshot(
        backupId: IdGenerator.newId(),
        businessId: businessId,
        ownerUid: ownerUid,
        schemaVersion: DatabaseHelper.schemaVersion,
        appVersion: appVersion,
        createdAt: now,
        businessUpdatedAt: bizUpdatedAt,
        tables: tables,
        recordCounts: counts,
        checksum: checksum,
      );
    });
  }

  BackupValidationResult validateSnapshot(
    BackupSnapshot snapshot, {
    String? expectedBusinessId,
    DateTime? localBusinessUpdatedAt,
  }) {
    if (snapshot.backupId.isEmpty || snapshot.businessId.isEmpty) {
      return const BackupValidationResult(
        isValid: false,
        error: 'Backup metadata is incomplete or invalid.',
      );
    }
    if (expectedBusinessId != null && snapshot.businessId != expectedBusinessId) {
      return const BackupValidationResult(
        isValid: false,
        error: 'Backup belongs to a different business profile and was rejected.',
      );
    }
    if (snapshot.schemaVersion <= 0 ||
        snapshot.schemaVersion > DatabaseHelper.schemaVersion) {
      return BackupValidationResult(
        isValid: false,
        error:
            'Backup schema version (${snapshot.schemaVersion}) is incompatible with this app version (${DatabaseHelper.schemaVersion}).',
      );
    }
    for (final entry in snapshot.recordCounts.entries) {
      final actual = snapshot.tables[entry.key]?.length ?? 0;
      if (actual != entry.value) {
        return BackupValidationResult(
          isValid: false,
          error:
              'Backup is truncated or corrupted (table "${entry.key}" count mismatch).',
        );
      }
    }
    if (!snapshot.verifyChecksum()) {
      return const BackupValidationResult(
        isValid: false,
        error: 'Backup integrity checksum verification failed.',
      );
    }
    final bizRows = snapshot.tables['business_profiles'] ?? const [];
    if (bizRows.isEmpty) {
      return const BackupValidationResult(
        isValid: false,
        error: 'Backup is missing its business profile record.',
      );
    }

    final newerLocal = localBusinessUpdatedAt != null &&
        localBusinessUpdatedAt.isAfter(snapshot.businessUpdatedAt);
    return BackupValidationResult(
      isValid: true,
      hasNewerLocalData: newerLocal,
    );
  }

  /// Restores a verified snapshot inside one atomic SQLite transaction.
  /// If validation fails or newer local data exists without explicit consent,
  /// existing local records are completely untouched.
  Future<BackupOperationResult> restoreSnapshot(
    BackupSnapshot snapshot, {
    String? expectedBusinessId,
    bool allowOverwriteNewerLocal = false,
  }) async {
    final db = await _dbHelper.database;
    final targetBizId = expectedBusinessId ?? snapshot.businessId;
    final existingBiz = await db.query(
      'business_profiles',
      columns: ['id', 'updated_at'],
      where: 'id = ?',
      whereArgs: [targetBizId],
      limit: 1,
    );
    final localUpdatedAt = existingBiz.isNotEmpty
        ? DateTime.tryParse(existingBiz.first['updated_at'] as String? ?? '')
        : null;

    final validation = validateSnapshot(
      snapshot,
      expectedBusinessId: expectedBusinessId,
      localBusinessUpdatedAt: localUpdatedAt,
    );
    if (!validation.isValid) {
      return BackupOperationResult(
        success: false,
        message: validation.error ?? 'Backup validation failed.',
      );
    }
    if (validation.hasNewerLocalData && !allowOverwriteNewerLocal) {
      return const BackupOperationResult(
        success: false,
        needsConfirmation: true,
        message:
            'Local business records are newer than this backup. Confirm overwrite to restore anyway.',
      );
    }

    try {
      await db.transaction((txn) async {
        // Delete in reverse FK order (child tables before parent tables).
        for (final table in backupTables.reversed) {
          if (table == 'business_profiles') {
            await txn.delete(table, where: 'id = ?', whereArgs: [targetBizId]);
          } else if (_childTableLinks.containsKey(table)) {
            final link = _childTableLinks[table]!;
            await txn.rawDelete(
              'DELETE FROM $table WHERE ${link.fkColumn} IN (SELECT id FROM ${link.parentTable} WHERE business_id = ?)',
              [targetBizId],
            );
          } else {
            await txn.delete(
              table,
              where: 'business_id = ?',
              whereArgs: [targetBizId],
            );
          }
        }

        // Insert in forward FK order.
        for (final table in backupTables) {
          final rows = snapshot.tables[table] ?? const [];
          for (final row in rows) {
            await txn.insert(
              table,
              row,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }

        await txn.insert(
          'sync_state',
          {
            'business_id': targetBizId,
            'last_backup_at': snapshot.createdAt.toIso8601String(),
            'last_backup_id': snapshot.backupId,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });

      await _prefs.setLastBackupAt(snapshot.createdAt.toIso8601String());
      return BackupOperationResult(
        success: true,
        message: 'Restored ${snapshot.totalRecords} record(s) from backup.',
        metadata: BackupMetadata(
          backupId: snapshot.backupId,
          businessId: snapshot.businessId,
          schemaVersion: snapshot.schemaVersion,
          createdAt: snapshot.createdAt,
          totalRecords: snapshot.totalRecords,
          checksum: snapshot.checksum,
        ),
      );
    } catch (e) {
      return BackupOperationResult(
        success: false,
        message: 'Restore failed and was rolled back (${e.runtimeType}).',
      );
    }
  }

  Future<String?> _resolveToken(
    String? explicit, {
    bool forceRefresh = false,
  }) async {
    if (explicit != null && explicit.isNotEmpty && !forceRefresh) {
      return explicit;
    }
    if (_tokenProvider != null) {
      try {
        final live = await _tokenProvider!(forceRefresh: forceRefresh);
        if (live != null && live.isNotEmpty) return live;
      } catch (_) {
        if (forceRefresh) return null;
      }
      if (forceRefresh) return null;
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

  Future<BackupOperationResult> uploadBackupToCloud(
    String businessId, {
    String ownerUid = '',
    String? bearerToken,
    bool isGuest = false,
  }) async {
    if (isGuest) {
      return const BackupOperationResult(
        success: false,
        message: 'Connect a Google account to enable Cloud Backup.',
      );
    }
    final baseUrl = SyncConfig.resolveBaseUrl(await _prefs.getSyncBaseUrl());
    if (baseUrl.trim().isEmpty) {
      return const BackupOperationResult(
        success: false,
        message: 'Cloud Backup is not configured in this build yet.',
      );
    }
    var token = await _resolveToken(bearerToken);
    if ((token == null || token.isEmpty) && _tokenProvider != null) {
      token = await _resolveToken(null, forceRefresh: true);
    }
    final snapshot = await createSnapshot(businessId, ownerUid: ownerUid);
    var res = await _apiClient.uploadBackup(
      baseUrl: baseUrl,
      snapshot: snapshot,
      bearerToken: token,
    );
    if (res.authExpired && _tokenProvider != null) {
      final refreshed = await _resolveToken(null, forceRefresh: true);
      if (refreshed != null && refreshed.isNotEmpty && refreshed != token) {
        token = refreshed;
        res = await _apiClient.uploadBackup(
          baseUrl: baseUrl,
          snapshot: snapshot,
          bearerToken: token,
        );
      }
    }
    if (!res.isSuccess) {
      return BackupOperationResult(
        success: false,
        authExpired: res.authExpired,
        message: res.error ?? 'Backup upload failed.',
      );
    }

    final iso = snapshot.createdAt.toIso8601String();
    await _prefs.setLastBackupAt(iso);
    final db = await _dbHelper.database;
    await db.rawInsert(
      '''
      INSERT INTO sync_state (business_id, last_backup_at, last_backup_id)
      VALUES (?, ?, ?)
      ON CONFLICT(business_id) DO UPDATE SET
        last_backup_at = excluded.last_backup_at,
        last_backup_id = excluded.last_backup_id
      ''',
      [businessId, iso, res.metadata?.backupId ?? snapshot.backupId],
    );

    return BackupOperationResult(
      success: true,
      metadata: res.metadata,
      message: 'Cloud backup completed (${snapshot.totalRecords} records).',
    );
  }

  Future<BackupOperationResult> restoreLatestFromCloud(
    String businessId, {
    bool allowOverwriteNewerLocal = false,
    String? bearerToken,
    bool isGuest = false,
  }) async {
    if (isGuest) {
      return const BackupOperationResult(
        success: false,
        message: 'Connect a Google account to restore a Cloud Backup.',
      );
    }
    final baseUrl = SyncConfig.resolveBaseUrl(await _prefs.getSyncBaseUrl());
    if (baseUrl.trim().isEmpty) {
      return const BackupOperationResult(
        success: false,
        message: 'Cloud Backup is not configured in this build yet.',
      );
    }
    var token = await _resolveToken(bearerToken);
    if ((token == null || token.isEmpty) && _tokenProvider != null) {
      token = await _resolveToken(null, forceRefresh: true);
    }
    var res = await _apiClient.fetchLatestBackup(
      baseUrl: baseUrl,
      businessId: businessId,
      bearerToken: token,
    );
    if (res.authExpired && _tokenProvider != null) {
      final refreshed = await _resolveToken(null, forceRefresh: true);
      if (refreshed != null && refreshed.isNotEmpty && refreshed != token) {
        token = refreshed;
        res = await _apiClient.fetchLatestBackup(
          baseUrl: baseUrl,
          businessId: businessId,
          bearerToken: token,
        );
      }
    }
    if (!res.isSuccess || res.snapshot == null) {
      return BackupOperationResult(
        success: false,
        authExpired: res.authExpired,
        message: res.error ?? 'No backup available.',
      );
    }
    return restoreSnapshot(
      res.snapshot!,
      expectedBusinessId: businessId,
      allowOverwriteNewerLocal: allowOverwriteNewerLocal,
    );
  }
}
