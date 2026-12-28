import 'package:flutter/foundation.dart';
import '../../data/repositories/inventory_repository.dart';
import '../../domain/models/product.dart';

class InventoryProvider extends ChangeNotifier {
  InventoryProvider({InventoryRepository? repository})
      : _repo = repository ?? InventoryRepository();

  final InventoryRepository _repo;

  List<Product> _products = [];
  List<Product> _lowStockProducts = [];
  double _totalValue = 0;
  bool _isLoading = false;
  int _loadEpoch = 0;

  List<Product> get products => _products;
  List<Product> get lowStockProducts => _lowStockProducts;
  double get totalValue => _totalValue;
  bool get isLoading => _isLoading;

  Future<void> load(
    String businessId, {
    String? query,
    String? category,
    bool lowStockOnly = false,
  }) async {
    final epoch = ++_loadEpoch;
    _isLoading = true;
    notifyListeners();
    try {
      final products = await _repo.getProducts(
        businessId,
        query: query,
        category: category,
        lowStockOnly: lowStockOnly,
      );
      final lowStock = await _repo.getLowStockProducts(businessId);
      final totalVal = await _repo.getTotalInventoryValue(businessId);
      if (epoch != _loadEpoch) return;
      _products = products;
      _lowStockProducts = lowStock;
      _totalValue = totalVal;
    } finally {
      if (epoch == _loadEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  void clear() {
    _loadEpoch++;
    _products = [];
    _lowStockProducts = [];
    _totalValue = 0;
    _isLoading = false;
    notifyListeners();
  }

  Future<Product> addProduct({
    required String businessId,
    required String name,
    String sku = '',
    String barcode = '',
    String category = 'General',
    String unit = 'pcs',
    String? imagePath,
    required double purchaseCost,
    required double sellingPrice,
    double openingQty = 0,
    double damagedQty = 0,
    double minStockLevel = 5,
    String notes = '',
  }) async {
    final p = await _repo.addProduct(
      businessId: businessId,
      name: name,
      sku: sku,
      barcode: barcode,
      category: category,
      unit: unit,
      imagePath: imagePath,
      purchaseCost: purchaseCost,
      sellingPrice: sellingPrice,
      openingQty: openingQty,
      damagedQty: damagedQty,
      minStockLevel: minStockLevel,
      notes: notes,
    );
    await load(businessId);
    return p;
  }

  Future<void> updateProduct(Product product) async {
    await _repo.updateProduct(product);
    await load(product.businessId);
  }

  Future<void> adjustStock({
    required String businessId,
    required String productId,
    required double quantityChange,
    required String stockBucket,
    required String reason,
    bool moveFromSaleableToDamaged = false,
  }) async {
    await _repo.adjustStock(
      businessId: businessId,
      productId: productId,
      quantityChange: quantityChange,
      stockBucket: stockBucket,
      reason: reason,
      moveFromSaleableToDamaged: moveFromSaleableToDamaged,
    );
    await load(businessId);
  }

  Future<List<InventoryMovement>> getMovements(
    String businessId, {
    String? productId,
  }) =>
      _repo.getMovements(businessId, productId: productId);

  Future<Product?> findByBarcode(String businessId, String barcode) =>
      _repo.findByBarcode(businessId, barcode);
}
