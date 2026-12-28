class Customer {
  const Customer({
    required this.id,
    required this.businessId,
    required this.name,
    this.phone = '',
    this.address = '',
    this.email = '',
    this.notes = '',
    this.totalPurchases = 0,
    this.totalPaid = 0,
    this.balanceDue = 0,
    this.storeCredit = 0,
    this.version = 1,
    this.syncStatus = 'pending',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String name;
  final String phone;
  final String address;
  final String email;
  final String notes;
  final double totalPurchases;
  final double totalPaid;
  final double balanceDue;
  final double storeCredit;
  final int version;
  final String syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  Customer copyWith({
    String? name,
    String? phone,
    String? address,
    String? email,
    String? notes,
    double? totalPurchases,
    double? totalPaid,
    double? balanceDue,
    double? storeCredit,
    int? version,
    String? syncStatus,
    DateTime? updatedAt,
  }) {
    return Customer(
      id: id,
      businessId: businessId,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      email: email ?? this.email,
      notes: notes ?? this.notes,
      totalPurchases: totalPurchases ?? this.totalPurchases,
      totalPaid: totalPaid ?? this.totalPaid,
      balanceDue: balanceDue ?? this.balanceDue,
      storeCredit: storeCredit ?? this.storeCredit,
      version: version ?? this.version,
      syncStatus: syncStatus ?? this.syncStatus,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'name': name,
        'phone': phone,
        'address': address,
        'email': email,
        'notes': notes,
        'total_purchases': totalPurchases,
        'total_paid': totalPaid,
        'balance_due': balanceDue,
        'store_credit': storeCredit,
        'version': version,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Customer.fromMap(Map<String, dynamic> map) => Customer(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        name: map['name'] as String,
        phone: map['phone'] as String? ?? '',
        address: map['address'] as String? ?? '',
        email: map['email'] as String? ?? '',
        notes: map['notes'] as String? ?? '',
        totalPurchases: (map['total_purchases'] as num? ?? 0).toDouble(),
        totalPaid: (map['total_paid'] as num? ?? 0).toDouble(),
        balanceDue: (map['balance_due'] as num? ?? 0).toDouble(),
        storeCredit: (map['store_credit'] as num? ?? 0).toDouble(),
        version: map['version'] as int? ?? 1,
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}

class Supplier {
  const Supplier({
    required this.id,
    required this.businessId,
    required this.name,
    this.phone = '',
    this.address = '',
    this.email = '',
    this.notes = '',
    this.totalPurchases = 0,
    this.totalPaid = 0,
    this.balanceDue = 0,
    this.version = 1,
    this.syncStatus = 'pending',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String name;
  final String phone;
  final String address;
  final String email;
  final String notes;
  final double totalPurchases;
  final double totalPaid;
  final double balanceDue;
  final int version;
  final String syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  Supplier copyWith({
    String? name,
    String? phone,
    String? address,
    String? email,
    String? notes,
    double? totalPurchases,
    double? totalPaid,
    double? balanceDue,
    int? version,
    String? syncStatus,
    DateTime? updatedAt,
  }) {
    return Supplier(
      id: id,
      businessId: businessId,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      email: email ?? this.email,
      notes: notes ?? this.notes,
      totalPurchases: totalPurchases ?? this.totalPurchases,
      totalPaid: totalPaid ?? this.totalPaid,
      balanceDue: balanceDue ?? this.balanceDue,
      version: version ?? this.version,
      syncStatus: syncStatus ?? this.syncStatus,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'name': name,
        'phone': phone,
        'address': address,
        'email': email,
        'notes': notes,
        'total_purchases': totalPurchases,
        'total_paid': totalPaid,
        'balance_due': balanceDue,
        'version': version,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Supplier.fromMap(Map<String, dynamic> map) => Supplier(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        name: map['name'] as String,
        phone: map['phone'] as String? ?? '',
        address: map['address'] as String? ?? '',
        email: map['email'] as String? ?? '',
        notes: map['notes'] as String? ?? '',
        totalPurchases: (map['total_purchases'] as num? ?? 0).toDouble(),
        totalPaid: (map['total_paid'] as num? ?? 0).toDouble(),
        balanceDue: (map['balance_due'] as num? ?? 0).toDouble(),
        version: map['version'] as int? ?? 1,
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}
