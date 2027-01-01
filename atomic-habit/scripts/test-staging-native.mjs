import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';

const expectedOrigin =
  'https://atomic-habit-tracker-staging.balaadhish-cbe.workers.dev';
const configuredOrigin =
  process.env.TRACKER_API_BASE_URL ?? expectedOrigin;
const origin = new URL(configuredOrigin).origin;
const recoveryKey = process.env.TRACKER_STAGING_ACCESS_KEY ?? '';
const email = process.env.TRACKER_STAGING_TEST_EMAIL ?? '';
const password = process.env.TRACKER_STAGING_TEST_PASSWORD ?? '';

if (origin !== expectedOrigin) {
  throw new Error('Staging smoke tests are restricted to the staging Worker.');
}
if (!email.endsWith('@example.test') || password.length < 12 || password.length > 128) {
  throw new Error('Use a test-only @example.test address and a 12-128 character staging password.');
}
if (!/^[A-Za-z0-9_-]{43}$/.test(recoveryKey)) {
  throw new Error('TRACKER_STAGING_ACCESS_KEY is missing or invalid.');
}

function cookiePair(response, name) {
  const cookie = response.headers.get('set-cookie') ?? '';
  const pair = cookie.split(';', 1)[0];
  if (!pair.startsWith(`${name}=`)) {
    throw new Error(`Expected ${name} cookie from staging.`);
  }
  return pair;
}

async function formPost(path, values, existingCookie = '') {
  const page = await fetch(`${origin}${path}`, {
    headers: existingCookie ? { Cookie: existingCookie } : {},
    redirect: 'manual',
  });
  assert.equal(page.status, 200, `Staging form ${path} was unavailable.`);
  const html = await page.text();
  const csrf = html.match(/name="csrf" value="([^"]+)"/)?.[1];
  if (!csrf) throw new Error(`Staging form ${path} has no CSRF token.`);
  const csrfCookie = cookiePair(page, '__Host-ah_form');
  return fetch(`${origin}${path}`, {
    method: 'POST',
    headers: {
      Origin: origin,
      'Content-Type': 'application/x-www-form-urlencoded',
      Cookie: [existingCookie, csrfCookie].filter(Boolean).join('; '),
    },
    body: new URLSearchParams({ ...values, csrf }),
    redirect: 'manual',
  });
}

const loginPage = await fetch(`${origin}/login`, { redirect: 'manual' });
assert.equal(loginPage.status, 200, 'Staging login/setup page was unavailable.');
assert.match(
  loginPage.headers.get('content-type') ?? '',
  /^text\/html\b/,
  'Staging login/setup page did not return HTML.',
);
const loginHtml = await loginPage.text();
assert.match(
  loginHtml,
  /<form method="post" action="\/(?:login|setup)">/,
  'Staging did not serve the expected login/setup form.',
);
assert.match(
  loginHtml,
  /<input id="email" type="email" name="email"/,
  'Staging login/setup form did not contain its email field.',
);

async function loginNative(client) {
  const response = await fetch(`${origin}/api/native/v1/login`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'User-Agent': `AtomicHabit-Staging-Test/${client}`,
    },
    body: JSON.stringify({ email, password }),
  });
  assert.equal(response.status, 200, `${client} native login failed.`);
  const result = await response.json();
  assert.match(result.access_token ?? '', /^n1\.[A-Za-z0-9_-]{43}$/);
  return result.access_token;
}

