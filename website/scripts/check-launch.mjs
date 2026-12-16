// Run after npm run build. The --live branch only issues public GET requests.
import assert from 'node:assert/strict'
import { execFileSync, spawn } from 'node:child_process'
import { mkdtempSync, readdirSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'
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
    const html = await response.text()
    for (const match of html.matchAll(/(?:href|src)="(\/_next\/static\/[^"?#]+\.(?:js|css))"/g)) bundles.add(match[1])
    assert.ok(html.includes('rel="canonical" href="' + origin + route + '"'), route + ' canonical')
    assert.ok(html.includes('content="' + origin + '/assets/repvel-social.png"'), route + ' preview')
    assert.ok(!html.includes('repvel.tropic45.chatgpt.site'))
    assert.ok(!html.includes('noindex'))
    if (route === '/') {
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
  for (const asset of ['repvel-social.png', 'watch.webp', 'Repvel-Story.png']) {
    const image = await get('/assets/' + asset)
    assert.match(image.headers.get('content-type') ?? '', /^image\//, asset + ' type')
    assert.ok((await image.arrayBuffer()).byteLength > 1000, asset + ' is empty')
  }
  console.log('Pages, scripts, styles, metadata, sitemap and images passed.')
}

export async function checkLocal(config = 'dist/server/wrangler.json', release) {
  const dir = mkdtempSync(join(tmpdir(), 'repvel-check-'))
  const args = ['--import', './scripts/sites-env.mjs', './node_modules/wrangler/bin/wrangler.js']
  const local = ['--local', '--config', config, '--persist-to', dir]
  const env = { ...process.env, WRANGLER_SEND_METRICS: 'false', NO_COLOR: '1' }
  const db = (...options) => execFileSync(process.execPath,
    [...args, 'd1', 'execute', 'DB', ...local, '--json', ...options], { env, encoding: 'utf8' })
  let worker
  // A fake ntfy topic records owner alerts so no real push is ever sent.
  const alerts = []
  const receiver = createServer((req, res) => {
    let body = ''
    req.on('data', chunk => { body += chunk })
    req.on('end', () => { alerts.push({ title: req.headers.title, body }); res.end('ok') })
  })
  try {
    receiver.listen(0, '127.0.0.1')
    await once(receiver, 'listening')
    const alertUrl = 'http://127.0.0.1:' + receiver.address().port + '/repvel-test'
    for (const file of readdirSync('drizzle').filter(name => name.endsWith('.sql')).sort()) {
      db('--file', join('drizzle', file))
    }
    worker = spawn(process.execPath, [...args, 'dev', ...local, '--ip', '127.0.0.1',
      '--port', '0', '--inspector-port', '0', '--var', 'SIGNUP_ALERT_URL:' + alertUrl], { env, stdio: ['ignore', 'pipe', 'inherit'] })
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
    const signup = async (body, expected, type = 'application/json') => {
      const res = await fetch(base + '/api/waitlist', {
        method: 'POST', body, headers: { 'Content-Type': type, Origin: base },
        redirect: 'error', signal: AbortSignal.timeout(5000),
      })
      assert.equal(res.status, expected)
      assert.equal(res.headers.get('cache-control'), 'no-store')
      const text = await res.text()
      assert.ok(!text.includes('example.com'))
      if (type === 'application/json') assert.deepEqual(JSON.parse(text), { ok: expected === 200 })
      else assert.match(text, expected === 200 ? /on the waitlist/ : /Check your email/)
    }
    await signup('{"email":"invalid"}', 400)
    await signup('{"email":"Sample@example.com"}', 200)
    await signup('{"email":" sample@example.com "}', 200)
    await signup('{"email":"other@example.com","company":"bot"}', 200)
    await signup('email=native%40example.com', 200, 'application/x-www-form-urlencoded')
    await signup('email=invalid', 400, 'application/x-www-form-urlencoded')
    const [rows] = JSON.parse(db('--command', 'SELECT email FROM beta_signups ORDER BY email'))
    assert.deepEqual(rows.results.map(row => row.email), ['native@example.com', 'sample@example.com'])
    const deadline = Date.now() + 5000
    while (alerts.length < 2 && Date.now() < deadline) await new Promise(done => setTimeout(done, 100))
    await new Promise(done => setTimeout(done, 500))
    assert.equal(alerts.length, 2, 'one owner alert per new signup, none for repeats or bots')
    for (const alert of alerts) {
      assert.equal(alert.title, 'New Repvel signup')
      assert.ok(!alert.body.includes('@'), 'alerts never include an address')
    }
    for (const alert of alerts) assert.match(alert.body, /^Waitlist total: [12]$/)
    console.log('Local signup, validation, duplicate handling, native form fallback and owner alerts passed.')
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
