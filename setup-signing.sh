#!/bin/bash
# Creates a local, self-signed code-signing identity so every `make` signs
# CrewBar the same way. Without it the app is ad-hoc signed, each rebuild
# gets a new signature, and macOS forgets the Accessibility approval.
#
# The identity lives in its own small keychain in ~/.crewbar-signing (not your
# login keychain), unlocked by a random password kept next to it (mode 600).
# It only signs this app on this Mac. Remove it with: rm -rf ~/.crewbar-signing
set -euo pipefail

DIR="$HOME/.crewbar-signing"
KC="$DIR/signing.keychain-db"
NAME="CrewBar Local Signing"

if [ -f "$KC" ]; then
  echo "Signing identity already set up in $KC"
  exit 0
fi

umask 077
mkdir -p "$DIR"
TMP="$(mktemp -d)"
cleanup() { rm -f "$TMP/cert.cnf" "$TMP/key.pem" "$TMP/cert.pem" "$TMP/id.p12"; rmdir "$TMP"; }
trap cleanup EXIT

openssl rand -hex 24 > "$DIR/signing.pass"
PASS="$(cat "$DIR/signing.pass")"

cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/cert.cnf" 2>/dev/null
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -name "$NAME" -out "$TMP/id.p12" -passout "pass:$PASS"

security create-keychain -p "$PASS" "$KC"
security set-keychain-settings "$KC"          # no auto-lock
security unlock-keychain -p "$PASS" "$KC"
security import "$TMP/id.p12" -k "$KC" -P "$PASS" -T /usr/bin/codesign >/dev/null
# Let codesign use the key without a password dialog.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KC" >/dev/null

echo "Created \"$NAME\" in $KC"
echo "Run 'make install' — approve Accessibility once more; later rebuilds keep it."
