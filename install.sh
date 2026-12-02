#!/bin/bash
# CrewBar installer:
#   1. copies the app to ~/Applications
#   2. copies the hook relay script to ~/.crewbar
#   3. backs up ~/.claude/settings.json, then adds the relay hooks (merged, never clobbered)
#   4. writes a starter config if you don't have one
set -euo pipefail
cd "$(dirname "$0")"

# From a release zip the app sits next to this script; from source it's in build/.
APP_SRC="CrewBar.app"
[ -d "$APP_SRC" ] || APP_SRC="build/CrewBar.app"
APP_DEST="$HOME/Applications/CrewBar.app"
DIR="$HOME/.crewbar"
SETTINGS="$HOME/.claude/settings.json"

if [ ! -d "$APP_SRC" ]; then
  echo "No CrewBar.app found — run 'make' first, or use a release zip." >&2
  exit 1
fi

echo "Installing app to $APP_DEST"
mkdir -p "$HOME/Applications" "$DIR"
AGENT="$HOME/Library/LaunchAgents/dev.crewbar.app.plist"
launchctl bootout "gui/$(id -u)/dev.crewbar.app" 2>/dev/null || true
pkill -x CrewBar 2>/dev/null && sleep 1 || true
rm -rf "$APP_DEST"
cp -R "$APP_SRC" "$APP_DEST"
xattr -dr com.apple.quarantine "$APP_DEST" 2>/dev/null || true

echo "Installing hook relay to $DIR"
cp hooks/crewbar-relay.sh hooks/crewbar-statusline.sh hooks/crewbar-keepalive.sh "$DIR/"
chmod +x "$DIR/crewbar-relay.sh" "$DIR/crewbar-statusline.sh" "$DIR/crewbar-keepalive.sh"

if [ ! -f "$DIR/config.json" ]; then
  echo "Writing starter config to $DIR/config.json"
  cat > "$DIR/config.json" <<'JSON'
{
  "skills": [
    { "title": "Review", "send": "/code-review", "icon": "eye", "color": "#7fc8f0" },
    { "title": "Simplify", "send": "/simplify", "icon": "wand.and.stars", "color": "#ffd166" },
    "/init"
  ],
  "showUsage": true
}
JSON
fi

# Live plan limits (unofficial endpoint, read-only login): opt in with CREWBAR_LIVE_USAGE=1.
if [ "${CREWBAR_LIVE_USAGE:-0}" = "1" ]; then
  python3 - "$DIR/config.json" <<'PY'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
c["liveUsage"] = True
json.dump(c, open(p, "w"), indent=2)
print("  live plan limits: on")
PY
fi

# No `claude` in Terminal but the Claude app has its own copy? Add a small command
# that runs it, so a terminal session (the official source of plan limits) is one word away.
if ! command -v claude >/dev/null 2>&1 && [ -d "$HOME/Library/Application Support/Claude/claude-code" ]; then
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/claude" <<'SH'
#!/bin/bash
# Runs the Claude Code that ships inside the Claude app (its newest version).
base="$HOME/Library/Application Support/Claude/claude-code"
bin="$(ls -d "$base"/*/*/claude.app/Contents/MacOS/claude 2>/dev/null | sort -V | tail -1)"
[ -n "$bin" ] || { echo "Claude Code wasn't found inside the Claude app." >&2; exit 1; }
exec "$bin" "$@"
SH
  chmod +x "$HOME/.local/bin/claude"
  echo "Added a 'claude' command (~/.local/bin/claude) that runs the Claude app's Claude Code"
fi

# Claude Code is optional: without it the crew, the video dial, weather and messengers still work.
if [ -d "$HOME/.claude" ] || command -v claude >/dev/null 2>&1 || [ -d "$HOME/Library/Application Support/Claude/claude-code" ]; then
HAS_CLAUDE=1
mkdir -p "$HOME/.claude"
# Keep the first backup: it's the settings from before CrewBar ever touched them.
if [ -f "$SETTINGS" ] && [ ! -f "$SETTINGS.crewbar-backup" ]; then
  cp "$SETTINGS" "$SETTINGS.crewbar-backup"
  echo "Backed up $SETTINGS to $SETTINGS.crewbar-backup"
fi

echo "Registering Claude Code hooks in $SETTINGS"
python3 - "$SETTINGS" "$DIR/crewbar-relay.sh" <<'PY'
import json, os, shlex, sys

settings_path, relay_path = sys.argv[1], sys.argv[2]
settings_path = os.path.realpath(settings_path)   # keep a symlinked settings.json a symlink
relay = shlex.quote(relay_path)                    # survives a home folder with spaces
same = {relay, relay_path}
settings = {}
if os.path.exists(settings_path):
    with open(settings_path) as f:
        settings = json.load(f)

hooks = settings.setdefault("hooks", {})

events = ["SessionStart", "SessionEnd", "Notification", "Stop",
          "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PreCompact"]
for event in events:
    entries = hooks.setdefault(event, [])
    if not any(h.get("command") in same for e in entries for h in e.get("hooks", [])):
        entries.append({"hooks": [{"type": "command", "command": relay, "timeout": 2}]})

# Status line: ours relays plan usage limits to CrewBar. If you already have
# one, it's kept and run after ours (saved in ~/.crewbar/statusline-next).
statusline_path = os.path.join(os.path.dirname(relay_path), "crewbar-statusline.sh")
statusline = shlex.quote(statusline_path)
current = settings.get("statusLine") or {}
if current.get("command") not in (statusline, statusline_path):
    if current.get("command"):
        with open(os.path.join(os.path.dirname(relay_path), "statusline-next"), "w") as f:
            f.write(current["command"])
    settings["statusLine"] = {"type": "command", "command": statusline}

tmp = settings_path + ".tmp"
with open(tmp, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
os.replace(tmp, settings_path)
print("  hooks registered")
PY
else
HAS_CLAUDE=0
echo "Claude Code not found: skipping its hooks. The crew, video dial, weather and messengers still work."
echo "  Install Claude Code later and run this installer again to connect it."
fi

echo
# Start at login, and come back by itself after a crash or a config change
# (a normal Quit from the menu bar exits cleanly and stays quit).
echo "Setting CrewBar to start at login ($AGENT)"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>dev.crewbar.app</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$DIR/crewbar-keepalive.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>2</integer>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PLIST

echo
echo "Done! Launching CrewBar…"
launchctl bootstrap "gui/$(id -u)" "$AGENT" 2>/dev/null || open "$APP_DEST"
echo
echo "First run:"
echo "  • macOS asks for Accessibility access (needed to press keys in your"
echo "    terminal). Approve it in System Settings → Privacy & Security."
[ "$HAS_CLAUDE" = 1 ] && echo "  • Start 'claude' in your terminal and say hi to Clawd."
true
