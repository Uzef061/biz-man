class BusinessProfile {
  const BusinessProfile({
    required this.id,
    required this.ownerUserId,
    required this.name,
    required this.businessType,
    this.ownerName = '',
    this.phone = '',
    this.address = '',
    this.currency = 'INR',
    this.financialYear = '2026-27',
    this.openingCash = 0,
    this.openingBank = 0,
    this.defaultTaxPercent = 0,
    this.invoicePrefix = 'INV',
    this.invoiceTerms = 'Thank you for your business!',
    this.version = 1,
    this.syncStatus = 'pending',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String ownerUserId;
  final String name;
  final String businessType;
  final String ownerName;
  final String phone;
  final String address;
  final String currency;
  final String financialYear;
  final double openingCash;
  final double openingBank;
  final double defaultTaxPercent;
  final String invoicePrefix;
  final String invoiceTerms;
  final int version;
  final String syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  BusinessProfile copyWith({
    String? name,
    String? businessType,
    String? ownerName,
    String? phone,
    String? address,
    String? currency,
    String? financialYear,
    double? openingCash,
    double? openingBank,
    double? defaultTaxPercent,
    String? invoicePrefix,
    String? invoiceTerms,
    int? version,
    String? syncStatus,
    DateTime? updatedAt,
  }) {
    return BusinessProfile(
      id: id,
      ownerUserId: ownerUserId,
      name: name ?? this.name,
      businessType: businessType ?? this.businessType,
      ownerName: ownerName ?? this.ownerName,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      currency: currency ?? this.currency,
      financialYear: financialYear ?? this.financialYear,
      openingCash: openingCash ?? this.openingCash,
      openingBank: openingBank ?? this.openingBank,
      defaultTaxPercent: defaultTaxPercent ?? this.defaultTaxPercent,
      invoicePrefix: invoicePrefix ?? this.invoicePrefix,
      invoiceTerms: invoiceTerms ?? this.invoiceTerms,
      version: version ?? this.version,
      syncStatus: syncStatus ?? this.syncStatus,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'owner_user_id': ownerUserId,
        'name': name,
        'business_type': businessType,
        'owner_name': ownerName,
        'phone': phone,
        'address': address,
        'currency': currency,
        'financial_year': financialYear,
        'opening_cash': openingCash,
        'opening_bank': openingBank,
        'default_tax_percent': defaultTaxPercent,
        'invoice_prefix': invoicePrefix,
        'invoice_terms': invoiceTerms,
        'version': version,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory BusinessProfile.fromMap(Map<String, dynamic> map) => BusinessProfile(
        id: map['id'] as String,
        ownerUserId: map['owner_user_id'] as String,
        name: map['name'] as String,
        businessType: map['business_type'] as String,
        ownerName: map['owner_name'] as String? ?? '',
        phone: map['phone'] as String? ?? '',
        address: map['address'] as String? ?? '',
        currency: map['currency'] as String? ?? 'INR',
        financialYear: map['financial_year'] as String? ?? '2026-27',
        openingCash: (map['opening_cash'] as num? ?? 0).toDouble(),
        openingBank: (map['opening_bank'] as num? ?? 0).toDouble(),
        defaultTaxPercent: (map['default_tax_percent'] as num? ?? 0).toDouble(),
        invoicePrefix: map['invoice_prefix'] as String? ?? 'INV',
        invoiceTerms:
            map['invoice_terms'] as String? ?? 'Thank you for your business!',
        version: map['version'] as int? ?? 1,
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}
