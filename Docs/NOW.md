# Repvel handoff

## Beta readiness · current priority · 2026-12-15

[Website](../website/LAUNCH.md) · Dec 15. [repvel.app](https://repvel.app) live. Demo cue, sliders and fallback fixed. Desktop, mobile, 35% cue, HTTPS, www, mail DNS, D1 schema, lint, types, 17 tests, build and local signup passed. Next — confirm removal workflow before a live signup test.

[Project settings](../project.yml) fixed unsigned phone and standalone Watch archives. [Archive check](../scripts/check_testflight_archive.py) passed with [offline privacy information](../Shared/PrivacyView.swift) and rejected a simulated double-app layout. [Privacy](https://repvel.app/privacy) live. Enrollment, signing, upload and paired installation pending.

Next — After enrollment confirm team access to the existing identifiers and HealthKit. Create and validate a signed BenchVBTPhone archive using the [packaging instructions](repvel-1.7.md).

## App · 2026-12-15

Updated privacy manifests and [new captures](../BenchVBT/Session/RepPipeline.swift) to use set-relative timing. All 132 core tests passed including five recorded sets. BenchVBTPhone passed 11 unit and 9 UI tests plus a separate privacy UI test on iOS 27.2. Local logs and unsigned 1.7.1 build 10 archive in `build/testflight.mmsu4Z`. Hardware and independent accuracy remain open.

Next — Follow the guide for set corrections on paired devices and record the results separately from simulator tests.

## Workspace · 2026-12-15

[Checkpoint hooks](checkpoints.md) are configured in this checkout. The three local clients detected project hooks. Codex confirmed seven trusted Repvel hooks. Live quota probes returned percentages for all three. Thresholds and interruptions were simulated.

Next — When resuming, run `scripts/repvel-context --recovery` and compare the latest check and branch with the current work. Keep the handoff short.
