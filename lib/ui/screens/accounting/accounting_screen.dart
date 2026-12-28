import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/database/seed_accounts.dart';
import '../../../domain/models/accounting.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/sync_provider.dart';

class AccountingScreen extends StatefulWidget {
  const AccountingScreen({super.key});

  @override
  State<AccountingScreen> createState() => _AccountingScreenState();
}

class _AccountingScreenState extends State<AccountingScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  List<LedgerEntry> _generalLedger = [];
  List<LedgerEntry> _cashBook = [];
  List<LedgerEntry> _bankBook = [];
  List<TrialBalanceRow> _trialBalance = [];
  ProfitAndLossReport? _pnl;
  BalanceSheetReport? _balanceSheet;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 6, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final ops = context.read<OperationsProvider>();
    final gl = await ops.getGeneralLedger(bizId);
    final cb = await ops.getGeneralLedger(bizId, accountCode: SeedAccounts.cash);
    final bb = await ops.getGeneralLedger(bizId, accountCode: SeedAccounts.bank);
    final tb = await ops.getTrialBalance(bizId);
    final pnl = await ops.getProfitAndLoss(bizId);
    final bs = await ops.getBalanceSheet(bizId);
    if (mounted) {
      setState(() {
        _generalLedger = gl;
        _cashBook = cb;
        _bankBook = bb;
        _trialBalance = tb;
        _pnl = pnl;
        _balanceSheet = bs;
        _loading = false;
      });
    }
  }

  Future<void> _showJournalDialog() async {
    final bizId = context.read<BusinessProvider>().businessId;
    final accounts = context.read<OperationsProvider>().accounts;
    if (bizId == null || accounts.length < 2) return;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ManualJournalDialog(
        businessId: bizId,
        accounts: accounts,
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Journal entry posted.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = context.watch<BusinessProvider>().currency;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: const [
              Tab(text: 'General Ledger'),
              Tab(text: 'Cash Book'),
              Tab(text: 'Bank Book'),
              Tab(text: 'Trial Balance'),
              Tab(text: 'P & L'),
              Tab(text: 'Balance Sheet'),
            ],
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabCtrl,
                    children: [
                      _LedgerList(entries: _generalLedger, cur: cur),
                      _LedgerList(entries: _cashBook, cur: cur),
                      _LedgerList(entries: _bankBook, cur: cur),
                      _TrialBalanceView(rows: _trialBalance, cur: cur),
                      _ProfitAndLossView(pnl: _pnl, cur: cur),
                      _BalanceSheetView(bs: _balanceSheet, cur: cur),
                    ],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showJournalDialog,
        icon: const Icon(Icons.edit_note_rounded),
        label: const Text('Journal Entry'),
      ),
    );
  }
}

