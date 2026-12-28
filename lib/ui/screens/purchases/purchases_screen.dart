import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/search_filter_bar.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import 'create_purchase_screen.dart';
import 'purchase_detail_screen.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  final _searchCtrl = TextEditingController();
  String _filter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ops = context.watch<OperationsProvider>();
    final cur = context.watch<BusinessProvider>().currency;
    final q = _searchCtrl.text.trim().toLowerCase();

    final list = ops.purchases.where((p) {
      if (_filter == 'Paid' && p.paymentStatus != 'paid') return false;
      if (_filter == 'Due' && p.dueAmount <= 0.005) return false;
      if (_filter == 'Overdue' && !p.isOverdue) return false;
      if (q.isEmpty) return true;
      return p.referenceNumber.toLowerCase().contains(q) ||
          p.supplierName.toLowerCase().contains(q);
    }).toList();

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
                  hintText: 'Search ref # or supplier...',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final f in ['All', 'Paid', 'Due', 'Overdue']) ...[
                        ChoiceChip(
                          label: Text(f),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? EmptyState(
                    icon: Icons.shopping_bag_outlined,
                    title: 'No purchases recorded yet',
                    subtitle:
                        'Record bulk purchases from suppliers to auto-update stock & weighted average cost.',
                    actionLabel: 'New Purchase',
                    onAction: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const CreatePurchaseScreen(),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final p = list[index];
                      final overdue = p.isOverdue;
                      final color = overdue
                          ? AppColors.error
                          : p.dueAmount > 0.005
                              ? AppColors.warning
                              : AppColors.success;
                      return AppCard(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => PurchaseDetailScreen(purchaseId: p.id),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.referenceNumber,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${p.supplierName} • ${AppFormatters.date(p.purchaseDate)}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${p.items.length} item(s) • ${p.paymentMethod.toUpperCase()}'
                                    '${p.dueDate != null ? ' • Due ${AppFormatters.date(p.dueDate!)}' : ''}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: overdue ? AppColors.error : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  AppFormatters.currency(p.totalAmount, currencyCode: cur),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    overdue
                                        ? 'OVERDUE ${AppFormatters.currency(p.dueAmount, currencyCode: cur)}'
                                        : p.dueAmount > 0.005
                                            ? 'DUE ${AppFormatters.currency(p.dueAmount, currencyCode: cur)}'
                                            : 'PAID',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: color,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const CreatePurchaseScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('New Purchase'),
      ),
    );
  }
}
