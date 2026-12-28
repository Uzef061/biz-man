import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/services/export_service.dart';
import '../../../domain/models/accounting.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';

class _ReportData {
  const _ReportData({
    required this.headers,
    required this.rows,
    required this.summary,
    this.statusLabel,
    this.statusOk,
    this.note,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final String summary;
  final String? statusLabel;
  final bool? statusOk;
  final String? note;
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _range = 'Month'; // Today, Week, Month, All
  String _reportType = 'Sales';
  bool _exporting = false;
  bool _loadingStatement = false;
  String? _statementError;

  ProfitAndLossReport? _pnl;
  BalanceSheetReport? _bs;
  List<TrialBalanceRow>? _tb;
  CashFlowSummary? _cf;
  double? _openingCashBank;

  static const Set<String> _statementTypes = {
    'Profit & Loss',
    'Balance Sheet',
    'Trial Balance',
    'Cash Flow',
  };

  List<String> get _reportTypes => const [
        'Sales',
        'Purchases',
        'Expenses',
        'Profit & Loss',
        'Balance Sheet',
        'Trial Balance',
        'Cash Flow',
        'Inventory',
        'Low Stock',
        'Customer Dues',
        'Supplier Dues',
        'Sales Returns',
        'Purchase Returns',
      ];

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

  DateTime? get _toDate => _range == 'All' ? null : AppFormatters.endOfDay(DateTime.now());

  Future<void> _loadStatementIfNeeded() async {
    if (!_statementTypes.contains(_reportType)) return;
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;

    final ops = context.read<OperationsProvider>();
    final from = _fromDate;
    final to = _toDate;
    final requestedType = _reportType;
    final requestedRange = _range;

    setState(() {
      _loadingStatement = true;
      _statementError = null;
    });

    try {
      switch (requestedType) {
        case 'Profit & Loss':
          final pnl = await ops.getProfitAndLoss(bizId, from: from, to: to);
          if (!mounted || _reportType != requestedType || _range != requestedRange) return;
          setState(() => _pnl = pnl);
          break;
        case 'Balance Sheet':
          final bs = await ops.getBalanceSheet(bizId, asOf: to);
          if (!mounted || _reportType != requestedType || _range != requestedRange) return;
          setState(() => _bs = bs);
          break;
        case 'Trial Balance':
          final tb = await ops.getTrialBalance(bizId, upTo: to);
          if (!mounted || _reportType != requestedType || _range != requestedRange) return;
          setState(() => _tb = tb);
          break;
        case 'Cash Flow':
          final cf = await ops.getCashFlowSummary(bizId, from: from, to: to);
          double opening = 0;
          if (from != null) {
            final prior = await ops.getCashFlowSummary(
              bizId,
              to: from.subtract(const Duration(milliseconds: 1)),
            );
            opening = prior.netCashFlow;
          }
          if (!mounted || _reportType != requestedType || _range != requestedRange) return;
          setState(() {
            _cf = cf;
            _openingCashBank = opening;
          });
          break;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _statementError = 'Could not load $_reportType: $e');
    } finally {
      if (mounted) setState(() => _loadingStatement = false);
    }
  }

  _ReportData _buildReport(
    OperationsProvider ops,
    InventoryProvider inv,
    PartyProvider parties,
    String cur,
  ) {
    final from = _fromDate;
    String money(double v) => AppFormatters.currency(v, currencyCode: cur);

    switch (_reportType) {
      case 'Profit & Loss':
        final pnl = _pnl;
        if (pnl == null) {
          return const _ReportData(headers: [], rows: [], summary: 'Loading Profit & Loss...');
        }
        final hasData = pnl.salesRevenue.abs() > 0.005 ||
            pnl.salesReturns.abs() > 0.005 ||
            pnl.otherIncome.abs() > 0.005 ||
            pnl.cogs.abs() > 0.005 ||
            pnl.operatingExpenses.abs() > 0.005;
        if (!hasData) {
          return const _ReportData(headers: [], rows: [], summary: 'Profit & Loss Statement');
        }
        final rows = <List<String>>[
          ['Revenue', 'Sales Revenue', money(pnl.salesRevenue)],
          if (pnl.salesReturns.abs() > 0.005)
            ['Revenue', 'Less: Sales Returns', '-${money(pnl.salesReturns)}'],
          ['Subtotal', 'Net Sales', money(pnl.netRevenue)],
          if (pnl.otherIncome.abs() > 0.005)
            ['Revenue', 'Other Income', money(pnl.otherIncome)],
          ['COGS', 'Cost of Goods Sold', '-${money(pnl.cogs)}'],
          ['Subtotal', 'Gross Profit', money(pnl.grossProfit)],
          ...pnl.expenseBreakdown.entries
              .map((e) => ['Operating Expense', e.key, '-${money(e.value)}']),
          ['Total', 'Total Operating Expenses', '-${money(pnl.operatingExpenses)}'],
          ['Result', 'Net Profit', money(pnl.netProfit)],
        ];
        return _ReportData(
          headers: const ['Section', 'Account / Line', 'Amount'],
          rows: rows,
          summary: 'Gross Profit: ${money(pnl.grossProfit)} • Net Profit: ${money(pnl.netProfit)}',
          statusLabel: pnl.netProfit >= 0 ? 'NET PROFIT' : 'NET LOSS',
          statusOk: pnl.netProfit >= 0,
        );

      case 'Balance Sheet':
        final bs = _bs;
        if (bs == null) {
          return const _ReportData(headers: [], rows: [], summary: 'Loading Balance Sheet...');
        }
        final hasData = bs.assets.isNotEmpty ||
            bs.liabilities.isNotEmpty ||
            bs.equity.isNotEmpty ||
            bs.currentEarnings.abs() > 0.005;
        if (!hasData) {
          return const _ReportData(headers: [], rows: [], summary: 'Balance Sheet');
        }
        final totalLiabAndEq = bs.totalLiabilities + bs.totalEquity;
        final rows = <List<String>>[
          ...bs.assets.entries.map((e) => ['Asset', e.key, money(e.value)]),
          ['Total Assets', 'Total Assets', money(bs.totalAssets)],
          ...bs.liabilities.entries.map((e) => ['Liability', e.key, money(e.value)]),
          ['Total Liabilities', 'Total Liabilities', money(bs.totalLiabilities)],
          ...bs.equity.entries.map((e) => ['Equity', e.key, money(e.value)]),
          ['Equity', 'Current Period Earnings', money(bs.currentEarnings)],
          [
            'Total L + E',
            'Total Liabilities & Equity',
            money(totalLiabAndEq),
          ],
        ];
        final diff = (bs.totalAssets - totalLiabAndEq).abs();
        final balanced = diff <= 0.01;
        return _ReportData(
          headers: const ['Category', 'Account', 'Balance'],
          rows: rows,
          summary:
              'Assets: ${money(bs.totalAssets)} • L + E: ${money(totalLiabAndEq)}',
          statusLabel: balanced
              ? 'BALANCED (A = L + E)'
              : 'OUT OF BALANCE (${money(diff)})',
          statusOk: balanced,
        );

      case 'Trial Balance':
        final tb = _tb;
        if (tb == null) {
          return const _ReportData(headers: [], rows: [], summary: 'Loading Trial Balance...');
        }
        if (tb.isEmpty) {
          return const _ReportData(headers: [], rows: [], summary: 'Trial Balance');
        }
        final totalDr = tb.fold<double>(0, (s, r) => s + r.debit);
        final totalCr = tb.fold<double>(0, (s, r) => s + r.credit);
        final diff = (totalDr - totalCr).abs();
        final balanced = diff <= 0.01;
        final rows = <List<String>>[
          ...tb.map((r) => [
                r.accountCode,
                r.accountName,
                r.debit > 0 ? money(r.debit) : '-',
                r.credit > 0 ? money(r.credit) : '-',
              ]),
          ['', 'TOTAL', money(totalDr), money(totalCr)],
        ];
        return _ReportData(
          headers: const ['Code', 'Account', 'Debit', 'Credit'],
          rows: rows,
          summary: 'Total DR: ${money(totalDr)} • Total CR: ${money(totalCr)}',
          statusLabel: balanced
              ? 'BALANCED (DR = CR)'
              : 'DIFFERENCE: ${money(diff)}',
          statusOk: balanced,
        );

      case 'Cash Flow':
        final cf = _cf;
        if (cf == null) {
          return const _ReportData(headers: [], rows: [], summary: 'Loading Cash Flow...');
        }
        final hasData = cf.operatingIn != 0 ||
            cf.operatingOut != 0 ||
            cf.investingIn != 0 ||
            cf.investingOut != 0 ||
            cf.financingIn != 0 ||
            cf.financingOut != 0 ||
            cf.cashInHand != 0 ||
            cf.bankBalance != 0;
        if (!hasData) {
          return const _ReportData(headers: [], rows: [], summary: 'Cash Flow Statement');
        }
        final opening = _openingCashBank ?? 0;
        final closing = cf.cashInHand + cf.bankBalance;
        final rows = <List<String>>[
          if (_range != 'All') ['Opening', 'Opening Cash & Bank (prior flow)', money(opening)],
          ['Operating', 'Cash Inflows', money(cf.operatingIn)],
          ['Operating', 'Cash Outflows', '-${money(cf.operatingOut)}'],
          ['Operating', 'Net Operating Cash Flow', money(cf.operatingNet)],
          ['Investing', 'Investing Inflows', money(cf.investingIn)],
          ['Investing', 'Investing Outflows', '-${money(cf.investingOut)}'],
          ['Investing', 'Net Investing Cash Flow', money(cf.investingNet)],
          ['Financing', 'Financing Inflows', money(cf.financingIn)],
          ['Financing', 'Financing Outflows', '-${money(cf.financingOut)}'],
          ['Financing', 'Net Financing Cash Flow', money(cf.financingNet)],
          ['Summary', 'Net Period Cash Change', money(cf.netCashFlow)],
          ['Closing', 'Cash in Hand', money(cf.cashInHand)],
          ['Closing', 'Bank Balance', money(cf.bankBalance)],
          ['Closing', 'Total Closing Cash & Bank', money(closing)],
        ];
        return _ReportData(
          headers: const ['Activity', 'Line Item', 'Amount'],
          rows: rows,
          summary: 'Net Cash Flow: ${money(cf.netCashFlow)} • Closing Cash & Bank: ${money(closing)}',
          note:
              'Cash flow tracks actual cash & bank movements only — credit sales and unpaid purchases are excluded until settled, so cash flow differs from accounting profit.',
        );

      case 'Sales':
        final list = ops.sales
            .where((s) => from == null || !s.saleDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.totalAmount);
        final profit = list.fold<double>(0, (a, b) => a + b.grossProfit);
        return _ReportData(
          headers: const ['Invoice', 'Date', 'Customer', 'Total', 'Due'],
          rows: list
              .map((s) => [
                    s.invoiceNumber,
                    AppFormatters.shortDate(s.saleDate),
                    s.customerName,
                    money(s.totalAmount),
                    money(s.dueAmount),
                  ])
              .toList(),
          summary: 'Total Sales: ${money(total)} • Gross Profit: ${money(profit)}',
        );
      case 'Purchases':
        final list = ops.purchases
            .where((p) => from == null || !p.purchaseDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.totalAmount);
        return _ReportData(
          headers: const ['Ref #', 'Date', 'Supplier', 'Total', 'Due'],
          rows: list
              .map((p) => [
                    p.referenceNumber,
                    AppFormatters.shortDate(p.purchaseDate),
                    p.supplierName,
                    money(p.totalAmount),
                    money(p.dueAmount),
                  ])
              .toList(),
          summary: 'Total Purchases: ${money(total)}',
        );
      case 'Expenses':
        final list = ops.expenses
            .where((e) => !e.isVoided && (from == null || !e.expenseDate.isBefore(from)))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.amount);
        return _ReportData(
          headers: const ['Ref #', 'Date', 'Category', 'Method', 'Amount'],
          rows: list
              .map((e) => [
                    e.referenceNumber,
                    AppFormatters.shortDate(e.expenseDate),
                    e.category,
                    e.paymentMethod.toUpperCase(),
                    money(e.amount),
                  ])
              .toList(),
          summary: 'Total Active Expenses: ${money(total)}',
        );
      case 'Inventory':
        final totalVal = inv.products.fold<double>(0, (a, b) => a + b.stockValue);
        return _ReportData(
          headers: const ['Product', 'Qty', 'Damaged', 'WAC', 'Value'],
          rows: inv.products
              .map((p) => [
                    p.name,
                    '${AppFormatters.number(p.saleableQty)} ${p.unit}',
                    AppFormatters.number(p.damagedQty),
                    money(p.purchaseCost),
                    money(p.stockValue),
                  ])
              .toList(),
          summary: 'Total Inventory Valuation: ${money(totalVal)}',
        );
      case 'Low Stock':
        return _ReportData(
          headers: const ['Product', 'Category', 'Available', 'Min Level'],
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
        final list = parties.customers.where((c) => c.balanceDue > 0.005).toList();
        final total = list.fold<double>(0, (a, b) => a + b.balanceDue);
        return _ReportData(
          headers: const ['Customer', 'Phone', 'Purchased', 'Paid', 'Due'],
          rows: list
              .map((c) => [
                    c.name,
                    c.phone,
                    money(c.totalPurchases),
                    money(c.totalPaid),
                    money(c.balanceDue),
                  ])
              .toList(),
          summary: 'Total Receivable: ${money(total)}',
        );
      case 'Supplier Dues':
        final list = parties.suppliers.where((s) => s.balanceDue > 0.005).toList();
        final total = list.fold<double>(0, (a, b) => a + b.balanceDue);
        return _ReportData(
          headers: const ['Supplier', 'Phone', 'Purchased', 'Paid', 'Payable'],
          rows: list
              .map((s) => [
                    s.name,
                    s.phone,
                    money(s.totalPurchases),
                    money(s.totalPaid),
                    money(s.balanceDue),
                  ])
              .toList(),
          summary: 'Total Payable: ${money(total)}',
        );
      case 'Sales Returns':
        final list = ops.salesReturns
            .where((r) => from == null || !r.returnDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.totalAmount);
        return _ReportData(
          headers: const ['Credit Note', 'Invoice', 'Date', 'Method', 'Amount'],
          rows: list
              .map((r) => [
                    r.creditNoteNumber,
                    r.invoiceNumber,
                    AppFormatters.shortDate(r.returnDate),
                    r.refundMethod,
                    money(r.totalAmount),
                  ])
              .toList(),
          summary: 'Total Sales Returns: ${money(total)}',
        );
      case 'Purchase Returns':
        final list = ops.purchaseReturns
            .where((r) => from == null || !r.returnDate.isBefore(from))
            .toList();
        final total = list.fold<double>(0, (a, b) => a + b.totalAmount);
        return _ReportData(
          headers: const ['Debit Note', 'Purchase', 'Date', 'Method', 'Amount'],
          rows: list
              .map((r) => [
                    r.debitNoteNumber,
                    r.referenceNumber,
                    AppFormatters.shortDate(r.returnDate),
                    r.refundMethod,
                    money(r.totalAmount),
                  ])
              .toList(),
          summary: 'Total Purchase Returns: ${money(total)}',
        );
      default:
        return const _ReportData(headers: [], rows: [], summary: '');
    }
  }

  Future<void> _exportPdf() async {
    final table = _buildReport(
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
        footerTotals: [
          table.summary,
          if (table.statusLabel != null) table.statusLabel!,
          if (table.note != null) table.note!,
        ],
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportCsv() async {
    final table = _buildReport(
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

  void _selectRange(String range) {
    setState(() => _range = range);
    _loadStatementIfNeeded();
  }

  void _selectReportType(String type) {
    setState(() => _reportType = type);
    _loadStatementIfNeeded();
  }

  @override
  Widget build(BuildContext context) {
    final table = _buildReport(
      context.watch<OperationsProvider>(),
      context.watch<InventoryProvider>(),
      context.watch<PartyProvider>(),
      context.watch<BusinessProvider>().currency,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          if (_exporting || _loadingStatement) const LinearProgressIndicator(minHeight: 2),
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
                            onSelected: (_) => _selectRange(r),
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
                                onSelected: (_) => _selectReportType(t),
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
                      if (table.statusLabel != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (table.statusOk == true
                                    ? AppColors.success
                                    : AppColors.error)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            table.statusLabel!,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: table.statusOk == true
                                  ? AppColors.success
                                  : AppColors.error,
                            ),
                          ),
                        ),
                      ],
                      if (table.note != null) ...[
                        const SizedBox(height: 6),
                        Text(table.note!, style: const TextStyle(fontSize: 11)),
                      ],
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
            child: _statementError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _statementError!,
                        style: const TextStyle(color: AppColors.error),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : _loadingStatement
                    ? const Center(child: CircularProgressIndicator())
                    : table.rows.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                'No records for $_reportType ($_range).',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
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
