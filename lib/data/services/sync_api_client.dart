import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../domain/models/backup_snapshot.dart';
import '../../domain/models/sync_item.dart';

class SyncPushResult {
  const SyncPushResult({
    required this.syncedIds,
    required this.errorsById,
    this.generalError,
    this.authExpired = false,
  });

  final List<String> syncedIds;
  final Map<String, String> errorsById;
  final String? generalError;
  final bool authExpired;
}

class RemoteSyncChange {
  const RemoteSyncChange({
    required this.id,
    required this.businessId,
    required this.entityType,
    required this.entityId,
    required this.operation, // insert | update | delete
    required this.version,
    required this.updatedAt,
    required this.payload,
  });

  final String id;
  final String businessId;
  final String entityType;
  final String entityId;
  final String operation;
  final int version;
  final DateTime updatedAt;
  final Map<String, dynamic> payload;

  factory RemoteSyncChange.fromJson(Map<String, dynamic> json) =>
      RemoteSyncChange(
        id: json['id'] as String? ?? '',
        businessId: json['business_id'] as String? ?? '',
        entityType: json['entity_type'] as String? ?? '',
        entityId: json['entity_id'] as String? ?? '',
        operation: json['operation'] as String? ?? 'update',
        version: (json['version'] as num? ?? 1).toInt(),
        updatedAt: DateTime.parse(
          json['updated_at'] as String? ?? DateTime.now().toIso8601String(),
        ),
        payload: json['payload'] is Map
            ? Map<String, dynamic>.from(json['payload'] as Map)
            : <String, dynamic>{},
      );
}

class SyncPullResult {
  const SyncPullResult({
    required this.changes,
    this.nextCursor,
    this.hasMore = false,
    this.generalError,
    this.authExpired = false,
  });

  final List<RemoteSyncChange> changes;
  final String? nextCursor;
  final bool hasMore;
  final String? generalError;
  final bool authExpired;
}

class BackupApiResult {
  const BackupApiResult({
    this.metadata,
    this.snapshot,
    this.error,
    this.authExpired = false,
  });

  final BackupMetadata? metadata;
  final BackupSnapshot? snapshot;
  final String? error;
  final bool authExpired;

  bool get isSuccess => error == null && !authExpired;
}

class SyncUrlValidationResult {
  const SyncUrlValidationResult({this.uri, this.error});

  final Uri? uri;
  final String? error;

  bool get isValid => uri != null && error == null;
}

/// REST API synchronization & backup adapter with strict HTTPS enforcement
/// and zero credential/token logging.
class SyncApiClient {
  SyncApiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Set<String> _loopbackHosts = {
    'localhost',
    '127.0.0.1',
    '::1',
    '10.0.2.2', // Android emulator host loopback
  };

