# Spidey Tracker — native Flutter migration preview
This is **not** the feature-complete release and must not replace the current
v1.6.0 Cloudflare production download. The Dart UI uses Flutter widgets, not
WebView/WebView2. Preview Android gets a separate ID so the installed app is
not overwritten. Preview builds use the isolated staging Worker and D1; the
existing Cloudflare website and production D1 remain unchanged.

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
- Android full-screen calls are separately opt-in. Special App Access opens
  only after a user tap; without permission, reminders remain private
  notifications. The lock-screen call UI offers Answer and Decline without
  task details, and spoken coaching waits until unlock. Android may suppress
  scheduled notifications after force-stop or due to manufacturer battery
  restrictions; the app does not bypass those limits.
- Original crimson/navy geometric web motif and matching native layout; no
  character artwork or Java/Go WebView wrapper is used.
- Flutter-specific CI workflow builds Android on Ubuntu and Windows from the
  same commit; it is configured to run for Flutter changes.

## Isolated staging
The preview API defaults to
`https://atomic-habit-tracker-staging.balaadhish-cbe.workers.dev`. CI passes
that URL explicitly with `TRACKER_API_BASE_URL`; production builds must pass
the production HTTPS origin explicitly. The client rejects non-HTTPS API
origins.

Deploy staging only by manually dispatching **Deploy isolated Flutter staging
API** on `flutter-migration`. The workflow creates or reuses only
`atomic-habit-tracker-staging` D1 and deploys only the separate
`atomic-habit-tracker-staging` Worker. Configure the repository's `staging`
GitHub Environment with a unique 43-character base64url
`TRACKER_STAGING_ACCESS_KEY`; the workflow also requires the existing
`CLOUDFLARE_API_TOKEN` Actions secret and test-only
`TRACKER_STAGING_TEST_EMAIL` (`@example.test`) /
`TRACKER_STAGING_TEST_PASSWORD` secrets. The workflow initializes only that
staging test owner, then runs web-session and two independent native-session
CRUD/sync checks against the staging Worker. These are API-level client tests,
not physical-device or native UI tests. The staging recovery key must be
different from the production key. Never enter production credentials or
personal data into staging.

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
flutter build apk --debug --dart-define=TRACKER_API_BASE_URL=https://atomic-habit-tracker-staging.balaadhish-cbe.workers.dev
flutter build windows --release --dart-define=TRACKER_API_BASE_URL=https://atomic-habit-tracker-staging.balaadhish-cbe.workers.dev
```
Android release builds require all four environment values
`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and
`ANDROID_KEY_PASSWORD`. The release variant deliberately refuses to fall back
to the debug key. Supply the original production identity from a secure
credential store; do not generate a replacement until its compatibility with
the published app has been checked.

## Installing staging previews

The staging website links to successful Flutter CI runs instead of the legacy production release. Download the Android artifact ZIP and extract `SpideyTracker-Android-Preview.apk`. The launcher and sign-in screen must say **Spidey Tracker Preview**; use only the configured staging test account. Production download links remain unchanged.

## Spidey chat and in-app calls

The Coach tab is a conversation with a pinned composer, distinct message bubbles and a Call button. Check-in, rename, tone and notification controls are in Coach settings. Chat and calls share the in-memory conversation for the signed-in session. Calls use device speech recognition and text-to-speech; explicit confirmation is required for mutations, including missed-task check-ins. Android rings using the chosen system ringtone while the incoming screen is visible. When enabled, an unfinished task due at least five minutes ago can open an incoming call while the app is active. In the background the local notification must be tapped; Android/Windows notification and battery settings can affect timing. You can say “I’m travelling, update me after 1hr” or “Call me in two hours”. The chosen callback is persisted separately from the task due time; the current call ends and a native notification is scheduled even if the UI closes. Android Answer/In 1 hour/In 2 hours notification actions open the app and perform the selected action after sign-in. Reminders for completed/deleted/rescheduled tasks are canceled when the local device syncs. Force-stop, revoked notification permission and OS power limits can prevent or delay delivery, so this is not a guaranteed carrier ringing service. No carrier/WhatsApp call, full-screen permission bypass or AI API key is used.

## Release status and remaining verification
Feature code and focused tests are present, but this is not a production release.
CI run [53116401640](https://github.com/AdhishMagic/Atomic-habits-tracker/actions/runs/53116401640)
passed Flutter analysis/tests, the web/API regression suite, the Android
release-signing guard, Android debug APK build, and Windows runner/installer/
portable ZIP build from one commit. The APK is debug-signed, not a production
release. Staging run [53116118870](https://github.com/AdhishMagic/Atomic-habits-tracker/actions/runs/53116118870)
stopped before Cloudflare API access because `TRACKER_STAGING_ACCESS_KEY` was
not configured; it created no staging resources and skipped CRUD/sync tests.
No physical Android device is attached; notification delivery, lock-screen
focus, detox, voice permissions, and real-device installation remain
unverified.

The signing audit found no keystore or private-key exposure in tracked files or
local history. The repository has no production certificate/keystore, and the
published APK certificate has not been confirmed against a recoverable key.
The legacy Android app ID is `com.atomichabit.personal`, while this preview is
`com.atomichabit.preview.atomic_habit`; this build cannot upgrade the installed
legacy app until package identity and its original signing certificate are
verified and deliberately aligned.
Gradle now blocks Android release builds unless an explicit keystore is supplied
and never uses the debug key for release. Preserve v1.6.0 and its Cloudflare
download links until isolated staging tests, certificate identity verification,
signed release builds, and real-device checks pass.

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
Verify a disposable staging-only account can log in, log out, create/read/update/
delete tasks, and synchronize across Android, Windows, and web. Test actual
visual behavior, voice/permissions, Android focus/countdown and opt-in detox,
Windows installation, and the signing certificate on actual devices. Keep
v1.6.0 rollback until all gates pass.

## Validation in this migration workspace
On Flutter 3.50.4 / Dart 3.14.4, `flutter pub get`, formatting, `flutter analyze`
(no issues), and `flutter test` passed locally after the staging URL/signing
guard changes. The full Node regression suite and staging script syntax checks
also passed. The Windows development machine has no Android SDK or Visual
Studio Desktop C++ workload; no physical Android device is attached. Staging
Worker provisioning and cross-client tests require the GitHub staging
environment's credentials and test account.
