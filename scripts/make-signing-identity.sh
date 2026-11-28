#!/usr/bin/env bash
# Creates a self-signed code-signing identity "Nur Local Signing" in the login keychain.
#
# Why: an ad-hoc signature changes with every build, so macOS treats each rebuild as a new app and
# forgets its Accessibility grant (needed by the screen shield and the voice hotkey). Signed with a
# stable certificate, the app keeps the same designated requirement and the grant survives rebuilds.
# scripts/build-app.sh uses this identity automatically when it exists.
#
# Usage: ./scripts/make-signing-identity.sh          (does nothing if the identity already exists)
#        ./scripts/make-signing-identity.sh --force  (deletes and recreates it; you'll need to re-grant Accessibility)
set -euo pipefail

NAME="Nur Local Signing"
KEYCHAIN="${NUR_SIGNING_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

has_identity() { security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -q "\"$NAME\""; }

if [[ "${1:-}" == "--force" ]]; then
  while security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; do
    security delete-identity -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1 \
      || security delete-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1 || break
  done
fi

if has_identity; then
  echo "✓ \"$NAME\" already exists in $(basename "$KEYCHAIN")"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/nur-sign.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
# The PKCS#12 password only protects the temporary file between these two commands.
P12PASS="nur-$(date +%s)-$RANDOM"

cat > "$WORK/cert.cnf" <<'CNF'
[ req ]
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = Nur Local Signing
O = Nur (local build)
[ ext ]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF

# /usr/bin/openssl (LibreSSL) writes a PKCS#12 that `security import` reads without the "-legacy" dance.
OPENSSL=/usr/bin/openssl
[[ -x "$OPENSSL" ]] || OPENSSL="$(command -v openssl)"
"$OPENSSL" req -new -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
  -config "$WORK/cert.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" >/dev/null 2>&1
LEGACY=""
"$OPENSSL" version | grep -q '^OpenSSL 3' && LEGACY="-legacy"
"$OPENSSL" pkcs12 -export $LEGACY -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/nur.p12" -passout "pass:$P12PASS" >/dev/null 2>&1

# -T lets codesign use the private key without asking each time.
security import "$WORK/nur.p12" -k "$KEYCHAIN" -P "$P12PASS" -f pkcs12 \
  -T /usr/bin/codesign -T /usr/bin/security >/dev/null

if has_identity; then
  echo "✓ Created \"$NAME\" in $(basename "$KEYCHAIN")"
  echo "  It is self-signed, so 'security find-identity -v' lists it as not trusted; codesign uses it anyway."
  echo "  Next: ./scripts/build-app.sh, then enable Nur once in System Settings → Privacy & Security → Accessibility."
else
  echo "✗ Import finished but no code-signing identity \"$NAME\" was found" >&2
  exit 1
fi
