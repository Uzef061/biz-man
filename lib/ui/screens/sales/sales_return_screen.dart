import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../data/repositories/transaction_repository.dart';
import '../../../domain/models/sale.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/sync_provider.dart';

class SalesReturnScreen extends StatefulWidget {
  const SalesReturnScreen({super.key, required this.sale});
  final Sale sale;

  @override
  State<SalesReturnScreen> createState() => _SalesReturnScreenState();
}

class _SalesReturnScreenState extends State<SalesReturnScreen> {
  final Map<String, double> _qtyByItem = {};
  final Map<String, bool> _damagedByItem = {};
  final _reasonCtrl = TextEditingController();
  final String _idempotencyKey = IdGenerator.newId();
  String _refundMethod = 'cash';
  bool _saving = false;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  ReturnAllocation get _preview {
    double selectedGross = 0;
    for (final item in widget.sale.items) {
      final qty = _qtyByItem[item.id] ?? 0;
      if (qty <= 0) continue;
      final unit = item.quantity > 0 ? item.lineTotal / item.quantity : item.unitPrice;
      selectedGross += qty * unit;
    }
    final isFinal = widget.sale.items.every((item) {
      final returning = _qtyByItem[item.id] ?? 0;
      return (item.returnableQty - returning) <= 0.0001;
    });
    return ReturnAllocation.compute(
      invoiceSubtotal: widget.sale.subtotal,
      invoiceDiscount: widget.sale.discountAmount,
      invoiceTax: widget.sale.taxAmount,
      selectedGross: selectedGross,
      alreadyReturnedNet: 0,
      alreadyReturnedTax: 0,
      isFinalReturn: isFinal && widget.sale.items.every((i) => i.returnedQty == 0),
    );
  }

  Future<void> _submit() async {
    if (_saving) return;
    final lines = <SalesReturnLineDraft>[];
    for (final item in widget.sale.items) {
      final qty = _qtyByItem[item.id] ?? 0;
      if (qty <= 0) continue;
      lines.add(SalesReturnLineDraft(
        saleItemId: item.id,
        productId: item.productId,
        productName: item.productName,
        quantity: qty,
        unitPrice: item.unitPrice,
        unitCost: item.unitCost,
        isDamaged: _damagedByItem[item.id] ?? false,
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
      final ret = await context.read<OperationsProvider>().recordSalesReturn(
            businessId: widget.sale.businessId,
            originalSale: widget.sale,
            items: lines,
            refundMethod: _refundMethod,
            reason: _reasonCtrl.text.trim(),
            idempotencyKey: _idempotencyKey,
          );
      await inv.load(widget.sale.businessId);
      await parties.load(widget.sale.businessId);
      await sync.refresh(widget.sale.businessId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Credit note ${ret.creditNoteNumber} created.')),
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
      appBar: AppBar(title: Text('Return • ${widget.sale.invoiceNumber}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select items to return (original invoice stays intact)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                ...widget.sale.items.where((i) => i.returnableQty > 0).map((item) {
                  final selectedQty = _qtyByItem[item.id] ?? 0;
                  final isDamaged = _damagedByItem[item.id] ?? false;
                  return Column(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.productName),
                        subtitle: Text(
                          'Returnable: ${AppFormatters.number(item.returnableQty)} ${item.unit} • '
                          '${AppFormatters.currency(item.unitPrice, currencyCode: cur)}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () => setState(() {
                                if (selectedQty > 0) {
                                  _qtyByItem[item.id] = selectedQty - 1;
                                }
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
                      ),
                      if (selectedQty > 0)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: isDamaged,
                          onChanged: (v) =>
                              setState(() => _damagedByItem[item.id] = v ?? false),
                          title: const Text(
                            'Mark as damaged (do not return to saleable stock)',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      const Divider(),
                    ],
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _refundMethod,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Refund Method'),
                  items: [
                    const DropdownMenuItem(value: 'cash', child: Text('Cash Refund')),
                    const DropdownMenuItem(value: 'bank', child: Text('Bank Refund')),
                    const DropdownMenuItem(value: 'store_credit', child: Text('Store Credit')),
                    if (widget.sale.customerId != null)
                      const DropdownMenuItem(
                        value: 'due_adjustment',
                        child: Text('Adjust Against Customer Dues'),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _refundMethod = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _reasonCtrl,
                  decoration: const InputDecoration(labelText: 'Return Reason'),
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
                    const Text('Credit Note Total', style: TextStyle(fontWeight: FontWeight.w700)),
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
            label: 'Create Credit Note',
            isLoading: _saving,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
