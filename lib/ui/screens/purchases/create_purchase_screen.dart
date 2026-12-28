import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../data/repositories/transaction_repository.dart';
import '../../../domain/models/party.dart';
import '../../../domain/models/product.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/sync_provider.dart';

class _PurchaseDraft {
  _PurchaseDraft({
    required this.product,
    required this.qtyCtrl,
    required this.costCtrl,
  });
  final Product product;
  final TextEditingController qtyCtrl;
  final TextEditingController costCtrl;

  double get qty => double.tryParse(qtyCtrl.text.trim()) ?? 0;
  double get cost => double.tryParse(costCtrl.text.trim()) ?? 0;
  double get total => qty * cost;

  void dispose() {
    qtyCtrl.dispose();
    costCtrl.dispose();
  }
}

class CreatePurchaseScreen extends StatefulWidget {
  const CreatePurchaseScreen({super.key});

  @override
  State<CreatePurchaseScreen> createState() => _CreatePurchaseScreenState();
}

class _CreatePurchaseScreenState extends State<CreatePurchaseScreen> {
  final List<_PurchaseDraft> _lines = [];
  Supplier? _selectedSupplier;
  String _paymentMethod = 'cash';
  final _refCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '0');
  final _taxCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  DateTime? _dueDate;
  final String _idempotencyKey = IdGenerator.newId();
  bool _customPaid = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _refCtrl.dispose();
    _discountCtrl.dispose();
    _taxCtrl.dispose();
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double get _subtotal => _lines.fold(0, (s, l) => s + l.total);
  double get _discount => double.tryParse(_discountCtrl.text.trim()) ?? 0;
  double get _tax => double.tryParse(_taxCtrl.text.trim()) ?? 0;
  double get _grandTotal => (_subtotal - _discount).clamp(0, double.infinity) + _tax;

  void _syncPaid() {
    if (_paymentMethod == 'credit') {
      _paidCtrl.text = '0';
    } else if (!_customPaid) {
      _paidCtrl.text = _grandTotal.toStringAsFixed(2);
    }
  }

  Future<void> _addProduct() async {
    final products = context.read<InventoryProvider>().products;
    final picked = await showModalBottomSheet<Product>(
      context: context,
      builder: (ctx) => ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: products.length,
        itemBuilder: (_, i) {
          final p = products[i];
          return ListTile(
            title: Text(p.name),
            subtitle: Text('Current stock: ${AppFormatters.number(p.saleableQty)} ${p.unit}'),
            onTap: () => Navigator.pop(ctx, p),
          );
        },
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final idx = _lines.indexWhere((l) => l.product.id == picked.id);
      if (idx >= 0) {
        final nextQty = _lines[idx].qty + 1;
        _lines[idx].qtyCtrl.text =
            nextQty % 1 == 0 ? nextQty.toInt().toString() : nextQty.toString();
      } else {
        _lines.add(_PurchaseDraft(
          product: picked,
          qtyCtrl: TextEditingController(text: '10'),
          costCtrl: TextEditingController(text: picked.purchaseCost.toString()),
        ));
      }
      _syncPaid();
    });
    if (_lines.any((l) => l.product.id == picked.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 1200),
          content: Text('Updated "${picked.name}" in purchase list.'),
        ),
      );
    }
  }

  Future<void> _save() async {
    final validLines = _lines.where((l) => l.qty > 0).toList();
    if (validLines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one product with quantity > 0.')),
      );
      return;
    }
    final paid = _paymentMethod == 'credit'
        ? (double.tryParse(_paidCtrl.text.trim()) ?? 0)
        : (_customPaid
            ? (double.tryParse(_paidCtrl.text.trim()) ?? _grandTotal)
            : _grandTotal);

    if ((_grandTotal - paid) > 0.01 && _selectedSupplier == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select a supplier for credit or partial purchases.'),
        ),
      );
      return;
    }

    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;

    setState(() => _saving = true);
    try {
      final inv = context.read<InventoryProvider>();
      final parties = context.read<PartyProvider>();
      final sync = context.read<SyncProvider>();
      final pur = await context.read<OperationsProvider>().recordPurchase(
            businessId: bizId,
            supplierId: _selectedSupplier?.id,
            supplierName: _selectedSupplier?.name ?? 'General Supplier',
            customReference: _refCtrl.text.trim(),
            purchaseDate: DateTime.now(),
            items: validLines
                .map((l) => PurchaseLineDraft(
                      productId: l.product.id,
                      productName: l.product.name,
                      quantity: l.qty,
                      unit: l.product.unit,
                      unitCost: l.cost,
                    ))
                .toList(),
            discountAmount: _discount,
            taxAmount: _tax,
            paidAmount: paid,
            paymentMethod: _paymentMethod,
            notes: _notesCtrl.text.trim(),
            dueDate: _dueDate,
            idempotencyKey: _idempotencyKey,
          );
      await inv.load(bizId);
      await parties.load(bizId);
      await sync.refresh(bizId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Purchase ${pur.referenceNumber} recorded.')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = context.watch<PartyProvider>().suppliers;
    final cur = context.watch<BusinessProvider>().currency;

    return Scaffold(
      appBar: AppBar(title: const Text('Bulk Purchase')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              children: [
                DropdownButtonFormField<Supplier?>(
                  initialValue: _selectedSupplier,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Supplier'),
                  items: [
                    const DropdownMenuItem<Supplier?>(
                      value: null,
                      child: Text('General Supplier'),
                    ),
                    ...suppliers.map(
                      (s) => DropdownMenuItem<Supplier?>(value: s, child: Text(s.name)),
                    ),
                  ],
                  onChanged: (v) => setState(() => _selectedSupplier = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _refCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Supplier Invoice / Ref # (Optional)',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Products', style: TextStyle(fontWeight: FontWeight.w700)),
                    TextButton.icon(
                      onPressed: _addProduct,
                      icon: const Icon(Icons.add_circle_outline),
                      label: const Text('Add Item'),
                    ),
                  ],
                ),
                if (_lines.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: Text('No items added yet.')),
                  )
                else
                  ..._lines.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final line = entry.value;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  line.product.name,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18),
                                onPressed: () => setState(() {
                                  line.dispose();
                                  _lines.removeAt(idx);
                                  _syncPaid();
                                }),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: line.qtyCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: 'Qty (${line.product.unit})',
                                  ),
                                  onChanged: (_) => setState(_syncPaid),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: line.costCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  decoration: const InputDecoration(labelText: 'Unit Cost'),
                                  onChanged: (_) => setState(_syncPaid),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _discountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Discount'),
                        onChanged: (_) => setState(_syncPaid),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _taxCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Tax Amount'),
                        onChanged: (_) => setState(_syncPaid),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _paymentMethod,
                  decoration: const InputDecoration(labelText: 'Payment Method'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'bank', child: Text('Bank Transfer')),
                    DropdownMenuItem(value: 'upi', child: Text('UPI')),
                    DropdownMenuItem(value: 'credit', child: Text('Credit (Pay Later)')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _paymentMethod = v;
                        _customPaid = false;
                        _syncPaid();
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _paidCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount Paid'),
                  onChanged: (_) => setState(() => _customPaid = true),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final now = DateTime.now();
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _dueDate ?? now.add(const Duration(days: 7)),
                            firstDate: DateTime(now.year - 1),
                            lastDate: now.add(const Duration(days: 730)),
                          );
                          if (picked != null && mounted) {
                            setState(() => _dueDate = picked);
                          }
                        },
                        icon: const Icon(Icons.event_outlined, size: 18),
                        label: Text(
                          _dueDate == null
                              ? 'Due Date (Optional)'
                              : 'Due: ${AppFormatters.date(_dueDate!)}',
                        ),
                      ),
                    ),
                    if (_dueDate != null)
                      IconButton(
                        tooltip: 'Clear due date',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() => _dueDate = null),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Total Purchase', style: TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      AppFormatters.currency(_grandTotal, currencyCode: cur),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          LoadingButton(
            label: 'Save Purchase',
            icon: Icons.check_circle_outline,
            isLoading: _saving,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}
