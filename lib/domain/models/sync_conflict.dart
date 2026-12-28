class SyncConflict {
  const SyncConflict({
    required this.id,
    required this.businessId,
    required this.entityType,
    required this.entityId,
    required this.isFinancial,
    required this.localVersion,
    required this.remoteVersion,
    required this.localUpdatedAt,
    required this.remoteUpdatedAt,
    required this.localPayloadJson,
    required this.remotePayloadJson,
    this.status = 'open',
    this.resolution,
    required this.createdAt,
    this.resolvedAt,
  });

  final String id;
  final String businessId;
  final String entityType;
  final String entityId;
  final bool isFinancial;
  final int localVersion;
  final int remoteVersion;
  final DateTime localUpdatedAt;
  final DateTime remoteUpdatedAt;
  final String localPayloadJson;
  final String remotePayloadJson;
  final String status; // open | resolved
  final String? resolution; // keep_local | accept_remote
  final DateTime createdAt;
  final DateTime? resolvedAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'entity_type': entityType,
        'entity_id': entityId,
        'is_financial': isFinancial ? 1 : 0,
        'local_version': localVersion,
        'remote_version': remoteVersion,
        'local_updated_at': localUpdatedAt.toIso8601String(),
        'remote_updated_at': remoteUpdatedAt.toIso8601String(),
        'local_payload_json': localPayloadJson,
        'remote_payload_json': remotePayloadJson,
        'status': status,
        'resolution': resolution,
        'created_at': createdAt.toIso8601String(),
        'resolved_at': resolvedAt?.toIso8601String(),
      };

  factory SyncConflict.fromMap(Map<String, dynamic> map) => SyncConflict(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        entityType: map['entity_type'] as String,
        entityId: map['entity_id'] as String,
        isFinancial: (map['is_financial'] as int? ?? 0) == 1,
        localVersion: map['local_version'] as int? ?? 1,
        remoteVersion: map['remote_version'] as int? ?? 1,
        localUpdatedAt: DateTime.parse(map['local_updated_at'] as String),
        remoteUpdatedAt: DateTime.parse(map['remote_updated_at'] as String),
        localPayloadJson: map['local_payload_json'] as String,
        remotePayloadJson: map['remote_payload_json'] as String,
        status: map['status'] as String? ?? 'open',
        resolution: map['resolution'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
        resolvedAt: map['resolved_at'] != null
            ? DateTime.tryParse(map['resolved_at'] as String)
            : null,
      );
}
