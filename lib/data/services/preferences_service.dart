import 'package:shared_preferences/shared_preferences.dart';

class PreferencesService {
  PreferencesService._();
  static final PreferencesService instance = PreferencesService._();

  SharedPreferences? _prefs;

  Future<SharedPreferences> get _store async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  static const String _keyActiveUserId = 'active_user_id';
  static const String _keyActiveBusinessId = 'active_business_id';
  static const String _keyThemeMode = 'theme_mode';
  static const String _keyDateFormat = 'date_format';
  static const String _keyNotificationsEnabled = 'notifications_enabled';
  static const String _keyLowStockAlerts = 'low_stock_alerts';
  static const String _keyDueAlerts = 'due_alerts';
  static const String _keySyncBaseUrl = 'sync_base_url';
  static const String _keyCloudSyncEnabled = 'cloud_sync_enabled';
  static const String _keyLastSyncedAt = 'last_synced_at';
  static const String _keyLastBackupAt = 'last_backup_at';
  static const String _keyDeviceId = 'device_id';
  static const String _keyAppPin = 'app_pin_enabled';

  Future<String?> getActiveUserId() async => (await _store).getString(_keyActiveUserId);
  Future<void> setActiveUserId(String? id) async {
    final s = await _store;
    if (id == null) {
      await s.remove(_keyActiveUserId);
    } else {
      await s.setString(_keyActiveUserId, id);
    }
  }

  Future<String?> getActiveBusinessId() async =>
      (await _store).getString(_keyActiveBusinessId);
  Future<void> setActiveBusinessId(String? id) async {
    final s = await _store;
    if (id == null) {
      await s.remove(_keyActiveBusinessId);
    } else {
      await s.setString(_keyActiveBusinessId, id);
    }
  }

  Future<String> getThemeMode() async =>
      (await _store).getString(_keyThemeMode) ?? 'light';
  Future<void> setThemeMode(String mode) async =>
      (await _store).setString(_keyThemeMode, mode);

  Future<String> getDateFormat() async =>
      (await _store).getString(_keyDateFormat) ?? 'dd MMM yyyy';
  Future<void> setDateFormat(String pattern) async =>
      (await _store).setString(_keyDateFormat, pattern);

  Future<bool> getNotificationsEnabled() async =>
      (await _store).getBool(_keyNotificationsEnabled) ?? true;
  Future<void> setNotificationsEnabled(bool enabled) async =>
      (await _store).setBool(_keyNotificationsEnabled, enabled);

  Future<bool> getLowStockAlerts() async =>
      (await _store).getBool(_keyLowStockAlerts) ?? true;
  Future<void> setLowStockAlerts(bool enabled) async =>
      (await _store).setBool(_keyLowStockAlerts, enabled);

  Future<bool> getDueAlerts() async =>
      (await _store).getBool(_keyDueAlerts) ?? true;
  Future<void> setDueAlerts(bool enabled) async =>
      (await _store).setBool(_keyDueAlerts, enabled);

  Future<String> getSyncBaseUrl() async =>
      (await _store).getString(_keySyncBaseUrl) ?? '';
  Future<void> setSyncBaseUrl(String url) async =>
      (await _store).setString(_keySyncBaseUrl, url);

  Future<bool> getCloudSyncEnabled() async =>
      (await _store).getBool(_keyCloudSyncEnabled) ?? true;
  Future<void> setCloudSyncEnabled(bool enabled) async =>
      (await _store).setBool(_keyCloudSyncEnabled, enabled);

  Future<String?> getLastSyncedAt() async =>
      (await _store).getString(_keyLastSyncedAt);
  Future<void> setLastSyncedAt(String iso) async =>
      (await _store).setString(_keyLastSyncedAt, iso);

  Future<String?> getLastBackupAt() async =>
      (await _store).getString(_keyLastBackupAt);
  Future<void> setLastBackupAt(String iso) async =>
      (await _store).setString(_keyLastBackupAt, iso);

  Future<String?> getDeviceId() async =>
      (await _store).getString(_keyDeviceId);
  Future<void> setDeviceId(String id) async =>
      (await _store).setString(_keyDeviceId, id);

  Future<bool> getAppLockEnabled() async =>
      (await _store).getBool(_keyAppPin) ?? false;
  Future<void> setAppLockEnabled(bool enabled) async =>
      (await _store).setBool(_keyAppPin, enabled);
}
