import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/search_filter_bar.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import 'create_sale_screen.dart';
import 'sale_detail_screen.dart';

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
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
    final query = _searchCtrl.text.trim().toLowerCase();

    final filtered = ops.sales.where((s) {
      if (_filter == 'Paid' && s.paymentStatus != 'paid') return false;
      if (_filter == 'Due' && s.dueAmount <= 0.005) return false;
      if (_filter == 'Overdue' && !s.isOverdue) return false;
      if (query.isNotEmpty) {
        return s.invoiceNumber.toLowerCase().contains(query) ||
            s.customerName.toLowerCase().contains(query);
      }
      return true;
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
                  hintText: 'Search invoice # or customer...',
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
            child: filtered.isEmpty
                ? EmptyState(
                    icon: Icons.point_of_sale_outlined,
                    title: 'No sales invoices yet',
                    subtitle:
                        'Create a sale to automatically update stock, customer balance, and accounting.',
                    actionLabel: 'New Sale',
                    onAction: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const CreateSaleScreen(),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final s = filtered[index];
                      final overdue = s.isOverdue;
                      final statusColor = overdue
                          ? AppColors.error
                          : s.paymentStatus == 'paid'
                              ? AppColors.success
                              : s.paymentStatus == 'partial'
                                  ? AppColors.warning
                                  : AppColors.error;
                      return AppCard(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => SaleDetailScreen(saleId: s.id),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.invoiceNumber,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${s.customerName} • ${AppFormatters.date(s.saleDate)}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${s.items.length} item(s) • ${s.paymentMethod.toUpperCase()}'
                                    '${s.dueDate != null ? ' • Due ${AppFormatters.date(s.dueDate!)}' : ''}',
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
                                  AppFormatters.currency(
                                    s.totalAmount,
                                    currencyCode: cur,
                                  ),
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
                                    color: statusColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    overdue
                                        ? 'OVERDUE ${AppFormatters.currency(s.dueAmount, currencyCode: cur)}'
                                        : s.dueAmount > 0.005
                                            ? 'DUE ${AppFormatters.currency(s.dueAmount, currencyCode: cur)}'
                                            : 'PAID',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: statusColor,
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
          MaterialPageRoute<void>(builder: (_) => const CreateSaleScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('New Sale'),
      ),
    );
  }
}
