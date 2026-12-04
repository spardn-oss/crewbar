#!/bin/bash
# One-line install of the latest CrewBar release:
#   curl -fsSL https://raw.githubusercontent.com/spardn-oss/crewbar/main/get.sh | bash
# Downloads the release zip from GitHub, unpacks it in a temp folder and runs
# its install.sh (app → ~/Applications, hooks → ~/.claude/settings.json, with a backup).
set -euo pipefail

REPO="spardn-oss/crewbar"

if [ "$(uname)" != "Darwin" ]; then echo "CrewBar is for macOS." >&2; exit 1; fi
if ! pgrep -x TouchBarServer >/dev/null; then
  echo "No Touch Bar on this Mac: CrewBar will float in a strip above the Dock."
fi

API="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest")" || API=""
asset() { printf '%s' "$API" | grep -o "\"browser_download_url\": *\"https://github.com/$REPO/releases/download/[^\"]*/$1\"" \
  | head -1 | sed 's/.*"\(https[^"]*\)"/\1/'; }
URL="$(asset 'CrewBar-[0-9.]*\.zip')"
SUMS="$(asset 'SHA256SUMS')"
if [ -z "$URL" ] || [ -z "$SUMS" ]; then echo "Couldn't find a CrewBar release to download." >&2; exit 1; fi
ZIP="${URL##*/}"

TMP="$(mktemp -d)"
cleanup() { rm -rf "${TMP:?}"; }
trap cleanup EXIT
echo "Downloading $URL"
curl -fL --progress-bar -o "$TMP/$ZIP" "$URL"
curl -fsSL -o "$TMP/SHA256SUMS" "$SUMS"
# Only install the exact file the release lists; anything else stops here.
(cd "$TMP" && grep " $ZIP\$" SHA256SUMS | shasum -a 256 -c -) || { echo "Checksum didn't match: not installing." >&2; exit 1; }
ditto -x -k "$TMP/$ZIP" "$TMP"
DIR="$(find "$TMP" -maxdepth 1 -type d -name 'CrewBar-*' | head -1)"
if [ -z "$DIR" ]; then echo "The download didn't contain CrewBar." >&2; exit 1; fi
"$DIR/install.sh"
