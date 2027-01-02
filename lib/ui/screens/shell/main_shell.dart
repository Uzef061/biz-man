import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/database/database_helper.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import '../../providers/inventory_provider.dart';
import '../../providers/operations_provider.dart';
import '../../providers/party_provider.dart';
import '../../providers/productivity_provider.dart';
import '../../providers/sync_provider.dart';
import '../accounting/accounting_screen.dart';
import '../cash_flow/cash_flow_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../expenses/expenses_screen.dart';
import '../inventory/inventory_screen.dart';
import '../notifications/notifications_screen.dart';
import '../parties/parties_screen.dart';
import '../productivity/productivity_screen.dart';
import '../purchases/purchases_screen.dart';
import '../reports/reports_screen.dart';
import '../sales/sales_screen.dart';
import '../settings/settings_screen.dart';

class _NavItem {
  const _NavItem(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _selectedIndex = 0;
  late final AnimationController _syncRotateCtrl;
  SyncProvider? _wiredSync;
  String? _activeBizId;
  bool _initialAutoSyncTriggered = false;
  bool _isRefreshingRemote = false;
  void Function(String businessId)? _syncCommittedHandler;
  Future<void> Function(String businessId, int pulledCount)? _remoteChangesHandler;

  static const List<_NavItem> _sections = [
    _NavItem('Dashboard', Icons.dashboard_outlined, Icons.dashboard_rounded),
    _NavItem('Inventory', Icons.inventory_2_outlined, Icons.inventory_2_rounded),
    _NavItem('Sales', Icons.point_of_sale_outlined, Icons.point_of_sale_rounded),
    _NavItem('Purchases', Icons.shopping_bag_outlined, Icons.shopping_bag_rounded),
    _NavItem('Parties', Icons.people_outline, Icons.people_rounded),
    _NavItem('Accounting', Icons.account_balance_outlined, Icons.account_balance_rounded),
    _NavItem('Expenses', Icons.receipt_long_outlined, Icons.receipt_long_rounded),
    _NavItem('Cash Flow', Icons.currency_exchange_outlined, Icons.currency_exchange_rounded),
    _NavItem('Reports', Icons.bar_chart_outlined, Icons.bar_chart_rounded),
    _NavItem('Productivity', Icons.checklist_outlined, Icons.checklist_rounded),
    _NavItem('Notifications', Icons.notifications_outlined, Icons.notifications_rounded),
    _NavItem('Settings', Icons.settings_outlined, Icons.settings_rounded),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncRotateCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _syncCommittedHandler = _handleLocalSyncCommitted;
    _remoteChangesHandler = _handleRemoteChangesApplied;
    DatabaseHelper.instance.onSyncCommitted = _syncCommittedHandler;
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshAll());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bizId = _activeBizId;
    final sync = _wiredSync;
    if (bizId == null || sync == null || !mounted) return;
    final auth = context.read<AuthProvider>();

    if (state == AppLifecycleState.resumed) {
      if (!auth.isGuest && sync.cloudSyncEnabled && sync.hasConfiguredEndpoint) {
        sync.startConnectivityMonitor(bizId);
        sync.scheduleDebouncedSync(bizId);
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      sync.pauseTimers();
    }
  }

  void _handleLocalSyncCommitted(String businessId) {
    if (!mounted) return;
    final activeBiz = context.read<BusinessProvider>().businessId;
    final auth = context.read<AuthProvider>();
    if (activeBiz != businessId || auth.isGuest) return;
    context.read<SyncProvider>().scheduleDebouncedSync(businessId);
  }

  Future<void> _handleRemoteChangesApplied(
    String businessId,
    int pulledCount,
  ) async {
    if (!mounted || pulledCount <= 0 || _isRefreshingRemote) return;
    final activeBiz = context.read<BusinessProvider>().businessId;
    if (activeBiz != businessId) return;
    _isRefreshingRemote = true;
    try {
      final inv = context.read<InventoryProvider>();
      final parties = context.read<PartyProvider>();
      final ops = context.read<OperationsProvider>();
      final prod = context.read<ProductivityProvider>();
      // Read-only provider reloads; never enqueue sync writes -> zero feedback loops.
      await Future.wait([
        inv.load(businessId),
        parties.load(businessId),
        ops.loadAll(businessId),
        prod.load(businessId),
      ]);
    } finally {
      _isRefreshingRemote = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (identical(DatabaseHelper.instance.onSyncCommitted, _syncCommittedHandler)) {
      DatabaseHelper.instance.onSyncCommitted = null;
    }
    if (identical(_wiredSync?.onRemoteChangesApplied, _remoteChangesHandler)) {
      _wiredSync?.onRemoteChangesApplied = null;
      _wiredSync?.pauseTimers();
      _wiredSync?.stopConnectivityMonitor();
    }
    _syncRotateCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshAll() async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final inv = context.read<InventoryProvider>();
    final parties = context.read<PartyProvider>();
    final ops = context.read<OperationsProvider>();
    final prod = context.read<ProductivityProvider>();
    final auth = context.read<AuthProvider>();
    final sync = context.read<SyncProvider>();

    if (_activeBizId != null && _activeBizId != bizId) {
      _wiredSync?.pauseTimers();
      _wiredSync?.stopConnectivityMonitor();
      _initialAutoSyncTriggered = false;
    }
    _activeBizId = bizId;
    _wiredSync = sync;
    sync.onRemoteChangesApplied = _remoteChangesHandler;
    sync.attachAuthTokenProvider(
      tokenProvider: ({bool forceRefresh = false}) =>
          auth.refreshAuthToken(forceRefresh: forceRefresh),
      isGuestProvider: () => auth.isGuest,
    );

    await Future.wait([
      inv.load(bizId),
      parties.load(bizId),
      ops.loadAll(bizId),
      prod.load(bizId),
      sync.refresh(bizId),
    ]);
    await prod.syncScheduledReminders(bizId);
    if (!auth.isGuest) {
      sync.startConnectivityMonitor(bizId);
      if (!_initialAutoSyncTriggered &&
          sync.cloudSyncEnabled &&
          sync.hasConfiguredEndpoint) {
        _initialAutoSyncTriggered = true;
        unawaited(sync.syncNow(bizId, force: false));
      }
    } else {
      sync.stopConnectivityMonitor();
      sync.pauseTimers();
    }
    await prod.refreshSmartAlerts(
      businessId: bizId,
      lowStockProducts: inv.lowStockProducts,
      customers: parties.customers,
      suppliers: parties.suppliers,
    );
  }

  Future<void> _triggerSync() async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final sync = context.read<SyncProvider>();
    final prod = context.read<ProductivityProvider>();
    _syncRotateCtrl.repeat();
    final summary = await sync.syncNow(bizId);
    _syncRotateCtrl.stop();
    _syncRotateCtrl.reset();
    if (summary.authExpired && mounted) {
      context.read<AuthProvider>().markSessionExpired();
    }
    await prod.addSyncNotification(
      businessId: bizId,
      success: summary.success,
      message: summary.message,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(summary.message)),
    );
  }

