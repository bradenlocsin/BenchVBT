# Repvel handoff

## Beta readiness · 2026-12-15

[repvel.app](https://repvel.app) live. [Waitlist](../website/LAUNCH.md#waitlist-follow-up) storage verified. Owner [phone alert](../website/LAUNCH.md#waitlist-follow-up) per new signup is live: `86945f7` (version `a79f63fc`) pushes to a private ntfy topic in the `SIGNUP_ALERT_URL` secret, total only. One production test signup alerted and was deleted; waitlist back to 0. [Spam protection](../website/LAUNCH.md#waitlist-follow-up) live: `fdaa847` (version `85cc85a9`) adds Turnstile, a 12/min per-IP limit and a 4 KB body cap; token-less posts get 403. Welcome email code shipped but off until `RESEND_API_KEY` is set. Branded [email templates](../website/emails/README.md) built locally (dark, inline, table layout; welcome email, 96px icon asset, preview script, 9 tests); all checks pass; exact `.eml` stays dark in light and dark Apple Mail on macOS with web fonts (a Gmail-sent test lost `<head>` and inverted, so don't test via Gmail). Live in `ee759f6` (version `41150aa8`); icon served at `/assets/email/repvel-icon-96.png`. Mail still off. Resend domain verified Dec 16 (DKIM, `send`/`rsend` CNAMEs, `_dmarc` p=none added; Zoho records unchanged; tracking off). `RESEND_API_KEY` stored; welcome emails live. A real form signup Dec 16 alerted and Resend delivered the welcome email to the owner's iCloud; test row deleted, waitlist back to 0. Next — test Gmail iOS dark mode. Leftover `*.repvel.app` Porkbun wildcard CNAME to remove.

Website · **On Cloudflare since Dec 15 23:07.** [repvel.app and www](../website/LAUNCH.md#domain-records) are custom domains of `repvel-production`, now serving `ee759f6` (version `41150aa8`). It adds a Worker HTTP→HTTPS redirect and strips `oai-authenticated-*` headers; Always Use HTTPS is on at the edge. Live check (now including plain HTTP), demo and asset loads passed. Zoho MX, SPF, DKIM unchanged. New waitlist started empty per owner; Sites still holds earlier signups and its old URL may still accept them. Next — reconcile Sites signups privately, then decide when to retire Sites.

[Unsigned phone and standalone Watch archives](../project.yml) passed [checks](../scripts/check_testflight_archive.py) with [offline privacy](../Shared/PrivacyView.swift). Simulated double-app rejected. [Privacy](https://repvel.app/privacy) live. Enrollment, signing, upload and paired installation pending.

Next — After enrollment confirm team access to the existing identifiers and HealthKit. Create and validate a signed BenchVBTPhone archive using the [packaging instructions](repvel-1.7.md).

## Website security · 2026-12-15

An external review was re-checked locally and nothing has been fixed yet. Open work: dependency upgrades with known advisories, response security headers, and abuse controls on the waitlist before any waitlist email ships. Specifics are in `Docs/research/2026-12-website-security.md`. That file is gitignored because this repo is public. If you can't access it, re-run `npm audit` in `website/` and ask the owner.

Next — Upgrade the flagged packages on a branch. Then run lint, build, tests, `npm audit` and `node scripts/check-launch.mjs`.

## App · 2026-12-15

Local [press, pushdown, Live Activity and report changes](repvel-1.7.md) matched three disputed counts in replay. Passed 137 core, 31 script, 12 unit and 11 UI tests and unsigned Release build.

Next — Check locked-phone updates, ten-minute rest expiry and trace requests on paired hardware. Verify accuracy on fresh sets.

## Workspace · 2026-12-15

[Checkpoint hooks](checkpoints.md) are configured in this checkout. The three local clients detected project hooks. Codex confirmed seven trusted Repvel hooks. Live quota probes returned percentages for all three. Thresholds and interruptions were simulated.

Next — When resuming, run `scripts/repvel-context --recovery` and compare the latest check and branch with the current work. Keep the handoff short.
