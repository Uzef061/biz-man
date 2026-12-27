class PaymentRecord {
  const PaymentRecord({
    required this.id,
    required this.businessId,
    required this.referenceNumber,
    required this.type, // receipt, payment, transfer, investing, financing
    required this.amount,
    required this.paymentDate,
    required this.paymentMethod, // cash, bank, upi
    this.toAccountCode,
    this.fromAccountCode,
    this.partyType, // customer | supplier
    this.partyId,
    this.partyName,
    this.cashFlowCategory = 'operating', // operating, investing, financing
    this.description = '',
    this.sourceType = '',
    this.sourceId = '',
    this.syncStatus = 'pending',
    required this.createdAt,
  });

  final String id;
  final String businessId;
  final String referenceNumber;
  final String type;
  final double amount;
  final DateTime paymentDate;
  final String paymentMethod;
  final String? toAccountCode;
  final String? fromAccountCode;
  final String? partyType;
  final String? partyId;
  final String? partyName;
  final String cashFlowCategory;
  final String description;
  final String sourceType;
  final String sourceId;
  final String syncStatus;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'reference_number': referenceNumber,
        'type': type,
        'amount': amount,
        'payment_date': paymentDate.toIso8601String(),
        'payment_method': paymentMethod,
        'to_account_code': toAccountCode,
        'from_account_code': fromAccountCode,
        'party_type': partyType,
        'party_id': partyId,
        'party_name': partyName,
        'cash_flow_category': cashFlowCategory,
        'description': description,
        'source_type': sourceType,
        'source_id': sourceId,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
      };

  factory PaymentRecord.fromMap(Map<String, dynamic> map) => PaymentRecord(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        referenceNumber: map['reference_number'] as String,
        type: map['type'] as String,
        amount: (map['amount'] as num).toDouble(),
        paymentDate: DateTime.parse(map['payment_date'] as String),
        paymentMethod: map['payment_method'] as String? ?? 'cash',
        toAccountCode: map['to_account_code'] as String?,
        fromAccountCode: map['from_account_code'] as String?,
        partyType: map['party_type'] as String?,
        partyId: map['party_id'] as String?,
        partyName: map['party_name'] as String?,
        cashFlowCategory: map['cash_flow_category'] as String? ?? 'operating',
        description: map['description'] as String? ?? '',
        sourceType: map['source_type'] as String? ?? '',
        sourceId: map['source_id'] as String? ?? '',
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}
