class Purchase {
  const Purchase({
    required this.id,
    required this.businessId,
    required this.referenceNumber,
    this.supplierId,
    this.supplierName = 'General Supplier',
    required this.purchaseDate,
    required this.subtotal,
    this.discountAmount = 0,
    this.taxAmount = 0,
    required this.totalAmount,
    required this.paidAmount,
    required this.dueAmount,
    required this.paymentMethod,
    this.paymentStatus = 'paid',
    this.notes = '',
    this.dueDate,
    this.version = 1,
    this.syncStatus = 'pending',
    required this.createdAt,
    required this.updatedAt,
    this.items = const [],
  });

  final String id;
  final String businessId;
  final String referenceNumber;
  final String? supplierId;
  final String supplierName;
  final DateTime purchaseDate;
  final double subtotal;
  final double discountAmount;
  final double taxAmount;
  final double totalAmount;
  final double paidAmount;
  final double dueAmount;
  final String paymentMethod;
  final String paymentStatus;
  final String notes;
  final DateTime? dueDate;
  final int version;
  final String syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<PurchaseItem> items;

  bool isOverdueAsOf([DateTime? asOf]) {
    if (dueAmount <= 0.005 || dueDate == null) return false;
    final ref = asOf ?? DateTime.now();
    final refDay = DateTime(ref.year, ref.month, ref.day);
    final dueDay = DateTime(dueDate!.year, dueDate!.month, dueDate!.day);
    return refDay.isAfter(dueDay);
  }

  bool get isOverdue => isOverdueAsOf();

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'reference_number': referenceNumber,
        'supplier_id': supplierId,
        'supplier_name': supplierName,
        'purchase_date': purchaseDate.toIso8601String(),
        'subtotal': subtotal,
        'discount_amount': discountAmount,
        'tax_amount': taxAmount,
        'total_amount': totalAmount,
        'paid_amount': paidAmount,
        'due_amount': dueAmount,
        'payment_method': paymentMethod,
        'payment_status': paymentStatus,
        'notes': notes,
        'due_date': dueDate?.toIso8601String(),
        'version': version,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Purchase.fromMap(
    Map<String, dynamic> map, {
    List<PurchaseItem> items = const [],
  }) =>
      Purchase(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        referenceNumber: map['reference_number'] as String,
        supplierId: map['supplier_id'] as String?,
        supplierName: map['supplier_name'] as String? ?? 'General Supplier',
        purchaseDate: DateTime.parse(map['purchase_date'] as String),
        subtotal: (map['subtotal'] as num).toDouble(),
        discountAmount: (map['discount_amount'] as num? ?? 0).toDouble(),
        taxAmount: (map['tax_amount'] as num? ?? 0).toDouble(),
        totalAmount: (map['total_amount'] as num).toDouble(),
        paidAmount: (map['paid_amount'] as num? ?? 0).toDouble(),
        dueAmount: (map['due_amount'] as num? ?? 0).toDouble(),
        paymentMethod: map['payment_method'] as String? ?? 'cash',
        paymentStatus: map['payment_status'] as String? ?? 'paid',
        notes: map['notes'] as String? ?? '',
        dueDate: map['due_date'] != null
            ? DateTime.parse(map['due_date'] as String)
            : null,
        version: map['version'] as int? ?? 1,
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
        items: items,
      );
}

class PurchaseItem {
  const PurchaseItem({
    required this.id,
    required this.purchaseId,
    required this.productId,
    required this.productName,
    required this.quantity,
    this.returnedQty = 0,
    required this.unit,
    required this.unitCost,
    this.discount = 0,
    required this.lineTotal,
  });

  final String id;
  final String purchaseId;
  final String productId;
  final String productName;
  final double quantity;
  final double returnedQty;
  final String unit;
  final double unitCost;
  final double discount;
  final double lineTotal;

  double get returnableQty => (quantity - returnedQty).clamp(0, quantity);

  Map<String, dynamic> toMap() => {
        'id': id,
        'purchase_id': purchaseId,
        'product_id': productId,
        'product_name': productName,
        'quantity': quantity,
        'returned_qty': returnedQty,
        'unit': unit,
        'unit_cost': unitCost,
        'discount': discount,
        'line_total': lineTotal,
      };

  factory PurchaseItem.fromMap(Map<String, dynamic> map) => PurchaseItem(
        id: map['id'] as String,
        purchaseId: map['purchase_id'] as String,
        productId: map['product_id'] as String,
        productName: map['product_name'] as String,
        quantity: (map['quantity'] as num).toDouble(),
        returnedQty: (map['returned_qty'] as num? ?? 0).toDouble(),
        unit: map['unit'] as String? ?? 'pcs',
        unitCost: (map['unit_cost'] as num).toDouble(),
        discount: (map['discount'] as num? ?? 0).toDouble(),
        lineTotal: (map['line_total'] as num).toDouble(),
      );
}
