import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import '../../core/config/sync_config.dart';
import '../../data/repositories/backup_repository.dart';
import '../../data/repositories/sync_repository.dart';
import '../../data/services/preferences_service.dart';
import '../../data/services/secure_token_service.dart';
import '../../data/services/sync_api_client.dart';
import '../../domain/models/sync_conflict.dart';

enum SyncVisualState {
  idle,
  disabled,
  offline,
  pending,
  syncing,
  synced,
  conflict,
  authExpired,
  failed,
}

class SyncProvider extends ChangeNotifier {
  SyncProvider({
    SyncRepository? repository,
    BackupRepository? backupRepository,
    PreferencesService? prefs,
    SecureTokenService? tokenService,
  })  : _repo = repository ?? SyncRepository(),
        _backupRepo = backupRepository ?? BackupRepository(),
        _prefs = prefs ?? PreferencesService.instance,
        _tokenService = tokenService ?? SecureTokenService.instance;

  final SyncRepository _repo;
  final BackupRepository _backupRepo;
  final PreferencesService _prefs;
  final SecureTokenService _tokenService;

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  String? _monitoredBusinessId;
  bool Function()? _isGuestProvider;

  int _pendingCount = 0;
  bool _isSyncing = false;
  bool _isBackingUp = false;
  bool _isRestoring = false;
  bool _authExpired = false;
  bool _isOffline = false;
  bool _cloudSyncEnabled = true;
  String? _lastMessage;
  String? _lastSyncedAt;
  String? _lastBackupAt;
  String? _lastBackupMessage;
  String _baseUrl = '';
  bool _hasBearerToken = false;
  List<SyncConflict> _openConflicts = [];
  int _loadEpoch = 0;

  int get pendingCount => _pendingCount;
  bool get isSyncing => _isSyncing;
  bool get isBackingUp => _isBackingUp;
  bool get isRestoring => _isRestoring;
  bool get authExpired => _authExpired;
  bool get isOffline => _isOffline;
  bool get cloudSyncEnabled => _cloudSyncEnabled;
  String? get lastMessage => _lastMessage;
  String? get lastSyncedAt => _lastSyncedAt;
  String? get lastBackupAt => _lastBackupAt;
  String? get lastBackupMessage => _lastBackupMessage;
  String get baseUrl => _baseUrl;
  String get effectiveBaseUrl => SyncConfig.resolveBaseUrl(_baseUrl);
  bool get hasConfiguredEndpoint => effectiveBaseUrl.trim().isNotEmpty;
  bool get hasBearerToken => _hasBearerToken;
  List<SyncConflict> get openConflicts => _openConflicts;
  int get openConflictCount => _openConflicts.length;

  /// Connects SyncProvider to the active AuthProvider so Firebase ID tokens
  /// are fetched and refreshed automatically without user configuration.
  void attachAuthTokenProvider({
    required Future<String?> Function({bool forceRefresh}) tokenProvider,
    required bool Function() isGuestProvider,
  }) {
    _isGuestProvider = isGuestProvider;
    _repo.setTokenProvider(tokenProvider);
    _backupRepo.setTokenProvider(tokenProvider);
  }

  bool _isGuestMode() => _isGuestProvider?.call() ?? false;

  SyncVisualState get visualState {
    if (_isSyncing) return SyncVisualState.syncing;
    if (_isGuestMode()) return SyncVisualState.idle;
    if (!_cloudSyncEnabled) return SyncVisualState.disabled;
    if (_authExpired) return SyncVisualState.authExpired;
    if (_openConflicts.isNotEmpty) return SyncVisualState.conflict;
    if (_isOffline) return SyncVisualState.offline;
    if (_lastMessage != null && _lastMessage!.toLowerCase().contains('fail')) {
      return SyncVisualState.failed;
    }
    if (_pendingCount > 0) return SyncVisualState.pending;
    if (_lastSyncedAt != null) return SyncVisualState.synced;
    return SyncVisualState.idle;
  }

  /// Watches connectivity transitions and silently retries pending sync items
  /// (respecting exponential backoff) when the device returns online.
  void startConnectivityMonitor(String businessId) {
    if (_monitoredBusinessId == businessId && _connSub != null) return;
    stopConnectivityMonitor();
    _monitoredBusinessId = businessId;
    try {
      _connSub = Connectivity().onConnectivityChanged.listen((results) {
        final online = results.any((r) => r != ConnectivityResult.none);
        _isOffline = !online;
        notifyListeners();
        if (online &&
            !_isGuestMode() &&
            _cloudSyncEnabled &&
            !_isSyncing &&
            !_authExpired &&
            hasConfiguredEndpoint &&
            _pendingCount > 0) {
          unawaited(syncNow(businessId, force: false));
        }
      });
    } catch (_) {
      // Gracefully skip on test/unsupported environments.
    }
  }

  void stopConnectivityMonitor() {
    _connSub?.cancel();
    _connSub = null;
    _monitoredBusinessId = null;
  }

