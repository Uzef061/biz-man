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
    Duration? debounceDuration,
    this._connectivityStream,
  })  : _repo = repository ?? SyncRepository(),
        _backupRepo = backupRepository ?? BackupRepository(),
        _prefs = prefs ?? PreferencesService.instance,
        _tokenService = tokenService ?? SecureTokenService.instance,
        _debounceDuration = debounceDuration ?? defaultDebounceDuration;

  static const Duration defaultDebounceDuration = Duration(seconds: 3);

  final SyncRepository _repo;
  final BackupRepository _backupRepo;
  final PreferencesService _prefs;
  final SecureTokenService _tokenService;
  final Duration _debounceDuration;
  final Stream<List<ConnectivityResult>>? _connectivityStream;

  /// Optional callback invoked when a foreground sync applies remote changes
  /// so UI providers can refresh without restarting the app.
  void Function(String businessId, int pulledCount)? onRemoteChangesApplied;

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _debounceTimer;
  Timer? _retryTimer;
  String? _monitoredBusinessId;
  String? _activeBusinessId;
  bool Function()? _isGuestProvider;
  bool _hasSeenConnectivityEvent = false;
  bool _disposed = false;

  @visibleForTesting
  bool get hasPendingDebounceTimer => _debounceTimer?.isActive ?? false;

  @visibleForTesting
  bool get hasPendingRetryTimer => _retryTimer?.isActive ?? false;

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

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _cancelTimers() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  /// Pauses scheduled debounce and retry timers (e.g. when the app moves to
  /// paused/detached lifecycle state) without clearing session state.
  void pauseTimers() {
    _cancelTimers();
  }

  bool _canAutoSync() =>
      !_disposed &&
      !_isGuestMode() &&
      _cloudSyncEnabled &&
      !_authExpired &&
      hasConfiguredEndpoint;

  /// Schedules a debounced automatic sync (default 3s) so rapid local writes
  /// coalesce into one batch upload. Preserves manual Sync Now (`force: true`).
  void scheduleDebouncedSync(String businessId, {Duration? delay}) {
    if (!_canAutoSync()) return;
    if (_activeBusinessId != null && _activeBusinessId != businessId) return;
    _activeBusinessId = businessId;
    final epoch = _loadEpoch;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(delay ?? _debounceDuration, () {
      _debounceTimer = null;
      if (_disposed || epoch != _loadEpoch || !_canAutoSync() || _isSyncing) {
        return;
      }
      unawaited(syncNow(businessId, force: false));
    });
  }

  Future<void> _scheduleRetryTimerIfNeeded(String businessId, int epoch) async {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (_disposed || epoch != _loadEpoch || !_canAutoSync()) return;

    final nextAt = await _repo.getEarliestNextRetryAt(businessId);
    if (_disposed || epoch != _loadEpoch || nextAt == null || !_canAutoSync()) {
      return;
    }

    final rawDelay = nextAt.difference(DateTime.now());
    final delay = rawDelay <= Duration.zero
        ? const Duration(milliseconds: 250)
        : rawDelay;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (_disposed || epoch != _loadEpoch || !_canAutoSync() || _isSyncing) {
        return;
      }
      unawaited(syncNow(businessId, force: false));
    });
  }

  /// Watches connectivity transitions and triggers push/pull sync when coming
  /// back online — even when there are zero pending local uploads.
  void startConnectivityMonitor(String businessId) {
    if (_monitoredBusinessId == businessId && _connSub != null) return;
    stopConnectivityMonitor();
    _monitoredBusinessId = businessId;
    _activeBusinessId = businessId;
    _hasSeenConnectivityEvent = false;
    try {
      final stream = _connectivityStream ?? Connectivity().onConnectivityChanged;
      _connSub = stream.listen((results) {
        if (_disposed) return;
        final online = results.any((r) => r != ConnectivityResult.none);
        final wasOffline = _isOffline;
        final isFirstEvent = !_hasSeenConnectivityEvent;
        _hasSeenConnectivityEvent = true;
        _isOffline = !online;
        _safeNotify();
        if (online &&
            (isFirstEvent || wasOffline || _pendingCount > 0) &&
            !_isSyncing &&
            _canAutoSync()) {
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
    _hasSeenConnectivityEvent = false;
  }

  @override
  void dispose() {
    _disposed = true;
    _loadEpoch++;
    stopConnectivityMonitor();
    _cancelTimers();
    super.dispose();
  }

  Future<void> refresh(String businessId) async {
    _activeBusinessId = businessId;
    final epoch = ++_loadEpoch;
    final pending = await _repo.getPendingCount(businessId);
    final conflicts = await _repo.getOpenConflicts(businessId);
    final lastSynced = await _repo.getLastSyncedAt(businessId);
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
    if (_disposed || epoch != _loadEpoch) return;
    _pendingCount = pending;
    _openConflicts = conflicts;
    _lastSyncedAt = lastSynced;
    _lastBackupAt = lastBackup;
    _baseUrl = url;
    _cloudSyncEnabled = enabled;
    _hasBearerToken = hasToken;
    _safeNotify();
    unawaited(_scheduleRetryTimerIfNeeded(businessId, epoch));
  }

  Future<void> setCloudSyncEnabled(bool enabled) async {
    _cloudSyncEnabled = enabled;
    await _prefs.setCloudSyncEnabled(enabled);
    if (!enabled) {
      _cancelTimers();
      _lastMessage = 'Cloud Sync is turned off. All changes stay saved locally.';
    } else if (_lastMessage?.contains('turned off') == true) {
      _lastMessage = null;
    }
    _safeNotify();
    if (enabled && _activeBusinessId != null && !_disposed) {
      unawaited(_scheduleRetryTimerIfNeeded(_activeBusinessId!, _loadEpoch));
    }
  }

  void clear() {
    stopConnectivityMonitor();
    _cancelTimers();
    _loadEpoch++;
    _activeBusinessId = null;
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
    _safeNotify();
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
    _safeNotify();
  }

  Future<void> saveBearerToken(String token) async {
    await _tokenService.saveSyncBearerToken(token);
    _hasBearerToken = token.trim().isNotEmpty;
    _authExpired = false;
    _safeNotify();
  }

  Future<void> clearBearerToken() async {
    await _tokenService.deleteSyncBearerToken();
    _hasBearerToken = false;
    _safeNotify();
  }

  Future<SyncRunSummary> syncNow(
    String businessId, {
    String? bearerToken,
    bool force = true,
  }) async {
    if (_disposed) {
      return const SyncRunSummary(
        success: false,
        syncedCount: 0,
        pulledCount: 0,
        pendingCount: 0,
        conflictCount: 0,
        message: 'Synchronization cancelled.',
      );
    }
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

    // Cancel any queued debounce since a sync is starting immediately.
    _debounceTimer?.cancel();
    _debounceTimer = null;

    _activeBusinessId ??= businessId;
    final epoch = _loadEpoch;
    _isSyncing = true;
    _safeNotify();
    try {
      final summary = await _repo.syncNow(
        businessId,
        bearerToken: bearerToken,
        force: force,
        isGuest: _isGuestMode(),
      );
      // Epoch / account-switch guard: never let a stale run overwrite a new session.
      if (_disposed ||
          epoch != _loadEpoch ||
          (_activeBusinessId != null && _activeBusinessId != businessId)) {
        return summary;
      }
      final lastSynced = await _repo.getLastSyncedAt(businessId);
      final conflicts = await _repo.getOpenConflicts(businessId);
      if (_disposed ||
          epoch != _loadEpoch ||
          (_activeBusinessId != null && _activeBusinessId != businessId)) {
        return summary;
      }
      _pendingCount = summary.pendingCount;
      _lastMessage = summary.message;
      _isOffline = summary.offline;
      _authExpired = summary.authExpired;
      _lastSyncedAt = lastSynced;
      _openConflicts = conflicts;
      if (summary.pulledCount > 0) {
        onRemoteChangesApplied?.call(businessId, summary.pulledCount);
      }
      unawaited(_scheduleRetryTimerIfNeeded(businessId, epoch));
      return summary;
    } finally {
      if (!_disposed && epoch == _loadEpoch) {
        _isSyncing = false;
        _safeNotify();
      }
    }
  }

  Future<BackupOperationResult> backupNow(
    String businessId, {
    String ownerUid = '',
    String? bearerToken,
  }) async {
    final epoch = _loadEpoch;
    _isBackingUp = true;
    _lastBackupMessage = null;
    _safeNotify();
    try {
      final result = await _backupRepo.uploadBackupToCloud(
        businessId,
        ownerUid: ownerUid,
        bearerToken: bearerToken,
        isGuest: _isGuestMode(),
      );
      if (_disposed || epoch != _loadEpoch) return result;
      _lastBackupMessage = result.message;
      _authExpired = result.authExpired;
      if (result.success) {
        _lastBackupAt = await _repo.getLastBackupAt(businessId);
      }
      return result;
    } finally {
      if (!_disposed && epoch == _loadEpoch) {
        _isBackingUp = false;
        _safeNotify();
      }
    }
  }

  Future<BackupOperationResult> restoreLatestBackup(
    String businessId, {
    bool allowOverwriteNewerLocal = false,
    String? bearerToken,
  }) async {
    final epoch = _loadEpoch;
    _isRestoring = true;
    _lastBackupMessage = null;
    _safeNotify();
    try {
      final result = await _backupRepo.restoreLatestFromCloud(
        businessId,
        allowOverwriteNewerLocal: allowOverwriteNewerLocal,
        bearerToken: bearerToken,
        isGuest: _isGuestMode(),
      );
      if (_disposed || epoch != _loadEpoch) return result;
      _lastBackupMessage = result.message;
      _authExpired = result.authExpired;
      if (result.success) {
        _lastBackupAt = await _repo.getLastBackupAt(businessId);
      }
      return result;
    } finally {
      if (!_disposed && epoch == _loadEpoch) {
        _isRestoring = false;
        _safeNotify();
      }
    }
  }

  Future<void> resolveConflict({
    required String businessId,
    required String conflictId,
    required String resolution, // keep_local | accept_remote
  }) async {
    final epoch = _loadEpoch;
    await _repo.resolveConflict(
      conflictId: conflictId,
      resolution: resolution,
    );
    if (_disposed || epoch != _loadEpoch) return;
    _openConflicts = await _repo.getOpenConflicts(businessId);
    _pendingCount = await _repo.getPendingCount(businessId);
    _safeNotify();
  }
}
