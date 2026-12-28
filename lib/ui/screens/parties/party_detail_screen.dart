import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../domain/models/accounting.dart';
import '../../../domain/models/party.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/sync_provider.dart';
import 'parties_screen.dart';

class PartyDetailScreen extends StatefulWidget {
  const PartyDetailScreen({
    super.key,
    required this.partyType, // customer | supplier
    required this.partyId,
  });

  final String partyType;
  final String partyId;

  @override
  State<PartyDetailScreen> createState() => _PartyDetailScreenState();
}

class _PartyDetailScreenState extends State<PartyDetailScreen> {
  List<LedgerEntry> _ledger = [];
  bool _loading = true;

  bool get isCustomer => widget.partyType == 'customer';

  @override
  void initState() {
    super.initState();
    _loadLedger();
  }

  Future<void> _loadLedger() async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final list = await context.read<PartyProvider>().getPartyLedger(
          businessId: bizId,
          partyType: widget.partyType,
          partyId: widget.partyId,
        );
    if (mounted) {
      setState(() {
        _ledger = list;
        _loading = false;
      });
    }
  }

  Future<void> _recordPayment(double currentDue) async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RecordPaymentDialog(
        businessId: bizId,
        partyId: widget.partyId,
        isCustomer: isCustomer,
        initialAmount: currentDue,
      ),
    );
    if (saved == true && mounted) {
      await _loadLedger();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isCustomer ? 'Receipt voucher posted.' : 'Payment voucher posted.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _editProfile(Customer? customer, Supplier? supplier) async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PartyFormDialog(
        businessId: bizId,
        isCustomer: isCustomer,
        existingCustomer: customer,
        existingSupplier: supplier,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isCustomer ? 'Customer profile updated.' : 'Supplier profile updated.'),
        ),
      );
    }
  }

  Future<void> _confirmDelete(String name) async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $name?'),
        content: const Text(
          'Deletion is only permitted when no sales, purchases, payments, or ledger entries exist for this party.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final prov = context.read<PartyProvider>();
      final sync = context.read<SyncProvider>();
      if (isCustomer) {
        await prov.deleteCustomerIfUnused(bizId, widget.partyId);
      } else {
        await prov.deleteSupplierIfUnused(bizId, widget.partyId);
      }
      await sync.refresh(bizId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$name deleted.')),
        );
        Navigator.pop(context);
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
    final parties = context.watch<PartyProvider>();
    final cur = context.watch<BusinessProvider>().currency;

    final Customer? customer = isCustomer
        ? parties.customers.cast<Customer?>().firstWhere(
              (c) => c?.id == widget.partyId,
              orElse: () => null,
            )
        : null;
    final Supplier? supplier = !isCustomer
        ? parties.suppliers.cast<Supplier?>().firstWhere(
              (s) => s?.id == widget.partyId,
              orElse: () => null,
            )
        : null;

    final name = customer?.name ?? supplier?.name ?? 'Party';
    final phone = customer?.phone ?? supplier?.phone ?? '';
    final address = customer?.address ?? supplier?.address ?? '';
    final email = customer?.email ?? supplier?.email ?? '';
    final notes = customer?.notes ?? supplier?.notes ?? '';
    final storeCredit = customer?.storeCredit ?? 0;
    final total = customer?.totalPurchases ?? supplier?.totalPurchases ?? 0;
    final paid = customer?.totalPaid ?? supplier?.totalPaid ?? 0;
    final due = customer?.balanceDue ?? supplier?.balanceDue ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          if (customer != null || supplier != null) ...[
            IconButton(
              tooltip: 'Edit Profile',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _editProfile(customer, supplier),
            ),
            IconButton(
              tooltip: 'Delete Party',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _confirmDelete(name),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (phone.isNotEmpty) Text('Phone: $phone'),
                if (email.isNotEmpty) Text('Email: $email'),
                if (address.isNotEmpty) Text('Address: $address'),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('Notes: $notes', style: const TextStyle(fontSize: 12)),
                ],
                if (isCustomer && storeCredit > 0.005) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Store Credit Available: ${AppFormatters.currency(storeCredit, currencyCode: cur)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ],
                const Divider(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: _Stat(
                        isCustomer ? 'Total Sales' : 'Total Purchases',
                        AppFormatters.currency(total, currencyCode: cur),
                      ),
                    ),
                    Expanded(
                      child: _Stat(
                        'Paid',
                        AppFormatters.currency(paid, currencyCode: cur),
                      ),
                    ),
                    Expanded(
                      child: _Stat(
                        'Balance Due',
                        AppFormatters.currency(due, currencyCode: cur),
                        color: due > 0 ? AppColors.warning : AppColors.success,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => _recordPayment(due),
                    icon: const Icon(Icons.payments_outlined),
                    label: Text(
                      isCustomer ? 'Record Receipt' : 'Record Supplier Payment',
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SectionHeader(title: isCustomer ? 'Customer Ledger' : 'Supplier Ledger'),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
          else if (_ledger.isEmpty)
            const AppCard(child: Text('No ledger entries yet.'))
          else
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: _ledger.map((l) {
                  return ListTile(
                    dense: true,
                    title: Text(l.referenceNumber, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${AppFormatters.date(l.entryDate)} • ${l.description}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (l.debit > 0)
                          Text(
                            'DR ${AppFormatters.currency(l.debit, currencyCode: cur)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.info,
                            ),
                          ),
                        if (l.credit > 0)
                          Text(
                            'CR ${AppFormatters.currency(l.credit, currencyCode: cur)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.success,
                            ),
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

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {this.color});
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
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color),
        ),
      ],
    );
  }
}

class _RecordPaymentDialog extends StatefulWidget {
  const _RecordPaymentDialog({
    required this.businessId,
    required this.partyId,
    required this.isCustomer,
    required this.initialAmount,
  });

  final String businessId;
  final String partyId;
  final bool isCustomer;
  final double initialAmount;

  @override
  State<_RecordPaymentDialog> createState() => _RecordPaymentDialogState();
}

class _RecordPaymentDialogState extends State<_RecordPaymentDialog> {
  late final TextEditingController _amountCtrl;
  final _descCtrl = TextEditingController();
  final String _idempotencyKey = IdGenerator.newId();
  String _method = 'cash';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _amountCtrl = TextEditingController(
      text: widget.initialAmount > 0 ? widget.initialAmount.toStringAsFixed(2) : '',
    );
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
    if (amt <= 0) {
      setState(() => _error = 'Enter a positive payment amount.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final prov = context.read<PartyProvider>();
      final ops = context.read<OperationsProvider>();
      final sync = context.read<SyncProvider>();
      if (widget.isCustomer) {
        await prov.receiveCustomerPayment(
          businessId: widget.businessId,
          customerId: widget.partyId,
          amount: amt,
          paymentMethod: _method,
          paymentDate: DateTime.now(),
          description: _descCtrl.text.trim(),
          idempotencyKey: _idempotencyKey,
        );
      } else {
        await prov.makeSupplierPayment(
          businessId: widget.businessId,
          supplierId: widget.partyId,
          amount: amt,
          paymentMethod: _method,
          paymentDate: DateTime.now(),
          description: _descCtrl.text.trim(),
          idempotencyKey: _idempotencyKey,
        );
      }
      await ops.loadAll(widget.businessId);
      await sync.refresh(widget.businessId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isCustomer ? 'Receive Payment' : 'Make Payment'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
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
              decoration: const InputDecoration(labelText: 'Note (Optional)'),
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
