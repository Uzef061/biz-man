import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/search_filter_bar.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import 'product_detail_screen.dart';
import 'product_form_screen.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _searchCtrl = TextEditingController();
  String _selectedCategory = 'All';
  bool _lowStockOnly = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    await context.read<InventoryProvider>().load(
          bizId,
          query: _searchCtrl.text,
          category: _selectedCategory,
          lowStockOnly: _lowStockOnly,
        );
  }

  @override
  Widget build(BuildContext context) {
    final bizProv = context.watch<BusinessProvider>();
    final inv = context.watch<InventoryProvider>();
    final cur = bizProv.currency;
    final categories = ['All', ...bizProv.categories.map((c) => c.name)];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              children: [
                SearchFilterBar(
                  controller: _searchCtrl,
                  hintText: 'Search name, SKU, or barcode...',
                  isSearching: inv.isLoading,
                  onChanged: (_) => _reload(),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      FilterChip(
                        label: const Text('Low Stock'),
                        selected: _lowStockOnly,
                        onSelected: (val) {
                          setState(() => _lowStockOnly = val);
                          _reload();
                        },
                      ),
                      const SizedBox(width: 8),
                      for (final cat in categories) ...[
                        ChoiceChip(
                          label: Text(cat),
                          selected: _selectedCategory == cat,
                          onSelected: (_) {
                            setState(() => _selectedCategory = cat);
                            _reload();
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${inv.products.length} product(s)',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      Text(
                        'Value (WAC): ${AppFormatters.currency(inv.totalValue, currencyCode: cur)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: inv.products.isEmpty
                ? EmptyState(
                    icon: Icons.inventory_2_outlined,
                    title: 'No products found',
                    subtitle: _lowStockOnly
                        ? 'All products are above minimum stock levels.'
                        : 'Add your first product to track stock and sales.',
                    actionLabel: _lowStockOnly ? 'Show All' : 'Add Product',
                    onAction: _lowStockOnly
                        ? () {
                            setState(() => _lowStockOnly = false);
                            _reload();
                          }
                        : () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const ProductFormScreen(),
                              ),
                            ).then((_) => _reload()),
                  )
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                      itemCount: inv.products.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final p = inv.products[index];
                        return AppCard(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => ProductDetailScreen(productId: p.id),
                            ),
                          ).then((_) => _reload()),
                          child: Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: AppColors.primarySoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: p.imagePath != null &&
                                        File(p.imagePath!).existsSync()
                                    ? Image.file(
                                        File(p.imagePath!),
                                        fit: BoxFit.cover,
                                      )
                                    : const Icon(
                                        Icons.inventory_2_outlined,
                                        color: AppColors.primaryDark,
                                      ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        p.category,
                                        if (p.sku.isNotEmpty) 'SKU: ${p.sku}',
                                      ].join(' • '),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Text(
                                          'Sell: ${AppFormatters.currency(p.sellingPrice, currencyCode: cur)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          'Cost: ${AppFormatters.currency(p.purchaseCost, currencyCode: cur)}',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.isLowStock
                                          ? AppColors.errorSoft
                                          : AppColors.successSoft,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${AppFormatters.number(p.saleableQty)} ${p.unit}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: p.isLowStock
                                            ? AppColors.error
                                            : AppColors.success,
                                      ),
                                    ),
                                  ),
                                  if (p.damagedQty > 0) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Damaged: ${AppFormatters.number(p.damagedQty)}',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: AppColors.warning,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const ProductFormScreen()),
        ).then((_) => _reload()),
        icon: const Icon(Icons.add),
        label: const Text('Add Product'),
      ),
    );
  }
}
