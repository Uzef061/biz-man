import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction over platform-encrypted key-value storage so unit tests can
/// inject an in-memory fake without platform channels.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _FlutterSecureKeyValueStore implements SecureKeyValueStore {
  _FlutterSecureKeyValueStore()
      : _storage = const FlutterSecureStorage(
          aOptions: AndroidOptions(),
          iOptions: IOSOptions(
            accessibility: KeychainAccessibility.first_unlock_this_device,
          ),
        );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Stores sensitive auth / cloud-sync bearer tokens using Android Keystore /
/// iOS Keychain instead of plaintext SharedPreferences.
/// Never log token values.
class SecureTokenService {
  SecureTokenService({SecureKeyValueStore? store})
      : _store = store ?? _FlutterSecureKeyValueStore();

  static final SecureTokenService instance = SecureTokenService();

  static const String _keySyncBearerToken = 'bizmanager_sync_bearer_token';
  static const String _keyAuthIdToken = 'bizmanager_auth_id_token';

  final SecureKeyValueStore _store;

  Future<String?> readSyncBearerToken() async {
    final value = await _store.read(_keySyncBearerToken);
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  Future<void> saveSyncBearerToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await deleteSyncBearerToken();
      return;
    }
    await _store.write(_keySyncBearerToken, trimmed);
  }

  Future<void> deleteSyncBearerToken() => _store.delete(_keySyncBearerToken);

  Future<String?> readAuthToken() async {
    final value = await _store.read(_keyAuthIdToken);
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  Future<void> saveAuthToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await deleteAuthToken();
      return;
    }
    await _store.write(_keyAuthIdToken, trimmed);
  }

  Future<void> deleteAuthToken() => _store.delete(_keyAuthIdToken);

  Future<void> clearAllTokens() async {
    await deleteSyncBearerToken();
    await deleteAuthToken();
  }
}
