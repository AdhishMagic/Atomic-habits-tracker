# Spidey Tracker — Personal Tracker | Web-Slinger Edition

Complete project source snapshot: web v1.5 with website recovery patch, Android v1.5, Windows v1.1.

## Quick start on your computer

1. Extract this ZIP. Open the **Atomic-Habit-Project** folder in VS Code.
2. Install Node.js 24 or later (node:sqlite is used by the local development server).
3. In the terminal:

```sh
cd atomic-habit
npm run local
```

4. Open **http://127.0.0.1:3000** in Chrome/Edge. This is a new local single-user workspace, not a clone of your private cloud data. No AI API key or npm package installation is needed for the web app. The local SQLite file is saved in atomic-habit/.local-data/tracker.sqlite. Keep it private.

npm run dev uses an in-memory preview database for testing and resets when restarted. npm run local is persistent. Both run only for development; the local runner binds to loopback and must not be exposed on the public internet.

## Project structure

- atomic-habit/worker/index.js — combined application, responsive dark Spider-Man UI, API, assistant, web lookup, workbook generation, PWA and private-hosted MCP server.
- atomic-habit/drizzle/ — five ordered SQLite/D1 schema migrations.
- atomic-habit/assets/ — theme CSS, vector illustrations, launcher icon and icon generation helpers.
- atomic-habit/scripts/ — local runtime, build, tests and validation.
- native-build/android/ — Android Java app, manifest/resources, native voice calls, notification alarms, focus timer, opt-in detox service and chunked Excel download bridge.
- native-build/windows/ — Go Windows WebView2 desktop app, embedded icon resource and WebView2 library source/license.
- native-build/setup/ — Go user-level Windows installer and uninstaller.
- native-build/deliver/ — release filenames, SHA-256 checksums, download locations and dependency licenses.

## Main features

Tasks, projects/subtasks, start and due times, progress notes, daily check-ins, weekly reporting, device-independent private cloud sync, local conversational assistant with configurable name and tone, public reference/paper/news lookup, call-style accountability and opt-in Android detox. Excel exports have four native charts, task details, subtasks, history, projects and check-ins. Closed tasks are retained at least 365 days; an archive must be downloaded and explicitly approved before deletion. Active tasks are never automatically deleted.

## Build / test web

```sh
cd atomic-habit
npm run test:all
npm run build
npm run validate
```

The tested web build is dependency-free and generates dist/server/index.js, dist/.openai/hosting.json and migration files. To deploy as a new private ChatGPT Site, set its own project ID in the .openai/hosting.json before using the Sites deployment workflow. Do not reuse or publish the private production D1 data. The cloud route expects authenticated identity headers injected by the trusted Sites gateway: do not put it on a public server that trusts arbitrary client-provided identity headers. External news/reference services may rate-limit or fail; the assistant offers a wider-web search link rather than inventing facts.

## Build Android

The shipped native project has no private keystore or passwords. Install Android SDK platform 35, Build Tools 35.0.1, Java, and Eclipse compiler JAR (ECJ 3.39.0 was used for the verified APK). On Linux or WSL with a Linux Android SDK, run native-build/android/build-android.sh after setting ANDROID_SDK_ROOT and ECJ_JAR. It compiles Java, creates resources/DEX and aligns APK. To sign your own build, supply KEYSTORE and KEYSTORE_PASSWORD_FILE stored outside the project. An unsigned or differently signed APK cannot upgrade the original signed APK; keep the original install for production or build with a new application ID for development. Native notification/microphone behavior depends on actual device permissions and battery settings.

## Build Windows

Install Go (the verified release used Go 1.27.5) and Microsoft Edge WebView2 Runtime. In PowerShell from the project root run:

```powershell
powershell -ExecutionPolicy RemoteSigned -File .\native-build\Build-Windows.ps1
```

The script compiles the portable x64 desktop app and embeds it in a user-level installer. Go retrieves the locked dependency versions if not cached. Windows personal builds are unsigned.

The native source opens your existing private Site URL by default. For your own new deployment, update the SITE and HOST constants in Android MainActivity.java and the site constant in windows/main.go. The local web server does not replace the remote private identity and cannot be accessed from a phone unless a separately secured deployment is configured.

## Access recovery

For the existing private site, use https://atomic-habit-personal-tracker.humblecrown128.chatgpt.site/repair?auto=1 to refresh only cached app files. Open in Chrome and use the original ChatGPT account if authentication is requested. No stored tasks or personal settings are removed.

## Privacy

This archive contains source code, graphics, third-party library source/licensing, migrations, test fixtures and local build instructions. It does **not** contain your real task database, login tokens, cloud credentials, private APK signing key, or private signing password.

### Mobile compatibility (v1.5.2)
The normal mobile layout automatically avoids full-window decorative compositing and continuous hidden animations while retaining the Spider-Man theme. If a device still has rendering trouble, open the existing private website with `?mobile-safe=1`. This keeps account access and task data unchanged. For local development, `npm run dev` also provides `/__mobile-preview` for testing 393px and 360px viewports using an isolated database.

## Independent hosting on Cloudflare
See [CLOUDFLARE_DEPLOYMENT.md](CLOUDFLARE_DEPLOYMENT.md) for Workers Free,
D1, private owner login and GitHub automatic deployment. The original local
runner is unchanged. No credentials or personal task records belong in Git.

## Flutter native client
The native Flutter client is under `flutter_app/`; it uses Flutter widgets and
the Cloudflare native bearer-token API, not the legacy Android or Windows
WebView wrappers. It now includes Excel/CSV import, charted exports, explicit
archive confirmation, analytics, a local confirmed-action coach with voice,
scheduled accountability reminders/call UI, a focus timer, and opt-in
Android-only digital detox. Those feature paths have local Flutter analyzer
and test coverage; they have not yet passed Android/Windows build or real-device
verification.

The Flutter workflow runs for every `flutter_app/**` push or pull request and
builds Android on Ubuntu and Windows on Windows from the same commit. The
current local Windows environment has no Android SDK or Visual Studio C++
workload. Local Flutter dependency resolution, analyzer, and tests pass, but
there has not yet been a GitHub Actions run or verified release artifact. Keep
the existing v1.6.0 release and Cloudflare download links unchanged until CI,
signing, installer, and device release gates pass. See
[flutter_app/README.md](flutter_app/README.md) for detailed limitations.
