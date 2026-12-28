import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../domain/models/sync_item.dart';

class SyncPushResult {
  const SyncPushResult({
    required this.syncedIds,
    required this.errorsById,
    this.generalError,
  });

  final List<String> syncedIds;
  final Map<String, String> errorsById;
  final String? generalError;
}

class SyncUrlValidationResult {
  const SyncUrlValidationResult({this.uri, this.error});

  final Uri? uri;
  final String? error;

  bool get isValid => uri != null && error == null;
}

/// REST API-ready synchronization adapter with strict HTTPS enforcement.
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

  Future<SyncPushResult> pushBatch({
    required String baseUrl,
    required List<SyncItem> items,
    String? bearerToken,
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
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (bearerToken != null && bearerToken.isNotEmpty)
          'Authorization': 'Bearer $bearerToken',
      };
      final body = jsonEncode({
        'operations': items
            .map((e) => {
                  'id': e.id,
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
          .post(uri, headers: headers, body: body)
          .timeout(const Duration(seconds: 15));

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
}