  /// Validates a sync endpoint URL.
  /// - Empty URL is rejected.
  /// - Remote hosts MUST use `https://`.
  /// - Plain `http://` is permitted ONLY for loopback hosts when [allowLocalHttp]
  ///   is true (defaults to [kDebugMode]).
  /// - Rejects malformed URLs, missing hosts, embedded credentials, and unsupported schemes.
  static SyncUrlValidationResult validateEndpointUrl(
    String raw, {
    bool allowLocalHttp = kDebugMode,
  }) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      return const SyncUrlValidationResult(
        error:
            'Cloud API endpoint is not configured. Configure an HTTPS REST endpoint in '
            'Settings > Cloud Sync API Endpoint. All changes remain safely stored locally.',
      );
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority || uri.host.isEmpty) {
      return const SyncUrlValidationResult(
        error: 'Enter a valid absolute URL (e.g. https://api.yourdomain.com).',
      );
    }
    if (uri.userInfo.isNotEmpty) {
      return const SyncUrlValidationResult(
        error: 'Do not embed usernames or passwords inside the server URL.',
      );
    }
    final scheme = uri.scheme.toLowerCase();
    final isLoopback = _loopbackHosts.contains(uri.host.toLowerCase());
    if (scheme == 'https') {
      return SyncUrlValidationResult(uri: uri);
    }
    if (scheme == 'http' && isLoopback && allowLocalHttp) {
      return SyncUrlValidationResult(uri: uri);
    }
    if (scheme == 'http') {
      return SyncUrlValidationResult(
        error: isLoopback
            ? 'HTTP localhost endpoints are allowed only in debug builds. Use HTTPS.'
            : 'Insecure HTTP endpoints are blocked. Use HTTPS for remote sync servers.',
      );
    }
    return const SyncUrlValidationResult(
      error: 'Unsupported URL scheme. Only HTTPS is allowed.',
    );
  }

  Map<String, String> _headers(String? bearerToken) => {
        'Content-Type': 'application/json',
        if (bearerToken != null && bearerToken.isNotEmpty)
          'Authorization': 'Bearer $bearerToken',
      };

  Future<SyncPushResult> pushBatch({
    required String baseUrl,
    required List<SyncItem> items,
    String? bearerToken,
    String? deviceId,
    bool allowLocalHttp = kDebugMode,
  }) async {
    final validation = validateEndpointUrl(
      baseUrl,
      allowLocalHttp: allowLocalHttp,
    );
    if (!validation.isValid) {
      return SyncPushResult(
        syncedIds: const [],
        errorsById: const {},
        generalError: validation.error,
      );
    }

    try {
      final base = validation.uri!.toString().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$base/sync/batch');
      final body = jsonEncode({
        if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
        'operations': items
            .map((e) => {
                  'id': e.id,
                  'idempotency_key': e.id,
                  'business_id': e.businessId,
                  'entity_type': e.entityType,
                  'entity_id': e.entityId,
                  'operation': e.operation,
                  'version': e.version,
                  'payload': jsonDecode(e.payloadJson),
                  'updated_at': e.updatedAt.toIso8601String(),
                })
            .toList(),
      });

      final response = await _client
          .post(uri, headers: _headers(bearerToken), body: body)
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 401 || response.statusCode == 403) {
        return const SyncPushResult(
          syncedIds: [],
          errorsById: {},
          authExpired: true,
          generalError: 'Authentication expired. Please sign in again to sync.',
        );
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final synced = (decoded['synced_ids'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
        final errorsRaw = decoded['errors'] as Map<String, dynamic>? ?? {};
        final errors = {
          for (final entry in errorsRaw.entries) entry.key: entry.value.toString()
        };
        return SyncPushResult(syncedIds: synced, errorsById: errors);
      }

      return SyncPushResult(
        syncedIds: const [],
        errorsById: const {},
        generalError: 'Server responded with HTTP ${response.statusCode}.',
      );
    } catch (e) {
      return SyncPushResult(
        syncedIds: const [],
        errorsById: const {},
        generalError: 'Sync failed: ${e.runtimeType}',
      );
    }
  }

  /// Pulls incremental server-side changes since [sinceCursor] for multi-device sync.
  Future<SyncPullResult> pullChanges({
    required String baseUrl,
    required String businessId,
    String? sinceCursor,
    String? bearerToken,
    String? deviceId,
    bool allowLocalHttp = kDebugMode,
  }) async {
    final validation = validateEndpointUrl(
      baseUrl,
      allowLocalHttp: allowLocalHttp,
    );
    if (!validation.isValid) {
      return SyncPullResult(
        changes: const [],
        generalError: validation.error,
      );
    }

    try {
      final base = validation.uri!.toString().replaceAll(RegExp(r'/+$'), '');
      final query = <String, String>{
        'business_id': businessId,
        if (sinceCursor != null && sinceCursor.isNotEmpty) 'since': sinceCursor,
        if (deviceId != null && deviceId.isNotEmpty) 'exclude_device': deviceId,
      };
      final uri = Uri.parse('$base/sync/pull').replace(queryParameters: query);
      final response = await _client
          .get(uri, headers: _headers(bearerToken))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 401 || response.statusCode == 403) {
        return const SyncPullResult(
          changes: [],
          authExpired: true,
          generalError: 'Authentication expired. Please sign in again to sync.',
        );
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final rawChanges = decoded['changes'] as List<dynamic>? ?? [];
        final changes = rawChanges
            .whereType<Map>()
            .map((m) => RemoteSyncChange.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        return SyncPullResult(
          changes: changes,
          nextCursor: decoded['next_cursor'] as String?,
          hasMore: decoded['has_more'] == true,
        );
      }
      return SyncPullResult(
        changes: const [],
        generalError: 'Pull failed with HTTP ${response.statusCode}.',
      );
    } catch (e) {
      return SyncPullResult(
        changes: const [],
        generalError: 'Pull failed: ${e.runtimeType}',
      );
    }
  }

  Future<BackupApiResult> uploadBackup({
    required String baseUrl,
    required BackupSnapshot snapshot,
    String? bearerToken,
    bool allowLocalHttp = kDebugMode,
  }) async {
    final validation = validateEndpointUrl(
      baseUrl,
      allowLocalHttp: allowLocalHttp,
    );
    if (!validation.isValid) {
      return BackupApiResult(error: validation.error);
    }

    try {
      final base = validation.uri!.toString().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$base/backup');
      final response = await _client
          .post(
            uri,
            headers: _headers(bearerToken),
            body: jsonEncode(snapshot.toJson()),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 401 || response.statusCode == 403) {
        return const BackupApiResult(
          authExpired: true,
          error: 'Authentication expired. Please sign in again to back up.',
        );
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        return BackupApiResult(
          metadata: BackupMetadata(
            backupId: decoded['backup_id'] as String? ?? snapshot.backupId,
            businessId: snapshot.businessId,
            schemaVersion: snapshot.schemaVersion,
            createdAt: snapshot.createdAt,
            totalRecords: snapshot.totalRecords,
            checksum: decoded['checksum'] as String? ?? snapshot.checksum,
          ),
        );
      }
      return BackupApiResult(
        error: 'Backup failed with HTTP ${response.statusCode}.',
      );
    } catch (e) {
      return BackupApiResult(error: 'Backup failed: ${e.runtimeType}');
    }
  }

  Future<BackupApiResult> fetchLatestBackup({
    required String baseUrl,
    required String businessId,
    String? bearerToken,
    bool allowLocalHttp = kDebugMode,
  }) async {
    final validation = validateEndpointUrl(
      baseUrl,
      allowLocalHttp: allowLocalHttp,
    );
    if (!validation.isValid) {
      return BackupApiResult(error: validation.error);
    }

    try {
      final base = validation.uri!.toString().replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$base/backup/latest')
          .replace(queryParameters: {'business_id': businessId});
      final response = await _client
          .get(uri, headers: _headers(bearerToken))
          .timeout(const Duration(seconds: 30));

      if (response.statusCode == 401 || response.statusCode == 403) {
        return const BackupApiResult(
          authExpired: true,
          error: 'Authentication expired. Please sign in again to restore.',
        );
      }
      if (response.statusCode == 404) {
        return const BackupApiResult(
          error: 'No cloud backup found for this business yet.',
        );
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final snapshot = BackupSnapshot.fromJson(decoded);
        return BackupApiResult(
          snapshot: snapshot,
          metadata: BackupMetadata(
            backupId: snapshot.backupId,
            businessId: snapshot.businessId,
            schemaVersion: snapshot.schemaVersion,
            createdAt: snapshot.createdAt,
            totalRecords: snapshot.totalRecords,
            checksum: snapshot.checksum,
          ),
        );
      }
      return BackupApiResult(
        error: 'Restore fetch failed with HTTP ${response.statusCode}.',
      );
    } catch (e) {
      return BackupApiResult(error: 'Restore fetch failed: ${e.runtimeType}');
    }
  }
}
