import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../data/database/seed_accounts.dart';
import '../../../domain/models/expense.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/sync_provider.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  String _selectedCat = 'All';

  Future<void> _addExpense() async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddExpenseDialog(businessId: bizId),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expense recorded.')),
      );
    }
  }

  Future<void> _editExpense(Expense expense) async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditExpenseDialog(businessId: bizId, expense: expense),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expense updated.')),
      );
    }
  }

  Future<void> _voidExpense(Expense expense) async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final voided = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _VoidExpenseDialog(businessId: bizId, expense: expense),
    );
    if (voided == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Expense ${expense.referenceNumber} voided & reversed.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ops = context.watch<OperationsProvider>();
    final cur = context.watch<BusinessProvider>().currency;
    final cats = ['All', ...SeedAccounts.defaultExpenseCategories];

    final filtered = ops.expenses.where((e) {
      if (_selectedCat == 'All') return true;
      return e.category == _selectedCat;
    }).toList();
    final activeFiltered = filtered.where((e) => !e.isVoided).toList();
    final voidedCount = filtered.length - activeFiltered.length;
    final total = activeFiltered.fold<double>(0, (s, e) => s + e.amount);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              children: [
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: cats
                        .map((c) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(c),
                                selected: _selectedCat == c,
                                onSelected: (_) => setState(() => _selectedCat = c),
                              ),
                            ))
                        .toList(),
                  ),
                ),
                const SizedBox(height: 8),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        voidedCount > 0
                            ? '${activeFiltered.length} active • $voidedCount voided'
                            : '${activeFiltered.length} expense(s)',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        AppFormatters.currency(total, currencyCode: cur),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.error,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No expenses yet',
                    subtitle: 'Log rent, electricity, salaries, transport, and more.',
                    actionLabel: 'Add Expense',
                    onAction: _addExpense,
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final e = filtered[i];
                      final voided = e.isVoided;
                      return AppCard(
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: voided
                                  ? Colors.grey.withValues(alpha: 0.16)
                                  : AppColors.errorSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              voided ? Icons.block_outlined : Icons.receipt_long_outlined,
                              color: voided ? Colors.grey : AppColors.error,
                              size: 20,
                            ),
                          ),
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  e.category,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    decoration: voided ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                              ),
                              if (voided)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'VOIDED',
                                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700),
                                  ),
                                ),
                            ],
                          ),
                          subtitle: Text(
                            '${e.referenceNumber} • ${AppFormatters.date(e.expenseDate)} • ${e.paymentMethod.toUpperCase()}'
                            '${e.description.isNotEmpty ? '\n${e.description}' : ''}'
                            '${voided && e.voidReason.isNotEmpty ? '\nVoid reason: ${e.voidReason}' : ''}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '-${AppFormatters.currency(e.amount, currencyCode: cur)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: voided ? Colors.grey : AppColors.error,
                                  decoration: voided ? TextDecoration.lineThrough : null,
                                ),
                              ),
                              if (!voided)
                                PopupMenuButton<String>(
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.more_vert, size: 18),
                                  onSelected: (v) {
                                    if (v == 'edit') {
                                      _editExpense(e);
                                    } else if (v == 'void') {
                                      _voidExpense(e);
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(value: 'edit', child: Text('Edit Details')),
                                    PopupMenuItem(
                                      value: 'void',
                                      child: Text('Void / Reverse', style: TextStyle(color: AppColors.error)),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addExpense,
        icon: const Icon(Icons.add),
        label: const Text('Add Expense'),
      ),
    );
  }
}

class _AddExpenseDialog extends StatefulWidget {
  const _AddExpenseDialog({required this.businessId});
  final String businessId;

  @override
  State<_AddExpenseDialog> createState() => _AddExpenseDialogState();
}

class _AddExpenseDialogState extends State<_AddExpenseDialog> {
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final String _idempotencyKey = IdGenerator.newId();
  String _category = SeedAccounts.defaultExpenseCategories.first;
  String _method = 'cash';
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
      setState(() => _error = 'Enter a positive expense amount.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ops = context.read<OperationsProvider>();
      final sync = context.read<SyncProvider>();
      await ops.recordExpense(
        businessId: widget.businessId,
        category: _category,
        amount: amt,
        expenseDate: DateTime.now(),
        paymentMethod: _method,
        description: _descCtrl.text.trim(),
        idempotencyKey: _idempotencyKey,
      );
      await sync.refresh(widget.businessId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save expense: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Expense'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: SeedAccounts.defaultExpenseCategories
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) setState(() => _category = v);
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
            DropdownButtonFormField<String>(
              initialValue: _method,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Payment Method'),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'bank', child: Text('Bank')),
                DropdownMenuItem(value: 'upi', child: Text('UPI')),
              ],
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) setState(() => _method = v);
                    },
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

class _EditExpenseDialog extends StatefulWidget {
  const _EditExpenseDialog({required this.businessId, required this.expense});
  final String businessId;
  final Expense expense;

  @override
  State<_EditExpenseDialog> createState() => _EditExpenseDialogState();
}

class _EditExpenseDialogState extends State<_EditExpenseDialog> {
  late String _category;
  late DateTime _date;
  late final TextEditingController _descCtrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _category = widget.expense.category;
    _date = widget.expense.expenseDate;
    _descCtrl = TextEditingController(text: widget.expense.description);
  }

  @override
  void dispose() {
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ops = context.read<OperationsProvider>();
      final sync = context.read<SyncProvider>();
      await ops.updateExpenseMetadata(
        businessId: widget.businessId,
        expenseId: widget.expense.id,
        category: _category,
        expenseDate: _date,
        description: _descCtrl.text.trim(),
      );
      await sync.refresh(widget.businessId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to update expense: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = SeedAccounts.defaultExpenseCategories.contains(_category)
        ? SeedAccounts.defaultExpenseCategories
        : [...SeedAccounts.defaultExpenseCategories, _category];
    return AlertDialog(
      title: Text('Edit ${widget.expense.referenceNumber}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Amount & payment method are locked to preserve ledger reconciliation. Use Void / Reverse to cancel this expense.',
              style: TextStyle(fontSize: 11),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: cats
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) setState(() => _category = v);
                    },
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _saving
                  ? null
                  : () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null && mounted) {
                        setState(() => _date = picked);
                      }
                    },
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text('Date: ${AppFormatters.date(_date)}'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _descCtrl,
              enabled: !_saving,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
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
              : const Text('Save Changes'),
        ),
      ],
    );
  }
}

class _VoidExpenseDialog extends StatefulWidget {
  const _VoidExpenseDialog({required this.businessId, required this.expense});
  final String businessId;
  final Expense expense;

  @override
  State<_VoidExpenseDialog> createState() => _VoidExpenseDialogState();
}

class _VoidExpenseDialogState extends State<_VoidExpenseDialog> {
  final _reasonCtrl = TextEditingController();
  final String _idempotencyKey = IdGenerator.newId();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ops = context.read<OperationsProvider>();
      final sync = context.read<SyncProvider>();
      await ops.voidExpense(
        businessId: widget.businessId,
        expenseId: widget.expense.id,
        reason: _reasonCtrl.text.trim(),
        idempotencyKey: _idempotencyKey,
      );
      await sync.refresh(widget.businessId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to void expense: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Void ${widget.expense.referenceNumber}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This posts a reversing journal entry and cash/bank receipt while keeping the original audit history intact.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reasonCtrl,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'Reason (Optional)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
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
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
          onPressed: _saving ? null : _confirm,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Void Expense'),
        ),
      ],
    );
  }
}
