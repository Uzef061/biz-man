import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../domain/models/accounting.dart';
import '../../../domain/models/party.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';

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
    final amountCtrl = TextEditingController(
      text: currentDue > 0 ? currentDue.toStringAsFixed(2) : '',
    );
    final descCtrl = TextEditingController();
    String method = 'cash';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(isCustomer ? 'Receive Payment' : 'Make Payment'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Amount *'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Payment Method'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'bank', child: Text('Bank')),
                  DropdownMenuItem(value: 'upi', child: Text('UPI')),
                ],
                onChanged: (v) {
                  if (v != null) setD(() => method = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Note (Optional)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
    if (amt <= 0) return;

    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;

    final prov = context.read<PartyProvider>();
    final ops = context.read<OperationsProvider>();
    try {
      if (isCustomer) {
        await prov.receiveCustomerPayment(
          businessId: bizId,
          customerId: widget.partyId,
          amount: amt,
          paymentMethod: method,
          paymentDate: DateTime.now(),
          description: descCtrl.text.trim(),
        );
      } else {
        await prov.makeSupplierPayment(
          businessId: bizId,
          supplierId: widget.partyId,
          amount: amt,
          paymentMethod: method,
          paymentDate: DateTime.now(),
          description: descCtrl.text.trim(),
        );
      }
      await ops.loadAll(bizId);
      await _loadLedger();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isCustomer ? 'Receipt voucher posted.' : 'Payment voucher posted.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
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
    final total = customer?.totalPurchases ?? supplier?.totalPurchases ?? 0;
    final paid = customer?.totalPaid ?? supplier?.totalPaid ?? 0;
    final due = customer?.balanceDue ?? supplier?.balanceDue ?? 0;

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (phone.isNotEmpty) Text('Phone: $phone'),
                if (address.isNotEmpty) Text('Address: $address'),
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
