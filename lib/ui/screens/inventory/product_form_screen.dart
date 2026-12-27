import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../domain/models/product.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';

class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({super.key, this.existing});
  final Product? existing;

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '0');
  final _damagedCtrl = TextEditingController(text: '0');
  final _minCtrl = TextEditingController(text: '5');
  final _notesCtrl = TextEditingController();

  String _category = 'General';
  String _unit = 'pcs';
  String? _imagePath;
  bool _saving = false;

  bool get isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final biz = context.read<BusinessProvider>();
    if (biz.categories.isNotEmpty) _category = biz.categories.first.name;
    if (biz.units.isNotEmpty) _unit = biz.units.first.name;

    final p = widget.existing;
    if (p != null) {
      _nameCtrl.text = p.name;
      _skuCtrl.text = p.sku;
      _barcodeCtrl.text = p.barcode;
      _costCtrl.text = p.purchaseCost.toString();
      _priceCtrl.text = p.sellingPrice.toString();
      _qtyCtrl.text = p.saleableQty.toString();
      _damagedCtrl.text = p.damagedQty.toString();
      _minCtrl.text = p.minStockLevel.toString();
      _notesCtrl.text = p.notes;
      _category = p.category;
      _unit = p.unit;
      _imagePath = p.imagePath;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _barcodeCtrl.dispose();
    _costCtrl.dispose();
    _priceCtrl.dispose();
    _qtyCtrl.dispose();
    _damagedCtrl.dispose();
    _minCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        imageQuality: 75,
      );
      if (picked != null) {
        setState(() => _imagePath = picked.path);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not pick image: $e')),
        );
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;

    setState(() => _saving = true);
    try {
      final inv = context.read<InventoryProvider>();
      final ops = context.read<OperationsProvider>();

      if (isEditing) {
        await inv.updateProduct(
          widget.existing!.copyWith(
            name: _nameCtrl.text.trim(),
            sku: _skuCtrl.text.trim(),
            barcode: _barcodeCtrl.text.trim(),
            category: _category,
            unit: _unit,
            imagePath: _imagePath,
            purchaseCost: double.tryParse(_costCtrl.text.trim()) ?? 0,
            sellingPrice: double.tryParse(_priceCtrl.text.trim()) ?? 0,
            minStockLevel: double.tryParse(_minCtrl.text.trim()) ?? 5,
            notes: _notesCtrl.text.trim(),
          ),
        );
      } else {
        await inv.addProduct(
          businessId: bizId,
          name: _nameCtrl.text.trim(),
          sku: _skuCtrl.text.trim(),
          barcode: _barcodeCtrl.text.trim(),
          category: _category,
          unit: _unit,
          imagePath: _imagePath,
          purchaseCost: double.tryParse(_costCtrl.text.trim()) ?? 0,
          sellingPrice: double.tryParse(_priceCtrl.text.trim()) ?? 0,
          openingQty: double.tryParse(_qtyCtrl.text.trim()) ?? 0,
          damagedQty: double.tryParse(_damagedCtrl.text.trim()) ?? 0,
          minStockLevel: double.tryParse(_minCtrl.text.trim()) ?? 5,
          notes: _notesCtrl.text.trim(),
        );
      }
      await ops.loadAll(bizId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEditing ? 'Product updated.' : 'Product added.'),
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final biz = context.watch<BusinessProvider>();
    final categories = {
      ...biz.categories.map((c) => c.name),
      _category,
    }.toList();
    final units = {
      ...biz.units.map((u) => u.name),
      _unit,
    }.toList();

    return Scaffold(
      appBar: AppBar(title: Text(isEditing ? 'Edit Product' : 'Add Product')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: GestureDetector(
                onTap: _pickImage,
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.primaryLight),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _imagePath != null && File(_imagePath!).existsSync()
                      ? Image.file(File(_imagePath!), fit: BoxFit.cover)
                      : const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_a_photo_outlined,
                                color: AppColors.primaryDark),
                            SizedBox(height: 4),
                            Text('Photo', style: TextStyle(fontSize: 11)),
                          ],
                        ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                children: [
                  TextFormField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Product Name *'),
                    validator: (v) => AppValidators.required(v, field: 'Product name'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _skuCtrl,
                          decoration: const InputDecoration(labelText: 'SKU / Code'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _barcodeCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Barcode',
                            suffixIcon: Icon(Icons.qr_code_2_outlined, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _category,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Category'),
                          items: categories
                              .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _category = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _unit,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Unit'),
                          items: units
                              .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _unit = v);
                          },
                        ),
                      ),
                    ],
                  ),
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
                        child: TextFormField(
                          controller: _costCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Purchase Cost *',
                          ),
                          validator: (v) =>
                              AppValidators.nonNegativeNumber(v, field: 'cost'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _priceCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Selling Price *',
                          ),
                          validator: (v) =>
                              AppValidators.positiveNumber(v, field: 'selling price'),
                        ),
                      ),
                    ],
                  ),
                  if (!isEditing) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _qtyCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Opening Saleable Qty',
                            ),
                            validator: (v) =>
                                AppValidators.nonNegativeNumber(v, field: 'qty'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _damagedCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Damaged Qty',
                            ),
                            validator: (v) =>
                                AppValidators.nonNegativeNumber(v, field: 'damaged qty'),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _minCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Minimum Stock Alert Level',
                    ),
                    validator: (v) =>
                        AppValidators.nonNegativeNumber(v, field: 'minimum level'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes (Optional)'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            LoadingButton(
              label: isEditing ? 'Update Product' : 'Save Product',
              icon: Icons.check,
              isLoading: _saving,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
