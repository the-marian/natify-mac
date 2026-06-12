#!/bin/bash
set -e

# Creates a stable, self-signed Code Signing certificate named "Natify Self-Signed"
# in your login keychain. build.sh signs the app with it instead of an ad-hoc
# signature, which gives the binary a *stable* code-signing identity. macOS keys
# the Accessibility (TCC) grant on that identity, so the permission now survives
# rebuilds — no more re-prompting or remove/re-add after every ./build.sh.
#
# Run this ONCE. It is idempotent: re-running is a no-op if the identity exists.

IDENTITY="Natify Self-Signed"

if security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
    echo "Identity '$IDENTITY' already exists — nothing to do."
    exit 0
fi

KEYCHAIN="$(security default-keychain -d user | tr -d ' "')"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/openssl.cnf" <<'EOF'
[ req ]
distinguished_name = dn
x509_extensions    = codesign_ext
prompt             = no
[ dn ]
CN = Natify Self-Signed
[ codesign_ext ]
basicConstraints   = critical, CA:false
keyUsage           = critical, digitalSignature
extendedKeyUsage   = critical, codeSigning
EOF

echo "Generating self-signed code-signing certificate..."
openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -days 3650 \
    -subj "/CN=$IDENTITY" \
    -extensions codesign_ext -config "$TMP/openssl.cnf"

# OpenSSL 3 defaults to AES/PBKDF2 PKCS12 encryption that macOS's
# `security import` rejects ("MAC verification failed"); -legacy restores the
# old algorithms it understands. LibreSSL (/usr/bin/openssl) lacks the flag but
# already uses the legacy defaults.
PKCS12_LEGACY=""
if openssl pkcs12 -help 2>&1 | grep -q -- '-legacy'; then
    PKCS12_LEGACY="-legacy"
fi
# macOS `security import` also rejects PKCS12 files with an *empty* password
# ("MAC verification failed"), so use a throwaway one — it only protects the
# temp .p12, which is deleted right after import.
P12_PASS="natify-temp"
openssl pkcs12 -export $PKCS12_LEGACY -name "$IDENTITY" \
    -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/cert.p12" -passout "pass:$P12_PASS"

echo "Importing into login keychain ($KEYCHAIN) and authorizing codesign..."
security import "$TMP/cert.p12" -k "$KEYCHAIN" -P "$P12_PASS" -T /usr/bin/codesign

echo "Trusting the certificate for code signing (may prompt for your password)..."
security add-trusted-cert -p codeSign -k "$KEYCHAIN" "$TMP/cert.pem" || \
    echo "  (trust step skipped/failed — codesign may still work; see notes below)"

echo ""
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
    echo "Done. '$IDENTITY' is ready."
else
    echo "Imported, but '$IDENTITY' is not listed as a valid codesigning identity yet."
    echo "Open Keychain Access → double-click the cert → Trust → Code Signing: Always Trust."
fi
echo ""
echo "Next: run ./build.sh. The first build may show a 'codesign wants to use key"
echo "in your keychain' dialog — click \"Always Allow\" so future builds are silent."
