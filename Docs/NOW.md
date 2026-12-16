# Repvel handoff

## Beta readiness · 2026-12-15

[repvel.app](https://repvel.app) live. [Waitlist](../website/LAUNCH.md#waitlist-follow-up) storage verified. Next — test alerts locally.

Website · **On Cloudflare since Dec 15 23:07.** [repvel.app and www](../website/LAUNCH.md#domain-records) are custom domains of `repvel-production`, serving `ea0b18a`. Live check, mobile menu and demo passed. Always Use HTTPS turned on Dec 15 after review found plain HTTP serving 200; local Worker HTTP redirect and identity-header stripping pass `cf:check`, not yet deployed. Zoho MX, SPF, DKIM unchanged. New waitlist started empty per owner; Sites still holds earlier signups and its old URL may still accept them. Next — reconcile Sites signups privately, then decide when to retire Sites.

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
