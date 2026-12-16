# Repvel website launch

December 15, 2026. [Public v1](https://repvel.greenchime8192.chatgpt.site) uses the [current manifest](.openai/hosting.json), Sites source commit `0741e07e9049bed79d226747bd54f1aad8626e1c`. Signed-out pages, assets and D1 table verified. Lint, types, 17 tests, build and local signup passed. Old project `appgprj_6b2042e10be48191bd611f3865a584bd` returned 401 at its URL and was unavailable here. Keep its source and any signups separate.

[repvel.app](https://repvel.app) and [www.repvel.app](https://www.repvel.app) are active with HTTPS. The [Worker](worker/index.ts) redirects www to the apex with HTTP 308, preserving path and query. Public page, metadata, sitemap, image and redirect checks passed. The production waitlist rejected invalid input and ignored a filled bot field as expected. Inserts and duplicate handling were tested in temporary local D1 only.

## Waitlist follow-up

**Verified December 15, 2026.** The [form](app/waitlist.tsx) confirms signup on screen. The [handler](app/api/waitlist/route.ts) saves a normalized email and signup time in [`DB.beta_signups`](db/schema.ts), with one row per email. A read-only Sites check confirmed a stored signup. Neither the owner nor the visitor receives automatic email. To check signups privately, use Sites for the [current project](.openai/hosting.json), inspect the database overview and read the table. Report counts by default. Keep addresses and exports out of Git.

**Proposed work, in priority order** (no implementation or sending authorized by this note)

1. **Instant owner alerts — live since Dec 15 (`86945f7`).** Each newly saved signup sends one push through [ntfy](https://ntfy.sh) to the owner’s phone with the running total and no visitor address ([alert](lib/signup-alert.ts)). Repeats, bot submissions and failed inserts send nothing. The push runs after the response, so a failed push never affects the signup. `npm run cf:check` proves this against a fake receiver. The owner's phone subscribes to a private ntfy.sh topic; a production test signup alerted and was then deleted. To change the topic, subscribe to a new long random one, then with approval run `npx wrangler secret put SIGNUP_ALERT_URL --name repvel-production` and enter `https://ntfy.sh/<topic>`. The topic name works as a password: keep it out of Git, chat logs and shared notes. Deploys use `--keep-vars`, so the secret persists. Unset means no alerts.
2. **Visitor confirmations — live since Dec 16.** Spam protection since `fdaa847`, branded template since `ee759f6`, `RESEND_API_KEY` stored; a real form signup was delivered by Resend and the test row deleted. A newly saved signup gets one [welcome email](lib/welcome-email.ts) from `beta@repvel.app` through [Resend](https://resend.com): invitations come separately, a spot isn't guaranteed, removal through `privacy@repvel.app`. Mail only sends when the [Turnstile](lib/turnstile.ts) bot check is configured and passed. The route also limits each IP to 12 posts a minute and caps bodies at 4 KB even without Content-Length. New and existing addresses get identical responses. `npm run cf:check` proves all of this against fake Turnstile and Resend services. To enable: (a) Done: Turnstile widget "Repvel waitlist" (managed, `repvel.app`), site key in [`lib/turnstile-key.ts`](lib/turnstile-key.ts), `TURNSTILE_SECRET` stored. Live check: widget loads invisibly, a token-less post gets 403 and saves nothing. (b) Done Dec 16: Resend account (repvelbeta), domain `repvel.app` verified in us-east-1, open and click tracking off, receiving not enabled. Cloudflare DNS gained `resend._domainkey` TXT, `send` and `rsend` CNAMEs (DNS only) and `_dmarc` TXT `v=DMARC1; p=none;`; Zoho MX, SPF and DKIM unchanged. A leftover `*.repvel.app` CNAME to `pixie.porkbun.com` still exists and should be removed separately. (c) Owner stores both secrets from `website/` in their own terminal: `npx wrangler secret put TURNSTILE_SECRET --name repvel-production` and `npx wrangler secret put RESEND_API_KEY --name repvel-production`. (d) Commit, release with approval, then send one production test signup to an owner inbox and delete the row.
3. **Private dashboard — built Dec 16, local only.** From `website/`, run `npm run admin` (or `npm run admin -- --demo` for fictional data). It opens [a page on 127.0.0.1](scripts/admin/server.mjs) that reads `beta_signups` through Wrangler's existing login: totals, signups per day, groups and sources, a searchable newest-first list, copy emails and CSV export. It is read-only, refuses requests addressed to any other host, and nothing is deployed, so there is no public page to protect. Since `00e9e2a` each signup stores a short `source` (link tag or referring domain, never a full URL; [`lib/signup-source.ts`](lib/signup-source.ts)) and the owner alert shows it. Tag links with `?ref=<channel>`. CSV copies contain addresses: keep them out of Git and delete them per the [privacy policy](app/privacy/page.tsx).

Before enabling mail, verify supported delivery options and costs, review provider disclosures and confirm how to remove a test record. Obtain approval before sending real email, changing accounts, spending or deploying.

## Simulator checks

The [live demo](https://repvel.app/#demo) rendered on desktop and at 390 × 844. Menu navigation, pause, resume and the expanded phone controls worked. With the default 315 lb max and 20% target, 225 lb produced 11 simulated reps with the first strong tap on rep 6. At 275 lb the set had six reps with a tap on rep 5. At 280 lb and a 35% target, loss reached 38% without meeting the two-rep rule. The [demo](app/demo.tsx) now explains that result. These are illustrative checks of the default simulation, independent of hardware validation.

## Domain records

**Cut over December 15, 2026, 23:07 MST.** Porkbun stays registrar with Cloudflare nameservers `alexandra` and `leo`. DNSSEC is off. `repvel.app` and `www.repvel.app` are [Worker Custom Domains](CLOUDFLARE.md#domain-cutover-and-recovery) of `repvel-production` serving `ea0b18a`. The www redirect happens in the [Worker](worker/index.ts). Mail, wildcard and Sites verification records were copied unchanged and are DNS-only.

To roll back to Sites, remove both Custom Domains, then restore apex A records `162.159.143.30` and `172.66.3.26` and `www` CNAME `custom-domains.chatgpt.site`, DNS-only. Keep `_openai-site-verification` and `_cf-custom-hostname` while Sites remains a fallback. Check mail DNS after any web DNS change.

## Mail

Verified December 15, 2026 in [Zoho Mail](https://mail.zoho.com/) and with an independent sender. One Zoho Mail Free mailbox serves all four public addresses on repvel.app. Incoming messages now go to Zoho. The original Gmail inbox retains its previous mail.

| Address | Purpose |
| --- | --- |
| support@repvel.app | Primary mailbox, product support |
| beta@repvel.app | Beta questions and invitations |
| hello@repvel.app | General inquiries |
| privacy@repvel.app | Privacy and removal requests |

All four received mail. Each reply automatically selected its matching From address with display name Repvel, reached the external inbox and passed SPF and DKIM. Select the intended sender when composing a new message. Check [Send Mail As](https://www.zoho.com/mail/help/dynamic-from-address.html) if any address is missing. Setup verification did not authorize future outreach.

Porkbun hosts DNS. Preserve the three MX records (10 mx.zoho.com, 20 mx2.zoho.com, 50 mx3.zoho.com), the single root SPF TXT (`v=spf1 include:zohomail.com ~all`), Zoho verification TXT and DKIM TXT at `zmail._domainkey`. Keep any other verification or authentication records. Avoid resetting to registrar defaults, enabling forwarding or replacing nameservers during web changes. Use [Zoho Admin](https://mailadmin.zoho.com/) for current values. Keep credentials, private addresses and message contents out of source control.

## Reproduce the local checks

Run from `website/` using Node 22.13 or newer with dependencies installed.

```sh
npm run lint
./node_modules/.bin/tsc --noEmit
node --test tests/*.test.mjs
npm run build
node scripts/check-launch.mjs
```

The last command starts the built Worker on loopback, migrates a temporary D1 database, checks the pages and signup behavior, then removes its temporary state. For manual inspection, see the local D1 setup and preview commands in [README](README.md). Use fictional addresses in local tests.

## Pending website update

The education pass in `6e7baaf` on `repvel-1.7.1` adds the explanation of rep speed, Watch cue, [dynamic set takeaway](lib/summary.ts), barbell polish and post-demo waitlist prompt. Its earlier local checks covered reduced motion, WebGL fallback and widths from 320 to 1440 pixels. The built preview uses `website-build` in `.claude/launch.json` on port 8790. The Cloudflare workflow follows that commit. The review aligned loss percentages across the chart and summary, clarified the first-rep example and added script and stylesheet checks.

## Future releases

For the owner-controlled Worker, use [Cloudflare setup and releases](CLOUDFLARE.md). Until cutover, the production release steps for Sites follow.

1. Compare the hosted version and the [manifest](.openai/hosting.json) before editing. Deploy only the website using the current Sites project. Preserve the server-side D1 binding `DB` and [beta_signups](drizzle/0000_chemical_vampiro.sql). Keep signup details out of Git. Avoid reapplying migrations.
2. Review [support](app/support/page.tsx) and [privacy](app/privacy/page.tsx) against actual app and provider behavior. Keep [contact and origin](app/site.ts), robots.txt and sitemap.xml in sync. Confirm the process for removal requests and end-of-beta deletion.
3. Run local checks above. After approval and publication, run `node scripts/check-launch.mjs --live` for read-only checks. Check the mobile menu, simulator and waitlist while signed out. Preserve the database during any rollback.
4. For an end-to-end production signup check, first confirm permission and a way to delete the test entry. Use one controlled address twice, verify one record and remove only that record. Invitations are separate.

## Self-hosting on Cloudflare

**December 15, 2026 · Local checks passed.** Run `npm run cf:check` without an account. [Setup, release commands and rollback](CLOUDFLARE.md) cover the move from Sites to owner-managed Workers. The new preview database is ready. The Sites waitlist remains the source for existing signups.

Observed: `wrangler deploy --dry-run --config dist/server/wrangler.json` bundled the built Worker without uploading. Total 1.47 MB, 408 KB gzip, 37 static assets, binding `env.DB`. The Sites build step only copies `.openai/hosting.json` and `drizzle/` into `dist/.openai`. No page uses [ChatGPT sign-in](app/chatgpt-auth.ts). The connector hook in the [Worker](worker/index.ts) is inactive without `ctx.props`.

The [release script](scripts/cloudflare.mjs) stages a copy of the default build, selects a separate Worker and D1 database for each target and checks the deployed Git revision. The [Vite config](vite.config.ts) still uses the starter name and placeholder ID for the Sites build.

Limits per [Workers limits](https://developers.cloudflare.com/workers/platform/limits/) and [D1 limits](https://developers.cloudflare.com/d1/platform/limits/), read December 15, 2026. The free plan allows 100,000 requests a day and 10 ms CPU per request. Worker size is listed as 3 MB on Free, though an older copy differs. Server rendering may exceed 10 ms. This is unmeasured, so test on `workers.dev` first and consider Workers Paid ([pricing](https://developers.cloudflare.com/workers/platform/pricing/)).

On Free or Pro the [DNS transition](https://developers.cloudflare.com/dns/zone-setups/full-setup/setup/) includes changing nameservers at Porkbun. Verify all mail and verification records before switching. Preserve the Sites fallback and reconcile late signups.