class _LedgerList extends StatelessWidget {
  const _LedgerList({required this.entries, required this.cur});
  final List<LedgerEntry> entries;
  final String cur;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const Center(child: Text('No accounting entries yet.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (_, i) {
        final e = entries[i];
        return AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${e.accountCode} • ${e.accountName}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Text(
                      '${e.referenceNumber} • ${AppFormatters.date(e.entryDate)}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    if (e.description.isNotEmpty)
                      Text(e.description, style: const TextStyle(fontSize: 11)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (e.debit > 0)
                    Text(
                      'DR ${AppFormatters.currency(e.debit, currencyCode: cur)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: AppColors.info,
                      ),
                    ),
                  if (e.credit > 0)
                    Text(
                      'CR ${AppFormatters.currency(e.credit, currencyCode: cur)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: AppColors.success,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TrialBalanceView extends StatelessWidget {
  const _TrialBalanceView({required this.rows, required this.cur});
  final List<TrialBalanceRow> rows;
  final String cur;

  @override
  Widget build(BuildContext context) {
    final totalDr = rows.fold<double>(0, (s, r) => s + r.debit);
    final totalCr = rows.fold<double>(0, (s, r) => s + r.credit);
    final balanced = (totalDr - totalCr).abs() < 0.05;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        AppCard(
          color: balanced ? AppColors.successSoft : AppColors.errorSoft,
          child: Row(
            children: [
              Icon(
                balanced ? Icons.verified_outlined : Icons.error_outline,
                color: balanced ? AppColors.success : AppColors.error,
              ),
              const SizedBox(width: 8),
              Text(
                balanced
                    ? 'Trial Balance is strictly balanced'
                    : 'Difference detected',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: balanced ? AppColors.success : AppColors.error,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              const ListTile(
                dense: true,
                title: Text('Account', style: TextStyle(fontWeight: FontWeight.w700)),
                trailing: Text('DR / CR', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              const Divider(),
              ...rows.map(
                (r) => ListTile(
                  dense: true,
                  title: Text('${r.accountCode} ${r.accountName}'),
                  trailing: Text(
                    r.debit > 0
                        ? 'DR ${AppFormatters.currency(r.debit, currencyCode: cur)}'
                        : 'CR ${AppFormatters.currency(r.credit, currencyCode: cur)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: r.debit > 0 ? AppColors.info : AppColors.success,
                    ),
                  ),
                ),
              ),
              const Divider(),
              ListTile(
                dense: true,
                title: const Text('Totals', style: TextStyle(fontWeight: FontWeight.w800)),
                trailing: Text(
                  'DR ${AppFormatters.currency(totalDr, currencyCode: cur)} | CR ${AppFormatters.currency(totalCr, currencyCode: cur)}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfitAndLossView extends StatelessWidget {
  const _ProfitAndLossView({required this.pnl, required this.cur});
  final ProfitAndLossReport? pnl;
  final String cur;

  @override
  Widget build(BuildContext context) {
    if (pnl == null) return const Center(child: Text('No data.'));
    final p = pnl!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        AppCard(
          child: Column(
            children: [
              _FinRow('Sales Revenue', AppFormatters.currency(p.salesRevenue, currencyCode: cur)),
              _FinRow('Less: Sales Returns', '-${AppFormatters.currency(p.salesReturns, currencyCode: cur)}'),
              const Divider(height: 12),
              _FinRow('Net Revenue', AppFormatters.currency(p.netRevenue, currencyCode: cur), bold: true),
              _FinRow('Less: Cost of Goods Sold', '-${AppFormatters.currency(p.cogs, currencyCode: cur)}'),
              const Divider(height: 12),
              _FinRow('Gross Profit', AppFormatters.currency(p.grossProfit, currencyCode: cur), bold: true),
              if (p.otherIncome > 0)
                _FinRow('Other Income', AppFormatters.currency(p.otherIncome, currencyCode: cur)),
              const Divider(height: 12),
              ...p.expenseBreakdown.entries.map(
                (e) => _FinRow(e.key, '-${AppFormatters.currency(e.value, currencyCode: cur)}'),
              ),
              _FinRow('Total Operating Expenses', '-${AppFormatters.currency(p.operatingExpenses, currencyCode: cur)}', bold: true),
              const Divider(height: 16),
              _FinRow(
                'Net Profit / (Loss)',
                AppFormatters.currency(p.netProfit, currencyCode: cur),
                bold: true,
                color: p.netProfit >= 0 ? AppColors.success : AppColors.error,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BalanceSheetView extends StatelessWidget {
  const _BalanceSheetView({required this.bs, required this.cur});
  final BalanceSheetReport? bs;
  final String cur;

  @override
  Widget build(BuildContext context) {
    if (bs == null) return const Center(child: Text('No data.'));
    final b = bs!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Assets', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 6),
              ...b.assets.entries.map(
                (e) => _FinRow(e.key, AppFormatters.currency(e.value, currencyCode: cur)),
              ),
              const Divider(height: 12),
              _FinRow('Total Assets', AppFormatters.currency(b.totalAssets, currencyCode: cur), bold: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Liabilities', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 6),
              if (b.liabilities.isEmpty)
                const Text('No liabilities recorded.', style: TextStyle(fontSize: 12)),
              ...b.liabilities.entries.map(
                (e) => _FinRow(e.key, AppFormatters.currency(e.value, currencyCode: cur)),
              ),
              const Divider(height: 12),
              _FinRow('Total Liabilities', AppFormatters.currency(b.totalLiabilities, currencyCode: cur), bold: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Equity', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 6),
              ...b.equity.entries.map(
                (e) => _FinRow(e.key, AppFormatters.currency(e.value, currencyCode: cur)),
              ),
              _FinRow(
                'Current Period Earnings',
                AppFormatters.currency(b.currentEarnings, currencyCode: cur),
              ),
              const Divider(height: 12),
              _FinRow(
                'Total Liabilities + Equity',
                AppFormatters.currency(b.totalLiabilities + b.totalEquity, currencyCode: cur),
                bold: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FinRow extends StatelessWidget {
  const _FinRow(this.label, this.value, {this.bold = false, this.color});
  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ManualJournalDialog extends StatefulWidget {
  const _ManualJournalDialog({
    required this.businessId,
    required this.accounts,
  });

  final String businessId;
  final List<Account> accounts;

  @override
  State<_ManualJournalDialog> createState() => _ManualJournalDialogState();
}

class _ManualJournalDialogState extends State<_ManualJournalDialog> {
  late String _drCode;
  late String _crCode;
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final String _idempotencyKey = IdGenerator.newId();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _drCode = widget.accounts.first.code;
    _crCode = widget.accounts.last.code;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final amt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (amt <= 0 || _drCode == _crCode) {
      setState(() => _error = 'Enter a positive amount and distinct accounts.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ops = context.read<OperationsProvider>();
      final sync = context.read<SyncProvider>();
      await ops.postManualJournalEntry(
        businessId: widget.businessId,
        entryDate: DateTime.now(),
        description: _descCtrl.text.trim().isEmpty
            ? 'Manual adjustment'
            : _descCtrl.text.trim(),
        debitAccountCode: _drCode,
        creditAccountCode: _crCode,
        amount: amt,
        idempotencyKey: _idempotencyKey,
      );
      await sync.refresh(widget.businessId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to post entry: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Manual Journal Entry'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _drCode,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Debit Account'),
              items: widget.accounts
                  .map((a) => DropdownMenuItem(
                        value: a.code,
                        child: Text('${a.code} • ${a.name}'),
                      ))
                  .toList(),
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) setState(() => _drCode = v);
                    },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _crCode,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Credit Account'),
              items: widget.accounts
                  .map((a) => DropdownMenuItem(
                        value: a.code,
                        child: Text('${a.code} • ${a.name}'),
                      ))
                  .toList(),
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) setState(() => _crCode = v);
                    },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _amountCtrl,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _descCtrl,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'Description *'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.error, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Post'),
        ),
      ],
    );
  }
}
