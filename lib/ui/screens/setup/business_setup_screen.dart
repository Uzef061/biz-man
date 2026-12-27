import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../data/database/seed_accounts.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';

class BusinessSetupScreen extends StatefulWidget {
  const BusinessSetupScreen({super.key});

  @override
  State<BusinessSetupScreen> createState() => _BusinessSetupScreenState();
}

class _BusinessSetupScreenState extends State<BusinessSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _ownerCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cashCtrl = TextEditingController(text: '0');
  final _bankCtrl = TextEditingController(text: '0');
  final _taxCtrl = TextEditingController(text: '0');
  final _fyCtrl = TextEditingController(text: '2026-27');

  String _businessType = SeedAccounts.businessCategories.first;
  String _currency = 'INR';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().user;
    if (user?.displayName != null && user!.displayName != 'Guest Owner') {
      _ownerCtrl.text = user.displayName!;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ownerCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _cashCtrl.dispose();
    _bankCtrl.dispose();
    _taxCtrl.dispose();
    _fyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    if (auth.user == null) return;

    setState(() => _saving = true);
    try {
      await context.read<BusinessProvider>().setupBusiness(
            ownerUserId: auth.user!.id,
            name: _nameCtrl.text,
            businessType: _businessType,
            ownerName: _ownerCtrl.text,
            phone: _phoneCtrl.text,
            address: _addressCtrl.text,
            currency: _currency,
            financialYear: _fyCtrl.text.trim().isEmpty ? '2026-27' : _fyCtrl.text.trim(),
            openingCash: double.tryParse(_cashCtrl.text.trim()) ?? 0,
            openingBank: double.tryParse(_bankCtrl.text.trim()) ?? 0,
            defaultTaxPercent: double.tryParse(_taxCtrl.text.trim()) ?? 0,
          );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Setup failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Set Up Your Business')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tell us a bit about your business so we can configure categories, units, currency, and accounting.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Business Name *',
                              hintText: 'e.g. FreshMart Grocery',
                            ),
                            validator: (v) =>
                                AppValidators.required(v, field: 'Business name'),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: _businessType,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: 'Business Type'),
                            items: SeedAccounts.businessCategories
                                .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _businessType = v);
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _ownerCtrl,
                            decoration:
                                const InputDecoration(labelText: 'Owner Name'),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration:
                                const InputDecoration(labelText: 'Phone Number'),
                            validator: AppValidators.phone,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _addressCtrl,
                            maxLines: 2,
                            decoration:
                                const InputDecoration(labelText: 'Business Address'),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: _currency,
                                  isExpanded: true,
                                  decoration:
                                      const InputDecoration(labelText: 'Currency'),
                                  items: AppFormatters.currencySymbols.keys
                                      .map((code) => DropdownMenuItem(
                                            value: code,
                                            child: Text(
                                              '$code (${AppFormatters.symbolFor(code).trim()})',
                                            ),
                                          ))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => _currency = v);
                                  },
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _fyCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Financial Year',
                                    hintText: '2026-27',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Optional Opening Balances',
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _cashCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Opening Cash',
                                  ),
                                  validator: (v) => AppValidators.nonNegativeNumber(
                                    v,
                                    field: 'opening cash',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _bankCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Opening Bank',
                                  ),
                                  validator: (v) => AppValidators.nonNegativeNumber(
                                    v,
                                    field: 'opening bank',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _taxCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Default Tax % (Optional)',
                              hintText: '0',
                            ),
                            validator: (v) => AppValidators.nonNegativeNumber(
                              v,
                              field: 'tax percent',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    LoadingButton(
                      label: 'Complete Setup',
                      icon: Icons.check_circle_outline,
                      isLoading: _saving,
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
