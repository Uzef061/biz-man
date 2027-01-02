import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../core/utils/id_generator.dart';
import '../../domain/models/app_user.dart';
import '../../firebase_options.dart';
import '../database/database_helper.dart';
import 'secure_token_service.dart';

enum AuthFailureKind {
  none,
  cancelled,
  firebaseNotConfigured,
  configurationError,
  networkError,
  platformError,
  sessionExpired,
  accountConflict,
  other,
}

enum GuestLinkResolution {
  /// Reassigns guest businesses under the existing Google user so both
  /// datasets remain intact without overwriting any records.
  mergeKeepBoth,

  /// Switches to the existing Google user's business while leaving all guest
  /// records completely preserved and untouched locally.
  keepExistingOnly,
}

class RemoteGoogleProfile {
  const RemoteGoogleProfile({
    required this.uid,
    this.displayName,
    this.email,
    this.photoUrl,
    this.idToken,
  });

  final String uid;
  final String? displayName;
  final String? email;
  final String? photoUrl;
  final String? idToken;
}

class GuestLinkConflict {
  const GuestLinkConflict({
    required this.guestUser,
    required this.existingAccount,
    required this.guestBusinessNames,
    required this.existingBusinessNames,
    required this.remoteProfile,
  });

  final AppUser guestUser;
  final AppUser existingAccount;
  final List<String> guestBusinessNames;
  final List<String> existingBusinessNames;
  final RemoteGoogleProfile remoteProfile;
}

class AuthResult {
  const AuthResult({
    this.user,
    this.cancelled = false,
    this.error,
    this.firebaseNotConfigured = false,
    this.failureKind = AuthFailureKind.none,
    this.diagnosticCode,
    this.conflict,
  });

  final AppUser? user;
  final bool cancelled;
  final String? error;
  final bool firebaseNotConfigured;
  final AuthFailureKind failureKind;
  final String? diagnosticCode;
  final GuestLinkConflict? conflict;

  bool get isSuccess =>
      user != null && error == null && !cancelled && conflict == null;

  bool get hasConflict => conflict != null;
}

/// Platform adapter over Firebase Auth + Google Sign-In so authentication,
/// token refresh, cancellation, network failure, and account-linking conflict
/// flows are fully unit-testable without real Firebase credentials.
abstract class AuthPlatformAdapter {
  bool get isConfigured;
  Future<void> initialize();
  Future<RemoteGoogleProfile?> signInWithGoogle();
  Future<String?> refreshIdToken({bool forceRefresh = false});
  Future<bool> hasActiveRemoteSession();
  Future<void> signOut();
}

class _FirebaseGoogleAuthAdapter implements AuthPlatformAdapter {
  bool _firebaseAvailable = false;
  bool _googleInitialized = false;

  @override
  bool get isConfigured => _firebaseAvailable;

