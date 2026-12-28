import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../app.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/services/export_service.dart';
import '../../../data/services/preferences_service.dart';
import '../../../domain/models/business_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/sync_provider.dart';
import '../../providers/theme_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notifEnabled = true;
  bool _lowStockAlerts = true;
  bool _dueAlerts = true;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = PreferencesService.instance;
    final n = await prefs.getNotificationsEnabled();
    final l = await prefs.getLowStockAlerts();
    final d = await prefs.getDueAlerts();
    if (mounted) {
      setState(() {
        _notifEnabled = n;
        _lowStockAlerts = l;
        _dueAlerts = d;
      });
    }
  }

  Future<void> _editBusinessDialog() async {
    final biz = context.read<BusinessProvider>().profile;
    if (biz == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditBusinessDialog(profile: biz),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Business profile updated.')),
      );
    }
  }

  Future<void> _editSyncUrl() async {
    final currentUrl = context.read<SyncProvider>().baseUrl;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditSyncUrlDialog(initialUrl: currentUrl),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sync endpoint saved.')),
      );
    }
  }

  Future<void> _editSyncToken() async {
    final hasToken = context.read<SyncProvider>().hasBearerToken;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _EditSyncTokenDialog(hasExistingToken: hasToken),
    );
    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result == 'cleared'
                ? 'Sync bearer token removed from secure storage.'
                : 'Sync bearer token saved securely.',
          ),
        ),
      );
    }
  }

  Future<void> _exportSalesCsv() async {
    final sales = context.read<OperationsProvider>().sales;
    if (sales.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No sales to export yet.')),
      );
      return;
    }
    await ExportService.exportCsv(
      fileName: 'bizmanager_sales_backup.csv',
      headers: ['Invoice', 'Date', 'Customer', 'Subtotal', 'Discount', 'Tax', 'Total', 'Paid', 'Due', 'Method'],
      rows: sales
          .map((s) => [
                s.invoiceNumber,
                AppFormatters.isoDate(s.saleDate),
                s.customerName,
                s.subtotal,
                s.discountAmount,
                s.taxAmount,
                s.totalAmount,
                s.paidAmount,
                s.dueAmount,
                s.paymentMethod,
              ])
          .toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final bizProv = context.watch<BusinessProvider>();
    final biz = bizProv.profile;
    final themeProv = context.watch<ThemeProvider>();
    final sync = context.watch<SyncProvider>();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // Account card
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: AppColors.primarySoft,
                  child: Icon(
                    auth.isGuest ? Icons.person_outline : Icons.verified_user_outlined,
                    color: AppColors.primaryDark,
                  ),
                ),
                title: Text(
                  auth.user?.displayName ?? 'Owner',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  auth.isGuest
                      ? 'Guest Mode • Data stored locally in SQLite'
                      : (auth.user?.email ?? 'Google Account Linked'),
                ),
              ),
              if (auth.isGuest) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: auth.isBusy
                        ? null
                        : () async {
                            final res = await auth.linkGoogleAccount();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  res.isSuccess
                                      ? 'Google account linked! All guest data preserved.'
                                      : (res.error ?? 'Cancelled'),
                                ),
                              ),
                            );
                          },
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Connect Google Account (Preserves Data)'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Business Settings
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: const Text('Business Profile & Invoice Settings'),
                subtitle: Text(
                  '${biz?.name ?? ''} • ${biz?.currency ?? 'INR'} • Tax ${biz?.defaultTaxPercent ?? 0}%',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _editBusinessDialog,
              ),
              const Divider(),
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Dark Theme'),
                value: themeProv.isDark,
                onChanged: themeProv.setDark,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Sync & Backup
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.cloud_sync_outlined),
                title: const Text('Cloud Sync API Endpoint'),
                subtitle: Text(
                  sync.baseUrl.isEmpty
                      ? 'Not configured (offline-first local mode)'
                      : sync.baseUrl,
                ),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: _editSyncUrl,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Text('Sync Bearer Token'),
                subtitle: Text(
                  sync.hasBearerToken
                      ? 'Stored securely (Keystore / Keychain)'
                      : 'Not configured (optional)',
                ),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: _editSyncToken,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.sync_rounded),
                title: Text('Pending Sync Queue: ${sync.pendingCount}'),
                subtitle: Text(
                  sync.lastSyncedAt != null
                      ? 'Last synced: ${sync.lastSyncedAt}'
                      : 'Changes are stored safely in SQLite',
                ),
                trailing: TextButton(
                  onPressed: biz == null || sync.isSyncing
                      ? null
                      : () async {
                          final summary = await sync.syncNow(biz.id);
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(summary.message)),
                          );
                        },
                  child: const Text('Sync Now'),
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: const Text('Export Sales Backup (CSV)'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _exportSalesCsv,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Notifications
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.notifications_outlined),
                title: const Text('Local Reminder Notifications'),
                value: _notifEnabled,
                onChanged: (v) async {
                  await PreferencesService.instance.setNotificationsEnabled(v);
                  setState(() => _notifEnabled = v);
                },
              ),
              const Divider(),
              SwitchListTile(
                secondary: const Icon(Icons.warning_amber_outlined),
                title: const Text('Low-Stock Alerts'),
                value: _lowStockAlerts,
                onChanged: (v) async {
                  await PreferencesService.instance.setLowStockAlerts(v);
                  setState(() => _lowStockAlerts = v);
                },
              ),
              const Divider(),
              SwitchListTile(
                secondary: const Icon(Icons.payments_outlined),
                title: const Text('Customer & Supplier Due Alerts'),
                value: _dueAlerts,
                onChanged: (v) async {
                  await PreferencesService.instance.setDueAlerts(v);
                  setState(() => _dueAlerts = v);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Optional demo data & sign out
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.science_outlined),
                title: const Text('Load Optional Demo Data'),
                subtitle: const Text('Only works when inventory is empty'),
                onTap: () async {
                  final bizId = biz?.id;
                  if (bizId == null) return;
                  final inv = context.read<InventoryProvider>();
                  final parties = context.read<PartyProvider>();
                  final ops = context.read<OperationsProvider>();
                  try {
                    await bizProv.loadDemoData();
                    await inv.load(bizId);
                    await parties.load(bizId);
                    await ops.loadAll(bizId);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Demo data loaded.')),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('$e')),
                      );
                    }
                  }
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.logout_rounded, color: AppColors.error),
                title: const Text(
                  'Sign Out / Switch Account',
                  style: TextStyle(color: AppColors.error),
                ),
                onTap: () async {
                  clearAccountScopedProviders(context);
                  await auth.signOut();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EditBusinessDialog extends StatefulWidget {
  const _EditBusinessDialog({required this.profile});
  final BusinessProfile profile;

  @override
  State<_EditBusinessDialog> createState() => _EditBusinessDialogState();
}

class _EditBusinessDialogState extends State<_EditBusinessDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _ownerCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addrCtrl;
  late final TextEditingController _taxCtrl;
  late final TextEditingController _prefixCtrl;
  late final TextEditingController _termsCtrl;
  late String _currency;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final biz = widget.profile;
    _nameCtrl = TextEditingController(text: biz.name);
    _ownerCtrl = TextEditingController(text: biz.ownerName);
    _phoneCtrl = TextEditingController(text: biz.phone);
    _addrCtrl = TextEditingController(text: biz.address);
    _taxCtrl = TextEditingController(text: biz.defaultTaxPercent.toString());
    _prefixCtrl = TextEditingController(text: biz.invoicePrefix);
    _termsCtrl = TextEditingController(text: biz.invoiceTerms);
    _currency = biz.currency;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ownerCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    _taxCtrl.dispose();
    _prefixCtrl.dispose();
    _termsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Business name is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<BusinessProvider>().updateProfile(
            widget.profile.copyWith(
              name: _nameCtrl.text.trim(),
              ownerName: _ownerCtrl.text.trim(),
              phone: _phoneCtrl.text.trim(),
              address: _addrCtrl.text.trim(),
              currency: _currency,
              defaultTaxPercent: double.tryParse(_taxCtrl.text.trim()) ?? 0,
              invoicePrefix: _prefixCtrl.text.trim().isEmpty
                  ? 'INV'
                  : _prefixCtrl.text.trim(),
              invoiceTerms: _termsCtrl.text.trim(),
            ),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to update profile: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Business Profile & Invoice'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _nameCtrl, enabled: !_saving, decoration: const InputDecoration(labelText: 'Business Name')),
            const SizedBox(height: 8),
            TextField(controller: _ownerCtrl, enabled: !_saving, decoration: const InputDecoration(labelText: 'Owner Name')),
            const SizedBox(height: 8),
            TextField(controller: _phoneCtrl, enabled: !_saving, decoration: const InputDecoration(labelText: 'Phone')),
            const SizedBox(height: 8),
            TextField(controller: _addrCtrl, enabled: !_saving, decoration: const InputDecoration(labelText: 'Address')),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _currency,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: AppFormatters.currencySymbols.keys
                  .map((c) => DropdownMenuItem(
                        value: c,
                        child: Text('$c (${AppFormatters.symbolFor(c).trim()})'),
                      ))
                  .toList(),
              onChanged: _saving
                  ? null
                  : (v) {
                      if (v != null) setState(() => _currency = v);
                    },
            ),
            const SizedBox(height: 8),
            TextField(controller: _taxCtrl, enabled: !_saving, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Default Tax %')),
            const SizedBox(height: 8),
            TextField(controller: _prefixCtrl, enabled: !_saving, decoration: const InputDecoration(labelText: 'Invoice Prefix')),
            const SizedBox(height: 8),
            TextField(controller: _termsCtrl, enabled: !_saving, maxLines: 2, decoration: const InputDecoration(labelText: 'Invoice Footer Terms')),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
      ],
    );
  }
}

