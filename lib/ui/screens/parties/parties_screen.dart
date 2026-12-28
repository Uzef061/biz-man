import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/search_filter_bar.dart';
import '../../../domain/models/party.dart';
import '../../providers/business_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/sync_provider.dart';
import 'party_detail_screen.dart';

class PartiesScreen extends StatefulWidget {
  const PartiesScreen({super.key});

  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _searchCtrl = TextEditingController();
  String _filter = 'All';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _showPartyDialog({required bool isCustomer}) async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PartyFormDialog(
        businessId: bizId,
        isCustomer: isCustomer,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isCustomer ? 'Customer saved.' : 'Supplier saved.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final parties = context.watch<PartyProvider>();
    final ops = context.watch<OperationsProvider>();
    final cur = context.watch<BusinessProvider>().currency;
    final q = _searchCtrl.text.trim().toLowerCase();

    final overdueCustomerIds = ops.sales
        .where((s) => s.isOverdue && s.customerId != null)
        .map((s) => s.customerId!)
        .toSet();
    final overdueSupplierIds = ops.purchases
        .where((p) => p.isOverdue && p.supplierId != null)
        .map((p) => p.supplierId!)
        .toSet();

    final customers = parties.customers.where((c) {
      if (_filter == 'Due' && c.balanceDue <= 0.005) return false;
      if (_filter == 'Overdue' && !overdueCustomerIds.contains(c.id)) return false;
      return q.isEmpty ||
          c.name.toLowerCase().contains(q) ||
          c.phone.contains(q);
    }).toList();
    final suppliers = parties.suppliers.where((s) {
      if (_filter == 'Due' && s.balanceDue <= 0.005) return false;
      if (_filter == 'Overdue' && !overdueSupplierIds.contains(s.id)) return false;
      return q.isEmpty ||
          s.name.toLowerCase().contains(q) ||
          s.phone.contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          TabBar(
            controller: _tabCtrl,
            tabs: [
              Tab(text: 'Customers (${parties.customers.length})'),
              Tab(text: 'Suppliers (${parties.suppliers.length})'),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Column(
              children: [
                SearchFilterBar(
                  controller: _searchCtrl,
                  hintText: 'Search name or phone...',
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final f in ['All', 'Due', 'Overdue']) ...[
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
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                customers.isEmpty
                    ? EmptyState(
                        icon: Icons.people_outline,
                        title: 'No customers yet',
                        subtitle: 'Track credit sales, receipts, and customer ledgers.',
                        actionLabel: 'Add Customer',
                        onAction: () => _showPartyDialog(isCustomer: true),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                        itemCount: customers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final c = customers[i];
                          return AppCard(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => PartyDetailScreen(
                                  partyType: 'customer',
                                  partyId: c.id,
                                ),
                              ),
                            ),
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: AppColors.primarySoft,
                                child: Text(
                                  c.name.isNotEmpty ? c.name[0].toUpperCase() : 'C',
                                  style: const TextStyle(color: AppColors.primaryDark),
                                ),
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                  if (overdueCustomerIds.contains(c.id))
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.error.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'OVERDUE',
                                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.error),
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Text(c.phone.isEmpty ? 'No phone' : c.phone),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    AppFormatters.currency(c.balanceDue, currencyCode: cur),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: c.balanceDue > 0 ? AppColors.warning : AppColors.success,
                                    ),
                                  ),
                                  Text(
                                    c.balanceDue > 0 ? 'To Receive' : 'Settled',
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                suppliers.isEmpty
                    ? EmptyState(
                        icon: Icons.local_shipping_outlined,
                        title: 'No suppliers yet',
                        subtitle: 'Track bulk purchases, payables, and supplier ledgers.',
                        actionLabel: 'Add Supplier',
                        onAction: () => _showPartyDialog(isCustomer: false),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                        itemCount: suppliers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final s = suppliers[i];
                          return AppCard(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => PartyDetailScreen(
                                  partyType: 'supplier',
                                  partyId: s.id,
                                ),
                              ),
                            ),
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: AppColors.infoSoft,
                                child: Text(
                                  s.name.isNotEmpty ? s.name[0].toUpperCase() : 'S',
                                  style: const TextStyle(color: AppColors.info),
                                ),
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                  if (overdueSupplierIds.contains(s.id))
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.error.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'OVERDUE',
                                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.error),
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Text(s.phone.isEmpty ? 'No phone' : s.phone),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    AppFormatters.currency(s.balanceDue, currencyCode: cur),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: s.balanceDue > 0 ? AppColors.error : AppColors.success,
                                    ),
                                  ),
                                  Text(
                                    s.balanceDue > 0 ? 'To Pay' : 'Settled',
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showPartyDialog(isCustomer: _tabCtrl.index == 0),
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Add Party'),
      ),
    );
  }
}

class PartyFormDialog extends StatefulWidget {
  const PartyFormDialog({
    super.key,
    required this.businessId,
    required this.isCustomer,
    this.existingCustomer,
    this.existingSupplier,
  });

  final String businessId;
  final bool isCustomer;
  final Customer? existingCustomer;
  final Supplier? existingSupplier;

  @override
  State<PartyFormDialog> createState() => _PartyFormDialogState();
}

class _PartyFormDialogState extends State<PartyFormDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _notesCtrl;
  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.existingCustomer != null || widget.existingSupplier != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existingCustomer?.name ?? widget.existingSupplier?.name ?? '',
    );
    _phoneCtrl = TextEditingController(
      text: widget.existingCustomer?.phone ?? widget.existingSupplier?.phone ?? '',
    );
    _addressCtrl = TextEditingController(
      text: widget.existingCustomer?.address ?? widget.existingSupplier?.address ?? '',
    );
    _emailCtrl = TextEditingController(
      text: widget.existingCustomer?.email ?? widget.existingSupplier?.email ?? '',
    );
    _notesCtrl = TextEditingController(
      text: widget.existingCustomer?.notes ?? widget.existingSupplier?.notes ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _emailCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Name is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final prov = context.read<PartyProvider>();
      final sync = context.read<SyncProvider>();
      if (widget.isCustomer) {
        await prov.saveCustomer(
          id: widget.existingCustomer?.id,
          businessId: widget.businessId,
          name: _nameCtrl.text,
          phone: _phoneCtrl.text,
          address: _addressCtrl.text,
          email: _emailCtrl.text,
          notes: _notesCtrl.text,
        );
      } else {
        await prov.saveSupplier(
          id: widget.existingSupplier?.id,
          businessId: widget.businessId,
          name: _nameCtrl.text,
          phone: _phoneCtrl.text,
          address: _addressCtrl.text,
          email: _emailCtrl.text,
          notes: _notesCtrl.text,
        );
      }
      await sync.refresh(widget.businessId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isEdit
        ? (widget.isCustomer ? 'Edit Customer' : 'Edit Supplier')
        : (widget.isCustomer ? 'Add Customer' : 'Add Supplier');
    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'Name *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              enabled: !_saving,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone Number'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _addressCtrl,
              enabled: !_saving,
              decoration: const InputDecoration(labelText: 'Address'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _emailCtrl,
              enabled: !_saving,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email (Optional)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              enabled: !_saving,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Notes (Optional)'),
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
