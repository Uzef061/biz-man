import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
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

class _CartLine {
  _CartLine({required this.product});
  final Product product;
  double quantity = 1;
  double discount = 0;
  double get total =>
      (product.sellingPrice * quantity - discount).clamp(0, double.infinity);
}

class CreateSaleScreen extends StatefulWidget {
  const CreateSaleScreen({super.key});

  @override
  State<CreateSaleScreen> createState() => _CreateSaleScreenState();
}

class _CreateSaleScreenState extends State<CreateSaleScreen> {
  final List<_CartLine> _cart = [];
  Customer? _selectedCustomer;
  String _paymentMethod = 'cash';
  final _discountCtrl = TextEditingController(text: '0');
  final _taxPercentCtrl = TextEditingController(text: '0');
  final _storeCreditCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final DateTime _saleDate = DateTime.now();
  DateTime? _dueDate;
  // Prevents accidental duplicate invoice submission on double-tap
  final String _idempotencyKey = IdGenerator.newId();
  bool _saving = false;
  bool _customPaid = false;

  @override
  void initState() {
    super.initState();
    final tax = context.read<BusinessProvider>().profile?.defaultTaxPercent ?? 0;
    _taxPercentCtrl.text = tax == 0 ? '0' : tax.toString();
  }

  @override
  void dispose() {
    _discountCtrl.dispose();
    _taxPercentCtrl.dispose();
    _storeCreditCtrl.dispose();
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double get _subtotal => _cart.fold(0, (s, l) => s + l.total);
  double get _discount => double.tryParse(_discountCtrl.text.trim()) ?? 0;
  double get _taxPct => double.tryParse(_taxPercentCtrl.text.trim()) ?? 0;
  double get _net => (_subtotal - _discount).clamp(0, double.infinity);
  double get _taxAmount => (_net * _taxPct / 100);
  double get _grandTotal => _net + _taxAmount;
  double get _availableStoreCredit => _selectedCustomer?.storeCredit ?? 0;
  double get _maxRedeemableCredit =>
      _availableStoreCredit < _grandTotal ? _availableStoreCredit : _grandTotal;
  double get _requestedStoreCredit =>
      double.tryParse(_storeCreditCtrl.text.trim()) ?? 0;
  double get _effectiveStoreCredit => _selectedCustomer == null
      ? 0
      : _requestedStoreCredit.clamp(0.0, _maxRedeemableCredit);
  double get _payableAfterCredit =>
      (_grandTotal - _effectiveStoreCredit).clamp(0.0, _grandTotal);

  void _syncPaidField() {
    if (_paymentMethod == 'credit') {
      _paidCtrl.text = '0';
      return;
    }
    if (!_customPaid) {
      _paidCtrl.text = _payableAfterCredit.toStringAsFixed(2);
    }
  }

  Future<void> _pickProduct() async {
    final products = context.read<InventoryProvider>().products;
    final cur = context.read<BusinessProvider>().currency;
    final searchCtrl = TextEditingController();

    final picked = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final list = products.where((p) {
            if (q.isEmpty) return true;
            return p.name.toLowerCase().contains(q) ||
                p.sku.toLowerCase().contains(q) ||
                p.barcode.toLowerCase().contains(q);
          }).toList();

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            builder: (ctx, scrollCtrl) => Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: searchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Search product or scan barcode...',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: list.isEmpty
                        ? const Center(child: Text('No products available.'))
                        : ListView.builder(
                            controller: scrollCtrl,
                            itemCount: list.length,
                            itemBuilder: (_, i) {
                              final p = list[i];
                              return ListTile(
                                title: Text(p.name),
                                subtitle: Text(
                                  'Stock: ${AppFormatters.number(p.saleableQty)} ${p.unit}',
                                ),
                                trailing: Text(
                                  AppFormatters.currency(
                                    p.sellingPrice,
                                    currencyCode: cur,
                                  ),
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                enabled: p.saleableQty > 0,
                                onTap: () => Navigator.pop(ctx, p),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (picked == null) return;
    setState(() {
      final idx = _cart.indexWhere((c) => c.product.id == picked.id);
      if (idx >= 0) {
        if (_cart[idx].quantity + 1 <= picked.saleableQty) {
          _cart[idx].quantity += 1;
        }
      } else {
        _cart.add(_CartLine(product: picked));
      }
      _syncPaidField();
    });
  }

  Future<void> _saveSale() async {
    if (_cart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one product.')),
      );
      return;
    }
    if (_requestedStoreCredit < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Store credit cannot be negative.')),
      );
      return;
    }
    if (_requestedStoreCredit > _availableStoreCredit + 0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Store credit exceeds available balance (${_availableStoreCredit.toStringAsFixed(2)}).',
          ),
        ),
      );
      return;
    }
    if (_requestedStoreCredit > _grandTotal + 0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Store credit cannot exceed invoice total.')),
      );
      return;
    }

    final paid = _paymentMethod == 'credit'
        ? (double.tryParse(_paidCtrl.text.trim()) ?? 0)
        : (_customPaid
            ? (double.tryParse(_paidCtrl.text.trim()) ?? _payableAfterCredit)
            : _payableAfterCredit);

