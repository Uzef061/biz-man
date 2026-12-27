import 'dart:convert';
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

/// REST API-ready synchronization adapter.
/// Replace or point [baseUrl] at your backend endpoint supporting
/// `POST /sync/batch` for idempotent upsert/delete processing.
class SyncApiClient {
  SyncApiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<SyncPushResult> pushBatch({
    required String baseUrl,
    required List<SyncItem> items,
    String? bearerToken,
  }) async {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/$'), '');
    if (trimmed.isEmpty) {
      return const SyncPushResult(
        syncedIds: [],
        errorsById: {},
        generalError:
            'Cloud API endpoint is not configured. Configure a REST endpoint in '
            'Settings > Backup & Sync. All changes remain safely stored locally.',
      );
    }

    try {
      final uri = Uri.parse('$trimmed/sync/batch');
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
        generalError: 'Sync failed: $e',
      );
    }
  }
}
