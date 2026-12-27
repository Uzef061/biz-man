import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/theme/app_theme.dart';
import 'ui/providers/auth_provider.dart';
import 'ui/providers/business_provider.dart';
import 'ui/providers/theme_provider.dart';
import 'ui/screens/auth/welcome_screen.dart';
import 'ui/screens/setup/business_setup_screen.dart';
import 'ui/screens/shell/main_shell.dart';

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
      _loadedUserId = null;
      return const WelcomeScreen();
    }

    final currentUserId = auth.user!.id;
    if (_loadedUserId != currentUserId && !biz.isLoading) {
      _loadedUserId = currentUserId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<BusinessProvider>().loadForUser(currentUserId);
        }
      });
    }

    if (!biz.checked || biz.isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (!biz.hasBusiness) {
      return const BusinessSetupScreen();
    }

    return const MainShell();
  }
}
