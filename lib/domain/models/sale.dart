class Sale {
  const Sale({
    required this.id,
    required this.businessId,
    required this.invoiceNumber,
    this.customerId,
    this.customerName = 'Walk-in Customer',
    required this.saleDate,
    required this.subtotal,
    this.discountAmount = 0,
    this.taxAmount = 0,
    required this.totalAmount,
    required this.paidAmount,
    this.storeCreditApplied = 0,
    required this.dueAmount,
    required this.cogsTotal,
    required this.paymentMethod, // cash, bank, upi, credit
    this.paymentStatus = 'paid', // paid, partial, unpaid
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
  final String invoiceNumber;
  final String? customerId;
  final String customerName;
  final DateTime saleDate;
  final double subtotal;
  final double discountAmount;
  final double taxAmount;
  final double totalAmount;
  final double paidAmount;
  final double storeCreditApplied;
  final double dueAmount;
  final double cogsTotal;
  final String paymentMethod;
  final String paymentStatus;
  final String notes;
  final DateTime? dueDate;
  final int version;
  final String syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<SaleItem> items;

  double get netRevenue => subtotal - discountAmount;
  double get grossProfit => netRevenue - cogsTotal;

  bool isOverdueAsOf([DateTime? asOf]) => isOverdueBalance(
        dueAmount: dueAmount,
        dueDate: dueDate,
        asOf: asOf,
      );

  bool get isOverdue => isOverdueAsOf();

  static bool isOverdueBalance({
    required double dueAmount,
    required DateTime? dueDate,
    DateTime? asOf,
  }) {
    if (dueAmount <= 0.005 || dueDate == null) return false;
    final ref = asOf ?? DateTime.now();
    final refDay = DateTime(ref.year, ref.month, ref.day);
    final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
    return refDay.isAfter(dueDay);
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'invoice_number': invoiceNumber,
        'customer_id': customerId,
        'customer_name': customerName,
        'sale_date': saleDate.toIso8601String(),
        'subtotal': subtotal,
        'discount_amount': discountAmount,
        'tax_amount': taxAmount,
        'total_amount': totalAmount,
        'paid_amount': paidAmount,
        'store_credit_applied': storeCreditApplied,
        'due_amount': dueAmount,
        'cogs_total': cogsTotal,
        'payment_method': paymentMethod,
        'payment_status': paymentStatus,
        'notes': notes,
        'due_date': dueDate?.toIso8601String(),
        'version': version,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Sale.fromMap(Map<String, dynamic> map, {List<SaleItem> items = const []}) =>
      Sale(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        invoiceNumber: map['invoice_number'] as String,
        customerId: map['customer_id'] as String?,
        customerName: map['customer_name'] as String? ?? 'Walk-in Customer',
        saleDate: DateTime.parse(map['sale_date'] as String),
        subtotal: (map['subtotal'] as num).toDouble(),
        discountAmount: (map['discount_amount'] as num? ?? 0).toDouble(),
        taxAmount: (map['tax_amount'] as num? ?? 0).toDouble(),
        totalAmount: (map['total_amount'] as num).toDouble(),
        paidAmount: (map['paid_amount'] as num? ?? 0).toDouble(),
        storeCreditApplied: (map['store_credit_applied'] as num? ?? 0).toDouble(),
        dueAmount: (map['due_amount'] as num? ?? 0).toDouble(),
        cogsTotal: (map['cogs_total'] as num? ?? 0).toDouble(),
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

class SaleItem {
  const SaleItem({
    required this.id,
    required this.saleId,
    required this.productId,
    required this.productName,
    required this.quantity,
    this.returnedQty = 0,
    required this.unit,
    required this.unitPrice,
    required this.unitCost,
    this.discount = 0,
    required this.lineTotal,
  });

  final String id;
  final String saleId;
  final String productId;
  final String productName;
  final double quantity;
  final double returnedQty;
  final String unit;
  final double unitPrice;
  final double unitCost;
  final double discount;
  final double lineTotal;

  double get returnableQty => (quantity - returnedQty).clamp(0, quantity);

  Map<String, dynamic> toMap() => {
        'id': id,
        'sale_id': saleId,
        'product_id': productId,
        'product_name': productName,
        'quantity': quantity,
        'returned_qty': returnedQty,
        'unit': unit,
        'unit_price': unitPrice,
        'unit_cost': unitCost,
        'discount': discount,
        'line_total': lineTotal,
      };

  factory SaleItem.fromMap(Map<String, dynamic> map) => SaleItem(
        id: map['id'] as String,
        saleId: map['sale_id'] as String,
        productId: map['product_id'] as String,
        productName: map['product_name'] as String,
        quantity: (map['quantity'] as num).toDouble(),
        returnedQty: (map['returned_qty'] as num? ?? 0).toDouble(),
        unit: map['unit'] as String? ?? 'pcs',
        unitPrice: (map['unit_price'] as num).toDouble(),
        unitCost: (map['unit_cost'] as num? ?? 0).toDouble(),
        discount: (map['discount'] as num? ?? 0).toDouble(),
        lineTotal: (map['line_total'] as num).toDouble(),
      );
}
