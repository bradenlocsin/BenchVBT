# Repvel handoff

## Beta readiness · 2026-12-15

[repvel.app](https://repvel.app) live. [Waitlist](../website/LAUNCH.md#waitlist-follow-up) storage verified. Owner [phone alert](../website/LAUNCH.md#waitlist-follow-up) per new signup is live: `86945f7` (version `a79f63fc`) pushes to a private ntfy topic in the `SIGNUP_ALERT_URL` secret, total only. One production test signup alerted and was deleted; waitlist back to 0. [Spam protection](../website/LAUNCH.md#waitlist-follow-up) live: `fdaa847` (version `85cc85a9`) adds Turnstile, a 12/min per-IP limit and a 4 KB body cap; token-less posts get 403. Welcome email code shipped but off until `RESEND_API_KEY` is set. Branded [email templates](../website/emails/README.md) built locally (dark, inline, table layout; welcome email, 96px icon asset, preview script, 9 tests); all checks pass; exact `.eml` stays dark in light and dark Apple Mail on macOS with web fonts (a Gmail-sent test lost `<head>` and inverted, so don't test via Gmail). Live in `ee759f6` (version `41150aa8`); icon served at `/assets/email/repvel-icon-96.png`. Mail still off. Resend domain verified Dec 16 (DKIM, `send`/`rsend` CNAMEs, `_dmarc` p=none added; Zoho records unchanged; tracking off). `RESEND_API_KEY` stored; welcome emails live. A real form signup Dec 16 alerted and Resend delivered the welcome email to the owner's iCloud; test row deleted, waitlist back to 0. Next — test Gmail iOS dark mode.

Website · **On Cloudflare since Dec 15 23:07.** [repvel.app and www](../website/LAUNCH.md#domain-records) are custom domains of `repvel-production`, now serving `ee759f6` (version `41150aa8`). It adds a Worker HTTP→HTTPS redirect and strips `oai-authenticated-*` headers; Always Use HTTPS is on at the edge. Live check (now including plain HTTP), demo and asset loads passed. Zoho MX, SPF, DKIM unchanged. New waitlist started empty per owner; Sites still holds earlier signups and its old URL may still accept them. Sites held no signups (owner, Dec 16). Next — owner decides when to retire Sites.

[Unsigned phone and standalone Watch archives](../project.yml) passed [checks](../scripts/check_testflight_archive.py) with [offline privacy](../Shared/PrivacyView.swift). Simulated double-app rejected. [Privacy](https://repvel.app/privacy) live. Enrollment, signing, upload and paired installation pending.

Next — After enrollment confirm team access to the existing identifiers and HealthKit. Create and validate a signed BenchVBTPhone archive using the [packaging instructions](repvel-1.7.md).

## Website security · 2026-12-16

Closed and live: Turnstile, 12/min rate limit, streamed 4 KB body cap, `oai-authenticated-*` header stripping in the Worker. Open: dependency advisories (critical RSC advisory in `react-server-dom-webpack@19.2.6`), response security headers, unused `app/chatgpt-auth.ts`, Porkbun wildcard CNAME. Specifics are in `Docs/research/2026-12-website-security.md` (gitignored; if missing, re-run `npm audit` in `website/` and ask the owner).

Dec 16 · **Package upgrades live.** `8ea1f9e` (Cloudflare version `5381868f`) on `repvel-1.7.1`, deployed with owner approval: React/RSC 19.3.1, Next 16.5.2, vinext 1.4.9, Vite 8.4.4, Cloudflare plugin 1.72.2, Wrangler 4.173.1, Zod 4, miniflare `sharp` override 0.35.6. `npm audit`: 36 → 8 moderate (dev/build only: drizzle-kit chain, fflate via vinext's `@vercel/og`); `--omit=dev` 0. `cf:check` and the deploy's live verification passed; live demo plays, mobile menu opens, no console errors.

Dec 16 · Wildcard `*.repvel.app` CNAME → `pixie.porkbun.com` (DNS only, TTL Auto) deleted in Cloudflare with owner approval; random subdomains now NXDOMAIN, Zoho MX and Resend records verified unchanged. **Security headers live** in `95e2fe1` (version `561078aa`), deployed with owner approval; defined in `lib/security-headers.mjs`, applied in `worker/index.ts`, asserted by `check-launch.mjs`: HSTS 1 year without includeSubDomains, enforced CSP `frame-ancestors 'none'; base-uri; object-src; form-action`, full CSP report-only, nosniff, DENY, Referrer- and Permissions-Policy. Release checks and live verification passed; live Turnstile issued a token with zero CSP reports. Old Sites URL returns 401 to signed-out GETs; owner confirmed Sites holds no signups, so nothing to migrate.

Next — After a week of real visits without CSP reports, consider enforcing the full CSP. Owner decides when to retire Sites.

## Website discoverability · 2026-12-16

**Live.** `00e9e2a` (Cloudflare version `598a139a`): homepage JSON-LD (Organization, WebSite, MobileApplication), footer description, `/llms.txt`, sitemap `lastmod`, and waitlist source tracking (`?ref`/`utm_source` or referring domain; shown in the owner alert; privacy policy updated). Migration 0001 (nullable `source`) applied to production D1 first, with owner approval. Deploy checks passed. A tagged production signup stored `source = launch-test` and was then deleted, so the waitlist is back to 0.

Admin dashboard: `npm run admin` (repo root or `website/`) opens a read-only waitlist dashboard on 127.0.0.1 ([how](../website/LAUNCH.md#waitlist-follow-up)); `-- --demo` for fictional data. Committed in `c7d922a`, never deployed.

**Live** `c7d922a` (Cloudflare version `88ce5103`): on phones the live demo follows the intro, and on all sizes "Your bench press max" is the first demo control, highlighted as a mint card; the hero's second button reads "Try your bench max". Desktop section order unchanged. Deploy checks and live 375/1440 px checks passed.

Next — Owner verifies repvel.app in Google Search Console and Bing Webmaster Tools; use `?ref=` links in bios.

## App · 2026-12-15

Local [press, pushdown, Live Activity and report changes](repvel-1.7.md) matched three disputed counts in replay. Passed 137 core, 31 script, 12 unit and 11 UI tests and unsigned Release build.

Dec 16 · Phone and Watch were still on 1.7.1 (10), from before these changes. Core and script tests passed again. `refresh.sh` built the uncommitted tree. After the phone trusted the Mac and `devicectl manage pair` ran, the same build was installed and launched on the iPhone 8 Plus and the Watch. The label still reads 1.7.1 (10) because the build number wasn't bumped. Changes are uncommitted.

Next — Check locked-phone updates, ten-minute rest expiry and trace requests on paired hardware. Verify accuracy on fresh sets.

## Workspace · 2026-12-15

[Checkpoint hooks](checkpoints.md) are configured in this checkout. The three local clients detected project hooks. Codex confirmed seven trusted Repvel hooks. Live quota probes returned percentages for all three. Thresholds and interruptions were simulated.

Next — When resuming, run `scripts/repvel-context --recovery` and compare the latest check and branch with the current work. Keep the handoff short.
