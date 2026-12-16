# Repvel handoff

## Beta readiness · 2026-12-15

[repvel.app](https://repvel.app) live. [Waitlist](../website/LAUNCH.md#waitlist-follow-up) storage verified. Next — test alerts locally.

Website education pass · Dec 15, committed locally on `repvel-1.7.1`, not pushed or deployed. Added why-rep-speed section, Watch cue payoff, dynamic set takeaway ([summary](../website/lib/summary.ts)), barbell polish and post-demo waitlist prompt. Lint, types, 23 tests, build and local launch check passed. Reduced motion, WebGL fallback and 320–1440 widths checked. Built preview via `website-build` in `.claude/launch.json` (port 8790). Production unchanged. Next — deploy only with owner approval, then run `node scripts/check-launch.mjs --live`.

[Unsigned phone and standalone Watch archives](../project.yml) passed [checks](../scripts/check_testflight_archive.py) with [offline privacy](../Shared/PrivacyView.swift). Simulated double-app rejected. [Privacy](https://repvel.app/privacy) live. Enrollment, signing, upload and paired installation pending.

Next — After enrollment confirm team access to the existing identifiers and HealthKit. Create and validate a signed BenchVBTPhone archive using the [packaging instructions](repvel-1.7.md).

## App · 2026-12-15

Updated privacy manifests and [new captures](../BenchVBT/Session/RepPipeline.swift) to use set-relative timing. All 132 core tests passed including five recorded sets. BenchVBTPhone passed 11 unit and 9 UI tests plus a separate privacy UI test on iOS 27.2. Local logs and unsigned 1.7.1 build 10 archive in `build/testflight.mmsu4Z`. Hardware and independent accuracy remain open.

Next — Follow the guide for set corrections on paired devices and record the results separately from simulator tests.

## Workspace · 2026-12-15

[Checkpoint hooks](checkpoints.md) are configured in this checkout. The three local clients detected project hooks. Codex confirmed seven trusted Repvel hooks. Live quota probes returned percentages for all three. Thresholds and interruptions were simulated.

Next — When resuming, run `scripts/repvel-context --recovery` and compare the latest check and branch with the current work. Keep the handoff short.
