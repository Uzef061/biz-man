import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../app.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../data/services/auth_service.dart';
import '../../../data/services/export_service.dart';
import '../../../data/services/preferences_service.dart';
import '../../../domain/models/business_profile.dart';
import '../../../domain/models/sync_conflict.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/sync_provider.dart';
import '../../providers/theme_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.firebaseIdTokenFetcher});

  /// Optional test hook overriding `FirebaseAuth.instance.currentUser?.getIdToken(true)`.
  final Future<String?> Function()? firebaseIdTokenFetcher;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notifEnabled = true;
  bool _lowStockAlerts = true;
  bool _dueAlerts = true;
  bool _copyingIdToken = false;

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

  Future<void> _copyFirebaseIdToken() async {
    if (_copyingIdToken) return;
    final auth = context.read<AuthProvider>();

    if (auth.isGuest || !auth.isAuthenticated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please sign in with Google first to copy a Firebase ID token.',
          ),
        ),
      );
      return;
    }

    setState(() => _copyingIdToken = true);
    try {
      String? token;
      if (widget.firebaseIdTokenFetcher != null) {
        token = await widget.firebaseIdTokenFetcher!();
      } else {
        if (Firebase.apps.isEmpty) {
          throw StateError('Firebase is not initialized.');
        }
        final currentUser = FirebaseAuth.instance.currentUser;
        if (currentUser == null) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No signed-in Firebase user found. Please sign in with Google again.',
              ),
            ),
          );
          return;
        }
        token = await currentUser.getIdToken(true);
      }

      if (!mounted) return;
      if (token == null || token.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to retrieve a Firebase ID token. Please try again.',
            ),
          ),
        );
        return;
      }

      await Clipboard.setData(ClipboardData(text: token));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Firebase ID token copied to clipboard.'),
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to retrieve Firebase ID token (${e.code}).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to copy Firebase ID token (${e.runtimeType}).',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _copyingIdToken = false);
      }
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

  Future<void> _handleLinkGoogle(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final bizId = context.read<BusinessProvider>().businessId;
    final sync = context.read<SyncProvider>();
    final res = await auth.linkGoogleAccount();
    if (!context.mounted) return;

    if (res.hasConflict && res.conflict != null) {
      final resolution = await showDialog<GuestLinkResolution>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _LinkConflictDialog(conflict: res.conflict!),
      );
      if (resolution == null || !context.mounted) {
        auth.clearLinkConflict();
        return;
      }
      final resolved = await auth.resolveLinkConflict(resolution);
      if (!context.mounted) return;
      if (resolved.isSuccess && resolved.user != null) {
        final bizProv = context.read<BusinessProvider>();
        await bizProv.loadForUser(resolved.user!.id);
        final activeBiz = bizProv.businessId;
        if (activeBiz != null) await sync.refresh(activeBiz);
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            resolved.isSuccess
                ? (resolution == GuestLinkResolution.mergeKeepBoth
                    ? 'Accounts linked! Both business datasets were preserved.'
                    : 'Switched to existing Google account. Guest data remains safe locally.')
                : (resolved.error ?? 'Account linking cancelled.'),
          ),
        ),
      );
      return;
    }

    if (res.isSuccess && bizId != null) {
      await sync.refresh(bizId);
    }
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
  }

  Future<void> _handleBackup(BuildContext context, BusinessProfile biz) async {
    final sync = context.read<SyncProvider>();
    final auth = context.read<AuthProvider>();
    final ownerUid = auth.user?.firebaseUid ?? auth.user?.id ?? '';
    final result = await sync.backupNow(biz.id, ownerUid: ownerUid);
    if (!context.mounted) return;
    if (result.authExpired) {
      auth.markSessionExpired();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.message)),
    );
  }

  Future<void> _handleRestore(BuildContext context, BusinessProfile biz) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore Cloud Backup?'),
        content: const Text(
          'BizManager verifies backup integrity before modifying local records. '
          'If local data is newer than the backup, you will be asked again before overwriting.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Check & Restore')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final sync = context.read<SyncProvider>();
    final auth = context.read<AuthProvider>();
    var result = await sync.restoreLatestBackup(biz.id);
    if (!context.mounted) return;

    if (result.needsConfirmation) {
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Local Data Is Newer'),
          content: Text(result.message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep Local')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Overwrite Local'),
            ),
          ],
        ),
      );
      if (overwrite != true || !context.mounted) return;
      result = await sync.restoreLatestBackup(
        biz.id,
        allowOverwriteNewerLocal: true,
      );
      if (!context.mounted) return;
    }

    if (result.authExpired) {
      auth.markSessionExpired();
    }
    if (result.success) {
      final inv = context.read<InventoryProvider>();
      final parties = context.read<PartyProvider>();
      final ops = context.read<OperationsProvider>();
      await Future.wait([
        inv.load(biz.id),
        parties.load(biz.id),
        ops.loadAll(biz.id),
        sync.refresh(biz.id),
      ]);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.message)),
    );
  }

  Future<void> _showConflictsDialog(BuildContext context, String businessId) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _SyncConflictsDialog(businessId: businessId),
    );
  }

  String _syncStateLabel(SyncVisualState state) {
    switch (state) {
      case SyncVisualState.syncing:
        return 'Syncing…';
      case SyncVisualState.synced:
        return 'Synced';
      case SyncVisualState.pending:
        return 'Pending';
      case SyncVisualState.offline:
        return 'Offline';
      case SyncVisualState.disabled:
        return 'Off';
      case SyncVisualState.conflict:
        return 'Conflicts';
      case SyncVisualState.authExpired:
        return 'Sign-In Required';
      case SyncVisualState.failed:
        return 'Sync Error';
      case SyncVisualState.idle:
        return 'Local';
    }
  }

  Color _syncStateColor(SyncVisualState state) {
    switch (state) {
      case SyncVisualState.synced:
        return AppColors.success;
      case SyncVisualState.pending:
      case SyncVisualState.syncing:
        return AppColors.warning;
      case SyncVisualState.conflict:
      case SyncVisualState.authExpired:
      case SyncVisualState.failed:
        return AppColors.error;
      case SyncVisualState.offline:
      case SyncVisualState.disabled:
      case SyncVisualState.idle:
        return AppColors.info;
    }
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
              if (auth.sessionExpired || sync.authExpired) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Session expired. Your local data is completely safe — sign in again to resume cloud sync and backup.',
                    style: TextStyle(fontSize: 12, color: AppColors.error),
                  ),
                ),
              ],
              if (auth.isGuest) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: auth.isBusy ? null : () => _handleLinkGoogle(context),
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

        // Sync & Backup (simple user-facing controls; technical config is debug-only)
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.cloud_sync_outlined),
                title: Row(
                  children: [
                    const Expanded(child: Text('Cloud Sync')),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: _syncStateColor(sync.visualState).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _syncStateLabel(sync.visualState),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: _syncStateColor(sync.visualState),
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  auth.isGuest
                      ? 'Guest mode saves data offline on this device. Connect Google to sync.'
                      : (sync.cloudSyncEnabled
                          ? 'Automatically syncs changes when online'
                          : 'Off • Changes stay saved locally on this device'),
                ),
                value: !auth.isGuest && sync.cloudSyncEnabled,
                onChanged: auth.isGuest ? null : sync.setCloudSyncEnabled,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.sync_rounded),
                title: Text('Pending records: ${sync.pendingCount}'),
                subtitle: Text(
                  [
                    if (sync.lastSyncedAt != null)
                      'Last successful sync: ${sync.lastSyncedAt}'
                    else
                      'Last successful sync: Not synced yet',
                    if (sync.lastMessage != null) sync.lastMessage!,
                  ].join('\n'),
                ),
                trailing: TextButton(
                  onPressed: biz == null ||
                          auth.isGuest ||
                          !sync.cloudSyncEnabled ||
                          sync.isSyncing
                      ? null
                      : () async {
                          final summary = await sync.syncNow(biz.id);
                          if (!context.mounted) return;
                          if (summary.authExpired) {
                            auth.markSessionExpired();
                          }
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(summary.message)),
                          );
                        },
                  child: sync.isSyncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Sync Now'),
                ),
              ),
              if (sync.openConflictCount > 0 && biz != null) ...[
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.warning_amber_rounded, color: AppColors.error),
                  title: Text('${sync.openConflictCount} Sync Conflict(s)'),
                  subtitle: const Text('Tap to review and choose local or remote version'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showConflictsDialog(context, biz.id),
                ),
              ],
              const Divider(),
              ListTile(
                leading: const Icon(Icons.backup_outlined),
                title: const Text('Cloud Backup & Restore'),
                subtitle: Text(
                  [
                    sync.lastBackupAt != null
                        ? 'Last backup: ${sync.lastBackupAt}'
                        : 'No cloud backup yet',
                    if (sync.lastBackupMessage != null) sync.lastBackupMessage!,
                  ].join('\n'),
                ),
              ),
              if (biz != null && !auth.isGuest)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: sync.isBackingUp || sync.isRestoring
                              ? null
                              : () => _handleBackup(context, biz),
                          icon: sync.isBackingUp
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.cloud_upload_outlined, size: 18),
                          label: const Text('Backup Now'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: sync.isBackingUp || sync.isRestoring
                              ? null
                              : () => _handleRestore(context, biz),
                          icon: sync.isRestoring
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.cloud_download_outlined, size: 18),
                          label: const Text('Restore'),
                        ),
                      ),
                    ],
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
        if (kDebugMode) ...[
          const SizedBox(height: 12),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.developer_mode_outlined),
                  title: Text('Developer Sync Tools (Debug Only)'),
                  subtitle: Text('Hidden in release builds for ordinary users'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Cloud Sync API Endpoint'),
                  subtitle: Text(
                    sync.effectiveBaseUrl.isEmpty
                        ? 'Not configured (offline-first local mode)'
                        : sync.effectiveBaseUrl,
                  ),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: _editSyncUrl,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.vpn_key_outlined),
                  title: const Text('Sync Bearer Token Override'),
                  subtitle: Text(
                    sync.hasBearerToken
                        ? 'Stored securely (Keystore / Keychain)'
                        : 'Automatic Firebase ID token',
                  ),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: _editSyncToken,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: const Text('Copy Firebase ID Token'),
                  subtitle: const Text(
                    'Debug tool • Copies a refreshed ID token to clipboard',
                  ),
                  trailing: _copyingIdToken
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: _copyingIdToken ? null : _copyFirebaseIdToken,
                ),
              ],
            ),
          ),
        ],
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

