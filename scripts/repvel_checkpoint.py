#!/usr/bin/env python3
"""Project-scoped checkpoint hooks. All durable state stays in .repvel/."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from datetime import datetime, timezone

from repvel_quota import percent, probe

ROOT = Path(__file__).resolve().parents[1]
STATE = ROOT / ".repvel"
AGENTS = ("codex", "claude", "gemini")
STAGES = {
    30: "Checkpoint the current task, verified results and next action now.",
    20: "Write a complete handoff now, including checks, blockers and the exact next step.",
    10: "Preserve progress immediately before more work. Defer new optional work.",
}
INFO = " Use Docs/NOW.md for shareable details only. Respect read-only requests."
START = "SessionStart"
TESTS = {
    "Swift": r"\bswift test\b",
    "Xcode": r"\bxcodebuild\b[^\n]*\btest\b",
    "Python": r"\b(?:python3? -m (?:unittest|pytest)|pytest)\b",
    "Website": r"\b(?:npm (?:run )?(?:lint|test|build)|node --test)\b",
}


def stamp():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def load(path):
    try:
        data = json.loads(path.read_text())
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def write(path, obj):
    with tempfile.NamedTemporaryFile(mode="w", dir=STATE, delete=False) as f:
        json.dump(obj, f, indent=2)
        f.write("\n")
    os.replace(f.name, path)


@contextmanager
def lock(name):
    if STATE.is_symlink():
        raise ValueError("Unexpected state directory")
    STATE.mkdir(mode=0o700, exist_ok=True)
    with (STATE / (name + ".lock")).open("a") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        yield


def quota(agent, force=False, status=None):
    now = time.time()
    path = STATE / (agent + ".json")
    with lock(agent):
        data = load(path)
        if status is not None:
            live = percent("claude", status, now)
            if live:
                data = dict(live, checked=now, source="statusLine")
                write(path, data)
        elif force or now - data.get("checked", 0) >= (30 if data.get("remaining", 100) <= 30 else 90):
            try:
                result = probe(agent)
            except (OSError, EOFError, KeyError, ValueError, TypeError, subprocess.SubprocessError):
                result = {}
            if result:
                data = dict(result, source="local usage")
            elif force and agent != "claude":
                data = {}  # Do not inherit a previous account's reading at startup.
            data["checked"] = time.time()
            write(path, data)
        now = time.time()
        if 0 <= now - data.get("measured", 0) <= 180 and (data.get("reset") or now+1) > now:
            return data.get("remaining")
    return None


def check_result(payload, event):
    call = payload.get("toolCall") or {}
    if (payload.get("tool_name") or call.get("name")) not in ("Bash", "run_command"):
        return None
    args = payload.get("tool_input") or call.get("args") or {}
    if isinstance(args, str):
        args = json.loads(args)
    cmd = args.get("command") or args.get("CommandLine") or ""
    # Ignore heredocs and quoted examples. Never retain a command or its output.
    if not isinstance(cmd, str) or "\n" in cmd or "<<" in cmd:
        return None
    pattern = r"(?:^|&&\s*|;\s*)\s*"
    families = [name for name, regex in TESTS.items() if re.search(pattern + regex, cmd)]
    if not families:
        return None
    res = payload.get("tool_response", payload.get("result", ""))
    code = None
    if isinstance(res, dict):
        code = res.get("exit_code", res.get("exitCode"))
        res = res.get("output", res.get("stdout", ""))
    if code is None and isinstance(res, str):
        match = re.search(r"(?im)^(?:Process exited with code|Command exited with code|Exit code:)\s*(-?\d+)", res)
        if match:
            code = int(match[1])
    if event == "PostToolUseFailure" or payload.get("error"):
        code = 1
    elif code is None and isinstance(res, str):
        # Some clients omit the shell exit code. Require a recognizable test summary.
        if re.search(r"(?m)^(FAILED \(|\*\* TEST FAILED \*\*|# fail [1-9])", res):
            code = 1
        elif re.search(r"(?m)^(OK(?: \(.*\))?|\*\* TEST SUCCEEDED \*\*|# fail 0)$", res):
            code = 0
    result = "unknown" if type(code) is not int else ("passed" if code == 0 else "failed")
    if any(x in cmd for x in ("|", ";", "&&")) and not re.fullmatch(r"cd [\w./-]+ && [^;&|]+", cmd):
        result = "compound command, verify separately"
    return {"check": ", ".join(families), "result": result, "time": stamp()}


def git(*args):
    return subprocess.check_output(["git", "--no-optional-locks", "-C", str(ROOT), *args],
                                   stderr=subprocess.DEVNULL, timeout=2).decode(errors="replace")


def snapshot(agent, event, payload, sid):
    # Save first, before any potentially slow quota request.
    with lock("state"):
        latest = STATE / "latest.json"
        prev = load(latest)
        branch = git("rev-parse", "--abbrev-ref", "HEAD").strip()
        head = git("rev-parse", "--short", "HEAD").strip()
        changed = git("status", "--porcelain=v1", "--no-renames", "-z", "-uall").split("\0")
        note = ROOT / "Docs/NOW.md"
        text = note.read_text()[:5000] if note.is_file() and not note.is_symlink() else ""
        current = {"time": stamp(), "agent": agent, "event": event, "session": sid,
                   "branch": branch, "head": head, "files": [v for v in changed if v],
                   "handoff": text}
        result = check_result(payload, event)
        if result:
            current["last_check"] = dict(result, agent=agent)
        elif (prev.get("branch"), prev.get("head")) == (branch, head) and prev.get("last_check"):
            current["last_check"] = prev["last_check"]
        # A fresh session must not erase an interrupted session's evidence.
        if event == START or (event in ("SessionEnd", "Stop") and prev.get("session") != sid):
            return current
        if prev and prev.get("session") != sid:
            write(STATE / "previous.json", prev)
        slot = (prev.get("slot", -1) + 1) % 24
        current["slot"] = slot
        write(STATE / ("checkpoint-%02d.json" % slot), current)
        write(latest, current)
        return current


def handle(agent, payload):
    event = payload.get("hook_event_name") or payload.get("hookEventName")
    if not event or payload.get("agent_id"):
        return {}
    cwd = Path(payload.get("cwd") or os.getcwd()).resolve()
    if cwd != ROOT and ROOT not in cwd.parents:
        return {}
    conv = payload.get("conversationId")
    if conv and payload.get("rootConversationId") not in (None, "", conv):
        return {}
    sid = hashlib.sha256((agent + str(payload.get("session_id") or conv or "")).encode()).hexdigest()[:12]
    current = snapshot(agent, event, payload, sid)
    if event not in (START, "UserPromptSubmit", "PostToolUse", "PreInvocation"):
        return {}
    if agent == "gemini" and event == "PostToolUse":
        return {}  # Antigravity only accepts context on SessionStart or PreInvocation.
    remaining = quota(agent, force=event == START)
    stage = next((n for n in (10, 20, 30) if remaining is not None and remaining <= n), None)
    messages = []
    with lock("state"):
        path = STATE / ("reminders-" + agent + ".json")
        sessions = load(path)
        state = sessions.pop(sid, {})
        if event == START and (STATE / "latest.json").exists():
            messages.append("On resume check scripts/repvel-context --recovery against current Git changes.")
        if stage and (stage != state.get("stage") or event == START):
            messages.append("Repvel usage at or below %d%% remaining. " % stage + STAGES[stage] + INFO)
            write(STATE / ("reserve-%s-%d.json" % (agent, stage)),
                  {"time": stamp(), "remaining": remaining, "checkpoint": current})
        if remaining is not None:
            state["stage"] = stage
        if event in ("PostToolUse", "PreInvocation"):
            state["steps"] = state.get("steps", 0) + 1
            interval = 5 if stage else 12
            if messages or state["steps"] >= interval:
                if not messages:
                    messages.append("If progress changed, refresh the short handoff before continuing." + INFO)
                state["steps"] = 0
        sessions[sid] = state
        write(path, dict(list(sessions.items())[-16:]))
    if not messages:
        return {}
    message = " ".join(messages)
    if agent == "gemini":
        return {"injectSteps": [{"systemMessage": {"systemMessage": message}}]}
    return {"hookSpecificOutput": {"hookEventName": event, "additionalContext": message}}


def main():
    command = sys.argv[1]
    if command == "show":
        data = load(STATE / "latest.json")
        if not data:
            print("No recovery snapshot yet. See Docs/NOW.md and git status.")
            return
        previous = load(STATE / "previous.json")
        if previous:
            print("Previous session:", previous.get("agent"), previous.get("event"), previous.get("time"),
                  "on", previous.get("branch"), previous.get("head"), "(.repvel/previous.json)")
            if data.get("handoff") != previous.get("handoff"):
                print("Earlier handoff (historical only):\n" + previous.get("handoff", ""))
        handoff = data.pop("handoff", "")
        print(json.dumps(data, indent=2))
        print("Saved handoff (verify against the current checkout):\n" + handoff)
    elif command == "refresh":
        for agent in AGENTS:
            n = quota(agent, force=True)
            print(agent, "unavailable" if n is None else "%.1f%% remaining" % n)
    elif command == "statusline":
        raw = sys.stdin.buffer.read()
        sys.stdout.buffer.write(raw)  # Preserve the existing status-line input.
        quota("claude", status=json.loads(raw).get("rate_limits") or {})
    elif command in AGENTS:
        print(json.dumps(handle(command, json.load(sys.stdin))))
    else:
        raise ValueError("Expected codex, claude, gemini, statusline, show or refresh")


if __name__ == "__main__":
    os.umask(0o077)
    try:
        main()
    except Exception as exc:
        if sys.argv[1:] and sys.argv[1] in (*AGENTS, "statusline"):
            print("Repvel checkpoint skipped (%s)" % type(exc).__name__, file=sys.stderr)
            if sys.argv[1] != "statusline":
                print("{}")
        else:
            raise
