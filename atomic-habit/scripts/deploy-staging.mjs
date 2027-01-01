import { spawnSync } from 'node:child_process';
import {
  existsSync,
  readFileSync,
  unlinkSync,
  writeFileSync,
} from 'node:fs';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const accountId = process.env.CLOUDFLARE_ACCOUNT_ID ?? '';
const apiToken = process.env.CLOUDFLARE_API_TOKEN ?? '';
const stagingAccessKey = process.env.TRACKER_STAGING_ACCESS_KEY ?? '';
const workerName = 'atomic-habit-tracker-staging';
const databaseName = 'atomic-habit-tracker-staging';
const apiRoot = `https://api.cloudflare.com/client/v4/accounts/${accountId}`;
const root = process.cwd();
const templatePath = join(root, 'wrangler.staging.jsonc');
const generatedConfigPath = join(root, '.wrangler.staging.generated.jsonc');
const wranglerPath = resolve(root, 'node_modules', 'wrangler', 'bin', 'wrangler.js');

if (!/^[a-f0-9]{32}$/.test(accountId) || !apiToken) {
  throw new Error('Set CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN.');
}
if (
  !/^[A-Za-z0-9_-]{43}$/.test(stagingAccessKey) ||
  Buffer.from(stagingAccessKey, 'base64url').toString('base64url') !==
    stagingAccessKey
) {
  throw new Error(
    'TRACKER_STAGING_ACCESS_KEY must be a canonical 43-character base64url key.',
  );
}
if (!existsSync(wranglerPath)) {
  throw new Error('Install the locked Wrangler dependency before staging deploy.');
}

async function cloudflare(path, options = {}) {
  const response = await fetch(`${apiRoot}${path}`, {
    ...options,
    headers: {
      Authorization: `Bearer ${apiToken}`,
      'Content-Type': 'application/json',
      ...options.headers,
    },
  });
  let payload;
  try {
    payload = await response.json();
  } catch {
    throw new Error(`Cloudflare API returned non-JSON for ${path}.`);
  }
  if (!response.ok || payload.success !== true) {
    throw new Error(`Cloudflare API request failed for ${path} (HTTP ${response.status}).`);
  }
  return payload;
}

async function findDatabase() {
  const matches = [];
  const perPage = 100;
  for (let page = 1; ; page += 1) {
    const payload = await cloudflare(
      `/d1/database?page=${page}&per_page=${perPage}`,
    );
    const result = Array.isArray(payload.result) ? payload.result : [];
    matches.push(...result.filter((item) => item.name === databaseName));
    if (
      matches.length > 1 ||
      result.length === 0 ||
      page * perPage >= (payload.result_info?.total_count ?? result.length)
    ) {
      break;
    }
  }
  if (matches.length > 1) {
    throw new Error('More than one staging D1 database has the configured name.');
  }
  return matches[0] ?? null;
}

function runWrangler(label, args, input, quiet = false) {
  const result = spawnSync(process.execPath, [wranglerPath, ...args], {
    cwd: root,
    encoding: 'utf8',
    env: { ...process.env, WRANGLER_SEND_METRICS: 'false' },
    input,
  });
  if (result.error) throw new Error(`${label} could not start.`);
  if (result.status !== 0) {
    if (!quiet && result.stderr) process.stderr.write(result.stderr);
    throw new Error(`${label} failed with exit code ${result.status}.`);
  }
  if (!quiet && result.stdout) process.stdout.write(result.stdout);
  if (!quiet && result.stderr) process.stderr.write(result.stderr);
}

let generatedConfig = false;
try {
  let database = await findDatabase();
  if (!database) {
    const created = await cloudflare('/d1/database', {
      method: 'POST',
      body: JSON.stringify({ name: databaseName }),
    });
    database = created.result;
  }
  const databaseId = database?.uuid ?? database?.id;
  if (!/^[a-f0-9-]{36}$/i.test(databaseId ?? '')) {
    throw new Error('Cloudflare did not return the staging D1 database ID.');
  }

  const template = JSON.parse(readFileSync(templatePath, 'utf8'));
  if (
    template.name !== workerName ||
    template.d1_databases?.length !== 1 ||
    template.d1_databases[0].database_name !== databaseName ||
    template.d1_databases[0].database_id !== '__STAGING_D1_DATABASE_ID__'
  ) {
    throw new Error('Staging Wrangler template does not match the isolated resource names.');
  }
  template.d1_databases[0].database_id = databaseId;
  writeFileSync(generatedConfigPath, `${JSON.stringify(template, null, 2)}\n`);
  generatedConfig = true;

  const configArgs = ['--config', generatedConfigPath];
  runWrangler('Apply staging D1 migrations', [
    'd1',
    'migrations',
    'apply',
    'DB',
    '--remote',
    ...configArgs,
    '--force',
  ]);
  runWrangler('Deploy staging Worker', ['deploy', ...configArgs]);
  runWrangler(
    'Set staging-only recovery key',
    ['secret', 'put', 'TRACKER_ACCESS_KEY', ...configArgs],
    `${stagingAccessKey}\n`,
    true,
  );

  const url = `https://${workerName}.balaadhish-cbe.workers.dev`;
  let loginReady = false;
  for (let attempt = 0; attempt < 12; attempt += 1) {
    try {
      const response = await fetch(`${url}/login`, { redirect: 'manual' });
      if (
        response.status === 200 &&
        response.headers.get('content-type')?.startsWith('text/html')
      ) {
        const html = await response.text();
        if (
          /<form method="post" action="\/(?:login|setup)">/.test(html) &&
          /<input id="email" type="email" name="email"/.test(html)
        ) {
          loginReady = true;
          break;
        }
      }
    } catch {
      // Worker propagation can lag briefly after deployment.
    }
    await delay(5000);
  }
  if (!loginReady) {
    throw new Error('Staging Worker did not serve the expected HTTPS login/setup page.');
  }
  console.log(`Staging login/setup page is ready at ${url}/login`);
} finally {
  if (generatedConfig) unlinkSync(generatedConfigPath);
}
