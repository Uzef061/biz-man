import 'package:flutter/foundation.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/preferences_service.dart';
import '../../domain/models/app_user.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider({AuthService? authService, PreferencesService? prefs})
      : _authService = authService ?? AuthService(),
        _prefs = prefs ?? PreferencesService.instance;

  final AuthService _authService;
  final PreferencesService _prefs;

  AppUser? _user;
  bool _initialized = false;
  bool _isBusy = false;
  bool _sessionExpired = false;
  String? _error;
  GuestLinkConflict? _pendingLinkConflict;

  AppUser? get user => _user;
  bool get initialized => _initialized;
  bool get isBusy => _isBusy;
  bool get sessionExpired => _sessionExpired;
  String? get error => _error;
  GuestLinkConflict? get pendingLinkConflict => _pendingLinkConflict;
  bool get isAuthenticated => _user != null;
  bool get isGuest => _user?.isGuest ?? true;
  bool get isFirebaseConfigured => _authService.isFirebaseConfigured;

  Future<void> initialize() async {
    await _authService.initialize();
    final savedUserId = await _prefs.getActiveUserId();
    if (savedUserId != null) {
      _user = await _authService.getUserById(savedUserId);
      if (_user != null && !_user!.isGuest && _authService.isFirebaseConfigured) {
        final active = await _authService.hasValidRemoteSession();
        if (!active) {
          // Keep user's local SQLite data visible & accessible; flag session expired.
          _sessionExpired = true;
        } else {
          await _authService.refreshAndStoreIdToken();
          _sessionExpired = false;
        }
      }
    }
    _initialized = true;
    notifyListeners();
  }

  Future<String?> refreshAuthToken({bool forceRefresh = false}) async {
    final token = await _authService.refreshAndStoreIdToken(
      forceRefresh: forceRefresh,
    );
    if (token == null && !isGuest && _authService.isFirebaseConfigured) {
      _sessionExpired = true;
      notifyListeners();
    }
    return token;
  }

  void markSessionExpired() {
    if (_sessionExpired) return;
    _sessionExpired = true;
    notifyListeners();
  }

  Future<bool> continueAsGuest() async {
    _isBusy = true;
    _error = null;
    _sessionExpired = false;
    _pendingLinkConflict = null;
    notifyListeners();
    try {
      final guest = await _authService.signInAsGuest();
      _user = guest;
      await _prefs.setActiveUserId(guest.id);
      return true;
    } catch (e) {
      _error = 'Failed to start guest session: ${e.runtimeType}';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<AuthResult> signInWithGoogle() async {
    _isBusy = true;
    _error = null;
    _pendingLinkConflict = null;
    notifyListeners();
    try {
      final result = await _authService.signInWithGoogle();
      if (result.isSuccess && result.user != null) {
        _user = result.user;
        _sessionExpired = false;
        await _prefs.setActiveUserId(_user!.id);
      } else if (result.error != null) {
        _error = result.error;
      }
      return result;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Non-destructively links an existing Guest session to a Google account.
  /// If both accounts already have local business data, sets
  /// [pendingLinkConflict] so the user chooses how to resolve without losing data.
  Future<AuthResult> linkGoogleAccount() async {
    if (_user == null || !_user!.isGuest) {
      return const AuthResult(error: 'Account is already linked.');
    }
    _isBusy = true;
    _error = null;
    _pendingLinkConflict = null;
    notifyListeners();
    try {
      final result = await _authService.signInWithGoogle(linkFromGuest: _user);
      if (result.hasConflict) {
        _pendingLinkConflict = result.conflict;
      } else if (result.isSuccess && result.user != null) {
        _user = result.user;
        _sessionExpired = false;
        await _prefs.setActiveUserId(_user!.id);
      } else if (result.error != null) {
        _error = result.error;
      }
      return result;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<AuthResult> resolveLinkConflict(GuestLinkResolution resolution) async {
    final conflict = _pendingLinkConflict;
    if (conflict == null) {
      return const AuthResult(error: 'No pending linking conflict.');
    }
    _isBusy = true;
    _error = null;
    notifyListeners();
    try {
      final result = await _authService.resolveGuestLinkConflict(
        conflict: conflict,
        resolution: resolution,
      );
      if (result.isSuccess && result.user != null) {
        _user = result.user;
        _sessionExpired = false;
        _pendingLinkConflict = null;
        await _prefs.setActiveUserId(_user!.id);
      } else if (result.error != null) {
        _error = result.error;
      }
      return result;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void clearLinkConflict() {
    _pendingLinkConflict = null;
    notifyListeners();
  }

  Future<void> signOut() async {
    _isBusy = true;
    notifyListeners();
    try {
      await _authService.signOut();
      await _prefs.setActiveUserId(null);
      _user = null;
      _error = null;
      _sessionExpired = false;
      _pendingLinkConflict = null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
