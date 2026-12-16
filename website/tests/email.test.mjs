import test from 'node:test'
import assert from 'node:assert/strict'
import { emails } from '../emails/index.ts'
import { welcomeEmail } from '../emails/welcome.ts'
import { renderEmail } from '../emails/layout.ts'
import { paragraph, steps, callout, button, footer } from '../emails/components.ts'
import { esc } from '../emails/text.ts'

const all = Object.entries(emails).map(([name, render]) => [name, render()])
const styles = html => [...html.matchAll(/<style[^>]*>([\s\S]*?)<\/style>/g)].map(m => m[1])
const preheaderOf = html => html.match(/<body[^>]*>\s*<div style="display:none[^"]*">([^&<]*)/)?.[1]

const hostile = '<script>alert("x")</script> & \'quoted\''
const minimal = (overrides = {}) => renderEmail({
  subject: 'Test subject', preheader: 'A preheader that is long enough to count here.',
  eyebrow: 'Notice', headline: { text: 'Plain', accent: 'accent.' }, lead: 'Lead.',
  blocks: [], footer: { reason: 'Reason.', year: 2026 }, ...overrides,
})

test('escapes user-ish text everywhere it is interpolated', () => {
  assert.equal(esc(hostile), '&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt; &amp; &#39;quoted&#39;')
  const { html, text } = minimal({
    subject: hostile, preheader: hostile, eyebrow: hostile,
    headline: { text: hostile, accent: hostile }, lead: hostile,
    blocks: [
      paragraph([hostile, { text: hostile, href: 'https://repvel.app/' }, { strong: hostile }]),
      steps([{ title: hostile, body: hostile, detail: callout({ label: hostile, rows: [{ key: hostile, value: hostile }] }) }]),
      button({ label: hostile, href: 'https://repvel.app/#demo' }),
    ],
    footer: { reason: hostile, links: [{ label: hostile, href: 'https://repvel.app/support' }] },
  })
  assert.ok(!html.includes('<script'), 'no raw script tag')
  assert.ok(!html.includes('"x"'), 'quotes are escaped')
  assert.ok(html.includes('&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;'))
  assert.ok(html.includes(`<title>${esc(hostile)}</title>`))
  // The plain-text part carries the text as written.
  assert.ok(text.includes(hostile.split(' ')[0]))
})

test('rejects links that are not https or mailto', () => {
  for (const href of ['http://repvel.app', 'javascript:alert(1)', '/relative', 'https://repvel.app/"onmouseover="x']) {
    assert.throws(() => paragraph([{ text: 'x', href }]), /https:\/\/ or mailto:/)
  }
})

