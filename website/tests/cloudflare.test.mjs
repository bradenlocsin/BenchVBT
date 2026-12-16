import assert from 'node:assert/strict'
import test from 'node:test'
import { checkPages } from '../scripts/check-launch.mjs'
import { databaseId, parseRelease, readSettings, turnstileSiteKey, workerConfig } from '../scripts/cloudflare.mjs'

const preview = { name: 'repvel-waitlist-preview', uuid: '11111111-1111-4111-8111-111111111111' }
const production = { name: 'repvel-waitlist-production', uuid: '22222222-2222-4222-8222-222222222222' }
const built = {
  main: 'index.js', assets: { directory: '../client' }, d1_databases: [{ binding: 'DB' }],
  routes: ['repvel.app/*'], vars: { unused: true }, compatibility_flags: ['nodejs_compat'],
}

test('only an explicit target plus approved revision can publish', () => {
  assert.deepEqual(parseRelease(['check']), { dryRun: true })
  for (const args of [[], ['production'], ['check', '--publish=1234567'], ['production', '--publish=HEAD'],
    ['production', '--publish=1234567', '--dry-run'], ['preview', '--publish=1234567', '--first-install'],
    ['other', '--publish=1234567']]) assert.throws(() => parseRelease(args))
  assert.deepEqual(parseRelease(['production', '--publish=1234567', '--first-install']),
    { target: 'production', commit: '1234567', firstInstall: true })
})

test('pin account and require a single workers.dev account label', () => {
  const settings = 'CLOUDFLARE_ACCOUNT_ID=' + 'a'.repeat(32) + '\nREPVEL_WORKERS_SUBDOMAIN='
  assert.equal(readSettings(settings + 'my-account').subdomain, 'my-account')
  for (const value of ['', 'x.example.com', 'x/path', '-invalid']) assert.throws(() => readSettings(settings + value))
  assert.throws(() => readSettings('REPVEL_WORKERS_SUBDOMAIN=example'))
})

test('resolve the exact D1 name and reject missing, ambiguous or placeholder IDs', () => {
  assert.equal(databaseId('preview', [production, preview]), preview.uuid)
  assert.equal(databaseId('production', [production, preview]), production.uuid)
  for (const dbs of [[preview], [production, production], [{ ...production, uuid: 'bad' }],
    [{ ...production, uuid: '00000000-0000-4000-8000-000000000000' }]]) {
    assert.throws(() => databaseId('production', dbs))
  }
})

test('preview and production stay separate and omit route and migration management', () => {
  for (const [target, db] of [['production', production], ['preview', preview]]) {
    const config = workerConfig(built, target, db.uuid, 'abc1234')
    assert.equal(config.name, 'repvel-' + target)
    assert.equal(config.workers_dev, target === 'preview')
    assert.equal(config.preview_urls, false)
    assert.deepEqual(config.vars, { REPVEL_RELEASE: 'abc1234' })
    assert.deepEqual(config.d1_databases, [{ binding: 'DB', database_name: db.name, database_id: db.uuid }])
    assert.equal(config.routes, undefined)
    assert.equal(config.migrations, undefined)
    assert.deepEqual(config.compatibility_flags, ['nodejs_compat'])
    assert.deepEqual(config.ratelimits, [{ name: 'SIGNUP_LIMIT',
      namespace_id: target === 'production' ? '1001' : '1002', simple: { limit: 12, period: 60 } }])
  }
  assert.throws(() => workerConfig({ ...built, d1_databases: [] }, 'preview', preview.uuid, 'abc1234'))
})

test('the Turnstile test key cannot be mistaken for a real one', () => {
  assert.equal(turnstileSiteKey('export const TURNSTILE_SITE_KEY = TEST_TURNSTILE_SITE_KEY'), '1x00000000000000000000AA')
  assert.equal(turnstileSiteKey('export const TURNSTILE_SITE_KEY = "0x4AAAAAAAreal"'), '0x4AAAAAAAreal')
  assert.throws(() => turnstileSiteKey('nothing here'))
})

test('a healthy response from an older deployment cannot pass release verification', async t => {
  const request = t.mock.method(globalThis, 'fetch', async () =>
    new Response('OK', { headers: { 'X-Repvel-Release': 'older' } }))
  await assert.rejects(checkPages('https://repvel.app', 'expected'), /release mismatch/)
  assert.equal(request.mock.callCount(), 1)
})

test('preview verification checks the noindex header', async t => {
  t.mock.method(globalThis, 'fetch', async () =>
    new Response('OK', { headers: { 'X-Repvel-Release': 'expected' } }))
  await assert.rejects(checkPages('https://repvel-preview.example.workers.dev', 'expected'), /noindex/)
})
