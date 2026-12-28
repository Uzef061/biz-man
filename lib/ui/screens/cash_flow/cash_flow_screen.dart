import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/metric_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../data/database/seed_accounts.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/sync_provider.dart';

class CashFlowScreen extends StatefulWidget {
  const CashFlowScreen({super.key});

  @override
  State<CashFlowScreen> createState() => _CashFlowScreenState();
}

class _CashFlowScreenState extends State<CashFlowScreen> {
  String _categoryFilter = 'All';

  Future<void> _showEntryDialog() async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CashFlowEntryDialog(businessId: bizId),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cash flow entry recorded.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ops = context.watch<OperationsProvider>();
    final cur = context.watch<BusinessProvider>().currency;
    final cf = ops.cashFlow;

    final items = ops.payments.where((p) {
      if (_categoryFilter == 'All') return true;
      return p.cashFlowCategory == _categoryFilter.toLowerCase();
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        children: [
          Row(
            children: [
              Expanded(
                child: MetricCard(
                  label: 'Cash in Hand',
                  value: AppFormatters.currency(ops.cashInHand, currencyCode: cur),
                  icon: Icons.payments_outlined,
                  iconColor: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricCard(
                  label: 'Bank Balance',
                  value: AppFormatters.currency(ops.bankBalance, currencyCode: cur),
                  icon: Icons.account_balance_outlined,
                  iconColor: AppColors.info,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (cf != null)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cash Flow Statement Summary',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  _CfRow(
                    'Operating Activities',
                    AppFormatters.currency(cf.operatingNet, currencyCode: cur),
                    subtitle:
                        'In: ${AppFormatters.compactCurrency(cf.operatingIn, currencyCode: cur)} • Out: ${AppFormatters.compactCurrency(cf.operatingOut, currencyCode: cur)}',
                    positive: cf.operatingNet >= 0,
                  ),
                  const Divider(height: 12),
                  _CfRow(
                    'Investing Activities',
                    AppFormatters.currency(cf.investingNet, currencyCode: cur),
                    positive: cf.investingNet >= 0,
                  ),
                  const Divider(height: 12),
                  _CfRow(
                    'Financing Activities',
                    AppFormatters.currency(cf.financingNet, currencyCode: cur),
                    positive: cf.financingNet >= 0,
                  ),
                  const Divider(height: 14),
                  _CfRow(
                    'Net Cash Flow',
                    AppFormatters.currency(cf.netCashFlow, currencyCode: cur),
                    positive: cf.netCashFlow >= 0,
                    bold: true,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          const SectionHeader(title: 'Cash & Bank Activity'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: ['All', 'Operating', 'Investing', 'Financing']
                .map((c) => ChoiceChip(
                      label: Text(c),
                      selected: _categoryFilter == c,
                      onSelected: (_) => setState(() => _categoryFilter = c),
                    ))
                .toList(),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const AppCard(child: Text('No cash or bank transactions yet.'))
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: items.take(50).map((p) {
                  final isReceipt = p.type == 'receipt';
                  final isTransfer = p.type == 'transfer';
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      isTransfer
                          ? Icons.swap_horiz_rounded
                          : (isReceipt
                              ? Icons.arrow_downward_rounded
                              : Icons.arrow_upward_rounded),
                      color: isTransfer
                          ? AppColors.info
                          : (isReceipt ? AppColors.success : AppColors.error),
                    ),
                    title: Text(p.description, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '${AppFormatters.date(p.paymentDate)} • ${p.cashFlowCategory.toUpperCase()} • ${p.paymentMethod.toUpperCase()}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Text(
                      '${isTransfer ? '' : (isReceipt ? '+' : '-')}${AppFormatters.currency(p.amount, currencyCode: cur)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: isTransfer
                            ? AppColors.info
                            : (isReceipt ? AppColors.success : AppColors.error),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showEntryDialog,
        icon: const Icon(Icons.swap_horiz_rounded),
        label: const Text('Transfer / Entry'),
      ),
    );
  }
}

class _CfRow extends StatelessWidget {
  const _CfRow(
    this.label,
    this.value, {
    this.subtitle,
    this.positive = true,
    this.bold = false,
  });

  final String label;
  final String value;
  final String? subtitle;
  final bool positive;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
            if (subtitle != null) Text(subtitle!, style: const TextStyle(fontSize: 11)),
          ],
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
            color: positive ? AppColors.success : AppColors.error,
          ),
        ),
      ],
    );
  }
}

class _CashFlowEntryDialog extends StatefulWidget {
  const _CashFlowEntryDialog({required this.businessId});
  final String businessId;

  @override
  State<_CashFlowEntryDialog> createState() => _CashFlowEntryDialogState();
}

class _CashFlowEntryDialogState extends State<_CashFlowEntryDialog> {
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final String _idempotencyKey = IdGenerator.newId();
  String _mode = 'cash_to_bank';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final amt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (amt <= 0) {
      setState(() => _error = 'Enter a positive amount.');
      return;
    }

    String type = 'transfer';
    String fromAcc = SeedAccounts.cash;
    String toAcc = SeedAccounts.bank;
    String cfCat = 'operating';
    String payMethod = 'cash';

    switch (_mode) {
      case 'cash_to_bank':
        fromAcc = SeedAccounts.cash;
        toAcc = SeedAccounts.bank;
        break;
      case 'bank_to_cash':
        fromAcc = SeedAccounts.bank;
        toAcc = SeedAccounts.cash;
        payMethod = 'bank';
        break;
      case 'buy_asset':
        type = 'investing';
        cfCat = 'investing';
        fromAcc = SeedAccounts.bank;
        toAcc = SeedAccounts.fixedAssets;
        payMethod = 'bank';
        break;
      case 'capital_in':
        type = 'financing';
        cfCat = 'financing';
        fromAcc = SeedAccounts.ownerCapital;
        toAcc = SeedAccounts.bank;
        payMethod = 'bank';
        break;
      case 'drawings':
        type = 'financing';
        cfCat = 'financing';
        fromAcc = SeedAccounts.cash;
        toAcc = SeedAccounts.ownerDrawings;
        break;
      case 'loan_in':
        type = 'financing';
        cfCat = 'financing';
        fromAcc = SeedAccounts.loansPayable;
        toAcc = SeedAccounts.bank;
        payMethod = 'bank';
        break;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ops = context.read<OperationsProvider>();
      final sync = context.read<SyncProvider>();
      await ops.recordCashFlowEntry(
        businessId: widget.businessId,
        type: type,
        amount: amt,
        date: DateTime.now(),
        fromAccountCode: fromAcc,
        toAccountCode: toAcc,
        cashFlowCategory: cfCat,
        paymentMethod: payMethod,
        description: _descCtrl.text.trim(),
        idempotencyKey: _idempotencyKey,
      );
      await sync.refresh(widget.businessId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save entry: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Cash Flow Action'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _mode,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Type'),
              items: const [
                DropdownMenuItem(value: 'cash_to_bank', child: Text('Transfer: Cash → Bank')),
                DropdownMenuItem(value: 'bank_to_cash', child: Text('Transfer: Bank → Cash')),
                DropdownMenuItem(value: 'buy_asset', child: Text('Investing: Buy Equipment')),
                DropdownMenuItem(value: 'capital_in', child: Text('Financing: Owner Capital In')),
                DropdownMenuItem(value: 'drawings', child: Text('Financing: Owner Drawings')),
                DropdownMenuItem(value: 'loan_in', child: Text('Financing: Loan Received')),
              ],
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) setState(() => _mode = v);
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
              decoration: const InputDecoration(labelText: 'Description'),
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
              : const Text('Save'),
        ),
      ],
    );
  }
}
