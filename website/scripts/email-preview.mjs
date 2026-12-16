// Renders every email in emails/ to .email-previews/<name>.html, .txt and .eml.
// Run from website/: node scripts/email-preview.mjs
// Open the .eml in Apple Mail (open -a Mail .email-previews/<name>.eml) to see
// the exact message. Gmail compose or API sends strip <head> and mislead.
// Fails if any HTML part is over 90 KB (Gmail clips at about 102 KB).
import { mkdirSync, writeFileSync } from 'node:fs'
import { emails } from '../emails/index.ts'

const LIMIT = 90 * 1024

// A minimal MIME message with the same parts Resend sends. Opening it sends nothing.
function eml(subject, html, text) {
  const boundary = 'repvel-' + Date.now().toString(36)
  const b64 = value => Buffer.from(value).toString('base64').replace(/.{76}/g, '$&\r\n')
  const part = (type, body) => ['--' + boundary, `Content-Type: ${type}; charset=utf-8`,
    'Content-Transfer-Encoding: base64', '', b64(body)].join('\r\n')
  return ['From: Repvel <beta@repvel.app>', 'To: preview@example.com',
    'Subject: =?utf-8?B?' + Buffer.from('[Preview] ' + subject).toString('base64') + '?=',
    'Date: ' + new Date().toUTCString(), 'MIME-Version: 1.0',
    `Content-Type: multipart/alternative; boundary="${boundary}"`, '',
    part('text/plain', text), part('text/html', html), '--' + boundary + '--', ''].join('\r\n')
}
const out = new URL('../.email-previews/', import.meta.url)
mkdirSync(out, { recursive: true })
let failed = false
for (const [name, render] of Object.entries(emails)) {
  const { subject, html, text } = render()
  writeFileSync(new URL(name + '.html', out), html)
  writeFileSync(new URL(name + '.txt', out), 'Subject: ' + subject + '\n\n' + text + '\n')
  writeFileSync(new URL(name + '.eml', out), eml(subject, html, text))
  const bytes = Buffer.byteLength(html)
  const over = bytes > LIMIT
  failed ||= over
  console.log(`${name}: ${bytes} bytes HTML (${(bytes / 1024).toFixed(1)} KB)${over ? ' — over the 90 KB limit' : ''}, ${Buffer.byteLength(text)} bytes text`)
}
console.log('Previews written to .email-previews/')
if (failed) process.exit(1)
