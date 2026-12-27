import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'app.dart';
import 'data/services/notification_service.dart';
import 'ui/providers/auth_provider.dart';
import 'ui/providers/business_provider.dart';
import 'ui/providers/inventory_provider.dart';
import 'ui/providers/operations_provider.dart';
import 'ui/providers/party_provider.dart';
import 'ui/providers/productivity_provider.dart';
import 'ui/providers/sync_provider.dart';
import 'ui/providers/theme_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.initialize();

  final themeProvider = ThemeProvider();
  await themeProvider.load();

  final authProvider = AuthProvider();
  await authProvider.initialize();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: themeProvider),
        ChangeNotifierProvider.value(value: authProvider),
        ChangeNotifierProvider(create: (_) => BusinessProvider()),
        ChangeNotifierProvider(create: (_) => InventoryProvider()),
        ChangeNotifierProvider(create: (_) => PartyProvider()),
        ChangeNotifierProvider(create: (_) => OperationsProvider()),
        ChangeNotifierProvider(create: (_) => ProductivityProvider()),
        ChangeNotifierProvider(create: (_) => SyncProvider()),
      ],
      child: const BizManagerApp(),
    ),
  );
}
