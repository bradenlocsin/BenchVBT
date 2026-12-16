# Repvel email

Dependency-free TypeScript templates for every Repvel email. Each email renders `{ subject, html, text }`. The HTML is dark, table-based and fully inline-styled. The plain-text part is written for people, not generated from the HTML.

The design source is the Repvel email design spec (version 1, 2026-12-16), together with the December 2026 client research. This guide is the working summary. If it disagrees with the code, the code and `tests/email.test.mjs` are authoritative.

## Files

| File | What it holds |
|---|---|
| `tokens.ts` | Colours, font stacks, site URLs, layout widths, plain-text wrap width |
| `text.ts` | `esc()` HTML escaping, `href()` link guard, `wrap()` and `indent()` for plain text |
| `components.ts` | Components. Each returns a `Block` with `html`, `text` and a `gap` above it |
| `layout.ts` | `renderEmail(content)`: head, `<style>` blocks, preheader, header, hero, blocks and footer |
| `welcome.ts` | The waitlist welcome email (`welcomeEmail()`) |
| `index.ts` | Registry of every email, used by the preview script and the tests |

Imports inside `emails/` are relative and end in `.ts`. The code uses erasable TypeScript only (no enums, namespaces or parameter properties), so plain `node` can import it with type stripping. Keep it that way: the tests and the preview script depend on it. Don't add npm dependencies.

## Add a new email

1. Create `emails/<name>.ts` that exports a function returning `renderEmail({...})`. Copy the shape of `welcome.ts`.
2. Register it in `index.ts` under a short preview name.
3. Send it from a `lib/` module the same way `lib/welcome-email.ts` does: Resend, `from: "Repvel <beta@repvel.app>"`, a monitored `reply_to`, both `html` and `text`, and a hashed `Idempotency-Key` that never contains the address. Render inside the `try` block so a template error can't break the request.
4. Run `node scripts/email-preview.mjs` and open `.email-previews/<name>.html` in a browser at 375 px and 600 px wide.
5. Add content assertions to `tests/email.test.mjs`. The generic checks run for every registered email automatically.

`renderEmail` takes:

| Field | Rule |
|---|---|
| `subject` | Sentence case. At most 50 characters. No emoji, no exclamation marks, no "Re:". Include "Repvel" when the From name might not show it |
| `preheader` | 40–90 characters. Adds to the subject instead of repeating it |
| `eyebrow` | 1–3 words, for example "Early access", "Beta invitation", "Setup", "Update" or "Notice" |
| `headline` | `{ text, accent }`. At most 8 words in total. The accent is the final 1–3 words and includes the full stop. Use `breakBeforeAccent` only when the plain part is 3 words or more |
| `lead` | At most two sentences |
| `blocks` | Components, in order |
| `footer` | `{ reason }`: one sentence naming the trigger and the sending address. `links` defaults to Privacy policy and Support. `year` defaults to the current UTC year |
| `textTitle` | Optional first line of the plain-text part. Defaults to the headline |

## Components

Every component takes optional `{ gap, text, tight }`. `gap` overrides the space above it in px. `text` replaces the plain-text counterpart, and `""` leaves the block out. `tight` joins the text to the previous block with one newline instead of a blank line.

Rich text (`Rich`) is a string, or an array of strings, `{ text, href }` links and `{ strong }` runs. Everything is escaped. Links must be `https://` or `mailto:`, otherwise rendering throws. In plain text a link becomes `label (url)` unless the label already is the address.

| Component | Use | Plain text |
|---|---|---|
| `eyebrow` (layout) | Mint mono label with a 24 px rule | omitted |
| `headline` (layout) | The one `<h1>`, with a serif italic mint accent phrase | the `textTitle` line |
| `lead` (layout) | 18/29 px first paragraph | wrapped paragraph |
| `paragraph(rich, { tone })` | 16/26 px body text. `tone: "muted"` for asides | wrapped paragraph |
| `heading(text)` | `<h2>`, 20/28 px, no accent | UPPERCASE line |
| `steps([{ title, body, detail }])` | Numbered `01`, `02` rows (2–5). `detail` nests a block such as a callout | `1. Title` with the body indented 3 spaces |
| `bullets([rich])` | Unordered facts (at most 5), mint square markers | `- item` |
| `callout({ label, variant, body, rows, textLabel })` | Boxed notice. `info` (mint label), `neutral` or `caution` (`#ffb29a` label). At most two per email and never nested | label line (unless `textLabel: false`), then content |
| `infoRows([{ key, value }])` | Key–value facts. Keys are written in normal case and uppercased by CSS. They stack below 480 px | `- Key: value` |
| `button({ label, href, showUrl })` | The one primary button. Robbins padded link, 52 px tall, full width on mobile. `showUrl` adds an "Or copy this link:" line for critical links | `Label: url` |
| `secondaryLink({ label, href })` | Standalone mint link with an arrow. At most two | `Label: url` |
| `divider()` | Hairline between main content and the removal line and sign-off. Never between steps | omitted |
| `signature({ thanks })` | "Repvel" and repvel.app. Signed by the brand, never a person | `Repvel` and the URL |
| `header` / `footer` (layout) | Icon tile plus live "Repvel" wordmark; footer reason, links and © year | footer after a `---` line |

