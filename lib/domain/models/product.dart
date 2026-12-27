/// Product record using Weighted Average Cost (WAC) for inventory valuation.
/// Tracks saleable quantity and damaged/inspection quantity separately.
class Product {
  const Product({
    required this.id,
    required this.businessId,
    required this.name,
    this.sku = '',
    this.barcode = '',
    this.category = 'General',
    this.unit = 'pcs',
    this.imagePath,
    required this.purchaseCost,
    required this.sellingPrice,
    required this.saleableQty,
    this.damagedQty = 0,
    this.minStockLevel = 5,
    this.notes = '',
    this.version = 1,
    this.syncStatus = 'pending',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String name;
  final String sku;
  final String barcode;
  final String category;
  final String unit;
  final String? imagePath;

  /// Weighted Average Cost per unit for saleable stock valuation.
  final double purchaseCost;
  final double sellingPrice;
  final double saleableQty;
  final double damagedQty;
  final double minStockLevel;
  final String notes;
  final int version;
  final String syncStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isLowStock => saleableQty <= minStockLevel;
  bool get isOutOfStock => saleableQty <= 0;
  double get stockValue => saleableQty * purchaseCost;
  double get marginPercent =>
      sellingPrice > 0 ? ((sellingPrice - purchaseCost) / sellingPrice) * 100 : 0;

  Product copyWith({
    String? name,
    String? sku,
    String? barcode,
    String? category,
    String? unit,
    String? imagePath,
    double? purchaseCost,
    double? sellingPrice,
    double? saleableQty,
    double? damagedQty,
    double? minStockLevel,
    String? notes,
    int? version,
    String? syncStatus,
    DateTime? updatedAt,
  }) {
    return Product(
      id: id,
      businessId: businessId,
      name: name ?? this.name,
      sku: sku ?? this.sku,
      barcode: barcode ?? this.barcode,
      category: category ?? this.category,
      unit: unit ?? this.unit,
      imagePath: imagePath ?? this.imagePath,
      purchaseCost: purchaseCost ?? this.purchaseCost,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      saleableQty: saleableQty ?? this.saleableQty,
      damagedQty: damagedQty ?? this.damagedQty,
      minStockLevel: minStockLevel ?? this.minStockLevel,
      notes: notes ?? this.notes,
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
        'sku': sku,
        'barcode': barcode,
        'category': category,
        'unit': unit,
        'image_path': imagePath,
        'purchase_cost': purchaseCost,
        'selling_price': sellingPrice,
        'saleable_qty': saleableQty,
        'damaged_qty': damagedQty,
        'min_stock_level': minStockLevel,
        'notes': notes,
        'version': version,
        'sync_status': syncStatus,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Product.fromMap(Map<String, dynamic> map) => Product(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        name: map['name'] as String,
        sku: map['sku'] as String? ?? '',
        barcode: map['barcode'] as String? ?? '',
        category: map['category'] as String? ?? 'General',
        unit: map['unit'] as String? ?? 'pcs',
        imagePath: map['image_path'] as String?,
        purchaseCost: (map['purchase_cost'] as num? ?? 0).toDouble(),
        sellingPrice: (map['selling_price'] as num? ?? 0).toDouble(),
        saleableQty: (map['saleable_qty'] as num? ?? 0).toDouble(),
        damagedQty: (map['damaged_qty'] as num? ?? 0).toDouble(),
        minStockLevel: (map['min_stock_level'] as num? ?? 5).toDouble(),
        notes: map['notes'] as String? ?? '',
        version: map['version'] as int? ?? 1,
        syncStatus: map['sync_status'] as String? ?? 'pending',
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}

class InventoryMovement {
  const InventoryMovement({
    required this.id,
    required this.businessId,
    required this.productId,
    required this.movementType,
    required this.stockBucket,
    required this.quantityChange,
    required this.unitCost,
    required this.balanceAfter,
    this.referenceType = '',
    this.referenceId = '',
    this.notes = '',
    required this.createdAt,
  });

  final String id;
  final String businessId;
  final String productId;
  final String movementType; // opening, purchase, sale, sales_return, purchase_return, adjustment, damage
  final String stockBucket; // saleable | damaged
  final double quantityChange; // signed (+in, -out)
  final double unitCost;
  final double balanceAfter;
  final String referenceType;
  final String referenceId;
  final String notes;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'product_id': productId,
        'movement_type': movementType,
        'stock_bucket': stockBucket,
        'quantity_change': quantityChange,
        'unit_cost': unitCost,
        'balance_after': balanceAfter,
        'reference_type': referenceType,
        'reference_id': referenceId,
        'notes': notes,
        'created_at': createdAt.toIso8601String(),
      };

  factory InventoryMovement.fromMap(Map<String, dynamic> map) =>
      InventoryMovement(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        productId: map['product_id'] as String,
        movementType: map['movement_type'] as String,
        stockBucket: map['stock_bucket'] as String? ?? 'saleable',
        quantityChange: (map['quantity_change'] as num).toDouble(),
        unitCost: (map['unit_cost'] as num? ?? 0).toDouble(),
        balanceAfter: (map['balance_after'] as num? ?? 0).toDouble(),
        referenceType: map['reference_type'] as String? ?? '',
        referenceId: map['reference_id'] as String? ?? '',
        notes: map['notes'] as String? ?? '',
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}
