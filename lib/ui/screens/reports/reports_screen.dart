import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/services/export_service.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _range = 'Month'; // Today, Week, Month, All
  String _reportType = 'Sales';
  bool _exporting = false;

  DateTime? get _fromDate {
    final now = DateTime.now();
    switch (_range) {
      case 'Today':
        return AppFormatters.startOfDay(now);
      case 'Week':
        return AppFormatters.startOfDay(now.subtract(const Duration(days: 6)));
      case 'Month':
        return AppFormatters.startOfDay(DateTime(now.year, now.month, 1));
      default:
        return null;
    }
  }

  List<String> get _reportTypes => const [
        'Sales',
        'Purchases',
        'Expenses',
        'Inventory',
        'Low Stock',
        'Customer Dues',
        'Supplier Dues',
        'Sales Returns',
        'Purchase Returns',
      ];

  ({List<String> headers, List<List<String>> rows, String summary}) _buildTable(
    OperationsProvider ops,
    InventoryProvider inv,
    PartyProvider parties,
    String cur,
  ) {
    final from = _fromDate;

    switch (_reportType) {
      case 'Sales':
        final list = ops.sales
            .where((s) => from == null || !s.saleDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.totalAmount);
        final profit = list.fold<double>(0, (a, b) => a + b.grossProfit);
        return (
          headers: ['Invoice', 'Date', 'Customer', 'Total', 'Due'],
          rows: list
              .map((s) => [
                    s.invoiceNumber,
                    AppFormatters.shortDate(s.saleDate),
                    s.customerName,
                    AppFormatters.currency(s.totalAmount, currencyCode: cur),
                    AppFormatters.currency(s.dueAmount, currencyCode: cur),
                  ])
              .toList(),
          summary:
              'Total Sales: ${AppFormatters.currency(total, currencyCode: cur)} • Gross Profit: ${AppFormatters.currency(profit, currencyCode: cur)}',
        );
      case 'Purchases':
        final list = ops.purchases
            .where((p) => from == null || !p.purchaseDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.totalAmount);
        return (
          headers: ['Ref #', 'Date', 'Supplier', 'Total', 'Due'],
          rows: list
              .map((p) => [
                    p.referenceNumber,
                    AppFormatters.shortDate(p.purchaseDate),
                    p.supplierName,
                    AppFormatters.currency(p.totalAmount, currencyCode: cur),
                    AppFormatters.currency(p.dueAmount, currencyCode: cur),
                  ])
              .toList(),
          summary: 'Total Purchases: ${AppFormatters.currency(total, currencyCode: cur)}',
        );
      case 'Expenses':
        final list = ops.expenses
            .where((e) => from == null || !e.expenseDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.amount);
        return (
          headers: ['Ref #', 'Date', 'Category', 'Method', 'Amount'],
          rows: list
              .map((e) => [
                    e.referenceNumber,
                    AppFormatters.shortDate(e.expenseDate),
                    e.category,
                    e.paymentMethod.toUpperCase(),
                    AppFormatters.currency(e.amount, currencyCode: cur),
                  ])
              .toList(),
          summary: 'Total Expenses: ${AppFormatters.currency(total, currencyCode: cur)}',
        );
      case 'Inventory':
        final totalVal = inv.products.fold<double>(0, (a, b) => a + b.stockValue);
        return (
          headers: ['Product', 'Qty', 'Damaged', 'WAC', 'Value'],
          rows: inv.products
              .map((p) => [
                    p.name,
                    '${AppFormatters.number(p.saleableQty)} ${p.unit}',
                    AppFormatters.number(p.damagedQty),
                    AppFormatters.currency(p.purchaseCost, currencyCode: cur),
                    AppFormatters.currency(p.stockValue, currencyCode: cur),
                  ])
              .toList(),
          summary: 'Total Inventory Valuation: ${AppFormatters.currency(totalVal, currencyCode: cur)}',
        );
      case 'Low Stock':
        return (
          headers: ['Product', 'Category', 'Available', 'Min Level'],
          rows: inv.lowStockProducts
              .map((p) => [
                    p.name,
                    p.category,
                    '${AppFormatters.number(p.saleableQty)} ${p.unit}',
                    '${AppFormatters.number(p.minStockLevel)} ${p.unit}',
                  ])
              .toList(),
          summary: '${inv.lowStockProducts.length} product(s) below minimum stock level',
        );
      case 'Customer Dues':
        final list = parties.customers.where((c) => c.balanceDue > 0).toList();
        final total = list.fold<double>(0, (a, b) => a + b.balanceDue);
        return (
          headers: ['Customer', 'Phone', 'Purchased', 'Paid', 'Due'],
          rows: list
              .map((c) => [
                    c.name,
                    c.phone,
                    AppFormatters.currency(c.totalPurchases, currencyCode: cur),
                    AppFormatters.currency(c.totalPaid, currencyCode: cur),
                    AppFormatters.currency(c.balanceDue, currencyCode: cur),
                  ])
              .toList(),
          summary: 'Total Receivable: ${AppFormatters.currency(total, currencyCode: cur)}',
        );
      case 'Supplier Dues':
        final list = parties.suppliers.where((s) => s.balanceDue > 0).toList();
        final total = list.fold<double>(0, (a, b) => a + b.balanceDue);
        return (
          headers: ['Supplier', 'Phone', 'Purchased', 'Paid', 'Payable'],
          rows: list
              .map((s) => [
                    s.name,
                    s.phone,
                    AppFormatters.currency(s.totalPurchases, currencyCode: cur),
                    AppFormatters.currency(s.totalPaid, currencyCode: cur),
                    AppFormatters.currency(s.balanceDue, currencyCode: cur),
                  ])
              .toList(),
          summary: 'Total Payable: ${AppFormatters.currency(total, currencyCode: cur)}',
        );
      case 'Sales Returns':
        final list = ops.salesReturns
            .where((r) => from == null || !r.returnDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.totalAmount);
        return (
          headers: ['Credit Note', 'Invoice', 'Date', 'Method', 'Amount'],
          rows: list
              .map((r) => [
                    r.creditNoteNumber,
                    r.invoiceNumber,
                    AppFormatters.shortDate(r.returnDate),
                    r.refundMethod,
                    AppFormatters.currency(r.totalAmount, currencyCode: cur),
                  ])
              .toList(),
          summary: 'Total Sales Returns: ${AppFormatters.currency(total, currencyCode: cur)}',
        );
      case 'Purchase Returns':
        final list = ops.purchaseReturns
            .where((r) => from == null || !r.returnDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.totalAmount);
        return (
          headers: ['Debit Note', 'Purchase', 'Date', 'Method', 'Amount'],
          rows: list
              .map((r) => [
                    r.debitNoteNumber,
                    r.referenceNumber,
                    AppFormatters.shortDate(r.returnDate),
                    r.refundMethod,
                    AppFormatters.currency(r.totalAmount, currencyCode: cur),
                  ])
              .toList(),
          summary: 'Total Purchase Returns: ${AppFormatters.currency(total, currencyCode: cur)}',
        );
      default:
        return (headers: <String>[], rows: <List<String>>[], summary: '');
    }
  }

  Future<void> _exportPdf() async {
    final table = _buildTable(
      context.read<OperationsProvider>(),
      context.read<InventoryProvider>(),
      context.read<PartyProvider>(),
      context.read<BusinessProvider>().currency,
    );
    final biz = context.read<BusinessProvider>().profile;
    setState(() => _exporting = true);
    try {
      await ExportService.printReportTable(
        title: '${biz?.name ?? 'BizManager'} — $_reportType Report',
        subtitle: 'Range: $_range • Generated ${AppFormatters.dateTime(DateTime.now())}',
        headers: table.headers,
        rows: table.rows,
        footerTotals: [table.summary],
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportCsv() async {
    final table = _buildTable(
      context.read<OperationsProvider>(),
      context.read<InventoryProvider>(),
      context.read<PartyProvider>(),
      context.read<BusinessProvider>().currency,
    );
    setState(() => _exporting = true);
    try {
      await ExportService.exportCsv(
        fileName: 'bizmanager_${_reportType.toLowerCase().replaceAll(' ', '_')}.csv',
        headers: table.headers,
        rows: table.rows,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final table = _buildTable(
      context.watch<OperationsProvider>(),
      context.watch<InventoryProvider>(),
      context.watch<PartyProvider>(),
      context.watch<BusinessProvider>().currency,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          if (_exporting) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              children: [
                Row(
                  children: [
                    for (final r in ['Today', 'Week', 'Month', 'All']) ...[
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: ChoiceChip(
                            label: Text(r, style: const TextStyle(fontSize: 12)),
                            selected: _range == r,
                            onSelected: (_) => setState(() => _range = r),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: _reportTypes
                        .map((t) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(t),
                                selected: _reportType == t,
                                onSelected: (_) => setState(() => _reportType = t),
                              ),
                            ))
                        .toList(),
                  ),
                ),
                const SizedBox(height: 8),
                AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        table.summary,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: table.rows.isEmpty || _exporting ? null : _exportPdf,
                              icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                              label: const Text('PDF'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: table.rows.isEmpty || _exporting ? null : _exportCsv,
                              icon: const Icon(Icons.table_chart_outlined, size: 18),
                              label: const Text('CSV'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: table.rows.isEmpty
                ? Center(child: Text('No records for $_reportType ($_range).'))
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    scrollDirection: Axis.horizontal,
                    child: SingleChildScrollView(
                      child: DataTable(
                        headingTextStyle: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                        dataTextStyle: const TextStyle(fontSize: 12),
                        columns: table.headers
                            .map((h) => DataColumn(label: Text(h)))
                            .toList(),
                        rows: table.rows
                            .map((r) => DataRow(
                                  cells: r.map((c) => DataCell(Text(c))).toList(),
                                ))
                            .toList(),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
