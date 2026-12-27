# BizManager Development & Build Workflow (No Local Android SDK)

This project keeps all Android, iOS, permission, and Firebase code intact while allowing day-to-day development **without installing Android Studio, Android SDK, command-line tools, or an emulator**.

## 1. Local Development Checklist (Current Machine)

Run these commands directly on this machine:

```powershell
cd C:\Users\UZEF\biz_manager
flutter pub get
flutter analyze
flutter test
```

- **Static analysis (`flutter analyze`)**: Verifies Dart/Flutter types, imports, lints, and widget code across the entire project.
- **Automated tests (`flutter test`)**: Runs SQLite repository tests (via `sqflite_common_ffi`), accounting integrity checks, file-backed persistence tests, PDF byte generation tests, and `360×800` light/dark widget layout tests.
- No Android SDK, Gradle build, or emulator is required to run either command.

## 2. Alternative Local Platform Check

Based on the currently installed toolchain (no extra SDKs installed):

- **Android (local)**: Not configured for local Gradle builds on this machine; keep `android/` intact for cloud CI or another machine.
- **Windows desktop**: Visual Studio C++ Desktop workload is incomplete, so Windows native builds cannot run with the current install.
- **Web (Chrome)**: Chrome is installed, **but** BizManager is intentionally created with `--platforms=android,ios` and uses mobile SQLite (`sqflite`) and local notifications (`flutter_local_notifications`), which are not drop-in Web targets without adding web-specific storage shims. Therefore, the local Dart VM test runner (`flutter test`) + static analysis (`flutter analyze`) is the cleanest zero-install verification path.

## 3. Cloud Android APK Build Workflow (GitHub Actions)

A ready-to-use workflow is included at `.github/workflows/android-build.yml`.

1. Push the project to a GitHub repository.
2. Open the **Actions** tab → **Build BizManager Android APK**.
3. Run the workflow manually (**Run workflow**) or push to `main` / `master`.
4. Download the generated `bizmanager-release-apk` artifact containing `app-release.apk`.

### Optional Cloud Extras Before Play Store Release
- Add Firebase config (`google-services.json` / `lib/firebase_options.dart`) if enabling Google Sign-In (see `FIREBASE_SETUP.md`). Keep secrets out of public repos using GitHub Actions Secrets.
- Configure a release keystore via GitHub Actions Secrets + `android/key.properties` before Play Store distribution. (Current `android/app/build.gradle.kts` signs release test APKs with debug keys.)

## 4. Readiness Status Distinction

- **Source-code & automated test readiness (Verified locally)**:
  - All app code, features, dependencies, Android permissions, and Firebase hooks are intact.
  - `flutter analyze`: 0 issues.
  - `flutter test`: 5/5 passed (database schema, WAC costing, atomic double-entry accounting, returns, idempotency, persistence across close/reopen, PDF generation, `360×800` light/dark widget checks).
- **Generated & runtime-tested Android APK (Not yet performed)**:
  - An Android `.apk` has **not** been compiled or installed on an Android device in this environment.
  - Complete the first APK build via GitHub Actions (`.github/workflows/android-build.yml`) and verify on a real phone once downloaded.
