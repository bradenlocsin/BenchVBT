# Repvel

## Resume and hand off

- For project work read `Docs/NOW.md` first and check current changes. For a restart or interruption, run `scripts/repvel-context --recovery` from the root. Compare timestamps, branch and files. Treat the snapshot as historical evidence. Never restore or overwrite changes automatically.
- Before multi-step edits, record the active goal and first next step in the relevant handoff. Refresh it after important findings or tests and before long operations. At 30% remaining checkpoint, at 20% prepare a full handoff, at 10% save immediately before new work. If usage is unknown, checkpoint by milestone. Follow these rules even if hooks are unavailable. No edits for review-only tasks or casual questions.
- At a milestone, pause or handoff, the editor re-reads `Docs/NOW.md` and replaces only the affected section. Preserve concurrent edits. Include date, outcome, source path, checks, open issues and one next action. Keep it under 250 words and safe to commit. Skip routine questions and unchanged results.
- Save detailed findings in the relevant source. Separate observed behavior, proposals and decisions. For private launch work only, consult `Docs/marketing/NOW.md` and `Docs/marketing/INDEX.md` if accessible. Update private details there. If unavailable, flag missing context and proceed only from verified sources.
- Keep strategy, outreach, identities, raw records, credentials and transcripts out of shared notes and Git. Never force-add private files. Ask before publishing, contacting anyone, spending money or changing accounts unless already authorized.

## Work and verification

- Preserve BenchVBT targets and identifiers. See `project.yml`.
- Core — `swift test --package-path Packages/VBTCore`. Calibration — `python3 -m unittest discover -s scripts`. Use the BenchVBTPhone test action for UI and persistence. `refresh.sh` also installs and launches on devices.
- Site — in `website/`, use `npm run lint`, `npm run build` and relevant behavior checks.
- Research — use primary sources, date and link findings, distinguish inference and flag uncertainty. Report what remains unverified. Local workflow details are in `Docs/marketing/WORKFLOW.md` if available.
