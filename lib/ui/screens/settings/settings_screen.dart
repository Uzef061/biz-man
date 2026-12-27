import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/services/export_service.dart';
import '../../../data/services/preferences_service.dart';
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
    final bizProv = context.read<BusinessProvider>();
    final biz = bizProv.profile;
    if (biz == null) return;

    final nameCtrl = TextEditingController(text: biz.name);
    final ownerCtrl = TextEditingController(text: biz.ownerName);
    final phoneCtrl = TextEditingController(text: biz.phone);
    final addrCtrl = TextEditingController(text: biz.address);
    final taxCtrl = TextEditingController(text: biz.defaultTaxPercent.toString());
    final prefixCtrl = TextEditingController(text: biz.invoicePrefix);
    final termsCtrl = TextEditingController(text: biz.invoiceTerms);
    String currency = biz.currency;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Business Profile & Invoice'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Business Name'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: ownerCtrl,
                  decoration: const InputDecoration(labelText: 'Owner Name'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'Phone'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: addrCtrl,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: currency,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Currency'),
                  items: AppFormatters.currencySymbols.keys
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setD(() => currency = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: taxCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Default Tax %'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: prefixCtrl,
                  decoration: const InputDecoration(labelText: 'Invoice Prefix'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: termsCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Invoice Footer Terms'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    await bizProv.updateProfile(
      biz.copyWith(
        name: nameCtrl.text.trim(),
        ownerName: ownerCtrl.text.trim(),
        phone: phoneCtrl.text.trim(),
        address: addrCtrl.text.trim(),
        currency: currency,
        defaultTaxPercent: double.tryParse(taxCtrl.text.trim()) ?? 0,
        invoicePrefix: prefixCtrl.text.trim().isEmpty ? 'INV' : prefixCtrl.text.trim(),
        invoiceTerms: termsCtrl.text.trim(),
      ),
    );
  }

  Future<void> _editSyncUrl() async {
    final sync = context.read<SyncProvider>();
    final ctrl = TextEditingController(text: sync.baseUrl);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cloud Sync API Endpoint'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'REST API Base URL',
            hintText: 'https://api.yourdomain.com',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      await sync.setBaseUrl(ctrl.text);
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
                  await auth.signOut();
                  if (context.mounted) {
                    bizProv.clear();
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
