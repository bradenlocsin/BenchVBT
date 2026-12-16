"""Read usage metadata via supported CLIs. Never request a model response."""
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import time
from datetime import datetime


def binary(name):
    # GUI applications often have a minimal PATH.
    for folder in (Path.home() / ".local/bin", Path("/opt/homebrew/bin"), Path("/usr/local/bin")):
        if (folder / name).is_file():
            return str(folder / name)
    return shutil.which(name) or name


def codex_limits():
    # stdio RPC is interactive. Closing stdin before the reply can lose the result.
    proc = subprocess.Popen([binary("codex"), "app-server"], stdin=subprocess.PIPE,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                            text=True, start_new_session=True)
    def rpc(method, params, ident=None):
        msg = {"method": method, "params": params}
        if ident is not None:
            msg["id"] = ident
        proc.stdin.write(json.dumps(msg) + "\n")
        proc.stdin.flush()
        if ident is not None:
            for line in proc.stdout:
                reply = json.loads(line)
                if reply.get("id") == ident:
                    return reply["result"]
            raise EOFError("App server closed")

    def timeout(*_):
        raise TimeoutError()

    previous = signal.signal(signal.SIGALRM, timeout)
    signal.alarm(5)
    try:
        rpc("initialize", {"clientInfo": {"name": "repvel_checkpoints", "version": "1.0"}}, 1)
        rpc("initialized", {})
        return rpc("account/rateLimits/read", {}, 2)["rateLimits"]
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)
        try:
            os.killpg(proc.pid, signal.SIGTERM)
            proc.wait(timeout=0.5)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait()
        proc.stdin.close()
        proc.stdout.close()


def percent(provider, data, now):
    """Lowest remaining percentage across active windows. Never infer from tokens."""
    values = []

    def add(n, reset=None):
        if type(n) in (float, int) and 0 <= n <= 100 and (not reset or reset > now):
            values.append((n, reset))

    if provider == "gemini":
        for group in data["command"]["data"]["groups"]:
            if "gemini" not in group["name"].lower():
                continue
            for bucket in group["buckets"]:
                reset = bucket.get("reset_time")
                if reset:
                    reset = datetime.fromisoformat(reset.replace("Z", "+00:00")).timestamp()
                fraction = bucket.get("remaining_fraction")
                if type(fraction) in (float, int):
                    add(100 * fraction, reset)
    else:
        names = ("primary", "secondary") if provider == "codex" else ("five_hour", "seven_day")
        for name in names:
            bucket = data.get(name) or {}
            used = bucket.get("usedPercent" if provider == "codex" else "used_percentage")
            if type(used) in (float, int):
                add(100 - used, bucket.get("resetsAt", bucket.get("resets_at")))
    if not values:
        return {}
    n, reset = min(values, key=lambda pair: pair[0])
    return {"remaining": round(n, 4), "measured": now, "reset": reset}


def probe(provider):
    if provider == "codex":
        data = codex_limits()
    elif provider == "gemini":
        data = json.loads(subprocess.check_output(
            [binary("agy"), "usage", "--json"], stdin=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, timeout=6))
    elif provider == "claude":
        # Optional local fallback when a Claude surface doesn't run a status line.
        path = Path.home() / "Library/Application Support/Planmeter/claude-limits.json"
        raw = json.loads(path.read_text())
        data = {}
        measured = []
        for key, name in (("week", "seven_day"), ("session", "five_hour")):
            item = raw.get(key, {})
            # Planmeter timestamps use Apple's 2001 epoch.
            if 0 <= time.time() - (item.get("measured", 0) + 978307200) < 180:
                measured.append(item["measured"] + 978307200)
                data[name] = {"used_percentage": item["percent"],
                              "resets_at": item["reset"] + 978307200}
        result = percent(provider, data, time.time())
        if result:
            result["measured"] = min(measured)
        return result
    else:
        raise ValueError(provider)
    return percent(provider, data, time.time())
