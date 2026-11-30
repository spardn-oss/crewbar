#!/bin/bash
# One-line install of the latest CrewBar release:
#   curl -fsSL https://raw.githubusercontent.com/spardn-oss/crewbar/main/get.sh | bash
# Downloads the release zip from GitHub, unpacks it in a temp folder and runs
# its install.sh (app → ~/Applications, hooks → ~/.claude/settings.json, with a backup).
set -euo pipefail

REPO="spardn-oss/crewbar"

if [ "$(uname)" != "Darwin" ]; then echo "CrewBar is for macOS." >&2; exit 1; fi
if ! pgrep -x TouchBarServer >/dev/null; then
  echo "Note: no Touch Bar found on this Mac. CrewBar needs a MacBook Pro with a Touch Bar."
fi

URL="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
  | grep -o '"browser_download_url": *"[^"]*\.zip"' | head -1 | sed 's/.*"\(http[^"]*\)"/\1/')" || true
if [ -z "$URL" ]; then echo "Couldn't find a CrewBar release to download." >&2; exit 1; fi

TMP="$(mktemp -d)"
cleanup() { rm -rf "${TMP:?}"; }
trap cleanup EXIT
echo "Downloading $URL"
curl -fL --progress-bar -o "$TMP/crewbar.zip" "$URL"
ditto -x -k "$TMP/crewbar.zip" "$TMP"
DIR="$(find "$TMP" -maxdepth 1 -type d -name 'CrewBar-*' | head -1)"
if [ -z "$DIR" ]; then echo "The download didn't contain CrewBar." >&2; exit 1; fi
"$DIR/install.sh"