  @override
  void dispose() {
    stopConnectivityMonitor();
    super.dispose();
  }

  Future<void> refresh(String businessId) async {
    final epoch = ++_loadEpoch;
    final pending = await _repo.getPendingCount(businessId);
    final conflicts = await _repo.getOpenConflicts(businessId);
    final lastSynced = await _prefs.getLastSyncedAt();
    final lastBackup = await _repo.getLastBackupAt(businessId);
    final url = await _prefs.getSyncBaseUrl();
    final enabled = await _prefs.getCloudSyncEnabled();
    bool hasToken = false;
    try {
      final token = await _tokenService.readSyncBearerToken();
      hasToken = token != null && token.isNotEmpty;
    } catch (_) {
      hasToken = false;
    }
    if (epoch != _loadEpoch) return;
    _pendingCount = pending;
    _openConflicts = conflicts;
    _lastSyncedAt = lastSynced;
    _lastBackupAt = lastBackup;
    _baseUrl = url;
    _cloudSyncEnabled = enabled;
    _hasBearerToken = hasToken;
    notifyListeners();
  }

  Future<void> setCloudSyncEnabled(bool enabled) async {
    _cloudSyncEnabled = enabled;
    await _prefs.setCloudSyncEnabled(enabled);
    if (!enabled) {
      _lastMessage = 'Cloud Sync is turned off. All changes stay saved locally.';
    } else if (_lastMessage?.contains('turned off') == true) {
      _lastMessage = null;
    }
    notifyListeners();
  }

  void clear() {
    stopConnectivityMonitor();
    _loadEpoch++;
    _pendingCount = 0;
    _isSyncing = false;
    _isBackingUp = false;
    _isRestoring = false;
    _authExpired = false;
    _isOffline = false;
    _lastMessage = null;
    _lastSyncedAt = null;
    _lastBackupAt = null;
    _lastBackupMessage = null;
    _openConflicts = [];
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
    _authExpired = false;
    notifyListeners();
  }

  Future<void> clearBearerToken() async {
    await _tokenService.deleteSyncBearerToken();
    _hasBearerToken = false;
    notifyListeners();
  }

  Future<SyncRunSummary> syncNow(
    String businessId, {
    String? bearerToken,
    bool force = true,
  }) async {
    if (_isSyncing) {
      return SyncRunSummary(
        success: false,
        syncedCount: 0,
        pulledCount: 0,
        pendingCount: _pendingCount,
        conflictCount: _openConflicts.length,
        message: 'Synchronization is already in progress.',
      );
    }
    _isSyncing = true;
    notifyListeners();
    try {
      final summary = await _repo.syncNow(
        businessId,
        bearerToken: bearerToken,
        force: force,
        isGuest: _isGuestMode(),
      );
      _pendingCount = summary.pendingCount;
      _lastMessage = summary.message;
      _isOffline = summary.offline;
      _authExpired = summary.authExpired;
      _lastSyncedAt = await _prefs.getLastSyncedAt();
      _openConflicts = await _repo.getOpenConflicts(businessId);
      return summary;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<BackupOperationResult> backupNow(
    String businessId, {
    String ownerUid = '',
    String? bearerToken,
  }) async {
    _isBackingUp = true;
    _lastBackupMessage = null;
    notifyListeners();
    try {
      final result = await _backupRepo.uploadBackupToCloud(
        businessId,
        ownerUid: ownerUid,
        bearerToken: bearerToken,
        isGuest: _isGuestMode(),
      );
      _lastBackupMessage = result.message;
      _authExpired = result.authExpired;
      if (result.success) {
        _lastBackupAt = await _repo.getLastBackupAt(businessId);
      }
      return result;
    } finally {
      _isBackingUp = false;
      notifyListeners();
    }
  }

  Future<BackupOperationResult> restoreLatestBackup(
    String businessId, {
    bool allowOverwriteNewerLocal = false,
    String? bearerToken,
  }) async {
    _isRestoring = true;
    _lastBackupMessage = null;
    notifyListeners();
    try {
      final result = await _backupRepo.restoreLatestFromCloud(
        businessId,
        allowOverwriteNewerLocal: allowOverwriteNewerLocal,
        bearerToken: bearerToken,
        isGuest: _isGuestMode(),
      );
      _lastBackupMessage = result.message;
      _authExpired = result.authExpired;
      if (result.success) {
        _lastBackupAt = await _repo.getLastBackupAt(businessId);
      }
      return result;
    } finally {
      _isRestoring = false;
      notifyListeners();
    }
  }

  Future<void> resolveConflict({
    required String businessId,
    required String conflictId,
    required String resolution, // keep_local | accept_remote
  }) async {
    await _repo.resolveConflict(
      conflictId: conflictId,
      resolution: resolution,
    );
    _openConflicts = await _repo.getOpenConflicts(businessId);
    _pendingCount = await _repo.getPendingCount(businessId);
    notifyListeners();
  }
}
