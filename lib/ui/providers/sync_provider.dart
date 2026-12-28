import 'package:flutter/foundation.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/services/preferences_service.dart';
import '../../data/services/secure_token_service.dart';
import '../../data/services/sync_api_client.dart';

class SyncProvider extends ChangeNotifier {
  SyncProvider({
    SyncRepository? repository,
    PreferencesService? prefs,
    SecureTokenService? tokenService,
  })  : _repo = repository ?? SyncRepository(),
        _prefs = prefs ?? PreferencesService.instance,
        _tokenService = tokenService ?? SecureTokenService.instance;

  final SyncRepository _repo;
  final PreferencesService _prefs;
  final SecureTokenService _tokenService;

  int _pendingCount = 0;
  bool _isSyncing = false;
  String? _lastMessage;
  String? _lastSyncedAt;
  String _baseUrl = '';
  bool _hasBearerToken = false;
  int _loadEpoch = 0;

  int get pendingCount => _pendingCount;
  bool get isSyncing => _isSyncing;
  String? get lastMessage => _lastMessage;
  String? get lastSyncedAt => _lastSyncedAt;
  String get baseUrl => _baseUrl;
  bool get hasBearerToken => _hasBearerToken;

  Future<void> refresh(String businessId) async {
    final epoch = ++_loadEpoch;
    final pending = await _repo.getPendingCount(businessId);
    final lastSynced = await _prefs.getLastSyncedAt();
    final url = await _prefs.getSyncBaseUrl();
    bool hasToken = false;
    try {
      final token = await _tokenService.readSyncBearerToken();
      hasToken = token != null && token.isNotEmpty;
    } catch (_) {
      hasToken = false;
    }
    if (epoch != _loadEpoch) return;
    _pendingCount = pending;
    _lastSyncedAt = lastSynced;
    _baseUrl = url;
    _hasBearerToken = hasToken;
    notifyListeners();
  }

  void clear() {
    _loadEpoch++;
    _pendingCount = 0;
    _isSyncing = false;
    _lastMessage = null;
    _lastSyncedAt = null;
    _hasBearerToken = false;
    notifyListeners();
  }

  Future<void> setBaseUrl(String url, {bool allowLocalHttp = kDebugMode}) async {
    final trimmed = url.trim();
    if (trimmed.isNotEmpty) {
      final result = SyncApiClient.validateEndpointUrl(
        trimmed,
        allowLocalHttp: allowLocalHttp,
      );
      if (!result.isValid) {
        throw FormatException(result.error ?? 'Invalid synchronization URL.');
      }
    }
    _baseUrl = trimmed;
    await _prefs.setSyncBaseUrl(_baseUrl);
    notifyListeners();
  }

  Future<void> saveBearerToken(String token) async {
    await _tokenService.saveSyncBearerToken(token);
    _hasBearerToken = token.trim().isNotEmpty;
    notifyListeners();
  }

  Future<void> clearBearerToken() async {
    await _tokenService.deleteSyncBearerToken();
    _hasBearerToken = false;
    notifyListeners();
  }

  Future<SyncRunSummary> syncNow(String businessId, {String? bearerToken}) async {
    _isSyncing = true;
    notifyListeners();
    try {
      final summary = await _repo.syncNow(businessId, bearerToken: bearerToken);
      _pendingCount = summary.pendingCount;
      _lastMessage = summary.message;
      _lastSyncedAt = await _prefs.getLastSyncedAt();
      return summary;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }
}