  Future<void> _initializeGoogleSignIn() async {
    if (kIsWeb || _googleInitialized) return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      await GoogleSignIn.instance.initialize(
        serverClientId: DefaultFirebaseOptions.androidWebClientId,
      );
    } else {
      await GoogleSignIn.instance.initialize();
    }
    _googleInitialized = true;
  }

  @override
  Future<void> initialize() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _firebaseAvailable = Firebase.apps.isNotEmpty;
    } on UnsupportedError catch (e) {
      _firebaseAvailable = false;
      debugPrint(
        '[BizManager][Auth] Firebase not configured for platform (offline-first): ${e.message}',
      );
    } catch (e) {
      _firebaseAvailable = false;
      debugPrint(
        '[BizManager][Auth] Firebase not configured (offline-first): ${e.runtimeType}',
      );
    }

    if (_firebaseAvailable && !kIsWeb && !_googleInitialized) {
      try {
        await _initializeGoogleSignIn();
      } catch (e) {
        debugPrint(
          '[BizManager][Auth] GoogleSignIn init skipped: ${e.runtimeType}',
        );
      }
    }
  }

  @override
  Future<RemoteGoogleProfile?> signInWithGoogle() async {
    final UserCredential credential;
    if (kIsWeb) {
      credential = await FirebaseAuth.instance.signInWithPopup(
        GoogleAuthProvider(),
      );
    } else {
      await _initializeGoogleSignIn();
      final GoogleSignInAccount googleUser =
          await GoogleSignIn.instance.authenticate();
      final GoogleSignInAuthentication googleAuth = googleUser.authentication;
      final idToken = googleAuth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw StateError(
          'Google Sign-In did not return an ID token. Verify SHA-1/SHA-256 '
          'fingerprints and the Web Client ID in Firebase Console.',
        );
      }
      final authCred = GoogleAuthProvider.credential(
        idToken: idToken,
      );
      credential = await FirebaseAuth.instance.signInWithCredential(authCred);
    }

    final fbUser = credential.user;
    if (fbUser == null) return null;
    String? token;
    try {
      token = await fbUser.getIdToken();
    } catch (_) {
      token = null;
    }
    return RemoteGoogleProfile(
      uid: fbUser.uid,
      displayName: fbUser.displayName,
      email: fbUser.email,
      photoUrl: fbUser.photoURL,
      idToken: token,
    );
  }

  @override
  Future<String?> refreshIdToken({bool forceRefresh = false}) async {
    if (!_firebaseAvailable) return null;
    final fbUser = FirebaseAuth.instance.currentUser;
    if (fbUser == null) return null;
    return fbUser.getIdToken(forceRefresh);
  }

  @override
  Future<bool> hasActiveRemoteSession() async {
    if (!_firebaseAvailable) return false;
    return FirebaseAuth.instance.currentUser != null;
  }

  @override
  Future<void> signOut() async {
    if (!_firebaseAvailable) return;
    try {
      if (!kIsWeb && _googleInitialized) {
        await GoogleSignIn.instance.signOut();
      }
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint('[BizManager][Auth] Sign-out error: ${e.runtimeType}');
    }
  }
}

/// Handles Firebase + Google Sign-In (google_sign_in 7.x API), secure token
/// persistence, offline Guest mode, and conflict-safe Guest -> Google linking.
class AuthService {
  AuthService({
    DatabaseHelper? dbHelper,
    AuthPlatformAdapter? adapter,
    SecureTokenService? tokenService,
  })  : _dbHelper = dbHelper ?? DatabaseHelper.instance,
        _adapter = adapter ?? _FirebaseGoogleAuthAdapter(),
        _tokenService = tokenService ?? SecureTokenService.instance;

  final DatabaseHelper _dbHelper;
  final AuthPlatformAdapter _adapter;
  final SecureTokenService _tokenService;

  bool get isFirebaseConfigured => _adapter.isConfigured;

  Future<void> initialize() => _adapter.initialize();