test('the welcome email keeps its required content', () => {
  const { subject, html, text } = welcomeEmail()
  assert.equal(subject, 'You’re on the Repvel beta waitlist')
  assert.ok(subject.length <= 50)
  for (const part of [html, text]) {
    assert.match(part, /privacy@repvel\.app/)
    assert.match(part, /watchOS 26 or later/)
    assert.match(part, /iOS 26 or later/)
    assert.match(part, /Joining the waitlist\s+doesn’t guarantee a spot\./)
    assert.match(part, /https:\/\/repvel\.app\/privacy#website/)
  }
  assert.match(html, /href="mailto:privacy@repvel\.app"/)
  assert.match(html, /Apple Watch<\/td>/)
  assert.match(html, /Paired iPhone<\/td>/)
  assert.match(html, /<h1[^>]*>You’re on the <em[^>]*>waitlist\.<\/em><\/h1>/)
  assert.equal((html.match(/<h1/g) ?? []).length, 1)
  assert.equal((html.match(/class="x-btn"/g) ?? []).length, 1, 'one primary button')
})

test('the welcome plain text matches the spec layout exactly', () => {
  assert.equal(welcomeEmail().text, `You’re on the Repvel beta waitlist.

Thanks for joining the Repvel beta waitlist. Repvel estimates every
rep’s speed on Apple Watch and taps your wrist when your bench press
slows to your target.

WHAT HAPPENS NEXT

1. Watch your inbox
   When beta spots open, we’ll email an invitation to this address.
   It comes separately from this message. Joining the waitlist
   doesn’t guarantee a spot.

2. Check your devices
   The beta needs both of these:
   - Apple Watch: watchOS 26 or later
   - Paired iPhone: iOS 26 or later

While you wait, try the live demo. It’s an illustrative bench
simulation, and you don’t need to sign up:
https://repvel.app/#demo

Didn’t sign up, or want off the list? Email privacy@repvel.app from
this address and we’ll remove it.

Repvel
https://repvel.app

---
This email was sent from beta@repvel.app because this address was
entered on the waitlist at repvel.app.
Privacy policy: https://repvel.app/privacy#website
Support: https://repvel.app/support`)
})

test('the copyright year follows the send date unless pinned', () => {
  assert.match(welcomeEmail({ year: 2026 }).html, /&copy;&nbsp;2026 Repvel/)
  assert.match(footer({ reason: 'r' }).html, new RegExp('&copy;&nbsp;' + new Date().getUTCFullYear()))
})

for (const [name, { subject, html, text }] of all) {
  test(`${name}: head, preheader and frame follow the client rules`, () => {
    assert.match(html, /^<!DOCTYPE html>\n<html lang="en" dir="ltr"/)
    assert.match(html, /<meta charset="utf-8">/)
    assert.match(html, /<meta name="color-scheme" content="light dark">/)
    assert.match(html, /<meta name="supported-color-schemes" content="light dark">/)
    assert.match(html, /<meta name="x-apple-disable-message-reformatting">/)
    assert.match(html, /<meta name="format-detection"/)
    assert.ok(html.includes(`<title>${esc(subject)}</title>`))
    assert.match(html, /<body class="x-canvas" bgcolor="#080d12" style="[^"]*background-color:#080d12/)
    const preheader = preheaderOf(html)
    assert.ok(preheader, 'preheader is the first element in <body>')
    assert.ok(preheader.length >= 40 && preheader.length <= 90, 'preheader is 40–90 characters: ' + preheader.length)
    assert.match(html, /(&#847;&zwnj;&nbsp;){60,}/, 'preheader filler')
    assert.match(html, /<!--\[if mso\]><table role="presentation"[^>]*width="600"/, 'Outlook ghost table')
    assert.match(html, /max-width:600px/)
  })

  test(`${name}: markup avoids what clients strip or block`, () => {
    for (const table of html.match(/<table[^>]*>/g)) {
      assert.match(table, /role="presentation"/, table)
      assert.match(table, /cellpadding="0" cellspacing="0" border="0"/, table)
    }
    const images = html.match(/<img[^>]*>/g) ?? []
    assert.ok(images.length > 0)
    for (const img of images) {
      assert.match(img, / alt="[^"]*"/, 'every image has alt: ' + img)
      assert.match(img, / width="\d+" height="\d+"/, img)
      assert.match(img, /src="https:\/\/repvel\.app\/[^"]+\.(png|jpe?g|gif)"/, img)
    }
    // The only empty alt is the header icon, which sits next to the live "Repvel" wordmark.
    for (const img of images.filter(img => img.includes('alt=""'))) {
      assert.match(img, /repvel-icon-96\.png/, 'decorative alt only for the header icon')
    }
    assert.ok(!/<svg|\.svg\b|\.webp\b|\.avif\b|data:image/i.test(html), 'no SVG, WebP, AVIF or data URIs')
    assert.ok(!/<link\b|<script\b/i.test(html))
    for (const url of html.matchAll(/href="([^"]+)"/g)) {
      assert.match(url[1], /^(https:\/\/repvel\.app(\/|$)|mailto:[a-z]+@repvel\.app)/, url[1])
    }
    assert.ok(!/utm_|[?&]ref=/.test(html), 'no tracking parameters')
    assert.ok(!/display:\s*(flex|grid)|position:|var\(|rgba?\(|hsla?\(|oklch|color-mix|box-shadow|:is\(|:where\(|:not\(/.test(html),
      'no CSS that Gmail strips or rejects')
    // Pure white appears only in the @media print palette inside <style>.
    assert.ok(!/#000000|#ffffff|#000\b|#fff\b/i.test(html.replace(/<style[^>]*>[\s\S]*?<\/style>/g, '')),
      'no pure black or white in the email itself')
  })

  test(`${name}: sizes stay under the Gmail limits`, () => {
    const bytes = Buffer.byteLength(html)
    assert.ok(bytes < 90 * 1024, `HTML is ${bytes} bytes`)
    const css = styles(html)
    assert.ok(css.length >= 1 && css.join('').length < 16384, 'combined <style> under 16,384 characters')
    assert.ok(styles(html.replace(/<!--\[if mso\]>[\s\S]*?<!\[endif\]-->/g, '')).length <= 3, 'at most three style blocks')
    for (const block of css) {
      assert.ok(!/(?:#[0-9a-f]{4}|#[0-9a-f]{8})\b/i.test(block), 'six-digit hex colours only')
      assert.ok(!/\(\s*(width|height)\s*[<>]=?/.test(block), 'no range media queries')
    }
  })

  test(`${name}: the plain-text part is plain`, () => {
    assert.ok(text.trim().length > 200)
    assert.ok(!/<\/?[a-z!][^>]*>/i.test(text), 'no HTML tags')
    assert.ok(!/&[a-z]+;|&#\d+;/i.test(text), 'no HTML entities')
    assert.ok(!/\*\*|^#/m.test(text), 'no markdown')
    for (const line of text.split('\n')) assert.ok(line.length <= 72 || /https:\/\/\S+$/.test(line), 'wrapped: ' + line)
    assert.match(text, /privacy@repvel\.app/)
  })
}
