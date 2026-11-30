#!/bin/bash
# Removes CrewBar: quits the app, deletes it and ~/.crewbar, and takes
# only CrewBar's own hook entries out of ~/.claude/settings.json.
set -euo pipefail
DIR="$HOME/.crewbar"
SETTINGS="$HOME/.claude/settings.json"

launchctl bootout "gui/$(id -u)/dev.crewbar.app" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/dev.crewbar.app.plist"
pkill -x CrewBar 2>/dev/null || true
rm -rf "$HOME/Applications/CrewBar.app"

if [ -f "$SETTINGS" ]; then
  cp "$SETTINGS" "$SETTINGS.crewbar-uninstall-backup"
  python3 - "$SETTINGS" "$DIR/crewbar-relay.sh" <<'PY'
import json, os, shlex, sys
path, relay_path = sys.argv[1], sys.argv[2]
path = os.path.realpath(path)
same = {relay_path, shlex.quote(relay_path)}
with open(path) as f:
    settings = json.load(f)
hooks = settings.get("hooks", {})
for event in list(hooks):
    kept = []
    for entry in hooks[event]:
        entry["hooks"] = [h for h in entry.get("hooks", []) if h.get("command") not in same]
        if entry["hooks"]:
            kept.append(entry)
    if kept:
        hooks[event] = kept
    else:
        del hooks[event]
if not hooks:
    settings.pop("hooks", None)
# Give back the status line CrewBar wrapped, or remove ours.
statusline = os.path.join(os.path.dirname(relay_path), "crewbar-statusline.sh")
if (settings.get("statusLine") or {}).get("command") in (statusline, shlex.quote(statusline)):
    nxt = os.path.join(os.path.dirname(relay_path), "statusline-next")
    if os.path.exists(nxt) and open(nxt).read().strip():
        settings["statusLine"] = {"type": "command", "command": open(nxt).read().strip()}
    else:
        settings.pop("statusLine", None)
tmp = path + ".tmp"
with open(tmp, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
os.replace(tmp, path)
print("  hooks removed")
PY
fi

rm -rf "$DIR"
echo "CrewBar removed. Bye from Clawd."
