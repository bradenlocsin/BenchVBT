// Release only to an owner-controlled Cloudflare account. No Sites or DNS operations.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { cpSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import { pathToFileURL } from 'node:url'
import { parseEnv } from 'node:util'
import { checkLive, checkLocal, checkPages } from './check-launch.mjs'

export const targets = {
  preview: { name: 'repvel-preview', database: 'repvel-waitlist-preview', limiter: '1002' },
  production: { name: 'repvel-production', database: 'repvel-waitlist-production', limiter: '1001' },
}

export function parseRelease(args) {
  const [target, publish, install] = args
  if (target === 'check' && args.length === 1) return { dryRun: true }
  assert.ok(Object.hasOwn(targets, target) && /^--publish=[0-9a-f]{7,40}$/.test(publish)
    && (args.length === 2 || (args.length === 3 && target === 'production' && install === '--first-install')),
  'Usage: npm run cf:check OR npm run cf:deploy -- preview|production --publish=<approved-commit> [--first-install]')
  return { target, commit: publish.slice('--publish='.length), firstInstall: !!install }
}

export function readSettings(text) {
  const { CLOUDFLARE_ACCOUNT_ID: account, REPVEL_WORKERS_SUBDOMAIN: subdomain } = parseEnv(text)
  assert.ok(/^[a-f0-9]{32}$/.test(account) && !/^0+$/.test(account), 'Set CLOUDFLARE_ACCOUNT_ID in .env.repvel')
  assert.ok(subdomain && /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(subdomain),
    'Set REPVEL_WORKERS_SUBDOMAIN to the account label only')
  return { account, subdomain }
}

export function databaseId(target, databases) {
  const name = targets[target].database
  const matches = databases.filter(db => db.name === name)
  assert.equal(matches.length, 1, 'Expected one existing D1 database named ' + name)
  const id = matches[0].uuid
  assert.ok(/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)
    && !id.startsWith('00000000-0000-'), 'Invalid or placeholder D1 ID')
  return id
}

export function workerConfig(built, target, id, release) {
  assert.deepEqual(built.d1_databases.map(db => db.binding), ['DB'])
  assert.equal(built.main, 'index.js')
  assert.equal(built.assets.directory, '../client')
  const { name, database, limiter } = targets[target]
  // Copy build settings only. Domains are attached once in the Cloudflare dashboard.
  return {
    name, main: built.main, no_bundle: built.no_bundle, rules: built.rules,
    compatibility_date: built.compatibility_date, compatibility_flags: built.compatibility_flags,
    assets: built.assets, workers_dev: target === 'preview', preview_urls: false,
    vars: { REPVEL_RELEASE: release },
    d1_databases: [{ binding: 'DB', database_name: database, database_id: id }],
    // Twelve waitlist posts a minute per IP, counted per Cloudflare location.
    ratelimits: [{ name: 'SIGNUP_LIMIT', namespace_id: limiter, simple: { limit: 12, period: 60 } }],
  }
}

const TEST_KEY = '1x00000000000000000000AA'
export function turnstileSiteKey(text = readFileSync('lib/turnstile-key.ts', 'utf8')) {
  const match = text.match(/export const TURNSTILE_SITE_KEY = (?:"([^"]+)"|TEST_TURNSTILE_SITE_KEY)/)
  assert.ok(match, 'TURNSTILE_SITE_KEY not found')
  return match[1] ?? TEST_KEY
}

const run = (cmd, args, options = {}) => execFileSync(cmd, args, { stdio: 'inherit', ...options })
const git = (...args) => run('git', args, { stdio: 'pipe', encoding: 'utf8' }).trim()

function approvedRelease(commit) {
  const head = git('rev-parse', 'HEAD')
  assert.equal(git('rev-parse', '--verify', commit + '^{commit}'), head, 'Approved commit must be HEAD')
  assert.ok(!git('status', '--porcelain', '--untracked-files=all', '--', '.'),
    'Commit or set aside website changes before publishing')
  return head
}

async function verify(target, subdomain, release) {
  const preview = 'https://' + targets.preview.name + '.' + subdomain + '.workers.dev'
  for (let attempt = 1; ; attempt++) {
    try {
      if (target === 'production') await checkLive(release)
      else await checkPages(preview, release)
      console.log('Verified', release, 'at', target === 'production' ? 'https://repvel.app' : preview)
      return
    } catch (error) {
      if (attempt === 6) throw error
      console.warn('Waiting for the new deployment to serve traffic…')
      await delay(5000)
    }
  }
}

async function main() {
  const { dryRun, target, commit, firstInstall } = parseRelease(process.argv.slice(2))
  const release = dryRun ? 'local-check' : approvedRelease(commit)
  if (!dryRun) assert.notEqual(turnstileSiteKey(), TEST_KEY,
    'Put the real Turnstile site key in lib/turnstile-key.ts before publishing')
  const settings = dryRun ? {} : readSettings(readFileSync('.env.repvel', 'utf8'))
  const env = { ...process.env, WRANGLER_SEND_METRICS: 'false' }
  if (!dryRun) env.CLOUDFLARE_ACCOUNT_ID = settings.account
  const wrangler = (args, capture = false) => run(process.execPath,
    ['--import', './scripts/sites-env.mjs', './node_modules/wrangler/bin/wrangler.js', ...args],
    { env, ...(capture ? { stdio: ['ignore', 'pipe', 'inherit'], encoding: 'utf8' } : {}) })

  run('npm', ['run', 'lint'])
  run('node_modules/.bin/tsc', ['--noEmit'])
  run(process.execPath, ['--test', ...readdirSync('tests').filter(f => f.endsWith('.test.mjs')).map(f => 'tests/' + f)])
  run('npm', ['run', 'build'])

  // Keep the original Sites output intact and upload the files we tested.
  mkdirSync('.wrangler', { recursive: true })
  const stage = mkdtempSync('.wrangler/repvel-')
  try {
    for (const dir of ['client', 'server']) cpSync('dist/' + dir, join(stage, dir), { recursive: true })
    const config = join(stage, 'server/wrangler.json')
    const built = JSON.parse(readFileSync(config, 'utf8'))
    for (const name of dryRun ? Object.keys(targets) : [target]) {
      const id = dryRun ? '00000000-0000-4000-8000-000000000000'
        : databaseId(name, JSON.parse(wrangler(['d1', 'list', '--json'], true)))
      writeFileSync(config, JSON.stringify(workerConfig(built, name, id, release)))
      console.log('Checking', targets[name].name, 'with temporary local D1')
      await checkLocal(config, release)
      const deploy = ['deploy', '--config', config, '--keep-vars']
      wrangler([...deploy, '--dry-run'])
      if (dryRun) continue

      // Verify schema without reading signup records or running migrations.
      wrangler(['d1', 'execute', 'DB', '--config', config, '--remote', '--command',
        'SELECT email, joined_at, source FROM beta_signups LIMIT 0'])
      assert.equal(approvedRelease(commit), release)
      console.log('Publishing', release, 'to', targets[name].name)
      wrangler(deploy)
      if (firstInstall) {
        console.log('Public verification pending. Once domains are attached, run node scripts/check-launch.mjs --live ' + release)
      } else {
        await verify(name, settings.subdomain, release)
      }
    }
  } finally {
    rmSync(stage, { recursive: true, force: true })
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => { console.error(error.message); process.exitCode = 1 })
}
