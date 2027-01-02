import 'package:flutter/foundation.dart';

/// Internal Cloud Sync endpoint configuration.
///
/// Ordinary users never enter or edit server URLs or bearer tokens.
/// Set the production endpoint at build time with:
/// `--dart-define=BIZMANAGER_API_URL=https://api.yourdomain.com`
class SyncConfig {
  const SyncConfig._();

  /// Production BizManager backend URL injected at build time.
  /// Remains empty when no production server is configured so the app stays
  /// cleanly offline-first instead of contacting a nonexistent host.
  static const String defaultApiBaseUrl = String.fromEnvironment(
    'BIZMANAGER_API_URL',
    defaultValue: '',
  );

  /// Resolves the effective API base URL.
  /// - In release builds, always prefers [defaultApiBaseUrl].
  /// - In debug builds, allows a developer-configured override URL.
  static String resolveBaseUrl(String storedOverride) {
    final override = storedOverride.trim();
    if (kDebugMode && override.isNotEmpty) {
      return override;
    }
    if (defaultApiBaseUrl.trim().isNotEmpty) {
      return defaultApiBaseUrl.trim();
    }
    return override;
  }
}