class _LinkConflictDialog extends StatelessWidget {
  const _LinkConflictDialog({required this.conflict});
  final GuestLinkConflict conflict;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Account Already Has Data'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Both your guest profile and this Google account already have local business data. Choose how to proceed — nothing will be deleted or overwritten:',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            Text(
              'Guest data: ${conflict.guestBusinessNames.join(', ')}',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
            const SizedBox(height: 4),
            Text(
              'Google account: ${conflict.existingBusinessNames.join(', ')}',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          onPressed: () =>
              Navigator.pop(context, GuestLinkResolution.keepExistingOnly),
          child: const Text('Keep Existing'),
        ),
        ElevatedButton(
          onPressed: () =>
              Navigator.pop(context, GuestLinkResolution.mergeKeepBoth),
          child: const Text('Keep Both'),
        ),
      ],
    );
  }
}

class _SyncConflictsDialog extends StatefulWidget {
  const _SyncConflictsDialog({required this.businessId});
  final String businessId;

  @override
  State<_SyncConflictsDialog> createState() => _SyncConflictsDialogState();
}

class _SyncConflictsDialogState extends State<_SyncConflictsDialog> {
  String? _busyId;

  Future<void> _resolve(SyncConflict c, String resolution) async {
    if (_busyId != null) return;
    setState(() => _busyId = c.id);
    try {
      await context.read<SyncProvider>().resolveConflict(
            businessId: widget.businessId,
            conflictId: c.id,
            resolution: resolution,
          );
      if (mounted && context.read<SyncProvider>().openConflicts.isEmpty) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not resolve conflict: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conflicts = context.watch<SyncProvider>().openConflicts;
    return AlertDialog(
      title: Text('Sync Conflicts (${conflicts.length})'),
      content: SizedBox(
        width: double.maxFinite,
        child: conflicts.isEmpty
            ? const Text('No open conflicts.')
            : ListView.separated(
                shrinkWrap: true,
                itemCount: conflicts.length,
                separatorBuilder: (_, _) => const Divider(height: 16),
                itemBuilder: (_, i) {
                  final c = conflicts[i];
                  final busy = _busyId == c.id;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${c.entityType.toUpperCase()} (${c.isFinancial ? 'Financial' : 'Metadata'})',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: c.isFinancial ? AppColors.error : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Local v${c.localVersion} (${AppFormatters.dateTime(c.localUpdatedAt)})\n'
                        'Remote v${c.remoteVersion} (${AppFormatters.dateTime(c.remoteUpdatedAt)})',
                        style: const TextStyle(fontSize: 11),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: busy ? null : () => _resolve(c, 'keep_local'),
                              child: const Text('Keep Local'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: busy ? null : () => _resolve(c, 'accept_remote'),
                              child: const Text('Accept Remote'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
