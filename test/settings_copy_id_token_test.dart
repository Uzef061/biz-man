import 'package:biz_manager/data/database/database_helper.dart';
import 'package:biz_manager/data/services/auth_service.dart';
import 'package:biz_manager/data/services/secure_token_service.dart';
import 'package:biz_manager/ui/providers/auth_provider.dart';
import 'package:biz_manager/ui/providers/business_provider.dart';
import 'package:biz_manager/ui/providers/inventory_provider.dart';
import 'package:biz_manager/ui/providers/operations_provider.dart';
import 'package:biz_manager/ui/providers/party_provider.dart';
import 'package:biz_manager/ui/providers/sync_provider.dart';
import 'package:biz_manager/ui/providers/theme_provider.dart';
import 'package:biz_manager/ui/screens/settings/settings_screen.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> _data = {};

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> delete(String key) async => _data.remove(key);
}

class _FakeAuthAdapter implements AuthPlatformAdapter {
  RemoteGoogleProfile? nextProfile;

  @override
  bool get isConfigured => true;

  @override
  Future<void> initialize() async {}

  @override
  Future<RemoteGoogleProfile?> signInWithGoogle() async => nextProfile;

  @override
  Future<String?> refreshIdToken({bool forceRefresh = false}) async => null;

  @override
  Future<bool> hasActiveRemoteSession() async => nextProfile != null;

  @override
  Future<void> signOut() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late _FakeAuthAdapter adapter;
  late AuthProvider authProvider;
  String? clipboardText;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>?;
        clipboardText = args?['text'] as String?;
        return null;
      }
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': clipboardText};
      }
      return null;
    });

    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        singleInstance: false,
        version: DatabaseHelper.schemaVersion,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
        onCreate: DatabaseHelper.createSchema,
        onUpgrade: DatabaseHelper.upgradeSchema,
      ),
    );
    DatabaseHelper.instance.setTestDatabase(db);

    adapter = _FakeAuthAdapter();
    final service = AuthService(
      adapter: adapter,
      tokenService: SecureTokenService(store: _InMemorySecureStore()),
    );
    authProvider = AuthProvider(authService: service);
    await authProvider.initialize();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await db.close();
  });

  Widget buildSettings({Future<String?> Function()? fetcher}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: authProvider),
        ChangeNotifierProvider(create: (_) => BusinessProvider()),
        ChangeNotifierProvider(create: (_) => InventoryProvider()),
        ChangeNotifierProvider(create: (_) => PartyProvider()),
        ChangeNotifierProvider(create: (_) => OperationsProvider()),
        ChangeNotifierProvider(create: (_) => SyncProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SettingsScreen(firebaseIdTokenFetcher: fetcher),
        ),
      ),
    );
  }

  testWidgets('Guest user cannot copy Firebase ID token and fetcher is not called', (tester) async {
    await tester.runAsync(() => authProvider.continueAsGuest());
    var called = false;

    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildSettings(fetcher: () async {
      called = true;
      return 'should-not-be-used';
    }));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final tile = find.text('Copy Firebase ID Token');
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(called, isFalse);
    expect(clipboardText, isNull);
    expect(
      find.text('Please sign in with Google first to copy a Firebase ID token.'),
      findsOneWidget,
    );
  });

  testWidgets('Signed-in user copies Firebase ID token to clipboard without displaying it', (tester) async {
    adapter.nextProfile = const RemoteGoogleProfile(
      uid: 'fb-copy-1',
      displayName: 'Test Owner',
      email: 'owner@example.com',
      idToken: 'initial-tok',
    );
    final res = await tester.runAsync(() => authProvider.signInWithGoogle());
    expect(res!.isSuccess, isTrue);

    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildSettings(fetcher: () async => 'fresh-id-token-xyz'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final tile = find.text('Copy Firebase ID Token');
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(clipboardText, 'fresh-id-token-xyz');
    expect(find.text('Firebase ID token copied to clipboard.'), findsOneWidget);
    expect(find.textContaining('fresh-id-token-xyz'), findsNothing);
  });

  testWidgets('Handles null token and FirebaseAuthException cleanly', (tester) async {
    adapter.nextProfile = const RemoteGoogleProfile(
      uid: 'fb-copy-2',
      displayName: 'Test Owner',
      email: 'owner@example.com',
    );
    await tester.runAsync(() => authProvider.signInWithGoogle());

    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildSettings(fetcher: () async => null));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Copy Firebase ID Token'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(clipboardText, isNull);
    expect(
      find.text('Unable to retrieve a Firebase ID token. Please try again.'),
      findsOneWidget,
    );

    // Dismiss the previous SnackBar immediately before testing FirebaseAuthException.
    ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
        .clearSnackBars();
    await tester.pump();

    await tester.pumpWidget(
      buildSettings(
        fetcher: () async => throw FirebaseAuthException(code: 'network-request-failed'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Copy Firebase ID Token'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(clipboardText, isNull);
    expect(
      find.text('Failed to retrieve Firebase ID token (network-request-failed).'),
      findsOneWidget,
    );
  });
}
