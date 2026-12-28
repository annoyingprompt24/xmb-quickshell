#!/usr/bin/env python3
"""Validate a plugin folder against plugin API v1 and list every command it can run.

    python3 plugin-check.py <plugin-folder> [<plugin-folder> ...]

Exits 1 if any folder has errors. See docs/PLUGIN_API.md.
"""
import json, os, re, sys

API = 1
NAME = re.compile(r"^[a-z0-9-]+$")
COLOR = re.compile(r"^#[0-9a-fA-F]{6,8}$")
SETTING_KEY = re.compile(r"^[A-Za-z0-9_]+$")
POSITION = re.compile(r"^(before|after):.+$")


def check_items(items, where, errors, commands, depth=0):
    if not isinstance(items, list):
        errors.append(f"{where}: must be a list")
        return
    if depth > 4:
        errors.append(f"{where}: nested more than 4 levels deep")
        return
    for i, it in enumerate(items):
        w = f"{where}[{i}]"
        if not isinstance(it, dict) or not isinstance(it.get("label"), str):
            errors.append(f"{w}: needs a string label")
            continue
        for k in ("sub", "icon", "cmd"):
            if k in it and not isinstance(it[k], str):
                errors.append(f"{w}.{k}: must be a string")
        if isinstance(it.get("cmd"), str):
            commands.append(it["cmd"])
        if "pill" in it:
            p = it["pill"]
            if not (isinstance(p, dict) and isinstance(p.get("text"), str)):
                errors.append(f"{w}.pill: needs a string text")
            elif "color" in p and not (isinstance(p["color"], str) and COLOR.match(p["color"])):
                errors.append(f"{w}.pill.color: must look like #rrggbb")
        if "dot" in it:
            d = it["dot"]
            if not (isinstance(d, dict) and isinstance(d.get("color"), str) and COLOR.match(d["color"])):
                errors.append(f"{w}.dot: needs a color like #rrggbb")
        if "close" in it:
            c = it["close"]
            if not (isinstance(c, dict) and isinstance(c.get("cmd"), str)):
                errors.append(f"{w}.close: needs a string cmd")
            else:
                commands.append(c["cmd"])
        if "input" in it:
            n = it["input"]
            if not (isinstance(n, dict) and isinstance(n.get("prompt"), str)):
                errors.append(f"{w}.input: needs a string prompt")
            elif not isinstance(it.get("cmd"), str):
                errors.append(f"{w}: an item with input needs a cmd that reads $XMB_INPUT")
        if "output" in it and it["output"] not in ("none", "notify", "clipboard", "panel"):
            errors.append(f"{w}.output: must be none, notify, clipboard or panel")
        if "runs" in it and it["runs"] not in ("host", "container"):
            errors.append(f"{w}.runs: must be host or container")
        if "children" in it:
            check_items(it["children"], w + ".children", errors, commands, depth + 1)
        if not any(k in it for k in ("cmd", "children", "input")):
            errors.append(f"{w}: has nothing to run (no cmd, children or input)")


def check(folder):
    errors, warnings, commands = [], [], []
    folder = folder.rstrip("/")
    path = os.path.join(folder, "plugin.json")
    try:
        with open(path) as f:
            m = json.load(f)
    except FileNotFoundError:
        return [f"{path} not found"], [], []
    except json.JSONDecodeError as e:
        return [f"plugin.json is not valid JSON: {e}"], [], []
    if not isinstance(m, dict):
        return ["plugin.json must be an object"], [], []

    if m.get("api") != API:
        errors.append(f"api must be {API} (found {m.get('api')!r})")
    name = os.path.basename(folder)
    if not NAME.match(name):
        errors.append(f"folder name {name!r} must match [a-z0-9-]+")
    if "name" in m and m["name"] != name:
        errors.append(f"name {m['name']!r} must match the folder name {name!r}")

    cat = m.get("category")
    if not (isinstance(cat, dict) and isinstance(cat.get("name"), str) and cat["name"]):
        errors.append("category.name is required")
    else:
        if "glyph" in cat and not isinstance(cat["glyph"], str):
            errors.append("category.glyph must be a string")
        if "position" in cat and not (isinstance(cat["position"], str) and POSITION.match(cat["position"])):
            errors.append("category.position must be before:<name> or after:<name>")

    req = m.get("requires", {})
    if not isinstance(req, dict):
        errors.append("requires must be an object")
    else:
        for k in ("commands", "compositor"):
            if k in req and not (isinstance(req[k], list) and all(isinstance(x, str) for x in req[k])):
                errors.append(f"requires.{k} must be a list of strings")
    if "runs" in m and m["runs"] not in ("host", "container"):
        errors.append("runs must be host or container")
    if "enabledByDefault" in m and not isinstance(m["enabledByDefault"], bool):
        errors.append("enabledByDefault must be true or false")

    if "items" in m:
        check_items(m["items"], "items", errors, commands)

    pv = m.get("provider")
    if pv is not None:
        if not (isinstance(pv, dict) and isinstance(pv.get("command"), list) and pv["command"]
                and all(isinstance(x, str) for x in pv["command"])):
            errors.append("provider.command must be a non-empty list of strings")
        else:
            commands.append(" ".join(pv["command"]))
            # a script named in the command should exist
            for arg in pv["command"][1:3]:
                if arg.endswith((".sh", ".py")) and not os.path.exists(os.path.join(folder, arg)):
                    errors.append(f"provider script {arg!r} not found in the plugin folder")
        for k in ("interval", "timeout"):
            if k in (pv or {}) and not (isinstance(pv[k], (int, float)) and pv[k] > 0):
                errors.append(f"provider.{k} must be a positive number")

    st = m.get("settings", {})
    if not isinstance(st, dict):
        errors.append("settings must be an object")
    else:
        for k, spec in st.items():
            if not SETTING_KEY.match(k):
                errors.append(f"settings.{k}: name must match [A-Za-z0-9_]+")
            if not isinstance(spec, dict) or spec.get("type") not in ("string", "bool", "int", "choice"):
                errors.append(f"settings.{k}: type must be string, bool, int or choice")
            elif spec["type"] == "choice" and not (isinstance(spec.get("choices"), list) and spec["choices"]):
                errors.append(f"settings.{k}: a choice needs a list of choices")

    if not commands and pv is None:
        warnings.append("the plugin has no items and no provider")
    return errors, warnings, commands


def main():
    folders = sys.argv[1:]
    if not folders:
        print(__doc__)
        return 2
    bad = 0
    for f in folders:
        errors, warnings, commands = check(f)
        status = "FAIL" if errors else "ok"
        print(f"{status}  {f}")
        for e in errors:
            print(f"   error:   {e}")
        for w in warnings:
            print(f"   warning: {w}")
        if commands and not errors:
            print("   runs:")
            for c in commands:
                print(f"     {c}")
        bad += bool(errors)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
