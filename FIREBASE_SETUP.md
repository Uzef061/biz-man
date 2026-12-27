# Firebase & Google Sign-In Configuration Guide for BizManager

BizManager is **offline-first**: Guest Mode and all SQLite features work completely out of the box without configuring Firebase. To enable **Google Sign-In** and link guest accounts to Google, follow these steps.

## 1. Create a Firebase Project
1. Open the [Firebase Console](https://console.firebase.google.com/).
2. Create a new project (e.g., `bizmanager-prod`).
3. Go to **Build → Authentication → Sign-in method**.
4. Enable **Google** and enter your support email.

## 2. Generate `firebase_options.dart` (Recommended)
Install FlutterFire CLI and run it from `C:\Users\UZEF\biz_manager`:
```bash
dart pub global activate flutterfire_cli
flutterfire configure
```
This creates `lib/firebase_options.dart` and automatically places `google-services.json` (Android) and `GoogleService-Info.plist` (iOS).

Then update `lib/main.dart` to pass options when initializing Firebase:
```dart
await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
```

## 3. Android Configuration
1. Register Android app with package name: `com.bizmanager.biz_manager`.
2. Generate your debug SHA-1 fingerprint:
   ```bash
   cd android && ./gradlew signingReport
   ```
   (Add release SHA-1 before publishing to Google Play.)
3. Add the SHA-1 fingerprint in Firebase Console → **Project Settings → Your Android app**.
4. Download `google-services.json` into `android/app/google-services.json`.
5. Ensure the Google Services Gradle plugin is applied in `android/settings.gradle` / `android/app/build.gradle`.

## 4. iOS Configuration
1. Register iOS app with bundle ID: `com.bizmanager.bizManager`.
2. Download `GoogleService-Info.plist` into `ios/Runner/GoogleService-Info.plist` via Xcode.
3. Add the `REVERSED_CLIENT_ID` from `GoogleService-Info.plist` as a URL Scheme under **Runner → Info → URL Types**.

## 5. Guest → Google Account Linking
BizManager preserves all local SQLite business records when a Guest user connects a Google account:
- Each business profile has a stable `id` and `owner_user_id`.
- When linking Google Sign-In, `AuthProvider.linkGoogleAccount()` updates the local user session and re-associates `owner_user_id` atomically inside SQLite without deleting or overwriting any business records.
- Pending changes remain queued for sync once your REST API backend URL is configured in **Settings → Backup & Sync**.

## 6. Cloud Sync REST API Endpoint
Set your REST API base URL in **Settings → Backup & Sync**. The modular `SyncApiClient` sends idempotent batched JSON payloads containing:
- `id` (sync queue UUID)
- `entity_type` (e.g., `sale`, `purchase`, `product`, `expense`)
- `entity_id`
- `operation` (`insert`, `update`, `delete`)
- `version` (monotonic integer)
- `payload` (JSON snapshot)
- `updated_at` (ISO-8601 timestamp)

Server responses mark each queue item as `synced` or return an error message for safe retry.
