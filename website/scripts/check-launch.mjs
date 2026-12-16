// Run after npm run build. The --live branch only issues public GET requests.
import assert from 'node:assert/strict'
import { execFileSync, spawn } from 'node:child_process'
import { mkdtempSync, readdirSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
import { securityHeaders } from '../lib/security-headers.mjs'
import { once } from 'node:events'
import { createServer } from 'node:http'

const origin = 'https://repvel.app'
const pages = ['/', '/privacy', '/support']

export async function checkPages(base, release) {
  const get = async route => {
    const response = await fetch(base + route, {
      redirect: 'manual', signal: AbortSignal.timeout(12000),
      headers: { 'User-Agent': 'Repvel-Launch-Check/1.0 (+https://repvel.app)' },
    })
    assert.equal(response.status, 200, route + ' returned ' + response.status)
    return response
  }
  const bundles = new Set()
  for (const route of pages) {
    const response = await get(route)
    if (release) {
      assert.equal(response.headers.get('x-repvel-release'), release, route + ' release mismatch')
      if (base.endsWith('.workers.dev')) assert.equal(response.headers.get('x-robots-tag'), 'noindex')
    }
    for (const [name, value] of Object.entries(securityHeaders)) {
      assert.equal(response.headers.get(name), value, route + ' ' + name)
    }
    const html = await response.text()
    for (const match of html.matchAll(/(?:href|src)="(\/_next\/static\/[^"?#]+\.(?:js|css))"/g)) bundles.add(match[1])
    assert.ok(html.includes('rel="canonical" href="' + origin + route + '"'), route + ' canonical')
    assert.ok(html.includes('content="' + origin + '/assets/repvel-social.png"'), route + ' preview')
    assert.ok(!html.includes('repvel.tropic45.chatgpt.site'))
    assert.ok(!html.includes('noindex'))
    assert.match(html, /Repvel is an Apple Watch app that estimates rep speed/, route + ' tagline')
    if (route === '/') {
      const [, json] = html.match(/<script type="application\/ld\+json">([^<]*)<\/script>/) ?? []
      assert.ok(json, 'structured data')
      const types = JSON.parse(json)['@graph'].map(node => node['@type'])
      assert.deepEqual(types, ['Organization', 'WebSite', 'MobileApplication'])
      assert.match(html, /id="waitlist"/)
      assert.match(html, /action="\/api\/waitlist"/)
      assert.match(html, /method="post"/i)
    } else if (route === '/support') {
      assert.match(html, /mailto:support@repvel\.app/)
      assert.match(html, /mailto:privacy@repvel\.app\?subject=/)
    } else {
      assert.match(html, /mailto:privacy@repvel\.app/)
    }
  }
  // A stale Worker can serve correct HTML while all of its hashed assets return 404.
  for (const extension of ['.css', '.js']) {
    assert.ok([...bundles].some(path => path.endsWith(extension)), 'Missing references to ' + extension)
  }
  await Promise.all([...bundles].map(async path => {
    const response = await get(path)
    assert.match(response.headers.get('content-type') ?? '', path.endsWith('.css') ? /text\/css/ : /javascript/, path)
    assert.ok((await response.arrayBuffer()).byteLength > 0, path + ' is empty')
  }))
  const sitemap = await (await get('/sitemap.xml')).text()
  for (const route of pages) assert.ok(sitemap.includes('<loc>' + origin + route + '</loc>'))
  assert.match(await (await get('/robots.txt')).text(), /Sitemap: https:\/\/repvel\.app\/sitemap.xml/)
  const llms = await get('/llms.txt')
  assert.match(llms.headers.get('content-type') ?? '', /^text\/plain/, 'llms.txt type')
  assert.match(await llms.text(), /^# Repvel\n/)
  for (const asset of ['repvel-social.png', 'watch.webp', 'Repvel-Story.png']) {
    const image = await get('/assets/' + asset)
    assert.match(image.headers.get('content-type') ?? '', /^image\//, asset + ' type')
    assert.ok((await image.arrayBuffer()).byteLength > 1000, asset + ' is empty')
  }
  console.log('Pages, scripts, styles, metadata, structured data, sitemap, llms.txt and images passed.')
}

export async function checkLocal(config = 'dist/server/wrangler.json', release) {
  const dir = mkdtempSync(join(tmpdir(), 'repvel-check-'))
  const args = ['--import', './scripts/sites-env.mjs', './node_modules/wrangler/bin/wrangler.js']
  const local = ['--local', '--config', config, '--persist-to', dir]
  const env = { ...process.env, WRANGLER_SEND_METRICS: 'false', NO_COLOR: '1' }
  const db = (...options) => execFileSync(process.execPath,
    [...args, 'd1', 'execute', 'DB', ...local, '--json', ...options], { env, encoding: 'utf8' })
  let worker
  // Fake ntfy, Turnstile and Resend services, so nothing real is pushed,
  // verified or mailed. The token "pass" passes the bot check; others fail.
  const alerts = [], emails = []
  const receiver = createServer((req, res) => {
    let body = ''
    req.on('data', chunk => { body += chunk })
    req.on('end', () => {
      if (req.url === '/siteverify') {
        const form = new URLSearchParams(body)
        res.setHeader('Content-Type', 'application/json')
        return res.end(JSON.stringify({ success: form.get('secret') === 'test-secret' && form.get('response') === 'pass' }))
      }
      if (req.url === '/emails') {
        emails.push({ auth: req.headers.authorization, key: req.headers['idempotency-key'], ...JSON.parse(body) })
        res.setHeader('Content-Type', 'application/json')
        return res.end('{"id":"fake"}')
      }
      alerts.push({ title: req.headers.title, body })
      res.end('ok')
    })
  })
  try {
    receiver.listen(0, '127.0.0.1')
    await once(receiver, 'listening')
    const fake = 'http://127.0.0.1:' + receiver.address().port
    const vars = ['SIGNUP_ALERT_URL:' + fake + '/repvel-test', 'TURNSTILE_SECRET:test-secret',
      'TURNSTILE_VERIFY_URL:' + fake + '/siteverify', 'RESEND_API_KEY:test-key', 'RESEND_API_URL:' + fake + '/emails']
    for (const file of readdirSync('drizzle').filter(name => name.endsWith('.sql')).sort()) {
      db('--file', join('drizzle', file))
    }
    worker = spawn(process.execPath, [...args, 'dev', ...local, '--ip', '127.0.0.1',
      '--port', '0', '--inspector-port', '0', ...vars.flatMap(v => ['--var', v])], { env, stdio: ['ignore', 'pipe', 'inherit'] })
    const base = await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('Local preview timed out')), 30000)
      worker.once('exit', () => { clearTimeout(timer); reject(new Error('Local preview exited')) })
      let output = ''
      worker.stdout.on('data', data => {
        output += data
        const match = output.match(/Ready on (http:\/\/127\.0\.0\.1:\d+)/)
        if (match) { clearTimeout(timer); resolve(match[1]) }
      })
    })
    await checkPages(base, release)
    const signup = async (body, expected, type = 'application/json', extra = {}) => {
      const res = await fetch(base + '/api/waitlist', {
        method: 'POST', body, headers: { 'Content-Type': type, Origin: base },
        redirect: 'error', signal: AbortSignal.timeout(5000), ...extra,
      })
      assert.equal(res.status, expected)
      assert.equal(res.headers.get('cache-control'), 'no-store')
      assert.equal(res.headers.get('x-content-type-options'), 'nosniff')
      const text = await res.text()
      assert.ok(!text.includes('example.com'))
      if (type === 'application/json') assert.deepEqual(JSON.parse(text), { ok: expected === 200 })
      else assert.match(text, expected === 200 ? /on the waitlist/ : /Check your email/)
    }
    const token = '"cf-turnstile-response":"pass"'
    await signup('{"email":"invalid",' + token + '}', 400)
    await signup('{"email":"Sample@example.com","source":"https://www.ChatGPT.com/?q=x",' + token + '}', 200)
    await signup('{"email":" sample@example.com ",' + token + '}', 200)
    await signup('{"email":"other@example.com","company":"bot",' + token + '}', 200)
    await signup('email=native%40example.com&cf-turnstile-response=pass', 200, 'application/x-www-form-urlencoded')
    await signup('email=invalid&cf-turnstile-response=pass', 400, 'application/x-www-form-urlencoded')
    // Failed or missing bot checks save nothing and mail no one.
    await signup('{"email":"nocheck@example.com"}', 403)
    await signup('{"email":"badcheck@example.com","cf-turnstile-response":"fail"}', 403)
    // A chunked body without Content-Length still can't exceed the cap.
    const big = new TextEncoder().encode('{"email":"a@example.com","company":"' + 'x'.repeat(5000) + '"}')
    await signup(new ReadableStream({ start(c) { c.enqueue(big); c.close() } }), 413, 'application/json', { duplex: 'half' })
    const [rows] = JSON.parse(db('--command', 'SELECT email, source FROM beta_signups ORDER BY email'))
    assert.deepEqual(rows.results.map(row => row.email), ['native@example.com', 'sample@example.com'])
    // Sources are stored as short cleaned labels, and a missing one stays empty.
    assert.deepEqual(rows.results.map(row => row.source), [null, 'chatgpt.com'])
    const deadline = Date.now() + 5000
    while (alerts.length < 2 && Date.now() < deadline) await new Promise(done => setTimeout(done, 100))
    await new Promise(done => setTimeout(done, 500))
    assert.equal(alerts.length, 2, 'one owner alert per new signup, none for repeats or bots')
    for (const alert of alerts) {
      assert.equal(alert.title, 'New Repvel signup')
      assert.ok(!alert.body.includes('@'), 'alerts never include an address')
    }
    for (const alert of alerts) assert.match(alert.body, /^Waitlist total: [12] · via (chatgpt\.com|unknown)$/)
    while (emails.length < 2 && Date.now() < deadline) await new Promise(done => setTimeout(done, 100))
    assert.deepEqual(emails.map(email => email.to[0]).sort(), ['native@example.com', 'sample@example.com'],
      'one welcome email per new signup, none for repeats, bots or failed checks')
    for (const email of emails) {
      assert.equal(email.auth, 'Bearer test-key')
      assert.equal(email.from, 'Repvel <beta@repvel.app>')
      assert.match(email.key, /^welcome-[0-9a-f]{40}$/)
      assert.ok(!email.key.includes('example'), 'idempotency keys never carry the address')
      assert.match(email.text, /privacy@repvel\.app/)
      assert.match(email.html, /privacy@repvel\.app/)
    }
    // The per-IP limit turns a burst away before it reaches the database.
    let limited = false
    for (let i = 0; i < 15 && !limited; i++) {
      const res = await fetch(base + '/api/waitlist', { method: 'POST', body: '{}',
        headers: { 'Content-Type': 'application/json', Origin: base }, signal: AbortSignal.timeout(5000) })
      limited = res.status === 429
    }
    assert.ok(limited, 'a burst of signups is rate limited')
    console.log('Local signup, validation, bot check, size cap, rate limit, duplicates, native form, owner alerts and welcome emails passed.')
  } finally {
    if (worker && worker.exitCode === null && !worker.signalCode) {
      const stopped = once(worker, 'exit')
      worker.kill('SIGTERM')
      await stopped
    }
    receiver.close()
    rmSync(dir, { recursive: true, force: true })
  }
}

export async function checkLive(release) {
  await checkPages(origin, release)
  for (const path of ['/', '/support?source=launch', '/privacy']) {
    const www = await fetch('https://www.repvel.app' + path, { redirect: 'manual', signal: AbortSignal.timeout(12000) })
    assert.ok([301, 308].includes(www.status), 'www ' + path + ' returned ' + www.status)
    assert.equal(www.headers.get('location'), origin + path)
    const plain = await fetch('http://repvel.app' + path, { redirect: 'manual', signal: AbortSignal.timeout(12000) })
    assert.ok([301, 308].includes(plain.status), 'http ' + path + ' returned ' + plain.status)
    assert.equal(plain.headers.get('location'), origin + path)
  }
  console.log('HTTPS, plain HTTP redirect and permanent www redirect passed. Live signup was not submitted.')
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (process.argv[2] === '--live') await checkLive(process.argv[3])
  else if (process.argv.length === 2) await checkLocal()
  else throw new Error('Usage: node scripts/check-launch.mjs [--live [release]]')
}
