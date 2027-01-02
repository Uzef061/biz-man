import 'dart:ui';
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

void _logSafeError(String source, Object error, StackTrace? stack) {
  // Log only error type and source without dumping sensitive financial payloads.
  debugPrint('[BizManager][$source] ${error.runtimeType}: $error');
  if (stack != null) {
    debugPrint('[BizManager][$source] Stack trace top: ${stack.toString().split('\n').take(3).join(' | ')}');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Global local error capture (no remote crash reporting backend configured).
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    _logSafeError('FlutterError', details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    _logSafeError('PlatformDispatcher', error, stack);
    return true;
  };

  await NotificationService.instance.initialize();

  final themeProvider = ThemeProvider();
  await themeProvider.load();

  // Initializes Firebase via DefaultFirebaseOptions.currentPlatform when
  // supported and restores the local Guest or Google session (offline-first).
  final authProvider = AuthProvider();
  await authProvider.initialize();

  // Always use the active Firebase session's ID token for cloud sync.
  // This takes precedence over any stale manually saved bearer token and
  // allows SyncRepository to refresh the token automatically after 401/403.
  final syncProvider = SyncProvider()
    ..attachAuthTokenProvider(
      tokenProvider: authProvider.refreshAuthToken,
      isGuestProvider: () => authProvider.isGuest,
    );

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
        ChangeNotifierProvider.value(value: syncProvider),
      ],
      child: const BizManagerApp(),
    ),
  );
}
