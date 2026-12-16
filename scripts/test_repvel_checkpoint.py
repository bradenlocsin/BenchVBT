"""Exercise the real workspace hook commands in disposable, offline repositories."""
import concurrent.futures
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch

import repvel_checkpoint as cp
from repvel_quota import percent


ROOT = Path(__file__).resolve().parents[1]
CONFIGS = {"codex": ".codex/hooks.json", "claude": ".claude/settings.json",
           "gemini": ".agents/hooks.json"}


class Recovery(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="Repvel hooks ")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.state = self.root / ".repvel"
        for folder in ("Docs", "scripts", "website"):
            (self.root / folder).mkdir()
        for script in ("repvel_checkpoint.py", "repvel_quota.py", "repvel-context"):
            shutil.copy2(ROOT / "scripts" / script, self.root / "scripts")
        # Keep even forced startup probes offline.
        with (self.root / "scripts/repvel_quota.py").open("a") as f:
            f.write("\ndef probe(agent):\n    return {'remaining': 70, 'measured': time.time()}\n")
        shutil.copy2(ROOT / ".gitignore", self.root)
        self.note = self.root / "Docs/NOW.md"
        self.note.write_text("Goal A. Next run tests.")
        self.git("init", "-q")
        self.git("add", ".")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                 "-c", "commit.gpgsign=false", "commit", "-qm", "fixture")
        self.state.mkdir()
        for agent in CONFIGS:
            self.level(agent, 55)

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True)

    def level(self, agent, n):
        now = time.time()
        (self.state / (agent + ".json")).write_text(json.dumps(
            {"remaining": n, "measured": now, "checked": now}))

    def read(self, name="latest"):
        return json.loads((self.state / (name + ".json")).read_text())

    def fire(self, agent, event, **extra):
        config = json.loads((ROOT / CONFIGS[agent]).read_text())
        block = next(iter(config.values()))[event][0]
        handler = block["hooks"][0] if "hooks" in block else block
        payload = {"cwd": str(self.root), "prompt": "PRIVATE INPUT", "lastUserInput": "PRIVATE INPUT"}
        if agent == "gemini":
            payload.update(hookEventName=event, conversationId="g")
        else:
            payload.update(hook_event_name=event, session_id="abc")
        payload.update(extra)
        proc = subprocess.run(handler["command"], input=json.dumps(payload), text=True,
                              capture_output=True, check=True, shell=True,
                              cwd=self.root / "website", timeout=handler["timeout"])
        self.assertFalse(proc.stderr)
        return json.loads(proc.stdout)

    def test_thresholds_and_rearm(self):
        for agent in CONFIGS:
            event = "PreInvocation" if agent == "gemini" else "PostToolUse"
            for n, stage in [(31, None), (30, 30), (28, None), (20, 20),
                             (10, 10), (9, None), (95, None), (4, 10)]:
                self.level(agent, n)
                result = self.fire(agent, event)
                if stage:
                    if agent == "gemini":
                        msg = result["injectSteps"][0]["systemMessage"]["systemMessage"]
                    else:
                        out = result["hookSpecificOutput"]
                        self.assertEqual(out["hookEventName"], event)
                        msg = out["additionalContext"]
                    self.assertIn(str(stage) + "%", msg)
                    reserve = self.read("reserve-%s-%d" % (agent, stage))
                    self.assertEqual(reserve["remaining"], n)
                    self.assertEqual(reserve["checkpoint"]["agent"], agent)
                else:
                    self.assertEqual(result, {})

    def test_interrupt_restart_and_privacy(self):
        (self.root / "website/a file.txt").write_text("PRIVATE INPUT")
        self.fire("codex", "PostToolUse", tool_name="Bash", tool_input={"command": "swift test"},
                  tool_response={"exit_code": 0, "output": "PRIVATE INPUT"})
        self.fire("codex", "Interrupt")
        before = self.read()
        self.assertIn("?? website/a file.txt", before["files"])
        self.assertEqual(before["last_check"]["result"], "passed")
        self.assertIn("--recovery", str(self.fire("claude", "SessionStart")))
        self.assertEqual(before, self.read())
        self.note.write_text("Goal B")
        self.fire("claude", "UserPromptSubmit")
        self.assertEqual(before, self.read("previous"))
        self.fire("claude", "PostToolUseFailure", tool_name="Bash",
                  tool_input={"command": "npm run build"})
        self.fire("claude", "StopFailure", error="rate_limit")
        self.assertEqual(self.read()["last_check"]["result"], "failed")
        output = subprocess.check_output([self.root / "scripts/repvel-context", "--recovery"], text=True)
        for field in ["Goal A", "Goal B", "StopFailure", "failed"]:
            self.assertIn(field, output)
        for f in self.state.glob("*.json"):
            self.assertNotIn("PRIVATE INPUT", f.read_text())
        self.assertNotIn(".repvel/", self.git("status", "--porcelain", "-uall"))

    def test_gemini_and_compaction(self):
        self.fire("gemini", "SessionStart")
        self.fire("gemini", "PreInvocation")
        self.fire("gemini", "PostToolUse", toolCall={"name": "run_command",
                  "args": {"CommandLine": "cd website && npm run lint"}},
                  result="Command exited with code 1.\nPRIVATE INPUT")
        self.fire("gemini", "Stop")
        self.assertEqual(self.read()["last_check"]["result"], "failed")
        for agent in ("codex", "claude"):
            for event in ("UserPromptSubmit", "PreCompact", "Stop", "SessionEnd"):
                self.fire(agent, event)
                self.assertEqual(self.read()["event"], event)

    def test_concurrent_events_and_rotation(self):
        with concurrent.futures.ThreadPoolExecutor(5) as pool:
            list(pool.map(lambda i: self.fire("codex", "PostToolUse", session_id=str(i)), range(26)))
        self.assertEqual(len(list(self.state.glob("checkpoint-*.json"))), 24)
        self.assertEqual(self.read()["slot"], 1)
        for f in self.state.glob("*.json"):
            json.loads(f.read_text())

    def test_statusline_passthrough(self):
        raw = '{"rate_limits":{"five_hour":{"used_percentage":86}},"other":"PRIVATE INPUT"}'
        out = subprocess.check_output(["python3", self.root / "scripts/repvel_checkpoint.py",
                                       "statusline"], input=raw, text=True)
        self.assertEqual(out, raw)
        self.assertEqual(self.read("claude")["remaining"], 14)
        self.assertNotIn("PRIVATE INPUT", str(self.read("claude")))

    def test_check_with_no_exit_code(self):
        payload = {"tool_name": "Bash", "tool_input": {"command": "python3 -m unittest"},
                   "tool_response": {"stdout": "Ran 2 tests\nOK\n"}}
        self.assertEqual(cp.check_result(payload, "PostToolUse")["result"], "passed")
        payload["tool_response"] = {"stdout": "starting"}
        self.assertEqual(cp.check_result(payload, "PostToolUse")["result"], "unknown")
        self.assertEqual(cp.check_result(payload, "PostToolUseFailure")["result"], "failed")

    def test_fresh_and_expired_measurements(self):
        with patch.object(cp, "STATE", self.state), patch.object(cp, "probe") as probe:
            probe.side_effect = lambda agent: {"measured": time.time(), "remaining": 18}
            self.assertEqual(cp.quota("codex", force=True), 18)
            self.assertEqual(cp.quota("codex"), 18)
            self.assertEqual(probe.call_count, 1)
            probe.side_effect = TimeoutError()
            self.assertIsNone(cp.quota("codex", force=True))
            cp.write(self.state / "claude.json", {"measured": time.time()-200, "remaining": 2})
            self.assertIsNone(cp.quota("claude"))

    def test_offline_and_no_mutation_outside_project(self):
        with patch.object(cp, "STATE", self.state), patch.object(cp, "ROOT", self.root), \
             patch.object(cp, "probe", side_effect=TimeoutError()):
            event = {"hook_event_name": "PostToolUse", "cwd": "/"}
            self.assertFalse(cp.handle("codex", event))
            self.assertFalse((self.state / "latest.json").exists())
            (self.state / "codex.json").unlink()
            event["cwd"] = str(self.root)
            for i in range(12):
                result = cp.handle("codex", event)
            self.assertIn("refresh", str(result))
            self.assertEqual(self.read()["event"], "PostToolUse")

    def test_usage_sources(self):
        self.assertEqual(percent("codex", {"primary":{"usedPercent": 10},
                         "secondary":{"usedPercent": 92}}, 1)["remaining"], 8)
        self.assertEqual(percent("claude", {"five_hour":{"used_percentage": 100},
                         "seven_day":{"used_percentage": 10}}, 1)["remaining"], 0)
        self.assertEqual(percent("codex", {"primary":{"usedPercent": 99, "resetsAt": 8}}, 10), {})
        self.assertEqual(percent("gemini", {"command":{"data":{"groups":[
            {"name":"Gemini Models", "buckets":[{"remaining_fraction":0.20},
            {"remaining_fraction":0.9}]}]}}}, 1)["remaining"], 20)


if __name__ == "__main__":
    unittest.main()
