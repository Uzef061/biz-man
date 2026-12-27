import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../core/utils/id_generator.dart';
import '../../domain/models/app_user.dart';
import '../database/database_helper.dart';

class AuthResult {
  const AuthResult({
    this.user,
    this.cancelled = false,
    this.error,
    this.firebaseNotConfigured = false,
  });

  final AppUser? user;
  final bool cancelled;
  final String? error;
  final bool firebaseNotConfigured;

  bool get isSuccess => user != null && error == null && !cancelled;
}

/// Handles Firebase + Google Sign-In (google_sign_in 7.x API) as well as
/// offline Guest mode and non-destructive Guest -> Google account linking.
class AuthService {
  AuthService({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;
  bool _firebaseAvailable = false;
  bool _googleInitialized = false;

  bool get isFirebaseConfigured => _firebaseAvailable;

  Future<void> initialize() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _firebaseAvailable = Firebase.apps.isNotEmpty;
    } catch (e) {
      _firebaseAvailable = false;
      debugPrint('Firebase not configured (running offline-first): $e');
    }

    if (_firebaseAvailable && !kIsWeb && !_googleInitialized) {
      try {
        await GoogleSignIn.instance.initialize();
        _googleInitialized = true;
      } catch (e) {
        debugPrint('GoogleSignIn initialization skipped: $e');
      }
    }
  }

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
    final rows = await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return AppUser.fromMap(rows.first);
  }

  /// Signs in with Google via Firebase Auth.
  /// If [linkFromGuest] is provided, existing local business records owned by
  /// that guest are atomically reassigned without overwriting any data.
  Future<AuthResult> signInWithGoogle({AppUser? linkFromGuest}) async {
    if (!_firebaseAvailable) {
      return const AuthResult(
        firebaseNotConfigured: true,
        error:
            'Firebase is not configured in this build. Add google-services.json '
            '/ GoogleService-Info.plist and run `flutterfire configure` '
            '(see FIREBASE_SETUP.md). You can continue using Guest mode offline.',
      );
    }

    try {
      final UserCredential credential;
      if (kIsWeb) {
        credential = await FirebaseAuth.instance.signInWithPopup(
          GoogleAuthProvider(),
        );
      } else {
        if (!_googleInitialized) {
          await GoogleSignIn.instance.initialize();
          _googleInitialized = true;
        }
        final GoogleSignInAccount googleUser =
            await GoogleSignIn.instance.authenticate();
        final GoogleSignInAuthentication googleAuth = googleUser.authentication;
        final authCred = GoogleAuthProvider.credential(
          idToken: googleAuth.idToken,
        );
        credential = await FirebaseAuth.instance.signInWithCredential(authCred);
      }

      final fbUser = credential.user;
      if (fbUser == null) {
        return const AuthResult(error: 'Unable to retrieve Google account details.');
      }

      final db = await _dbHelper.database;
      final now = DateTime.now();

      final AppUser appUser = await db.transaction((txn) async {
        // Check if this Google user already exists locally
        final existingRows = await txn.query(
          'users',
          where: 'firebase_uid = ?',
          whereArgs: [fbUser.uid],
          limit: 1,
        );

        late AppUser saved;
        if (linkFromGuest != null && linkFromGuest.isGuest) {
          // Preserve guest ID and upgrade the record to a linked Google user so
          // all foreign/owner references stay intact without overwriting data.
          saved = linkFromGuest.copyWith(
            isGuest: false,
            displayName: fbUser.displayName ?? linkFromGuest.displayName,
            email: fbUser.email,
            photoUrl: fbUser.photoURL,
            firebaseUid: fbUser.uid,
            updatedAt: now,
          );
          if (existingRows.isNotEmpty &&
              existingRows.first['id'] != linkFromGuest.id) {
            final targetId = existingRows.first['id'] as String;
            await txn.update(
              'business_profiles',
              {'owner_user_id': targetId, 'updated_at': now.toIso8601String()},
              where: 'owner_user_id = ?',
              whereArgs: [linkFromGuest.id],
            );
            saved = AppUser.fromMap(existingRows.first).copyWith(
              isGuest: false,
              displayName: fbUser.displayName,
              email: fbUser.email,
              photoUrl: fbUser.photoURL,
              updatedAt: now,
            );
            await txn.update(
              'users',
              saved.toMap(),
              where: 'id = ?',
              whereArgs: [saved.id],
            );
          } else {
            await txn.update(
              'users',
              saved.toMap(),
              where: 'id = ?',
              whereArgs: [saved.id],
            );
          }
        } else if (existingRows.isNotEmpty) {
          saved = AppUser.fromMap(existingRows.first).copyWith(
            displayName: fbUser.displayName,
            email: fbUser.email,
            photoUrl: fbUser.photoURL,
            updatedAt: now,
          );
          await txn.update(
            'users',
            saved.toMap(),
            where: 'id = ?',
            whereArgs: [saved.id],
          );
        } else {
          saved = AppUser(
            id: IdGenerator.newId(),
            isGuest: false,
            displayName: fbUser.displayName ?? 'Business Owner',
            email: fbUser.email,
            photoUrl: fbUser.photoURL,
            firebaseUid: fbUser.uid,
            createdAt: now,
            updatedAt: now,
          );
          await txn.insert('users', saved.toMap());
        }
        return saved;
      });

      return AuthResult(user: appUser);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return const AuthResult(cancelled: true);
      }
      return AuthResult(error: 'Google Sign-In failed: ${e.description ?? e.code.name}');
    } on FirebaseAuthException catch (e) {
      return AuthResult(error: 'Authentication error: ${e.message ?? e.code}');
    } catch (e) {
      return AuthResult(error: 'Sign-in failed: $e');
    }
  }

  Future<void> signOut() async {
    if (_firebaseAvailable) {
      try {
        if (!kIsWeb && _googleInitialized) {
          await GoogleSignIn.instance.signOut();
        }
        await FirebaseAuth.instance.signOut();
      } catch (e) {
        debugPrint('Sign-out error: $e');
      }
    }
  }
}