## Brand tokens

| Token | Hex | Use |
|---|---|---|
| canvas | `#080d12` | body, wrapper, container and every content cell |
| surface / border | `#0c151d` / `#24353f` | callouts |
| hairline | `#222b32` (`#25323b` inside callouts) | dividers |
| strong | `#f4f8fb` | headline, titles, values |
| body | `#bac6cf` | paragraphs |
| muted | `#aab8c4` | step bodies, asides |
| fine | `#94a7b3` | footer, mono keys |
| accent | `#5bf0be` | eyebrow, accent phrase, links, numerals, info callout label |
| button | `#62efbf` fill, `#95f6d2` border, `#041c16` label | primary button only |
| caution | `#ffb29a` | caution callout label only |

Every text colour reaches at least 7:1 on both dark backgrounds. Mint marks things: the eyebrow, the accent phrase, the one button and link text. It is never used for body text, backgrounds larger than the button, callout borders or the footer. Blue stays inside the logo.

Fonts: Geist for sans, Instrument Serif Italic for the accent and Geist Mono for labels, loaded from repvel.app with `@font-face`. Only Apple Mail and a few other clients load them. Everywhere else the system stacks in `tokens.ts` (SF, Segoe UI, Roboto, Georgia Italic) are the intended look. Weights are 400, 600 and 700 only.

Images: PNG or JPEG only, hosted on `https://repvel.app/assets/email/`, with `width`/`height` attributes at 1× and a 2× or 3× file. Never overwrite a published image: give a changed one a new name (`…-v2.png`). The only image today is `repvel-icon-96.png` (96 px app-icon tile with rounded corners and a 1 px `#222b32` edge baked in, shown at 32 px). Its `alt` is empty because the live "Repvel" wordmark sits next to it. Any image that carries meaning needs descriptive alt text.

## Copy and voice

- Use the site's voice: short declarative sentences, "you" for the reader and "we" for Repvel. Calm and factual. No exclamation marks, emoji or hype.
- Use curly apostrophes (’). Write "Apple Watch", "iPhone", "watchOS 26 or later" and "iOS 26 or later". Write "beta" in lowercase and "Repvel" with only the first letter capitalised. No Oxford comma.
- Describe Repvel only with sentences the site already uses. Add no accuracy, safety or outcome claims ("estimates", not "measures exactly").
- Don't invent dates, numbers, spot counts, timelines or names. Never write "soon", "in the coming weeks" or "limited spots" unless the site says so.
- Write button labels verb first, 1–3 words, in sentence case ("Try live demo").
- Plain text: wrap at 68 characters, use no markdown, write full URLs, put a `---` line before the footer and keep the content the same as the HTML.
- Never put personal data in URLs, tags or idempotency keys. Add no tracking pixels, redirects or UTM parameters, and keep Resend open and click tracking off.

## Consent boundary

The waitlist form promises: "We’ll only use your email to contact you about the Repvel beta." Mail about the beta (welcome, invitation, TestFlight steps, beta notices) is inside that promise. Anything else, such as an App Store launch promotion, a newsletter or other products, needs fresh opt-in consent first. Get legal review before the first such send.

- A single welcome in direct response to a signup is transactional. Removal is by email to privacy@repvel.app, stated in the body.
- Any send to the waitlist as a list (invitations, announcements) must include `List-Unsubscribe` with an HTTPS endpoint and `List-Unsubscribe-Post: List-Unsubscribe=One-Click`, plus a visible unsubscribe link. The endpoint must accept POST and stop mail within 48 hours. None of this exists yet. Build it before the first list send.
- Commercial (marketing) mail also needs a real postal address in the footer under CAN-SPAM. None has been supplied, and none should be invented.

