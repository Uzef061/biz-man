import 'dart:convert';
import 'package:crypto/crypto.dart';

class BackupSnapshot {
  const BackupSnapshot({
    required this.backupId,
    required this.businessId,
    required this.ownerUid,
    required this.schemaVersion,
    required this.appVersion,
    required this.createdAt,
    required this.businessUpdatedAt,
    required this.tables,
    required this.recordCounts,
    required this.checksum,
  });

  final String backupId;
  final String businessId;
  final String ownerUid;
  final int schemaVersion;
  final String appVersion;
  final DateTime createdAt;
  final DateTime businessUpdatedAt;
  final Map<String, List<Map<String, dynamic>>> tables;
  final Map<String, int> recordCounts;
  final String checksum;

  int get totalRecords => recordCounts.values.fold<int>(0, (a, b) => a + b);

  /// Deterministic canonical SHA-256 over the tables payload for tamper and
  /// truncation detection before any restore transaction begins.
  static String computeChecksum(Map<String, List<Map<String, dynamic>>> tables) {
    final sortedKeys = tables.keys.toList()..sort();
    final canonical = <String, dynamic>{
      for (final key in sortedKeys)
        key: tables[key]!
            .map((row) {
              final rk = row.keys.toList()..sort();
              return {for (final k in rk) k: row[k]};
            })
            .toList(),
    };
    final bytes = utf8.encode(jsonEncode(canonical));
    return sha256.convert(bytes).toString();
  }

  bool verifyChecksum() => computeChecksum(tables) == checksum;

  Map<String, dynamic> toJson() => {
        'backup_id': backupId,
        'business_id': businessId,
        'owner_uid': ownerUid,
        'schema_version': schemaVersion,
        'app_version': appVersion,
        'created_at': createdAt.toIso8601String(),
        'business_updated_at': businessUpdatedAt.toIso8601String(),
        'record_counts': recordCounts,
        'checksum': checksum,
        'tables': tables,
      };

  factory BackupSnapshot.fromJson(Map<String, dynamic> json) {
    final rawTables = json['tables'] as Map<String, dynamic>? ?? {};
    final tables = <String, List<Map<String, dynamic>>>{
      for (final entry in rawTables.entries)
        entry.key: (entry.value as List<dynamic>? ?? [])
            .map((r) => Map<String, dynamic>.from(r as Map))
            .toList(),
    };
    final rawCounts = json['record_counts'] as Map<String, dynamic>? ?? {};
    final counts = <String, int>{
      for (final entry in rawCounts.entries)
        entry.key: (entry.value as num).toInt(),
    };
    return BackupSnapshot(
      backupId: json['backup_id'] as String? ?? '',
      businessId: json['business_id'] as String? ?? '',
      ownerUid: json['owner_uid'] as String? ?? '',
      schemaVersion: (json['schema_version'] as num? ?? 0).toInt(),
      appVersion: json['app_version'] as String? ?? '',
      createdAt: DateTime.parse(json['created_at'] as String),
      businessUpdatedAt: DateTime.parse(
        json['business_updated_at'] as String? ?? json['created_at'] as String,
      ),
      tables: tables,
      recordCounts: counts,
      checksum: json['checksum'] as String? ?? '',
    );
  }
}

class BackupMetadata {
  const BackupMetadata({
    required this.backupId,
    required this.businessId,
    required this.schemaVersion,
    required this.createdAt,
    required this.totalRecords,
    required this.checksum,
  });

  final String backupId;
  final String businessId;
  final int schemaVersion;
  final DateTime createdAt;
  final int totalRecords;
  final String checksum;

  factory BackupMetadata.fromJson(Map<String, dynamic> json) => BackupMetadata(
        backupId: json['backup_id'] as String? ?? '',
        businessId: json['business_id'] as String? ?? '',
        schemaVersion: (json['schema_version'] as num? ?? 0).toInt(),
        createdAt: DateTime.parse(json['created_at'] as String),
        totalRecords: (json['total_records'] as num? ?? 0).toInt(),
        checksum: json['checksum'] as String? ?? '',
      );
}
