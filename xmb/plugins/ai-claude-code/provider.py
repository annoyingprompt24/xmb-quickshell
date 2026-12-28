#!/usr/bin/env python3
"""Claude Code background agents as plugin items (plugin API v1).

Prints {"items": [...], "badge": {...}}. Agent ids become part of shell commands, so only ids made of
[A-Za-z0-9._-] are shown; everything else the CLI reports is displayed as text only.
"""
import json, os, re, subprocess, sys

home = os.path.expanduser("~")
env = dict(os.environ, PATH=os.pathsep.join([home + "/.npm-global/bin", home + "/.local/bin", os.environ.get("PATH", "")]))
try:
    out = subprocess.run(["claude", "agents", "--json", "--all"], capture_output=True, text=True, env=env, timeout=8)
    agents = json.loads(out.stdout)
    if not isinstance(agents, list):
        raise ValueError("unexpected output")
except Exception:
    sys.exit(1)            # keep the last good list on screen

SAFE = re.compile(r"^[A-Za-z0-9._-]+$")
PREFIX = 'PATH="$HOME/.npm-global/bin:$HOME/.local/bin:$PATH"; '


def state(a):
    # `status` is the live activity; `state` lags and can contradict it, so it only refines idle
    st, se = str(a.get("status") or "").lower(), str(a.get("state") or "").lower()
    if re.search(r"error|fail|crash", st + " " + se): return "bad", "#ff6a5a", "Failed", False
    if re.search(r"busy|run|work|active", st):        return "work", "#3fd6ea", "Working", True
    if re.search(r"block|wait|input|permission|approv", st): return "need", "#ffc933", "Needs you", True
    if re.search(r"idle|done|complete|finish|ready", st):    return "done", "#7dffb0", "Done", False
    return "other", "#7fb8d6", str(a.get("status") or a.get("state") or "?"), False


items, need, work = [], 0, 0
for a in agents:
    if a.get("kind") == "interactive":
        continue
    aid = str(a.get("id") or a.get("name") or a.get("sessionId") or "")
    if not SAFE.match(aid):
        continue
    detail = intent = ""
    try:
        with open(f"{home}/.claude/jobs/{aid}/state.json") as f:
            js = json.load(f)
        detail, intent = js.get("detail", ""), js.get("intent", "")
    except Exception:
        pass
    kind, color, text, pulse = state(a)
    need += kind in ("need", "bad")
    work += kind == "work"
    cwd = str(a.get("cwd") or "").replace(home, "~")
    items.append({
        "label": str(a.get("name") or aid),
        "sub": detail or intent or cwd,
        "pill": {"text": text, "color": color},
        "dot": {"color": color, "pulse": pulse},
        "cmd": f'{PREFIX}$XMB_TERMINAL claude attach "{aid}"',
        "close": {"cmd": f'{PREFIX}claude stop "{aid}"; claude rm "{aid}"'},
    })

badge = None
if need or work:
    badge = {"count": need or work, "color": "#ffc933" if need else "#3fd6ea", "pulse": True}
print(json.dumps({"items": items, "badge": badge}))
