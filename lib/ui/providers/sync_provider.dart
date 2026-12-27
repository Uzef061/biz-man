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

  int get pendingCount => _pendingCount;
  bool get isSyncing => _isSyncing;
  String? get lastMessage => _lastMessage;
  String? get lastSyncedAt => _lastSyncedAt;
  String get baseUrl => _baseUrl;

  Future<void> refresh(String businessId) async {
    _pendingCount = await _repo.getPendingCount(businessId);
    _lastSyncedAt = await _prefs.getLastSyncedAt();
    _baseUrl = await _prefs.getSyncBaseUrl();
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
