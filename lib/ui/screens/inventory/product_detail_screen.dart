import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../domain/models/product.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import 'product_form_screen.dart';

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({super.key, required this.productId});
  final String productId;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  List<InventoryMovement> _movements = [];
  bool _loadingMoves = true;

  @override
  void initState() {
    super.initState();
    _loadMovements();
  }

  Future<void> _loadMovements() async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final list = await context
        .read<InventoryProvider>()
        .getMovements(bizId, productId: widget.productId);
    if (mounted) {
      setState(() {
        _movements = list;
        _loadingMoves = false;
      });
    }
  }

  Future<void> _showAdjustDialog(Product product) async {
    final qtyCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    String mode = 'add'; // add | remove | to_damaged

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDialog) => AlertDialog(
          title: const Text('Adjust Stock'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: mode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Action'),
                items: const [
                  DropdownMenuItem(value: 'add', child: Text('Add Saleable Stock')),
                  DropdownMenuItem(value: 'remove', child: Text('Remove / Write-off')),
                  DropdownMenuItem(
                    value: 'to_damaged',
                    child: Text('Move Saleable → Damaged'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setStateDialog(() => mode = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Quantity (${product.unit})'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(labelText: 'Reason'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) return;

    try {
      final inv = context.read<InventoryProvider>();
      final ops = context.read<OperationsProvider>();
      await inv.adjustStock(
        businessId: product.businessId,
        productId: product.id,
        quantityChange: mode == 'remove' ? -qty : qty,
        stockBucket: 'saleable',
        reason: reasonCtrl.text.trim().isEmpty ? 'Manual adjustment' : reasonCtrl.text.trim(),
        moveFromSaleableToDamaged: mode == 'to_damaged',
      );
      await ops.loadAll(product.businessId);
      await _loadMovements();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Stock adjusted successfully.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inv = context.watch<InventoryProvider>();
    final cur = context.watch<BusinessProvider>().currency;
    final product = inv.products.cast<Product?>().firstWhere(
          (p) => p?.id == widget.productId,
          orElse: () => null,
        );

    if (product == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Product Details')),
        body: const Center(child: Text('Product not found.')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(product.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => ProductFormScreen(existing: product),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(product.category, style: const TextStyle(fontSize: 12)),
                        if (product.sku.isNotEmpty)
                          Text('SKU: ${product.sku}', style: const TextStyle(fontSize: 12)),
                        if (product.barcode.isNotEmpty)
                          Text('Barcode: ${product.barcode}',
                              style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                    ElevatedButton.icon(
                      onPressed: () => _showAdjustDialog(product),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Adjust Stock'),
                    ),
                  ],
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: _InfoCell(
                        label: 'Saleable Qty',
                        value: '${AppFormatters.number(product.saleableQty)} ${product.unit}',
                        color: product.isLowStock ? AppColors.error : AppColors.success,
                      ),
                    ),
                    Expanded(
                      child: _InfoCell(
                        label: 'Damaged Qty',
                        value: '${AppFormatters.number(product.damagedQty)} ${product.unit}',
                        color: product.damagedQty > 0 ? AppColors.warning : null,
                      ),
                    ),
                    Expanded(
                      child: _InfoCell(
                        label: 'Min Alert',
                        value: '${AppFormatters.number(product.minStockLevel)} ${product.unit}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _InfoCell(
                        label: 'Avg Cost (WAC)',
                        value: AppFormatters.currency(product.purchaseCost, currencyCode: cur),
                      ),
                    ),
                    Expanded(
                      child: _InfoCell(
                        label: 'Selling Price',
                        value: AppFormatters.currency(product.sellingPrice, currencyCode: cur),
                      ),
                    ),
                    Expanded(
                      child: _InfoCell(
                        label: 'Stock Value',
                        value: AppFormatters.currency(product.stockValue, currencyCode: cur),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SectionHeader(title: 'Stock Movement History'),
          const SizedBox(height: 8),
          if (_loadingMoves)
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
          else if (_movements.isEmpty)
            const AppCard(child: Text('No stock movements yet.'))
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: _movements.map((m) {
                  final isIn = m.quantityChange > 0;
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      isIn ? Icons.add_circle_outline : Icons.remove_circle_outline,
                      color: isIn ? AppColors.success : AppColors.error,
                    ),
                    title: Text(
                      '${m.movementType.toUpperCase()} (${m.stockBucket})',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    subtitle: Text(
                      '${AppFormatters.dateTime(m.createdAt)}'
                      '${m.notes.isNotEmpty ? '\n${m.notes}' : ''}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${isIn ? '+' : ''}${AppFormatters.number(m.quantityChange)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: isIn ? AppColors.success : AppColors.error,
                          ),
                        ),
                        Text(
                          'Bal: ${AppFormatters.number(m.balanceAfter)}',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoCell extends StatelessWidget {
  const _InfoCell({required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}
