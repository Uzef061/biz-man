import 'package:flutter/foundation.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/services/preferences_service.dart';

class SyncProvider extends ChangeNotifier {
  SyncProvider({SyncRepository? repository, PreferencesService? prefs})
      : _repo = repository ?? SyncRepository(),
        _prefs = prefs ?? PreferencesService.instance;

  final SyncRepository _repo;
  final PreferencesService _prefs;

  int _pendingCount = 0;
  bool _isSyncing = false;
  String? _lastMessage;
  String? _lastSyncedAt;
  String _baseUrl = '';
  int _loadEpoch = 0;

  int get pendingCount => _pendingCount;
  bool get isSyncing => _isSyncing;
  String? get lastMessage => _lastMessage;
  String? get lastSyncedAt => _lastSyncedAt;
  String get baseUrl => _baseUrl;

  Future<void> refresh(String businessId) async {
    final epoch = ++_loadEpoch;
    final pending = await _repo.getPendingCount(businessId);
    final lastSynced = await _prefs.getLastSyncedAt();
    final url = await _prefs.getSyncBaseUrl();
    if (epoch != _loadEpoch) return;
    _pendingCount = pending;
    _lastSyncedAt = lastSynced;
    _baseUrl = url;
    notifyListeners();
  }

  void clear() {
    _loadEpoch++;
    _pendingCount = 0;
    _isSyncing = false;
    _lastMessage = null;
    _lastSyncedAt = null;
    notifyListeners();
  }

  Future<void> setBaseUrl(String url) async {
    _baseUrl = url.trim();
    await _prefs.setSyncBaseUrl(_baseUrl);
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
