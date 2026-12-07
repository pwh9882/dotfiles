#!/usr/bin/env python3
"""Carry the Rex Mac app's look between Macs through the dotfiles repo.

The app keeps its settings in macOS defaults (com.superlogical.rex), not in
~/.config/rex, so init.lua can't hold them. This copies the ones that should
be the same on every Mac (font, themes, tab and sidebar layout) to
app-settings.json next to this file, and back.

    app-settings.py export   this Mac's settings -> app-settings.json
    app-settings.py diff     what `apply` would change on this Mac
    app-settings.py apply    app-settings.json -> this Mac's settings

Rex reads its settings when it starts: quit Rex, run `apply`, open Rex.

Left out on purpose, because they belong to one Mac: the host list
(RexSync.servers holds addresses and user names, and this repo is public),
the SSH agent choice, the quick terminal's session, window sizes and the
sidebar's width and collapsed state.
"""

import base64
import json
import pathlib
import plistlib
import subprocess
import sys
import tempfile

DOMAIN = "com.superlogical.rex"
STORE = pathlib.Path(__file__).resolve().parent / "app-settings.json"

# Settings → Interface, Appearance and Terminal. Add a key here to carry it.
KEYS = [
    "Workspace.terminalFontName",
    "Workspace.terminalFontPointSize",
    "Workspace.terminalFallbackFontNames",
    "Workspace.customThemes",
    "Workspace.darkThemeID",
    "Workspace.lightThemeID",
    "Workspace.interfaceStyle",
    "Workspace.paneDensity",
    "Workspace.inactivePaneFadeMode",
    "Workspace.usesStandardInactiveWindowPaneStyles",
    "Workspace.tabStyle",
    "Workspace.tabBarEdge",
    "Workspace.tabIconCount",
    "Workspace.tabIconTintMode",
    "Workspace.tabsFillAvailableSpace",
    "Workspace.sidebarPosition",
    "Workspace.sidebarShowsActivity",
    "Workspace.sidebarShowsNavigation",
    "Workspace.sidebarShowsOnlyOnlineHosts",
    "Workspace.hiddenChromeButtons",
    "Workspace.showsKeySequenceHints",
    "Workspace.activityGrouping",
    "Workspace.experiments.usesNewQuickSwitcher",
    "rex.agents.names-sessions",
]


def read_defaults():
    out = subprocess.run(
        ["defaults", "export", DOMAIN, "-"], capture_output=True, check=True
    ).stdout
    return plistlib.loads(out) if out.strip() else {}


def to_json(value):
    """Rex stores some settings as JSON inside a data blob; keep those readable."""
    if isinstance(value, bytes):
        try:
            return {"$json": json.loads(value.decode("utf-8"))}
        except (UnicodeDecodeError, ValueError):
            return {"$data": base64.b64encode(value).decode("ascii")}
    return value


def from_json(value):
    if isinstance(value, dict) and set(value) == {"$json"}:
        return json.dumps(
            value["$json"], ensure_ascii=False, separators=(",", ":")
        ).encode("utf-8")
    if isinstance(value, dict) and set(value) == {"$data"}:
        return base64.b64decode(value["$data"])
    return value


def same(stored, current):
    """Compare by meaning: a JSON blob may differ in spacing or key order."""
    if isinstance(stored, dict) and set(stored) == {"$json"}:
        return to_json(current) == stored
    return to_json(current) == stored and type(current) is type(from_json(stored))


def load_store():
    if not STORE.exists():
        sys.exit(f"{STORE.name} is missing; run `export` on the Mac to copy from.")
    return json.loads(STORE.read_text(encoding="utf-8"))


def changes():
    current = read_defaults()
    return [
        key for key, stored in load_store().items()
        if key in KEYS and (key not in current or not same(stored, current[key]))
    ]


def export():
    current = read_defaults()
    stored = {key: to_json(current[key]) for key in KEYS if key in current}
    STORE.write_text(
        json.dumps(stored, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    print(f"wrote {len(stored)} settings to {STORE}")


def diff():
    changed = changes()
    for key in changed:
        print(key)
    print(f"{len(changed)} settings differ from {STORE.name}")


def apply():
    changed = changes()
    if not changed:
        print("nothing to change")
        return
    stored = load_store()
    plist = {key: from_json(stored[key]) for key in changed}
    with tempfile.NamedTemporaryFile(suffix=".plist") as tmp:
        plistlib.dump(plist, tmp)
        tmp.flush()
        # `defaults import` sets these keys and leaves every other key alone.
        subprocess.run(["defaults", "import", DOMAIN, tmp.name], check=True)
    for key in changed:
        print(f"set {key}")
    running = subprocess.run(["pgrep", "-x", "Rex"], capture_output=True).returncode == 0
    if running:
        print("Rex is running: quit and open it again to see the changes.")


if __name__ == "__main__":
    commands = {"export": export, "diff": diff, "apply": apply}
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        sys.exit(__doc__.strip())
    commands[sys.argv[1]]()
