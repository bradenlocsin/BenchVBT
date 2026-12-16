# Resuming Repvel after an interruption

Open the same checkout in local Codex, Claude Code or Gemini Antigravity. Start a new session with “Resume Repvel.” The instructions direct the editor to check the shared handoff, the local recovery record and the current Git changes. A recovery snapshot is evidence. It never automatically changes your working files.

## What gets saved

- Editors update [the handoff](NOW.md) before multi-step changes, after findings or checks, and at handoff. This is where the goal, interpretation and next action live. Keep private details in the private launch note.
- Project hooks save the current time, branch, revision, changed file list, a short copy of the shared handoff and the most recent recognized check on that revision. The check has its own timestamp. A later edit may invalidate it. Unknown exit codes stay unknown unless the output includes a recognized test summary.
- The records include no raw prompts, command bodies, command output, chat transcripts or file diffs. Changed filenames and the shared handoff can still be sensitive. Keep the local records private. The original files on disk are the work itself. Snapshots cannot restore deleted code or recover an unwritten finding.

| Local tool | Automatic checkpoints and reminders | Quota source |
|---|---|---|
| Codex | Prompt, tool completion, before compaction, interrupt, stop and session end. Startup checks for previous work. | Codex app server's read-only account limit request |
| Claude Code | Same events plus tool failure and failed turn. | Status line in this checkout, with fresh local Planmeter readings as a fallback |
| Gemini Antigravity | Before model calls, after tools and on stop. Startup and pre-invocation support reminders. | Local Antigravity CLI usage report for Gemini models |

## Usage and handoffs

The lowest remaining percentage across applicable current windows drives the reminders. At 30% save progress, at 20% write a complete handoff, and at 10% prioritize saving before starting more work. A jump across several levels triggers the most urgent reminder. The hook saves a separate snapshot at each observed level, then prompts the editor at a supported event. This never starts an extra model turn or forces an unfinished task to stop.

During activity the hooks reuse quota readings for 90 seconds, or 30 seconds at low allowance. A reading over three minutes old or past its reset is ignored. The Claude status line can supply newer readings. When usage is missing, snapshots still work. Editors also receive a periodic reminder after 12 eligible events, or five when low. The hooks cannot predict a sudden cutoff. A long call may spend the rest of an allowance before another reminder is possible.

## Local checks and recovery

Run from the root of this checkout.

| Command | Result |
|---|---|
| `scripts/repvel-context` | Current branch, changes and handoff |
| `scripts/repvel-context --recovery` | Latest snapshot and previous session reference when available |
| `scripts/repvel-context --usage` | Refresh current local quota readings without sending prompts |
| `python3 -m unittest discover -s scripts` | Run calibration and checkpoint tests using disposable Git repositories for hooks |

The Git-ignored `.repvel/` folder holds `latest.json`, `previous.json`, the last 24 rotating snapshots, and one reserve per observed platform and threshold. Writes are serialized and replaced atomically. A new checkout starts with no recovery history. Compare the saved revision, branch, times and checks against the actual files. For overlapping sessions, inspect the rotating records and coordinate a single editor per file.

## Setup boundaries

- Local sessions use Python 3.9+ and Git. Fresh sessions load the project hooks in `.codex/hooks.json`, `.claude/settings.json` and `.agents/hooks.json`. Use each client's hook review screen after changes. Codex trusts exact hook definitions. Recheck trust after changes, moving the checkout or using another profile.
- Usage reports reflect the signed-in local CLI accounts. If an app and its CLI use different accounts, the CLI reading may differ. No account switching, credit purchases, background service or remote sync is involved.
- The machine-specific Claude status-line wrapper in `.claude/settings.local.json` forwards its input to the pre-existing Planmeter command. Other machines may need to configure their own status line. Removing just that local override restores the user-level status line.
- Ordinary web chats have no local hooks. Use a curated brief for those chats. Never upload recovery records.
