// Local admin dashboard for the Repvel waitlist.
//
//   npm run admin                 live production waitlist
//   npm run admin -- --demo       fictional sample data, no Cloudflare access
//   npm run admin -- --preview    the preview database
//
// Reads through Wrangler's existing Cloudflare login and serves the page on
// 127.0.0.1 only. Read-only: it never changes or deletes signups. Signup
// addresses stay on this Mac; nothing here is deployed.
import { execFile } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { createServer } from 'node:http'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { promisify } from 'node:util'
import { readSettings, targets } from '../cloudflare.mjs'
import { demoRows, summarize } from './data.mjs'

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
const page = readFileSync(join(dirname(fileURLToPath(import.meta.url)), 'dashboard.html'))
const args = process.argv.slice(2)
const demo = args.includes('--demo')
const target = args.includes('--preview') ? 'preview' : 'production'
const port = Number(args[args.indexOf('--port') + 1]) || 8799
const run = promisify(execFile)

async function readRows() {
  if (demo) return demoRows()
  const { account } = readSettings(readFileSync(join(root, '.env.repvel'), 'utf8'))
  const { stdout } = await run(process.execPath, ['--import', './scripts/sites-env.mjs',
    './node_modules/wrangler/bin/wrangler.js', 'd1', 'execute', targets[target].database, '--remote', '--json',
    '--command', 'SELECT email, joined_at, source FROM beta_signups ORDER BY joined_at DESC'], {
    cwd: root, maxBuffer: 64 * 1024 * 1024,
    env: { ...process.env, CLOUDFLARE_ACCOUNT_ID: account, WRANGLER_SEND_METRICS: 'false', WRANGLER_HIDE_BANNER: 'true' },
  })
  const [result] = JSON.parse(stdout)
  if (!result?.success) throw new Error('The waitlist query failed')
  return result.results
}

async function siteStatus() {
  if (demo || target !== 'production') return null
  try {
    const response = await fetch('https://repvel.app/', { method: 'HEAD', signal: AbortSignal.timeout(8000) })
    return { status: response.status, release: response.headers.get('x-repvel-release') }
  } catch {
    return { status: 0, release: null }
  }
}

// Wrangler takes a few seconds, so keep the last answer briefly unless asked to refresh.
let cache = null
async function snapshot(fresh) {
  if (!fresh && cache && Date.now() - cache.at < 60000) return cache.body
  const [rows, site] = await Promise.all([readRows(), siteStatus()])
  const body = JSON.stringify({ ...summarize(rows), site, target: demo ? 'demo' : target, fetchedAt: Date.now() })
  cache = { at: Date.now(), body }
  return body
}

const allowedHosts = new Set(['127.0.0.1:' + port, 'localhost:' + port])
const baseHeaders = {
  'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'no-referrer',
  'Content-Security-Policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
}

const server = createServer(async (req, res) => {
  // Only this Mac's own address, so another website can't read the data
  // through a rebinding trick.
  if (!allowedHosts.has(req.headers.host ?? '') || req.method !== 'GET') {
    res.writeHead(403, baseHeaders).end('Forbidden')
    return
  }
  const url = new URL(req.url, 'http://' + req.headers.host)
  if (url.pathname === '/') {
    res.writeHead(200, { ...baseHeaders, 'Content-Type': 'text/html; charset=utf-8' }).end(page)
  } else if (url.pathname === '/api/data') {
    try {
      const body = await snapshot(url.searchParams.has('fresh'))
      res.writeHead(200, { ...baseHeaders, 'Content-Type': 'application/json' }).end(body)
    } catch (error) {
      // Report the cause without echoing any signup data.
      console.error('Could not read the waitlist:', error.message.split('\n')[0])
      res.writeHead(502, { ...baseHeaders, 'Content-Type': 'application/json' })
        .end(JSON.stringify({ error: 'Could not read the waitlist. Check that Wrangler is logged in (npx wrangler login) and .env.repvel is set.' }))
    }
  } else {
    res.writeHead(404, baseHeaders).end('Not found')
  }
})

server.listen(port, '127.0.0.1', () => {
  const address = 'http://127.0.0.1:' + port
  console.log('Repvel admin (' + (demo ? 'demo data' : target + ' waitlist') + ') at ' + address)
  console.log('Press Ctrl+C to stop.')
  if (!args.includes('--no-open') && process.platform === 'darwin') execFile('open', [address])
})
