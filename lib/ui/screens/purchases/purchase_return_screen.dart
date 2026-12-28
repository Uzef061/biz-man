import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../data/repositories/transaction_repository.dart';
import '../../../domain/models/purchase.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/sync_provider.dart';

class PurchaseReturnScreen extends StatefulWidget {
  const PurchaseReturnScreen({super.key, required this.purchase});
  final Purchase purchase;

  @override
  State<PurchaseReturnScreen> createState() => _PurchaseReturnScreenState();
}

class _PurchaseReturnScreenState extends State<PurchaseReturnScreen> {
  final Map<String, double> _qtyByItem = {};
  final _reasonCtrl = TextEditingController();
  final String _idempotencyKey = IdGenerator.newId();
  String _refundMethod = 'due_adjustment';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.purchase.supplierId == null) {
      _refundMethod = 'cash';
    }
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  ReturnAllocation get _preview {
    double selectedGross = 0;
    for (final item in widget.purchase.items) {
      final qty = _qtyByItem[item.id] ?? 0;
      if (qty <= 0) continue;
      final unit = item.quantity > 0 ? item.lineTotal / item.quantity : item.unitCost;
      selectedGross += qty * unit;
    }
    final isFinal = widget.purchase.items.every((item) {
      final returning = _qtyByItem[item.id] ?? 0;
      return (item.returnableQty - returning) <= 0.0001;
    });
    return ReturnAllocation.compute(
      invoiceSubtotal: widget.purchase.subtotal,
      invoiceDiscount: widget.purchase.discountAmount,
      invoiceTax: widget.purchase.taxAmount,
      selectedGross: selectedGross,
      alreadyReturnedNet: 0,
      alreadyReturnedTax: 0,
      isFinalReturn: isFinal && widget.purchase.items.every((i) => i.returnedQty == 0),
    );
  }

  Future<void> _submit() async {
    if (_saving) return;
    final lines = <PurchaseReturnLineDraft>[];
    for (final item in widget.purchase.items) {
      final qty = _qtyByItem[item.id] ?? 0;
      if (qty <= 0) continue;
      lines.add(PurchaseReturnLineDraft(
        purchaseItemId: item.id,
        productId: item.productId,
        productName: item.productName,
        quantity: qty,
        unitCost: item.unitCost,
        reason: _reasonCtrl.text.trim(),
      ));
    }
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one item quantity to return.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final inv = context.read<InventoryProvider>();
      final parties = context.read<PartyProvider>();
      final sync = context.read<SyncProvider>();
      final ret = await context.read<OperationsProvider>().recordPurchaseReturn(
            businessId: widget.purchase.businessId,
            originalPurchase: widget.purchase,
            items: lines,
            refundMethod: _refundMethod,
            reason: _reasonCtrl.text.trim(),
            idempotencyKey: _idempotencyKey,
          );
      await inv.load(widget.purchase.businessId);
      await parties.load(widget.purchase.businessId);
      await sync.refresh(widget.purchase.businessId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Debit note ${ret.debitNoteNumber} created.')),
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
    final cur = context.watch<BusinessProvider>().currency;
    return Scaffold(
      appBar: AppBar(title: Text('Return • ${widget.purchase.referenceNumber}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              children: widget.purchase.items.where((i) => i.returnableQty > 0).map((item) {
                final selectedQty = _qtyByItem[item.id] ?? 0;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.productName),
                  subtitle: Text(
                    'Returnable: ${AppFormatters.number(item.returnableQty)} ${item.unit} • '
                    '${AppFormatters.currency(item.unitCost, currencyCode: cur)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => setState(() {
                          if (selectedQty > 0) _qtyByItem[item.id] = selectedQty - 1;
                        }),
                      ),
                      Text(AppFormatters.number(selectedQty)),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: () => setState(() {
                          if (selectedQty < item.returnableQty) {
                            _qtyByItem[item.id] = selectedQty + 1;
                          }
                        }),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _refundMethod,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Settlement'),
                  items: [
                    if (widget.purchase.supplierId != null)
                      const DropdownMenuItem(
                        value: 'due_adjustment',
                        child: Text('Adjust Against Supplier Payable'),
                      ),
                    const DropdownMenuItem(value: 'cash', child: Text('Cash Refund')),
                    const DropdownMenuItem(value: 'bank', child: Text('Bank Refund')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _refundMethod = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _reasonCtrl,
                  decoration: const InputDecoration(labelText: 'Reason'),
                ),
                const SizedBox(height: 12),
                if (_preview.discountShare > 0)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Pro-rata Discount'),
                      Text('-${AppFormatters.currency(_preview.discountShare, currencyCode: cur)}'),
                    ],
                  ),
                if (_preview.taxAmount > 0)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Pro-rata Tax Reversal'),
                      Text(AppFormatters.currency(_preview.taxAmount, currencyCode: cur)),
                    ],
                  ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Debit Note Total', style: TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      AppFormatters.currency(_preview.totalRefund, currencyCode: cur),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          LoadingButton(
            label: 'Create Debit Note',
            isLoading: _saving,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
