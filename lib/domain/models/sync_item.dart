class SyncItem {
  const SyncItem({
    required this.id,
    required this.businessId,
    required this.entityType,
    required this.entityId,
    required this.operation, // insert, update, delete
    required this.payloadJson,
    this.version = 1,
    this.status = 'pending', // pending, synced, failed
    this.retryCount = 0,
    this.lastError,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String entityType;
  final String entityId;
  final String operation;
  final String payloadJson;
  final int version;
  final String status;
  final int retryCount;
  final String? lastError;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'entity_type': entityType,
        'entity_id': entityId,
        'operation': operation,
        'payload_json': payloadJson,
        'version': version,
        'status': status,
        'retry_count': retryCount,
        'last_error': lastError,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory SyncItem.fromMap(Map<String, dynamic> map) => SyncItem(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        entityType: map['entity_type'] as String,
        entityId: map['entity_id'] as String,
        operation: map['operation'] as String,
        payloadJson: map['payload_json'] as String,
        version: map['version'] as int? ?? 1,
        status: map['status'] as String? ?? 'pending',
        retryCount: map['retry_count'] as int? ?? 0,
        lastError: map['last_error'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}
