class SalesReturn {
  const SalesReturn({
    required this.id,
    required this.businessId,
    required this.creditNoteNumber,
    required this.saleId,
    required this.invoiceNumber,
    this.customerId,
    this.customerName = 'Walk-in Customer',
    required this.returnDate,
    required this.totalAmount,
    required this.refundMethod, // cash, bank, store_credit, due_adjustment
    this.reason = '',
    this.syncStatus = 'pending',
    required this.createdAt,
    this.items = const [],
  });

  final String id;
  final String businessId;
  final String creditNoteNumber;
  final String saleId;
  final String invoiceNumber;
  final String? customerId;
  final String customerName;
  final DateTime returnDate;
  final double totalAmount;
  final String refundMethod;
  final String reason;
  final String syncStatus;
  final DateTime createdAt;
  final List<SalesReturnItem> items;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'credit_note_number': creditNoteNumber,
        'sale_id': saleId,
        'invoice_number': invoiceNumber,
        'customer_id': customerId,
        'customer_name': customerName,
        'return_date': returnDate.toIso8601String(),
        'total_amount': totalAmount,
        'refund_method': refundMethod,
        'reason': reason,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
      };

  factory SalesReturn.fromMap(
    Map<String, dynamic> map, {
    List<SalesReturnItem> items = const [],
  }) =>
      SalesReturn(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        creditNoteNumber: map['credit_note_number'] as String,
        saleId: map['sale_id'] as String,
        invoiceNumber: map['invoice_number'] as String,
        customerId: map['customer_id'] as String?,
        customerName: map['customer_name'] as String? ?? 'Walk-in Customer',
        returnDate: DateTime.parse(map['return_date'] as String),
        totalAmount: (map['total_amount'] as num).toDouble(),
        refundMethod: map['refund_method'] as String,
        reason: map['reason'] as String? ?? '',
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
        items: items,
      );
}

class SalesReturnItem {
  const SalesReturnItem({
    required this.id,
    required this.salesReturnId,
    required this.saleItemId,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    required this.unitCost,
    required this.lineTotal,
    this.isDamaged = false,
    this.reason = '',
  });

  final String id;
  final String salesReturnId;
  final String saleItemId;
  final String productId;
  final String productName;
  final double quantity;
  final double unitPrice;
  final double unitCost;
  final double lineTotal;
  final bool isDamaged;
  final String reason;

  Map<String, dynamic> toMap() => {
        'id': id,
        'sales_return_id': salesReturnId,
        'sale_item_id': saleItemId,
        'product_id': productId,
        'product_name': productName,
        'quantity': quantity,
        'unit_price': unitPrice,
        'unit_cost': unitCost,
        'line_total': lineTotal,
        'is_damaged': isDamaged ? 1 : 0,
        'reason': reason,
      };

  factory SalesReturnItem.fromMap(Map<String, dynamic> map) => SalesReturnItem(
        id: map['id'] as String,
        salesReturnId: map['sales_return_id'] as String,
        saleItemId: map['sale_item_id'] as String,
        productId: map['product_id'] as String,
        productName: map['product_name'] as String,
        quantity: (map['quantity'] as num).toDouble(),
        unitPrice: (map['unit_price'] as num).toDouble(),
        unitCost: (map['unit_cost'] as num? ?? 0).toDouble(),
        lineTotal: (map['line_total'] as num).toDouble(),
        isDamaged: (map['is_damaged'] as int? ?? 0) == 1,
        reason: map['reason'] as String? ?? '',
      );
}

class PurchaseReturn {
  const PurchaseReturn({
    required this.id,
    required this.businessId,
    required this.debitNoteNumber,
    required this.purchaseId,
    required this.referenceNumber,
    this.supplierId,
    this.supplierName = 'General Supplier',
    required this.returnDate,
    required this.totalAmount,
    required this.refundMethod, // due_adjustment, cash, bank
    this.reason = '',
    this.syncStatus = 'pending',
    required this.createdAt,
    this.items = const [],
  });

  final String id;
  final String businessId;
  final String debitNoteNumber;
  final String purchaseId;
  final String referenceNumber;
  final String? supplierId;
  final String supplierName;
  final DateTime returnDate;
  final double totalAmount;
  final String refundMethod;
  final String reason;
  final String syncStatus;
  final DateTime createdAt;
  final List<PurchaseReturnItem> items;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'debit_note_number': debitNoteNumber,
        'purchase_id': purchaseId,
        'reference_number': referenceNumber,
        'supplier_id': supplierId,
        'supplier_name': supplierName,
        'return_date': returnDate.toIso8601String(),
        'total_amount': totalAmount,
        'refund_method': refundMethod,
        'reason': reason,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
      };

  factory PurchaseReturn.fromMap(
    Map<String, dynamic> map, {
    List<PurchaseReturnItem> items = const [],
  }) =>
      PurchaseReturn(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        debitNoteNumber: map['debit_note_number'] as String,
        purchaseId: map['purchase_id'] as String,
        referenceNumber: map['reference_number'] as String,
        supplierId: map['supplier_id'] as String?,
        supplierName: map['supplier_name'] as String? ?? 'General Supplier',
        returnDate: DateTime.parse(map['return_date'] as String),
        totalAmount: (map['total_amount'] as num).toDouble(),
        refundMethod: map['refund_method'] as String,
        reason: map['reason'] as String? ?? '',
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
        items: items,
      );
}

class PurchaseReturnItem {
  const PurchaseReturnItem({
    required this.id,
    required this.purchaseReturnId,
    required this.purchaseItemId,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitCost,
    required this.lineTotal,
    this.reason = '',
  });

  final String id;
  final String purchaseReturnId;
  final String purchaseItemId;
  final String productId;
  final String productName;
  final double quantity;
  final double unitCost;
  final double lineTotal;
  final String reason;

  Map<String, dynamic> toMap() => {
        'id': id,
        'purchase_return_id': purchaseReturnId,
        'purchase_item_id': purchaseItemId,
        'product_id': productId,
        'product_name': productName,
        'quantity': quantity,
        'unit_cost': unitCost,
        'line_total': lineTotal,
        'reason': reason,
      };

  factory PurchaseReturnItem.fromMap(Map<String, dynamic> map) =>
      PurchaseReturnItem(
        id: map['id'] as String,
        purchaseReturnId: map['purchase_return_id'] as String,
        purchaseItemId: map['purchase_item_id'] as String,
        productId: map['product_id'] as String,
        productName: map['product_name'] as String,
        quantity: (map['quantity'] as num).toDouble(),
        unitCost: (map['unit_cost'] as num).toDouble(),
        lineTotal: (map['line_total'] as num).toDouble(),
        reason: map['reason'] as String? ?? '',
      );
}
