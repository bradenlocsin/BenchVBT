// Run after npm run build. The --live branch only issues public GET requests.
import assert from 'node:assert/strict'
import { execFileSync, spawn } from 'node:child_process'
import { mkdtempSync, readdirSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { once } from 'node:events'

const origin = 'https://repvel.app'
const pages = ['/', '/privacy', '/support']

async function checkPages(base) {
  const get = async route => {
    const response = await fetch(base + route, { redirect: 'manual', signal: AbortSignal.timeout(12000) })
    assert.equal(response.status, 200, route + ' returned ' + response.status)
    return response
  }
  for (const route of pages) {
    const html = await (await get(route)).text()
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
  const sitemap = await (await get('/sitemap.xml')).text()
  for (const route of pages) assert.ok(sitemap.includes('<loc>' + origin + route + '</loc>'))
  assert.match(await (await get('/robots.txt')).text(), /Sitemap: https:\/\/repvel\.app\/sitemap.xml/)
  for (const asset of ['repvel-social.png', 'watch.webp', 'Repvel-Story.png']) {
    const image = await get('/assets/' + asset)
    assert.match(image.headers.get('content-type') ?? '', /^image\//, asset + ' type')
    assert.ok((await image.arrayBuffer()).byteLength > 1000, asset + ' is empty')
  }
  console.log('Pages, metadata, sitemap and images passed.')
}

async function checkLocal() {
  const dir = mkdtempSync(join(tmpdir(), 'repvel-check-'))
  const args = ['--import', './scripts/sites-env.mjs', './node_modules/wrangler/bin/wrangler.js']
  const local = ['--local', '--config', 'dist/server/wrangler.json', '--persist-to', dir]
  const env = { ...process.env, WRANGLER_SEND_METRICS: 'false', NO_COLOR: '1' }
  const db = (...options) => execFileSync(process.execPath,
    [...args, 'd1', 'execute', 'DB', ...local, '--json', ...options], { env, encoding: 'utf8' })
  let worker
  try {
    for (const file of readdirSync('drizzle').filter(name => name.endsWith('.sql')).sort()) {
      db('--file', join('drizzle', file))
    }
    worker = spawn(process.execPath, [...args, 'dev', ...local, '--ip', '127.0.0.1',
      '--port', '0', '--inspector-port', '0'], { env, stdio: ['ignore', 'pipe', 'inherit'] })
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
    await checkPages(base)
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
    console.log('Local signup, validation, duplicate handling and native form fallback passed.')
  } finally {
    if (worker && worker.exitCode === null && !worker.signalCode) {
      const stopped = once(worker, 'exit')
      worker.kill('SIGTERM')
      await stopped
    }
    rmSync(dir, { recursive: true, force: true })
  }
}

if (process.argv[2] === '--live') {
  await checkPages(origin)
  for (const path of ['/', '/support?source=launch', '/privacy']) {
    const www = await fetch('https://www.repvel.app' + path, { redirect: 'manual', signal: AbortSignal.timeout(12000) })
    assert.ok([301, 308].includes(www.status), 'www ' + path + ' returned ' + www.status)
    assert.equal(www.headers.get('location'), origin + path)
  }
  console.log('HTTPS and permanent www redirect passed. Live signup was not submitted.')
} else {
  await checkLocal()
}
