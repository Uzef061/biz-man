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
  String? _error;

  AppUser? get user => _user;
  bool get initialized => _initialized;
  bool get isBusy => _isBusy;
  String? get error => _error;
  bool get isAuthenticated => _user != null;
  bool get isGuest => _user?.isGuest ?? true;
  bool get isFirebaseConfigured => _authService.isFirebaseConfigured;

  Future<void> initialize() async {
    await _authService.initialize();
    final savedUserId = await _prefs.getActiveUserId();
    if (savedUserId != null) {
      _user = await _authService.getUserById(savedUserId);
    }
    _initialized = true;
    notifyListeners();
  }

  Future<bool> continueAsGuest() async {
    _isBusy = true;
    _error = null;
    notifyListeners();
    try {
      final guest = await _authService.signInAsGuest();
      _user = guest;
      await _prefs.setActiveUserId(guest.id);
      return true;
    } catch (e) {
      _error = 'Failed to start guest session: $e';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<AuthResult> signInWithGoogle() async {
    _isBusy = true;
    _error = null;
    notifyListeners();
    try {
      final result = await _authService.signInWithGoogle();
      if (result.isSuccess && result.user != null) {
        _user = result.user;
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
  Future<AuthResult> linkGoogleAccount() async {
    if (_user == null || !_user!.isGuest) {
      return const AuthResult(error: 'Account is already linked.');
    }
    _isBusy = true;
    _error = null;
    notifyListeners();
    try {
      final result = await _authService.signInWithGoogle(linkFromGuest: _user);
      if (result.isSuccess && result.user != null) {
        _user = result.user;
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

  Future<void> signOut() async {
    _isBusy = true;
    notifyListeners();
    try {
      await _authService.signOut();
      await _prefs.setActiveUserId(null);
      _user = null;
      _error = null;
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