  void _navigateTo(int index) {
    setState(() => _selectedIndex = index);
  }

  Widget _buildBody() {
    switch (_selectedIndex) {
      case 0:
        return DashboardScreen(onNavigate: _navigateTo, onRefresh: _refreshAll);
      case 1:
        return const InventoryScreen();
      case 2:
        return const SalesScreen();
      case 3:
        return const PurchasesScreen();
      case 4:
        return const PartiesScreen();
      case 5:
        return const AccountingScreen();
      case 6:
        return const ExpensesScreen();
      case 7:
        return const CashFlowScreen();
      case 8:
        return const ReportsScreen();
      case 9:
        return const ProductivityScreen();
      case 10:
        return const NotificationsScreen();
      case 11:
        return const SettingsScreen();
      default:
        return DashboardScreen(onNavigate: _navigateTo, onRefresh: _refreshAll);
    }
  }

  @override
  Widget build(BuildContext context) {
    final biz = context.watch<BusinessProvider>().profile;
    final auth = context.watch<AuthProvider>();
    final unread = context.watch<ProductivityProvider>().unreadCount;
    final pendingSync = context.watch<SyncProvider>().pendingCount;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_sections[_selectedIndex].label),
            if (biz != null && _selectedIndex == 0)
              Text(
                biz.name,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.lightTextSecondary,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: pendingSync > 0
                ? 'Sync ($pendingSync pending)'
                : 'Synced locally',
            onPressed: _triggerSync,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                RotationTransition(
                  turns: _syncRotateCtrl,
                  child: const Icon(Icons.sync_rounded),
                ),
                if (pendingSync > 0)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => _navigateTo(10),
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text('$unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurfaceAlt : AppColors.primarySoft,
                  border: Border(
                    bottom: BorderSide(
                      color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.storefront_rounded,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                biz?.name ?? 'BizManager',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                auth.isGuest
                                    ? 'Guest Mode (Offline)'
                                    : (auth.user?.email ?? 'Google Connected'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.lightTextSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _sections.length,
                  itemBuilder: (context, index) {
                    final item = _sections[index];
                    final active = index == _selectedIndex;
                    return ListTile(
                      dense: true,
                      selected: active,
                      selectedTileColor:
                          isDark ? const Color(0xFF42291A) : AppColors.primarySoft,
                      selectedColor:
                          isDark ? AppColors.primaryLight : AppColors.primaryDark,
                      leading: Icon(active ? item.selectedIcon : item.icon),
                      title: Text(
                        item.label,
                        style: TextStyle(
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      trailing: index == 10 && unread > 0
                          ? CircleAvatar(
                              radius: 10,
                              backgroundColor: AppColors.primary,
                              child: Text(
                                '$unread',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : null,
                      onTap: () {
                        Navigator.pop(context);
                        _navigateTo(index);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: KeyedSubtree(
          key: ValueKey(_selectedIndex),
          child: _buildBody(),
        ),
      ),
      bottomNavigationBar: _buildBottomNav(isDark),
    );
  }

  Widget _buildBottomNav(bool isDark) {
    final inBottomBar = _selectedIndex < 5;
    final inactiveColor = isDark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;
    final navBar = NavigationBar(
      selectedIndex: inBottomBar ? _selectedIndex : 0,
      onDestinationSelected: _navigateTo,
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(
            inBottomBar ? Icons.dashboard_rounded : Icons.dashboard_outlined,
          ),
          label: 'Home',
        ),
        const NavigationDestination(
          icon: Icon(Icons.inventory_2_outlined),
          selectedIcon: Icon(Icons.inventory_2_rounded),
          label: 'Stock',
        ),
        const NavigationDestination(
          icon: Icon(Icons.point_of_sale_outlined),
          selectedIcon: Icon(Icons.point_of_sale_rounded),
          label: 'Sales',
        ),
        const NavigationDestination(
          icon: Icon(Icons.shopping_bag_outlined),
          selectedIcon: Icon(Icons.shopping_bag_rounded),
          label: 'Buy',
        ),
        const NavigationDestination(
          icon: Icon(Icons.people_outline),
          selectedIcon: Icon(Icons.people_rounded),
          label: 'Parties',
        ),
      ],
    );

    if (inBottomBar) return navBar;

    // When a drawer-only section (indices 5..11) is open, visually clear the
    // bottom bar indicator so Home is never falsely highlighted as active.
    return NavigationBarTheme(
      data: NavigationBarThemeData(
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.all(
          IconThemeData(color: inactiveColor),
        ),
        labelTextStyle: WidgetStateProperty.all(
          TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: inactiveColor,
          ),
        ),
      ),
      child: navBar,
    );
  }
}
