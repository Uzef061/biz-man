class Expense {
  const Expense({
    required this.id,
    required this.businessId,
    required this.referenceNumber,
    required this.category,
    required this.amount,
    required this.expenseDate,
    required this.paymentMethod, // cash, bank, upi
    this.description = '',
    this.isVoided = false,
    this.voidReason = '',
    this.version = 1,
    this.syncStatus = 'pending',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String referenceNumber;
  final String category;
  final double amount;
  final DateTime expenseDate;
  final String paymentMethod;
  final String description;
  final bool isVoided;
  final String voidReason;
  final int version;
  final String syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  Expense copyWith({
    String? category,
    DateTime? expenseDate,
    String? description,
    bool? isVoided,
    String? voidReason,
    int? version,
    String? syncStatus,
    DateTime? updatedAt,
  }) {
    return Expense(
      id: id,
      businessId: businessId,
      referenceNumber: referenceNumber,
      category: category ?? this.category,
      amount: amount,
      expenseDate: expenseDate ?? this.expenseDate,
      paymentMethod: paymentMethod,
      description: description ?? this.description,
      isVoided: isVoided ?? this.isVoided,
      voidReason: voidReason ?? this.voidReason,
      version: version ?? this.version,
      syncStatus: syncStatus ?? this.syncStatus,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'reference_number': referenceNumber,
        'category': category,
        'amount': amount,
        'expense_date': expenseDate.toIso8601String(),
        'payment_method': paymentMethod,
        'description': description,
        'is_voided': isVoided ? 1 : 0,
        'void_reason': voidReason,
        'version': version,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Expense.fromMap(Map<String, dynamic> map) => Expense(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        referenceNumber: map['reference_number'] as String,
        category: map['category'] as String,
        amount: (map['amount'] as num).toDouble(),
        expenseDate: DateTime.parse(map['expense_date'] as String),
        paymentMethod: map['payment_method'] as String? ?? 'cash',
        description: map['description'] as String? ?? '',
        isVoided: (map['is_voided'] as int? ?? 0) == 1,
        voidReason: map['void_reason'] as String? ?? '',
        version: map['version'] as int? ?? 1,
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}
