# Spidey Tracker: independent Cloudflare deployment

This setup deploys the **web app** and private D1 workspace. It does not export or
change the existing ChatGPT-hosted database or redirect the old native binaries.

## 1. Repository and free services
- Keep source in GitHub. The repository is currently public; keep credentials,
  personal data, SQLite files, and signing keys out of Git. Consider changing
  the repo visibility to private in GitHub Settings if you want private source.
- Use **Cloudflare Workers Free + D1 Free**. No R2 subscription, Workers Paid,
  Zero Trust subscription, AI API, or paid domain is required for this setup.
- Use the dedicated `atomic-habit/worker/cloudflare.js` entry point from
  `wrangler.jsonc`. **Never deploy `worker/index.js` directly**, because that
  original entry point trusts its existing hosting gateway's identity header.

## 2. Create the database and pin its identity
The intended `atomic-habit-tracker` D1 database was created in the owner's Cloudflare account with Asia Pacific location. Its returned ID is now pinned in `atomic-habit/wrangler.jsonc` under binding `DB`. Keep this ID unchanged. Database IDs are resource identifiers, not secrets.

If first deploying with a config that has no ID, Wrangler can provision a D1
database automatically. Verify the bound database in the Worker dashboard and
commit its actual ID immediately; do not accidentally create a new database on
future pushes. No personal data is copied from the old workspace.

## 3. Automatic deployment already connected
The repository has a GitHub Actions workflow at `.github/workflows/cloudflare.yml`.
Push to `main` and it runs the standalone security tests, applies new D1
migrations, and deploys the existing Worker. The encrypted GitHub Actions secret
`CLOUDFLARE_API_TOKEN` is configured; do not commit or expose it. Do not connect
a second Cloudflare native build pipeline. The CI token is due to expire on
December 30, 2027.

## 4. One private email/password account
Keep the previously generated 43-character `TRACKER_ACCESS_KEY` stored as a
Cloudflare secret. It is now a recovery credential and session-signing/pepper
secret, not the daily login password. If it must be replaced, sign in to Wrangler
on your own machine and upload a cryptographically random new key; then use
the account setup page again.

Visit https://atomic-habit-tracker.balaadhish-cbe.workers.dev/ once and choose
your email and a unique strong password (12–128 characters). Enter your
previously saved recovery key only for first-time setup or password reset.
The owner row is stored in the existing D1 database with a salted, server-peppered
PBKDF2 verifier. No public account registration exists. The email identifies
one private local account, not a verified email provider. The existing task owner
ID stays the same. Resetting credentials revokes prior sessions; task data is
unchanged. Do not share your password or recovery key in chat. The password is
never persisted in plaintext. Session cookies are secure, host-only, HTTP-only,
and expire after seven days. Login forms use same-origin policy and a host-only
CSRF token for compatible browsers and WebViews; repeated attempts are limited.

## 5. Verify before switching devices
- Visit the actual `workers.dev` address reported by Cloudflare. Confirm it
  rejects unauthenticated task/API requests even with a supplied identity header.
- Sign in, create a disposable task, reload, complete it, test another browser,
  and confirm the same data appears after a new deploy.
- Test Excel analytics and reminder functions within Workers Free limits.
  Cloudflare Free has a per-invocation CPU cap; large workbooks require specific
  runtime verification. No automatic upgrade is configured.
- Open the mobile and desktop browser layouts; verify private sign-out and
  unexpired session persistence.

## Native installers and reminders
The v1.6 Android and updated Windows sources target the Cloudflare hostname
and open the same account setup/login form. The website links to the Android APK,
Windows setup EXE and portable EXE in the
[v1.6 Cloudflare release](https://github.com/AdhishMagic/Atomic-habits-tracker/releases/tag/v1.6.0-cloudflare).
The release binaries came from the supplied update archive; their SHA-256 hashes
are listed in the release. The native build workflow also produces Windows
executables and an unsigned Android APK as Actions artifacts. To upgrade an
existing Android installation, sign with the original private key; never commit it.
The original Dot reminder connector/schedules still read the original site, not
this independent DB. The standalone /mcp and internal release seeding route are
disabled until separately secured. Native call delivery needs device testing.
Do not retire the original site before the new site and native packages are
verified and any desired task history has been manually exported/imported.