## Sending setup

Live since 2026-12-16. A real form signup that day was delivered to an iCloud inbox.

- **Provider:** Resend (account `repvelbeta`), domain `repvel.app` verified in North Virginia (us-east-1). Open and click tracking are off and receiving is not enabled. Don't turn on Resend receiving: its MX record would conflict with Zoho, which handles `beta@` and `privacy@`.
- **DNS (Cloudflare, added by hand, not Resend's Auto configure):** TXT `resend._domainkey` (DKIM), CNAMEs `send` and `rsend` to `*.forge.rmta.net` (DNS only, never proxied) and TXT `_dmarc` `v=DMARC1; p=none;`. Zoho's MX, root SPF and `zmail._domainkey` are separate and must stay. Tighten DMARC to `quarantine` only after Gmail "Show original" shows SPF, DKIM and DMARC passing for both Resend and Zoho mail.
- **Secrets on `repvel-production`:** `RESEND_API_KEY` (a sending-only key for `repvel.app`). Store or rotate it with `npx wrangler secret put RESEND_API_KEY --name repvel-production` from `website/` after loading `.env.repvel`. No release is needed. Without the key, signups still work and no email is sent.
- **When it sends:** only for a new address (not duplicates), and only when `TURNSTILE_SECRET` is set, so bots can't trigger mail. Check deliveries in Resend → Emails.
- **Local checks** never reach Resend: `node scripts/check-launch.mjs` points `RESEND_API_URL` at a fake receiver.

## Testing checklist

1. `node --test tests/*.test.mjs` checks escaping, required content, the exact welcome text, the preheader, alt text, roles, banned CSS and markup, link hosts, HTML under 90 KB and `<style>` under 16,384 characters.
2. `node scripts/email-preview.mjs` writes `.email-previews/<name>.html`, `.txt` and `.eml`, and fails over 90 KB. Gmail clips at about 102 KB.
   Open the `.eml` in Apple Mail (`open -a Mail .email-previews/<name>.eml`) to see the exact message in light and dark appearance. It loads the icon and fonts from repvel.app. Don't test by sending through Gmail compose or the Gmail API: Gmail strips `<head>` (the `color-scheme` meta and every `<style>` block), rewrites links and lists inline images as attachments. On 2026-12-16 that made Apple Mail invert a Gmail-sent copy in dark mode, while the exact `.eml` stayed dark in both appearances.
3. Open the preview in a browser at 375 px and 600 px, with `prefers-color-scheme` set to light and to dark (both should look the same). Remove the `<style>` blocks to see what Gmail mobile web and Gmail with non-Google accounts show, and block images to check the header still reads "Repvel".
4. Before launch, send to real inboxes in light and dark appearance: Apple Mail on iOS and macOS, Gmail on iOS, Android and web, Outlook.com or new Outlook, Outlook mobile, Yahoo and Zoho. Use Resend's `delivered@resend.dev` for API checks. Never send to made-up addresses.
5. In Gmail, use "Show original" to confirm SPF, DKIM and DMARC pass.

## Open risks

- **Verified 2026-12-16:** Apple Mail on macOS keeps the dark design in light and dark appearance, with web fonts loaded (exact `.eml`).

- **Gmail iOS dark mode is untested.** It may fully invert dark emails. Every colour is live text and the icon is an opaque tile, so the email should stay legible, but this needs an iPhone check with the Gmail app in light and dark mode.
- **Zoho Mail and new Outlook for Windows are unverified.** There is no caniemail data for Zoho, and new Outlook is assumed to match Outlook.com.
- **Web fonts in other clients.** Apple Mail on macOS loaded Geist and Instrument Serif on 2026-12-16 even though the font files have no `Access-Control-Allow-Origin` header. Other clients use the fallbacks, which are designed to be the intended look.
- **Classic Outlook for Windows** gets square corners and Segoe UI. No VML is used.
- **The hidden preheader** is common practice but conflicts with Google's "don't hide content" guidance. The filler entities are untested in Yahoo and Zoho.
- **Hosted assets.** `repvel-icon-96.png` is live at `https://repvel.app/assets/email/` since `ee759f6`. Keep any new email asset deployed before the email that uses it sends.
