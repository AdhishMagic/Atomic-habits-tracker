# Atomic Habit — native Flutter migration preview
This is **not** the feature-complete release and must not replace the current
v1.6.0 Cloudflare production download. The Dart UI uses Flutter widgets, not
WebView/WebView2. Preview Android gets a separate ID so the installed app is
not overwritten. The existing Cloudflare website is the sole production data
source. Test in an isolated D1 database before deployment.

## Implemented in this work
- New versioned native login/logout API with separate revocable tokens,
  password verification against the existing owner, shared rate limits,
  expiration, recovery-key and revision invalidation, cookie/Origin isolation.
- All existing tracker routes exposed through an explicit authenticated native
  API allowlist. No browser auth or business rules removed.
- Optional read-only summary token endpoint for Cloudflare reminder integration.
- Native Flutter login, dark crimson/navy theme and original logo, responsive
  mobile/desktop navigation, Today, task/project CRUD, subtasks, history,
  status updates, daily check-in, progress charts, and recovery.
- Excel/CSV import with server preview and explicit apply; charted Excel export;
  annual archive workbook save, read-back confirmation, and explicit deletion
  confirmation for only the unchanged exported closed tasks.
- Local coach commands for tasks, projects, reminders, saved notes, and
  check-ins; ambiguous/destructive actions require confirmation. Voice input
  and spoken replies use platform speech services and require device testing.
- Optional local due-time accountability notifications and incoming-call UI,
  shared-account task state, local focus timer with an Android lock-screen
  countdown, and opt-in Android digital detox. Detox uses only selected
  foreground package names, never screen contents or keystrokes.
- Original crimson/navy geometric web motif and matching native layout; no
  character artwork or Java/Go WebView wrapper is used.
- Flutter-specific CI workflow builds Android on Ubuntu and Windows from the
  same commit; it is configured to run for Flutter changes.

## Run on the Windows development machine
Use the already-installed Flutter 3.50.4 stable SDK, Visual Studio with Desktop
development with C++, Android SDK and JDK, then:
```powershell
cd flutter_app
flutter doctor -v
python tool/bootstrap_runners.py
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter run -d windows
flutter build apk --debug
flutter build windows --release
```
The production Worker needs the new native API before sign-in with the Flutter
client will succeed. Do not deploy partial code or alter existing download links
without the remaining release tests and user authorization.

## Release status and remaining verification
Feature code and focused tests are present, but this is not a production release.
Android SDK and Visual Studio C++ build tools are unavailable on the current
Windows development machine, and no Android device is attached. Therefore the
Android/Windows runner builds, installer and portable ZIP, signature checks,
locked-screen/background behavior, voice permissions, and live cross-device
smoke test remain unverified. A GitHub Actions run must build both platform
artifacts from the same commit before they can be reported as available.

The current CI APK is explicitly a debug-signature test artifact, not a
production-signed APK. A release-signing identity has not been supplied through
GitHub secrets, and no production signature should be fabricated or replaced.
Windows installers/ZIPs must package the complete Flutter Release directory.
Keep the existing v1.6.0 release and Cloudflare download links unchanged until
all CI, signing, install, and device release gates pass.

## API (existing Cloudflare Workers/D1 only)
- POST /api/native/v1/login {email,password} -> access_token, expires_at (Unix seconds).
- GET /api/native/v1/tracker/state with Authorization: Bearer <access_token>.
- Existing /api/... routes -> /api/native/v1/tracker/... with original bodies.
- POST /api/native/v1/logout revokes client session.
- GET /api/service/v1/summary with separate 32-byte base64url secret
  TRACKER_SUMMARY_KEY stored in Worker encrypted secrets and authorized service
  runtime only; no password reuse or keys in source. Default unavailable until
  configured. Read-only, no owner login, no writes or access to full /api/state.
The web cookie/CSRF flow remains independent. Never put secrets in GitHub,
Flutter assets, source code, logs, or chat.

## Release proof
CI on changes under flutter_app/** must compile both targets from the same commit.
Test actual visual behavior, voice/permissions, and a disposable task created on
one client and visible on the other and web. Verify release signature, real phone
installation/Play Protect and Windows install separately. Keep v1.6.0 rollback.

## Validation in this migration workspace
On Flutter 3.50.4 / Dart 3.14.4, `dart format`, `flutter analyze` (no issues),
`flutter pub get`, and `flutter test` (all tests passed) have been run.
`flutter doctor -v` reports that the Android SDK and Visual Studio Desktop C++
workload are not installed. No signed release APK, Windows installer/ZIP,
actual-device test, or live cross-device production test has been verified.
