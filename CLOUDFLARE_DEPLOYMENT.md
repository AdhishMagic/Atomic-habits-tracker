# Atomic Habit: independent Cloudflare deployment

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

## 3. Connect GitHub (automatic deployment)
- Cloudflare Dashboard → Workers & Pages → Create application → Import a Git repository.
- Authorize **only this repository** in the Cloudflare Workers & Pages GitHub app.
- Select `AdhishMagic/Atomic-habits-tracker`, production branch `main`.
- Worker name: `atomic-habit-tracker` (must match `wrangler.jsonc`).
- Root directory: `atomic-habit`.
- Build command: `npm run test:cloudflare`.
- Deploy command: `npm run cf:deploy` (applies all pending D1 migrations and then deploys the Worker, using the migration tracking table).
- Disable preview deployments until you deliberately create an isolated preview
  database. Do not run production database migrations from preview branches.

If the D1 database was provisioned manually and pinned, you can run
`npm run cf:migrate` before deployment for future additive migrations.

## 4. Owner-only login setup
The standalone Worker refuses to serve the private app until its access key is
configured. On your own computer, generate a random login key:

    node -e "console.log(require('crypto').randomBytes(32).toString('base64url'))"

Save it in your own password manager; do not commit it or send it in chat.
In Cloudflare Dashboard → Workers & Pages → atomic-habit-tracker →
Settings → Variables and Secrets, add a **Secret** named `TRACKER_ACCESS_KEY`
and paste your generated key. Save/deploy the Worker. This is an application
login credential, not an AI or external API key. Changing it invalidates existing
sessions but does not delete tasks. The login uses host-bound HMAC-signed
seven-day sessions with Secure, HttpOnly, SameSite=Strict cookies; sign out is
available in Settings. Only the one owner workspace is accessible.

The initial Worker is intentionally locked until this secret is present.
Do not set up Cloudflare Access or R2 subscriptions unless you explicitly want
those separate services and understand billing.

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
The existing Android and Windows binaries point to the original private site.
The new web app hides old download controls so no outdated binary is offered.
Build new native binaries with the new verified hostname in Android
MainActivity.java (SITE and HOST) and Windows main.go (site URL). Keep the same
original Android signing key if upgrading an existing APK; never commit it.
New installer hosting is a separate release step (R2 billing may be required).
The original Dot reminder connector/schedules still read the original site, not
this independent DB. The standalone /mcp and internal release seeding route are
disabled until separately secured. Native call delivery needs device testing.
Do not retire the original site before the new site and native packages are
verified and any desired task history has been manually exported/imported.