  /// Creates or restores a local Guest user persisted in SQLite.
  Future<AppUser> signInAsGuest() async {
    final db = await _dbHelper.database;
    final existing = await db.query(
      'users',
      where: 'is_guest = 1',
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (existing.isNotEmpty) {
      return AppUser.fromMap(existing.first);
    }

    final now = DateTime.now();
    final guest = AppUser(
      id: IdGenerator.newId(),
      isGuest: true,
      displayName: 'Guest Owner',
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('users', guest.toMap());
    return guest;
  }

  Future<AppUser?> getUserById(String id) async {
    final db = await _dbHelper.database;
    final rows =
        await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return AppUser.fromMap(rows.first);
  }

  Future<bool> hasValidRemoteSession() async {
    try {
      return await _adapter.hasActiveRemoteSession();
    } catch (_) {
      return false;
    }
  }

  /// Refreshes and persists the Firebase ID token in secure storage (never
  /// SharedPreferences and never logged).
  Future<String?> refreshAndStoreIdToken({bool forceRefresh = false}) async {
    try {
      final token = await _adapter.refreshIdToken(forceRefresh: forceRefresh);
      if (token != null && token.isNotEmpty) {
        await _tokenService.saveAuthToken(token);
        return token;
      }
      if (forceRefresh) return null;
      return await _tokenService.readAuthToken();
    } catch (_) {
      return null;
    }
  }

  /// Signs in with Google via Firebase Auth.
  /// If [linkFromGuest] is provided and both the guest and target Google
  /// account already own business data locally, returns a [GuestLinkConflict]
  /// so the user chooses how to proceed instead of silently overwriting data.
  Future<AuthResult> signInWithGoogle({AppUser? linkFromGuest}) async {
    if (!_adapter.isConfigured) {
      return const AuthResult(
        firebaseNotConfigured: true,
        failureKind: AuthFailureKind.firebaseNotConfigured,
        error:
            'Firebase is not configured in this build. Add google-services.json '
            '/ GoogleService-Info.plist and run `flutterfire configure` '
            '(see FIREBASE_SETUP.md). You can continue using Guest mode offline.',
      );
    }

    try {
      final profile = await _adapter.signInWithGoogle();
      if (profile == null) {
        return const AuthResult(
          failureKind: AuthFailureKind.other,
          error: 'Unable to retrieve Google account details.',
        );
      }

      if (profile.idToken != null && profile.idToken!.isNotEmpty) {
        await _persistTokenSafely(profile.idToken!);
      }

      return await _persistOrLinkUser(profile: profile, linkFromGuest: linkFromGuest);
    } on GoogleSignInException catch (e) {
      return mapGoogleSignInException(e);
    } on FirebaseAuthException catch (e) {
      return mapFirebaseAuthException(e);
    } on PlatformException catch (e) {
      final safeMsg = sanitizeDiagnostic(e.message);
      debugPrint(
        '[BizManager][Auth] PlatformException code=${e.code} message=$safeMsg',
      );
      final combined = '${e.code} ${safeMsg ?? ''}'.toLowerCase();
      if (_looksLikeNetworkError(combined)) {
        return AuthResult(
          failureKind: AuthFailureKind.networkError,
          diagnosticCode: 'platform/${e.code}',
          error:
              'Network unavailable during Google Sign-In. Check your connection or continue offline as Guest.',
        );
      }
      if (_looksLikeConfigError(combined)) {
        return AuthResult(
          failureKind: AuthFailureKind.configurationError,
          diagnosticCode: 'platform/${e.code}',
          error:
              'Google Sign-In configuration error (${e.code}): '
              '${safeMsg ?? 'Verify SHA-1/SHA-256 fingerprints and OAuth settings in Firebase Console.'}',
        );
      }
      return AuthResult(
        failureKind: AuthFailureKind.platformError,
        diagnosticCode: 'platform/${e.code}',
        error:
            'Google Sign-In platform error (${e.code})${safeMsg != null ? ': $safeMsg' : '.'}',
      );
    } on StateError catch (e) {
      final safeMsg = sanitizeDiagnostic(e.message);
      debugPrint('[BizManager][Auth] StateError during sign-in: $safeMsg');
      return AuthResult(
        failureKind: AuthFailureKind.configurationError,
        diagnosticCode: 'state_error',
        error: safeMsg ??
            'Google Sign-In could not complete. Verify Firebase OAuth configuration and SHA-1/SHA-256 fingerprints.',
      );
    } catch (e) {
      debugPrint('[BizManager][Auth] Unexpected sign-in error: ${e.runtimeType}');
      return AuthResult(
        failureKind: AuthFailureKind.other,
        diagnosticCode: e.runtimeType.toString(),
        error: 'Sign-in failed (${e.runtimeType}).',
      );
    }
  }

  static final RegExp _jwtLikePattern =
      RegExp(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9._-]+');
  static final RegExp _secretAssignPattern = RegExp(
    r'(id_?token|access_?token|refresh_?token|bearer|secret|password)\s*[:=]\s*\S+',
    caseSensitive: false,
  );

  /// Redacts token-like substrings and bounds length so diagnostic logs and
  /// user-visible errors never expose credentials.
  @visibleForTesting
  static String? sanitizeDiagnostic(String? raw) {
    if (raw == null) return null;
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    cleaned = cleaned.replaceAll(_jwtLikePattern, '[REDACTED]');
    cleaned = cleaned.replaceAll(_secretAssignPattern, r'$1=[REDACTED]');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.length > 240) {
      cleaned = '${cleaned.substring(0, 240)}…';
    }
    return cleaned;
  }

  static bool _looksLikeNetworkError(String lower) =>
      lower.contains('network') ||
      lower.contains('offline') ||
      lower.contains('timeout') ||
      lower.contains('timed out') ||
      lower.contains('unreachable') ||
      lower.contains('connection');

  static bool _looksLikeConfigError(String lower) =>
      lower.contains('reauth') ||
      lower.contains('[16]') ||
      lower.contains('28444') ||
      lower.contains('developer') ||
      lower.contains('api exception: 10') ||
      lower.contains('status code 10') ||
      lower.contains('sha') ||
      lower.contains('fingerprint') ||
      lower.contains('oauth') ||
      lower.contains('serverclientid') ||
      lower.contains('client_id') ||
      lower.contains('misconfigur') ||
      lower.contains('not set up') ||
      lower.contains('package name') ||
      lower.contains('signature') ||
      lower.contains('unauthorized');

  /// Maps [GoogleSignInException] accurately without misclassifying Android
  /// Credential Manager configuration/reauth errors (`[16]`, `[28444]`, SHA-1
  /// mismatch) as genuine user cancellations.
  @visibleForTesting
  static AuthResult mapGoogleSignInException(GoogleSignInException e) {
    final safeDesc = sanitizeDiagnostic(e.description);
    final detailsType = e.details?.runtimeType.toString();
    debugPrint(
      '[BizManager][Auth] GoogleSignInException code=${e.code.name} '
      'desc=${safeDesc ?? "<none>"} detailsType=${detailsType ?? "<none>"}',
    );
    final lower = (safeDesc ?? '').toLowerCase();

    if (e.code == GoogleSignInExceptionCode.canceled) {
      if (_looksLikeConfigError(lower)) {
        return AuthResult(
          failureKind: AuthFailureKind.configurationError,
          diagnosticCode: 'google_sign_in/canceled_config',
          error:
              'Google Sign-In was rejected by Google Play Services '
              '(${safeDesc ?? 'configuration error'}). '
              'This usually means the APK SHA-1/SHA-256 fingerprint does not '
              'match Firebase Console (GitHub Actions generates a new debug '
              'keystore on every build unless a persistent keystore is configured).',
        );
      }
      if (_looksLikeNetworkError(lower)) {
        return AuthResult(
          failureKind: AuthFailureKind.networkError,
          diagnosticCode: 'google_sign_in/canceled_network',
          error:
              'Google Sign-In could not reach Google servers. Check your '
              'internet connection or continue offline as Guest.',
        );
      }
      return const AuthResult(
        cancelled: true,
        failureKind: AuthFailureKind.cancelled,
        diagnosticCode: 'google_sign_in/canceled',
      );
    }

    if (e.code == GoogleSignInExceptionCode.clientConfigurationError ||
        e.code == GoogleSignInExceptionCode.providerConfigurationError) {
      return AuthResult(
        failureKind: AuthFailureKind.configurationError,
        diagnosticCode: 'google_sign_in/${e.code.name}',
        error:
            'Google Sign-In configuration error (${e.code.name})'
            '${safeDesc != null ? ': $safeDesc' : '.'} '
            'Verify package name, SHA-1/SHA-256 fingerprints of this APK, '
            'and Web Client ID in Firebase Console.',
      );
    }

    if (e.code == GoogleSignInExceptionCode.uiUnavailable) {
      return AuthResult(
        failureKind: AuthFailureKind.platformError,
        diagnosticCode: 'google_sign_in/${e.code.name}',
        error:
            'Google Sign-In screen is unavailable right now. Please try again.',
      );
    }

    if (e.code == GoogleSignInExceptionCode.interrupted) {
      return AuthResult(
        failureKind: AuthFailureKind.platformError,
        diagnosticCode: 'google_sign_in/${e.code.name}',
        error:
            'Google Sign-In was interrupted'
            '${safeDesc != null ? ': $safeDesc' : '.'} Please try again.',
      );
    }

    if (e.code == GoogleSignInExceptionCode.userMismatch) {
      return AuthResult(
        failureKind: AuthFailureKind.other,
        diagnosticCode: 'google_sign_in/${e.code.name}',
        error:
            'The selected Google account does not match the active session. '
            'Sign out and try again.',
      );
    }

    if (_looksLikeNetworkError(lower)) {
      return AuthResult(
        failureKind: AuthFailureKind.networkError,
        diagnosticCode: 'google_sign_in/${e.code.name}',
        error:
            'Network unavailable. Check your connection or continue offline as Guest.',
      );
    }

    if (_looksLikeConfigError(lower)) {
      return AuthResult(
        failureKind: AuthFailureKind.configurationError,
        diagnosticCode: 'google_sign_in/${e.code.name}',
        error:
            'Google Sign-In configuration error: ${safeDesc ?? e.code.name}. '
            'Verify this APK\'s SHA-1/SHA-256 fingerprints in Firebase Console.',
      );
    }

    return AuthResult(
      failureKind: AuthFailureKind.other,
      diagnosticCode: 'google_sign_in/${e.code.name}',
      error: 'Google Sign-In failed: ${safeDesc ?? e.code.name}',
    );
  }

  /// Maps [FirebaseAuthException] to actionable, token-safe results.
  @visibleForTesting
  static AuthResult mapFirebaseAuthException(FirebaseAuthException e) {
    final safeMsg = sanitizeDiagnostic(e.message);
    debugPrint(
      '[BizManager][Auth] FirebaseAuthException code=${e.code} '
      'msg=${safeMsg ?? "<none>"}',
    );
    final code = e.code.toLowerCase();
    if (_looksLikeNetworkError(code) ||
        _looksLikeNetworkError((safeMsg ?? '').toLowerCase())) {
      return AuthResult(
        failureKind: AuthFailureKind.networkError,
        diagnosticCode: 'firebase_auth/${e.code}',
        error:
            'Network error during sign-in. Your local data is safe; try again when online.',
      );
    }
    if (code.contains('token-expired') || code.contains('user-token-expired')) {
      return AuthResult(
        failureKind: AuthFailureKind.sessionExpired,
        diagnosticCode: 'firebase_auth/${e.code}',
        error: 'Your session has expired. Please sign in with Google again.',
      );
    }
    if (code == 'operation-not-allowed' ||
        code == 'invalid-api-key' ||
        code == 'app-not-authorized' ||
        code == 'invalid-credential') {
      return AuthResult(
        failureKind: AuthFailureKind.configurationError,
        diagnosticCode: 'firebase_auth/${e.code}',
        error:
            'Firebase authentication error (${e.code})'
            '${safeMsg != null ? ': $safeMsg' : '.'} '
            'Verify Google provider, API key, and SHA-1/SHA-256 fingerprints in Firebase Console.',
      );
    }
    return AuthResult(
      failureKind: AuthFailureKind.other,
      diagnosticCode: 'firebase_auth/${e.code}',
      error: 'Authentication error (${e.code}): ${safeMsg ?? e.code}',
    );
  }

  Future<AuthResult> _persistOrLinkUser({
    required RemoteGoogleProfile profile,
    AppUser? linkFromGuest,
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final existingRows = await db.query(
      'users',
      where: 'firebase_uid = ?',
      whereArgs: [profile.uid],
      limit: 1,
    );

    if (linkFromGuest != null &&
        linkFromGuest.isGuest &&
        existingRows.isNotEmpty &&
        existingRows.first['id'] != linkFromGuest.id) {
      final targetUser = AppUser.fromMap(existingRows.first);
      final guestBiz = await db.query(
        'business_profiles',
        columns: ['id', 'name'],
        where: 'owner_user_id = ?',
        whereArgs: [linkFromGuest.id],
      );
      final targetBiz = await db.query(
        'business_profiles',
        columns: ['id', 'name'],
        where: 'owner_user_id = ?',
        whereArgs: [targetUser.id],
      );

      // Both accounts already contain business records -> never silently overwrite!
      if (guestBiz.isNotEmpty && targetBiz.isNotEmpty) {
        return AuthResult(
          failureKind: AuthFailureKind.accountConflict,
          conflict: GuestLinkConflict(
            guestUser: linkFromGuest,
            existingAccount: targetUser,
            guestBusinessNames: guestBiz.map((r) => r['name'] as String).toList(),
            existingBusinessNames:
                targetBiz.map((r) => r['name'] as String).toList(),
            remoteProfile: profile,
          ),
        );
      }

      // Only one side has data -> safe atomic merge/reassign preserving all IDs.
      final merged = await resolveGuestLinkConflict(
        conflict: GuestLinkConflict(
          guestUser: linkFromGuest,
          existingAccount: targetUser,
          guestBusinessNames: guestBiz.map((r) => r['name'] as String).toList(),
          existingBusinessNames:
              targetBiz.map((r) => r['name'] as String).toList(),
          remoteProfile: profile,
        ),
        resolution: GuestLinkResolution.mergeKeepBoth,
      );
      return merged;
    }

    final AppUser saved = await db.transaction((txn) async {
      if (linkFromGuest != null && linkFromGuest.isGuest) {
        // Upgrade guest user in place so every owner_user_id FK remains valid.
        final upgraded = linkFromGuest.copyWith(
          isGuest: false,
          displayName: profile.displayName ?? linkFromGuest.displayName,
          email: profile.email,
          photoUrl: profile.photoUrl,
          firebaseUid: profile.uid,
          updatedAt: now,
        );
        await txn.update(
          'users',
          upgraded.toMap(),
          where: 'id = ?',
          whereArgs: [upgraded.id],
        );
        final guestBusinesses = await txn.query(
          'business_profiles',
          where: 'owner_user_id = ?',
          whereArgs: [upgraded.id],
        );
        for (final row in guestBusinesses) {
          final nextVer = (row['version'] as int? ?? 1) + 1;
          final updatedBiz = {
            ...row,
            'version': nextVer,
            'sync_status': 'pending',
            'updated_at': now.toIso8601String(),
          };
          await txn.update(
            'business_profiles',
            {'version': nextVer, 'sync_status': 'pending', 'updated_at': now.toIso8601String()},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          await _dbHelper.enqueueSync(
            txn,
            businessId: row['id'] as String,
            entityType: 'business_profile',
            entityId: row['id'] as String,
            operation: 'update',
            payload: updatedBiz,
            version: nextVer,
          );
        }
        return upgraded;
      }

      if (existingRows.isNotEmpty) {
        final refreshed = AppUser.fromMap(existingRows.first).copyWith(
          isGuest: false,
          displayName: profile.displayName ?? existingRows.first['display_name'] as String?,
          email: profile.email ?? existingRows.first['email'] as String?,
          photoUrl: profile.photoUrl ?? existingRows.first['photo_url'] as String?,
          updatedAt: now,
        );
        await txn.update(
          'users',
          refreshed.toMap(),
          where: 'id = ?',
          whereArgs: [refreshed.id],
        );
        return refreshed;
      }

      final created = AppUser(
        id: IdGenerator.newId(),
        isGuest: false,
        displayName: profile.displayName ?? 'Business Owner',
        email: profile.email,
        photoUrl: profile.photoUrl,
        firebaseUid: profile.uid,
        createdAt: now,
        updatedAt: now,
      );
      await txn.insert('users', created.toMap());
      return created;
    });

    return AuthResult(user: saved);
  }

  /// Resolves a [GuestLinkConflict] atomically without deleting or overwriting
  /// any business records from either account.
  Future<AuthResult> resolveGuestLinkConflict({
    required GuestLinkConflict conflict,
    required GuestLinkResolution resolution,
  }) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final saved = await db.transaction((txn) async {
      final target = conflict.existingAccount.copyWith(
        isGuest: false,
        displayName: conflict.remoteProfile.displayName ??
            conflict.existingAccount.displayName,
        email: conflict.remoteProfile.email ?? conflict.existingAccount.email,
        photoUrl:
            conflict.remoteProfile.photoUrl ?? conflict.existingAccount.photoUrl,
        updatedAt: now,
      );
      await txn.update(
        'users',
        target.toMap(),
        where: 'id = ?',
        whereArgs: [target.id],
      );

      if (resolution == GuestLinkResolution.mergeKeepBoth) {
        final guestBizRows = await txn.query(
          'business_profiles',
          where: 'owner_user_id = ?',
          whereArgs: [conflict.guestUser.id],
        );
        for (final row in guestBizRows) {
          final nextVer = (row['version'] as int? ?? 1) + 1;
          final updatedBiz = {
            ...row,
            'owner_user_id': target.id,
            'version': nextVer,
            'sync_status': 'pending',
            'updated_at': now.toIso8601String(),
          };
          await txn.update(
            'business_profiles',
            {
              'owner_user_id': target.id,
              'version': nextVer,
              'sync_status': 'pending',
              'updated_at': now.toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [row['id']],
          );
          await _dbHelper.enqueueSync(
            txn,
            businessId: row['id'] as String,
            entityType: 'business_profile',
            entityId: row['id'] as String,
            operation: 'update',
            payload: updatedBiz,
            version: nextVer,
          );
        }
      }
      // On keepExistingOnly, guest user & guest businesses stay untouched locally!
      return target;
    });

    return AuthResult(user: saved);
  }

  Future<void> _persistTokenSafely(String token) async {
    try {
      await _tokenService.saveAuthToken(token);
    } catch (_) {
      // Never fail local sign-in if platform secure storage is unavailable in tests.
    }
  }

  Future<void> signOut() async {
    try {
      await _tokenService.deleteAuthToken();
    } catch (_) {}
    await _adapter.signOut();
  }
}