async function nativeRequest(token, method, path, body) {
  const response = await fetch(`${origin}/api/native/v1/tracker${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      ...(body ? { 'Content-Type': 'application/json' } : {}),
    },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
  return response;
}

async function nativeState(token) {
  const response = await nativeRequest(token, 'GET', '/state');
  assert.equal(response.status, 200, 'Native state read failed.');
  return response.json();
}

async function webState(cookie) {
  const response = await fetch(`${origin}/api/state`, {
    headers: { Cookie: cookie },
  });
  assert.equal(response.status, 200, 'Web state read failed.');
  return response.json();
}

const setup = await formPost('/setup', {
  key: recoveryKey,
  email,
  password,
  confirm: password,
  next: '/',
});
assert.equal(setup.status, 303, 'Staging test owner setup failed.');
const setupCookie = cookiePair(setup, '__Host-ah_session');
assert.equal((await formPost('/logout', {}, setupCookie)).status, 303);

const webLogin = await formPost('/login', { email, password, next: '/' });
assert.equal(webLogin.status, 303, 'Staging web login failed.');
const webCookie = cookiePair(webLogin, '__Host-ah_session');

// A staging download must not install the legacy production wrapper.
const previewBuilds = 'https://github.com/AdhishMagic/Atomic-habits-tracker/actions/workflows/flutter.yml?query=branch%3Aflutter-migration';
for (const platform of ['android', 'windows', 'windows-zip']) {
  const response = await fetch(`${origin}/downloads/${platform}`, {
    headers: { Cookie: webCookie }, redirect: 'manual',
  });
  assert.equal(response.status, 303);
  assert.equal(response.headers.get('location'), previewBuilds);
}

const androidToken = await loginNative('Android');
const windowsToken = await loginNative('Windows');
let taskId;
let latestTask;
let deletionVerified = false;

try {
  const title = `staging-sync-${randomUUID()}`;
  const created = await nativeRequest(androidToken, 'POST', '/tasks', {
    title,
  });
  assert.equal(created.status, 201, 'Android task creation failed.');
  taskId = (await created.json()).id;
  assert.equal(typeof taskId, 'string');

  latestTask = (await nativeState(androidToken)).tasks.find(
    (task) => task.id === taskId,
  );
  assert.equal(latestTask?.title, title, 'Android could not read its new task.');
  const fromWindows = (await nativeState(windowsToken)).tasks.find(
    (task) => task.id === taskId,
  );
  const fromWeb = (await webState(webCookie)).tasks.find(
    (task) => task.id === taskId,
  );
  assert.equal(fromWindows?.title, title, 'Windows did not read Android task.');
  assert.equal(fromWeb?.title, title, 'Web did not read Android task.');

  const update = await nativeRequest(
    windowsToken,
    'PATCH',
    `/tasks/${taskId}`,
    { status: 'done', expected_updated_at: fromWindows.updated_at },
  );
  assert.equal(update.status, 200, 'Windows task update failed.');
  latestTask = (await nativeState(androidToken)).tasks.find(
    (task) => task.id === taskId,
  );
  assert.equal(latestTask?.status, 'done', 'Android did not read Windows update.');
  assert.equal(
    (await webState(webCookie)).tasks.find((task) => task.id === taskId)?.status,
    'done',
    'Web did not read Windows update.',
  );

  const removed = await nativeRequest(
    androidToken,
    'DELETE',
    `/tasks/${taskId}`,
    { confirmed: true, expected_updated_at: latestTask.updated_at },
  );
  assert.equal(removed.status, 200, 'Android task deletion failed.');
  const deletedTask = (await nativeState(windowsToken)).tasks.find(
    (task) => task.id === taskId,
  );
  assert.ok(!deletedTask || deletedTask.deleted_at, 'Windows still sees an active deleted task.');
  deletionVerified = true;

  for (const [client, token] of [
    ['Android', androidToken],
    ['Windows', windowsToken],
  ]) {
    const logout = await fetch(`${origin}/api/native/v1/logout`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}` },
    });
    assert.equal(logout.status, 200, `${client} logout failed.`);
    assert.equal(
      (await nativeRequest(token, 'GET', '/state')).status,
      401,
      `${client} token remained active after logout.`,
    );
  }

  const webLogout = await formPost('/logout', {}, webCookie);
  assert.equal(webLogout.status, 303, 'Web logout failed.');
  assert.equal(
    (await fetch(`${origin}/api/state`, { headers: { Cookie: webCookie } }))
      .status,
    401,
    'Web session remained active after logout.',
  );
} finally {
  if (taskId && !deletionVerified) {
    const currentTask =
      latestTask ??
      (await nativeState(androidToken)).tasks.find((task) => task.id === taskId);
    if (currentTask && !currentTask.deleted_at) {
      const cleanup = await nativeRequest(
        androidToken,
        'DELETE',
        `/tasks/${taskId}`,
        {
          confirmed: true,
          expected_updated_at: currentTask.updated_at,
        },
      );
      if (cleanup.status !== 200) {
        throw new Error('Staging smoke-test task cleanup failed.');
      }
    }
  }
}

console.log(
  'PASS: staging web login/logout and native Android/Windows login, task create/read/update/delete, cross-client synchronization, and token revocation.',
);
