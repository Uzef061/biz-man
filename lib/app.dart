import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/theme/app_theme.dart';
import 'ui/providers/auth_provider.dart';
import 'ui/providers/business_provider.dart';
import 'ui/providers/inventory_provider.dart';
import 'ui/providers/operations_provider.dart';
import 'ui/providers/party_provider.dart';
import 'ui/providers/productivity_provider.dart';
import 'ui/providers/sync_provider.dart';
import 'ui/providers/theme_provider.dart';
import 'ui/screens/auth/welcome_screen.dart';
import 'ui/screens/setup/business_setup_screen.dart';
import 'ui/screens/shell/main_shell.dart';

/// Clears all account-specific in-memory providers and invalidates any
/// in-flight async loads so previous-account data can never leak across sessions.
void clearAccountScopedProviders(BuildContext context) {
  context.read<BusinessProvider>().clear();
  context.read<InventoryProvider>().clear();
  context.read<PartyProvider>().clear();
  context.read<OperationsProvider>().clear();
  context.read<ProductivityProvider>().clear();
  context.read<SyncProvider>().clear();
}

class BizManagerApp extends StatelessWidget {
  const BizManagerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeProv = context.watch<ThemeProvider>();
    return MaterialApp(
      title: 'BizManager',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeProv.themeMode,
      home: const _AppGate(),
    );
  }
}

class _AppGate extends StatefulWidget {
  const _AppGate();

  @override
  State<_AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<_AppGate> {
  String? _loadedUserId;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final biz = context.watch<BusinessProvider>();

    if (!auth.initialized) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (!auth.isAuthenticated) {
      if (_loadedUserId != null) {
        _loadedUserId = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) clearAccountScopedProviders(context);
        });
      }
      return const WelcomeScreen();
    }

    final currentUserId = auth.user!.id;
    if (_loadedUserId != currentUserId) {
      _loadedUserId = currentUserId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        clearAccountScopedProviders(context);
        context.read<BusinessProvider>().loadForUser(currentUserId);
      });
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (!biz.checked || biz.isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (!biz.hasBusiness) {
      return const BusinessSetupScreen();
    }

    return MainShell(key: ValueKey('${currentUserId}_${biz.businessId}'));
  }
}