class _EditSyncUrlDialog extends StatefulWidget {
  const _EditSyncUrlDialog({required this.initialUrl});
  final String initialUrl;

  @override
  State<_EditSyncUrlDialog> createState() => _EditSyncUrlDialogState();
}

class _EditSyncUrlDialogState extends State<_EditSyncUrlDialog> {
  late final TextEditingController _ctrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<SyncProvider>().setBaseUrl(_ctrl.text);
      if (mounted) Navigator.pop(context, true);
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _saving = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save endpoint: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Cloud Sync API Endpoint'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _ctrl,
            enabled: !_saving,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'REST API Base URL',
              hintText: 'https://api.yourdomain.com',
              helperText: 'HTTPS is required for remote servers.',
              helperMaxLines: 2,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
      ],
    );
  }
}

class _EditSyncTokenDialog extends StatefulWidget {
  const _EditSyncTokenDialog({required this.hasExistingToken});
  final bool hasExistingToken;

  @override
  State<_EditSyncTokenDialog> createState() => _EditSyncTokenDialogState();
}

class _EditSyncTokenDialogState extends State<_EditSyncTokenDialog> {
  final _ctrl = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final token = _ctrl.text.trim();
    if (token.isEmpty) {
      setState(() => _error = 'Enter a bearer token or tap Clear to remove.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<SyncProvider>().saveBearerToken(token);
      if (mounted) Navigator.pop(context, 'saved');
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save token securely: ${e.runtimeType}';
          _saving = false;
        });
      }
    }
  }

  Future<void> _clear() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<SyncProvider>().clearBearerToken();
      if (mounted) Navigator.pop(context, 'cleared');
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to clear token: ${e.runtimeType}';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sync Bearer Token'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.hasExistingToken
                ? 'A token is currently stored in secure device storage. Enter a new token to replace it, or clear it.'
                : 'Store an optional REST API bearer token in secure device storage (never saved in SharedPreferences).',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            enabled: !_saving,
            obscureText: _obscure,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Bearer Token',
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
          ],
        ],
      ),
      actions: [
        if (widget.hasExistingToken)
          TextButton(
            onPressed: _saving ? null : _clear,
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Clear'),
          ),
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
      ],
    );
  }
}