    final due = (_payableAfterCredit - paid).clamp(0.0, _payableAfterCredit);
    if (due > 0.01 && _selectedCustomer == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select a customer for credit or partial payment sales.'),
        ),
      );
      return;
    }

    final biz = context.read<BusinessProvider>().profile;
    if (biz == null) return;

    setState(() => _saving = true);
    try {
      final inv = context.read<InventoryProvider>();
      final parties = context.read<PartyProvider>();
      final sync = context.read<SyncProvider>();
      final sale = await context.read<OperationsProvider>().recordSale(
            businessId: biz.id,
            invoicePrefix: biz.invoicePrefix,
            customerId: _selectedCustomer?.id,
            customerName: _selectedCustomer?.name ?? 'Walk-in Customer',
            saleDate: _saleDate,
            items: _cart
                .map((l) => SaleLineDraft(
                      productId: l.product.id,
                      productName: l.product.name,
                      quantity: l.quantity,
                      unit: l.product.unit,
                      unitPrice: l.product.sellingPrice,
                      unitCost: l.product.purchaseCost,
                      discount: l.discount,
                    ))
                .toList(),
            discountAmount: _discount,
            taxAmount: _taxAmount,
            storeCreditApplied: _effectiveStoreCredit,
            paidAmount: paid,
            paymentMethod: _paymentMethod,
            notes: _notesCtrl.text.trim(),
            dueDate: _dueDate,
            idempotencyKey: _idempotencyKey,
          );
      await inv.load(biz.id);
      await parties.load(biz.id);
      await sync.refresh(biz.id);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Invoice ${sale.invoiceNumber} created.')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final customers = context.watch<PartyProvider>().customers;
    final cur = context.watch<BusinessProvider>().currency;

    return Scaffold(
      appBar: AppBar(title: const Text('New Sale')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<Customer?>(
                  initialValue: _selectedCustomer,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Customer'),
                  items: [
                    const DropdownMenuItem<Customer?>(
                      value: null,
                      child: Text('Walk-in Customer'),
                    ),
                    ...customers.map(
                      (c) => DropdownMenuItem<Customer?>(
                        value: c,
                        child: Text(c.name),
                      ),
                    ),
                  ],
                  onChanged: (v) => setState(() {
                    _selectedCustomer = v;
                    _storeCreditCtrl.text = '0';
                    _customPaid = false;
                    _syncPaidField();
                  }),
                ),
                if (_selectedCustomer != null && _availableStoreCredit > 0.005) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Available Store Credit: ${AppFormatters.currency(_availableStoreCredit, currencyCode: cur)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryDark,
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () => setState(() {
                                _storeCreditCtrl.text = _maxRedeemableCredit.toStringAsFixed(2);
                                _customPaid = false;
                                _syncPaidField();
                              }),
                              child: const Text('Apply Max'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _storeCreditCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Redeem Store Credit',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {
                            _customPaid = false;
                            _syncPaidField();
                          }),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Items',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    TextButton.icon(
                      onPressed: _pickProduct,
                      icon: const Icon(Icons.add_circle_outline),
                      label: const Text('Add Product'),
                    ),
                  ],
                ),
                if (_cart.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Center(child: Text('No items added yet.')),
                  )
                else
                  ..._cart.asMap().entries.map((entry) {
                    final i = entry.key;
                    final line = entry.value;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(line.product.name,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        '${AppFormatters.currency(line.product.sellingPrice, currencyCode: cur)} / ${line.product.unit} '
                        '(Avail: ${AppFormatters.number(line.product.saleableQty)})',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline, size: 20),
                            onPressed: () => setState(() {
                              if (line.quantity > 1) {
                                line.quantity -= 1;
                              } else {
                                _cart.removeAt(i);
                              }
                              _syncPaidField();
                            }),
                          ),
                          Text(
                            AppFormatters.number(line.quantity),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline, size: 20),
                            onPressed: () => setState(() {
                              if (line.quantity + 1 <= line.product.saleableQty) {
                                line.quantity += 1;
                              }
                              _syncPaidField();
                            }),
                          ),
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
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Discount'),
                        onChanged: (_) => setState(_syncPaidField),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _taxPercentCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Tax %'),
                        onChanged: (_) => setState(_syncPaidField),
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
                        _syncPaidField();
                      });
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _paidCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: _paymentMethod == 'credit'
                        ? 'Advance Paid (Optional)'
                        : 'Amount Received',
                  ),
                  onChanged: (_) => setState(() => _customPaid = true),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _dueDate ?? _saleDate.add(const Duration(days: 7)),
                            firstDate: DateTime(_saleDate.year - 1),
                            lastDate: _saleDate.add(const Duration(days: 730)),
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
                TextField(
                  controller: _notesCtrl,
                  decoration: const InputDecoration(labelText: 'Notes (Optional)'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              children: [
                _SumRow('Subtotal', AppFormatters.currency(_subtotal, currencyCode: cur)),
                if (_discount > 0)
                  _SumRow('Discount', '-${AppFormatters.currency(_discount, currencyCode: cur)}'),
                if (_taxAmount > 0)
                  _SumRow('Tax', AppFormatters.currency(_taxAmount, currencyCode: cur)),
                const Divider(height: 16),
                _SumRow(
                  'Grand Total',
                  AppFormatters.currency(_grandTotal, currencyCode: cur),
                  bold: true,
                  color: AppColors.primaryDark,
                ),
                if (_effectiveStoreCredit > 0) ...[
                  _SumRow(
                    'Store Credit Applied',
                    '-${AppFormatters.currency(_effectiveStoreCredit, currencyCode: cur)}',
                    color: AppColors.primaryDark,
                  ),
                  _SumRow(
                    'Remaining Payable',
                    AppFormatters.currency(_payableAfterCredit, currencyCode: cur),
                    bold: true,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          LoadingButton(
            label: 'Complete Sale',
            icon: Icons.check_circle_outline,
            isLoading: _saving,
            onPressed: _saveSale,
          ),
        ],
      ),
    );
  }
}

class _SumRow extends StatelessWidget {
  const _SumRow(this.label, this.value, {this.bold = false, this.color});
  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
          Text(
            value,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              fontSize: bold ? 16 : 14,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
