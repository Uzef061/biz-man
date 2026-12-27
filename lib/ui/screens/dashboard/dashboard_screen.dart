import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/metric_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/productivity_provider.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.onNavigate,
    required this.onRefresh,
  });

  final ValueChanged<int> onNavigate;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final bizProv = context.watch<BusinessProvider>();
    final ops = context.watch<OperationsProvider>();
    final inv = context.watch<InventoryProvider>();
    final parties = context.watch<PartyProvider>();
    final prod = context.watch<ProductivityProvider>();
    final cur = bizProv.currency;

    final hasAnyData = ops.sales.isNotEmpty ||
        ops.purchases.isNotEmpty ||
        ops.expenses.isNotEmpty ||
        inv.products.isNotEmpty;

    final grossProfit = ops.pnlAll?.grossProfit ?? 0;
    final netProfit = ops.pnlAll?.netProfit ?? 0;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (!hasAnyData) ...[
            AppCard(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF332318)
                  : AppColors.primarySoft,
              borderColor: AppColors.primaryLight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.rocket_launch_outlined, color: AppColors.primary),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Welcome to BizManager!',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Add your first product or sale to see live charts and reports. '
                    'Want to explore first? Load optional sample data.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () => onNavigate(1),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add Product'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            await bizProv.loadDemoData();
                            await onRefresh();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Optional demo data loaded.'),
                                ),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('$e')),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.science_outlined, size: 18),
                        label: const Text('Load Demo Data'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Today's Pulse
          const SectionHeader(title: "Today's Summary"),
          const SizedBox(height: 10),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: [
              MetricCard(
                label: "Today's Sales",
                value: AppFormatters.currency(ops.todaySales, currencyCode: cur),
                icon: Icons.trending_up_rounded,
                iconColor: AppColors.success,
                onTap: () => onNavigate(2),
              ),
              MetricCard(
                label: "Today's Purchases",
                value: AppFormatters.currency(ops.todayPurchases, currencyCode: cur),
                icon: Icons.shopping_cart_outlined,
                iconColor: AppColors.info,
                onTap: () => onNavigate(3),
              ),
              MetricCard(
                label: "Today's Expenses",
                value: AppFormatters.currency(ops.todayExpenses, currencyCode: cur),
                icon: Icons.receipt_long_outlined,
                iconColor: AppColors.error,
                onTap: () => onNavigate(6),
              ),
              MetricCard(
                label: 'Net Profit (All)',
                value: AppFormatters.currency(netProfit, currencyCode: cur),
                subtitle: 'Gross: ${AppFormatters.compactCurrency(grossProfit, currencyCode: cur)}',
                icon: Icons.account_balance_wallet_outlined,
                iconColor: netProfit >= 0 ? AppColors.success : AppColors.error,
                onTap: () => onNavigate(8),
              ),
            ],
          ),

          const SizedBox(height: 16),
          const SectionHeader(title: 'Balances & Valuation'),
          const SizedBox(height: 10),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.6,
            children: [
              MetricCard(
                label: 'Cash in Hand',
                value: AppFormatters.currency(ops.cashInHand, currencyCode: cur),
                icon: Icons.payments_outlined,
                iconColor: AppColors.primary,
                onTap: () => onNavigate(7),
              ),
              MetricCard(
                label: 'Bank Balance',
                value: AppFormatters.currency(ops.bankBalance, currencyCode: cur),
                icon: Icons.account_balance_outlined,
                iconColor: AppColors.info,
                onTap: () => onNavigate(7),
              ),
              MetricCard(
                label: 'Customer Dues',
                value: AppFormatters.currency(parties.totalCustomerDues, currencyCode: cur),
                icon: Icons.call_received_rounded,
                iconColor: AppColors.warning,
                onTap: () => onNavigate(4),
              ),
              MetricCard(
                label: 'Supplier Dues',
                value: AppFormatters.currency(parties.totalSupplierDues, currencyCode: cur),
                icon: Icons.call_made_rounded,
                iconColor: AppColors.error,
                onTap: () => onNavigate(4),
              ),
            ],
          ),
          const SizedBox(height: 10),
          MetricCard(
            label: 'Total Inventory Value (Weighted Average Cost)',
            value: AppFormatters.currency(inv.totalValue, currencyCode: cur),
            subtitle: '${inv.products.length} product(s) • ${inv.lowStockProducts.length} low stock',
            icon: Icons.inventory_2_outlined,
            iconColor: AppColors.primaryDark,
            onTap: () => onNavigate(1),
          ),

          if (hasAnyData) ...[
            const SizedBox(height: 20),
            const SectionHeader(title: 'Last 7 Days: Sales vs Purchases'),
            const SizedBox(height: 10),
            _SalesVsPurchasesChart(ops: ops, currencyCode: cur),
            const SizedBox(height: 16),
            const SectionHeader(title: 'Profit Trend (Last 7 Days)'),
            const SizedBox(height: 10),
            _ProfitTrendChart(ops: ops, currencyCode: cur),
            const SizedBox(height: 16),
            if ((ops.pnlAll?.expenseBreakdown ?? {}).isNotEmpty) ...[
              const SectionHeader(title: 'Expenses Overview'),
              const SizedBox(height: 10),
              _ExpensesBreakdownCard(
                breakdown: ops.pnlAll!.expenseBreakdown,
                currencyCode: cur,
              ),
            ],
          ],

          if (inv.lowStockProducts.isNotEmpty) ...[
            const SizedBox(height: 20),
            SectionHeader(
              title: 'Low-Stock Alerts (${inv.lowStockProducts.length})',
              actionLabel: 'View Stock',
              onAction: () => onNavigate(1),
            ),
            const SizedBox(height: 8),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: inv.lowStockProducts.take(5).map((p) {
                  return ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.warning,
                    ),
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('Min level: ${AppFormatters.number(p.minStockLevel)} ${p.unit}'),
                    trailing: Text(
                      '${AppFormatters.number(p.saleableQty)} ${p.unit}',
                      style: const TextStyle(
                        color: AppColors.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],

          const SizedBox(height: 20),
          SectionHeader(
            title: 'Recent Transactions',
            actionLabel: 'Sales',
            onAction: () => onNavigate(2),
          ),
          const SizedBox(height: 8),
          if (ops.sales.isEmpty && ops.purchases.isEmpty && ops.expenses.isEmpty)
            const AppCard(
              child: Text(
                'No transactions recorded yet.',
                style: TextStyle(fontSize: 13),
              ),
            )
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ...ops.sales.take(3).map(
                        (s) => ListTile(
                          dense: true,
                          leading: const Icon(Icons.arrow_downward_rounded,
                              color: AppColors.success),
                          title: Text('${s.invoiceNumber} • ${s.customerName}'),
                          subtitle: Text(AppFormatters.date(s.saleDate)),
                          trailing: Text(
                            '+${AppFormatters.currency(s.totalAmount, currencyCode: cur)}',
                            style: const TextStyle(
                              color: AppColors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ...ops.purchases.take(2).map(
                        (p) => ListTile(
                          dense: true,
                          leading: const Icon(Icons.shopping_bag_outlined,
                              color: AppColors.info),
                          title: Text('${p.referenceNumber} • ${p.supplierName}'),
                          subtitle: Text(AppFormatters.date(p.purchaseDate)),
                          trailing: Text(
                            '-${AppFormatters.currency(p.totalAmount, currencyCode: cur)}',
                            style: const TextStyle(
                              color: AppColors.info,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ...ops.expenses.take(2).map(
                        (e) => ListTile(
                          dense: true,
                          leading: const Icon(Icons.receipt_long_outlined,
                              color: AppColors.error),
                          title: Text('${e.category} • ${e.referenceNumber}'),
                          subtitle: Text(AppFormatters.date(e.expenseDate)),
                          trailing: Text(
                            '-${AppFormatters.currency(e.amount, currencyCode: cur)}',
                            style: const TextStyle(
                              color: AppColors.error,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),

          const SizedBox(height: 20),
          SectionHeader(
            title: 'Upcoming Reminders',
            actionLabel: 'Manage',
            onAction: () => onNavigate(9),
          ),
          const SizedBox(height: 8),
          if (prod.upcomingReminders.isEmpty)
            const AppCard(
              child: Text(
                'No upcoming reminders. Add reminders from Productivity.',
                style: TextStyle(fontSize: 13),
              ),
            )
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: prod.upcomingReminders
                    .map(
                      (r) => ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.alarm_rounded,
                          color: r.isOverdue ? AppColors.error : AppColors.primary,
                        ),
                        title: Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(AppFormatters.dateTime(r.dueAt)),
                        trailing: Text(
                          r.priority.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: r.isOverdue ? AppColors.error : AppColors.primaryDark,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class _SalesVsPurchasesChart extends StatelessWidget {
  const _SalesVsPurchasesChart({
    required this.ops,
    required this.currencyCode,
  });

  final OperationsProvider ops;
  final String currencyCode;

  @override
  Widget build(BuildContext context) {
    final today = AppFormatters.startOfDay(DateTime.now());
    final days = List.generate(7, (i) => today.subtract(Duration(days: 6 - i)));

    final groups = <BarChartGroupData>[];
    double maxY = 100;

    for (var i = 0; i < days.length; i++) {
      final dStart = days[i];
      final dEnd = AppFormatters.endOfDay(dStart);
      final salesSum = ops.sales
          .where((s) => !s.saleDate.isBefore(dStart) && !s.saleDate.isAfter(dEnd))
          .fold<double>(0, (a, b) => a + b.totalAmount);
      final purSum = ops.purchases
          .where((p) => !p.purchaseDate.isBefore(dStart) && !p.purchaseDate.isAfter(dEnd))
          .fold<double>(0, (a, b) => a + b.totalAmount);
      if (salesSum > maxY) maxY = salesSum;
      if (purSum > maxY) maxY = purSum;
      groups.add(
        BarChartGroupData(
          x: i,
          barRods: [
            BarChartRodData(
              toY: salesSum,
              width: 8,
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(4),
            ),
            BarChartRodData(
              toY: purSum,
              width: 8,
              color: AppColors.info,
              borderRadius: BorderRadius.circular(4),
            ),
          ],
        ),
      );
    }

    return AppCard(
      child: Column(
        children: [
          const Row(
            children: [
              _LegendDot(color: AppColors.primary, label: 'Sales'),
              SizedBox(width: 14),
              _LegendDot(color: AppColors.info, label: 'Purchases'),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 180,
            child: BarChart(
              BarChartData(
                maxY: maxY * 1.2,
                gridData: const FlGridData(show: true, drawVerticalLine: false),
                borderData: FlBorderData(show: false),
                barGroups: groups,
                titlesData: FlTitlesData(
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (val, meta) => Text(
                        AppFormatters.compactCurrency(val, currencyCode: currencyCode),
                        style: const TextStyle(fontSize: 9),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (val, meta) {
                        final idx = val.toInt();
                        if (idx < 0 || idx >= days.length) return const SizedBox.shrink();
                        return Text(
                          '${days[idx].day}',
                          style: const TextStyle(fontSize: 10),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfitTrendChart extends StatelessWidget {
  const _ProfitTrendChart({
    required this.ops,
    required this.currencyCode,
  });

  final OperationsProvider ops;
  final String currencyCode;

  @override
  Widget build(BuildContext context) {
    final today = AppFormatters.startOfDay(DateTime.now());
    final days = List.generate(7, (i) => today.subtract(Duration(days: 6 - i)));
    final spots = <FlSpot>[];

    for (var i = 0; i < days.length; i++) {
      final dStart = days[i];
      final dEnd = AppFormatters.endOfDay(dStart);
      final gross = ops.sales
          .where((s) => !s.saleDate.isBefore(dStart) && !s.saleDate.isAfter(dEnd))
          .fold<double>(0, (a, b) => a + b.grossProfit);
      final exp = ops.expenses
          .where((e) => !e.expenseDate.isBefore(dStart) && !e.expenseDate.isAfter(dEnd))
          .fold<double>(0, (a, b) => a + b.amount);
      spots.add(FlSpot(i.toDouble(), gross - exp));
    }

    return AppCard(
      child: SizedBox(
        height: 170,
        child: LineChart(
          LineChartData(
            gridData: const FlGridData(show: true, drawVerticalLine: false),
            borderData: FlBorderData(show: false),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: true,
                color: AppColors.success,
                barWidth: 2.5,
                dotData: const FlDotData(show: true),
                belowBarData: BarAreaData(
                  show: true,
                  color: AppColors.success.withValues(alpha: 0.12),
                ),
              ),
            ],
            titlesData: FlTitlesData(
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 44,
                  getTitlesWidget: (val, meta) => Text(
                    AppFormatters.compactCurrency(val, currencyCode: currencyCode),
                    style: const TextStyle(fontSize: 9),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  getTitlesWidget: (val, meta) {
                    final idx = val.toInt();
                    if (idx < 0 || idx >= days.length) return const SizedBox.shrink();
                    return Text('${days[idx].day}', style: const TextStyle(fontSize: 10));
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpensesBreakdownCard extends StatelessWidget {
  const _ExpensesBreakdownCard({
    required this.breakdown,
    required this.currencyCode,
  });

  final Map<String, double> breakdown;
  final String currencyCode;

  @override
  Widget build(BuildContext context) {
    final total = breakdown.values.fold<double>(0, (a, b) => a + b);
    final colors = [
      AppColors.primary,
      AppColors.info,
      AppColors.error,
      AppColors.warning,
      AppColors.success,
    ];
    final entries = breakdown.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return AppCard(
      child: Row(
        children: [
          SizedBox(
            width: 110,
            height: 110,
            child: PieChart(
              PieChartData(
                centerSpaceRadius: 24,
                sectionsSpace: 2,
                sections: [
                  for (var i = 0; i < entries.length && i < 5; i++)
                    PieChartSectionData(
                      value: entries[i].value,
                      color: colors[i % colors.length],
                      radius: 26,
                      showTitle: false,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < entries.length && i < 5; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: colors[i % colors.length],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            entries[i].key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Text(
                          total > 0
                              ? '${((entries[i].value / total) * 100).toStringAsFixed(0)}%'
                              : '0%',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
      ],
    );
  }
}
