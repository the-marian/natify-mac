#!/bin/bash
set -e

# Cuts a Natify release: builds the signed auto-updatable bundle, signs + folds
# it into the Sparkle appcast, and publishes a GitHub Release whose assets the
# app's SUFeedURL points at.
#
#   ./release.sh            # release the version currently in ./VERSION
#   ./release.sh 1.1        # bump ./VERSION to 1.1, then release
#
# One-time prerequisites:
#   - ./create-signing-cert.sh has been run (stable "Natify Self-Signed" cert).
#   - generate_keys has been run once (EdDSA private key in the login keychain;
#     its public key is the SUPublicEDKey in Resources/Info.plist).
#   - gh CLI is installed and authenticated for the repo.
#   - The VERSION bump is committed, so the tag created here points at it.

REPO="the-marian/natify-mac"
PRODUCT="Natify"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Persistent, gitignored. Every released zip stays here so generate_appcast can
# compute binary deltas against prior versions and maintain a cumulative feed.
ARCHIVES="$SCRIPT_DIR/.appcast"
GEN="$SCRIPT_DIR/.build/artifacts/sparkle/Sparkle/bin/generate_appcast"
# Enclosure URLs resolve against whichever release is newest, so every asset
# (zip, deltas, appcast) is served from the latest release — matching SUFeedURL.
DOWNLOAD_PREFIX="https://github.com/$REPO/releases/latest/download/"

command -v gh >/dev/null 2>&1 || { echo "ERROR: gh CLI not found (brew install gh)." >&2; exit 1; }

# Optional first arg bumps the marketing version.
if [ -n "${1:-}" ]; then echo "$1" > "$SCRIPT_DIR/VERSION"; fi
VERSION="$(tr -d '[:space:]' < "$SCRIPT_DIR/VERSION")"
TAG="v$VERSION"
ZIP_NAME="$PRODUCT-$VERSION.zip"

# 1. Build the universal, stable-signed (no hardened runtime) bundle + zip + dmg.
DIST=1 "$SCRIPT_DIR/build.sh"

[ -x "$GEN" ] || { echo "ERROR: generate_appcast missing at $GEN" >&2; exit 1; }

# 2. Stage the new zip alongside prior releases.
mkdir -p "$ARCHIVES"
cp "$SCRIPT_DIR/.build/dist/$ZIP_NAME" "$ARCHIVES/"

# 3. EdDSA-sign every archive (key pulled from the keychain) and (re)write the
#    appcast, generating deltas from the previous versions present in $ARCHIVES.
"$GEN" "$ARCHIVES" --download-url-prefix "$DOWNLOAD_PREFIX"

# 4. Publish the release. Upload the new zip, the appcast, the first-install dmg,
#    and any deltas generate_appcast produced for this update.
ASSETS=("$ARCHIVES/$ZIP_NAME" "$ARCHIVES/appcast.xml" "$SCRIPT_DIR/.build/dist/$PRODUCT.dmg")
for delta in "$ARCHIVES"/*.delta; do
    [ -e "$delta" ] && ASSETS+=("$delta")
done

echo ""
echo "Publishing $TAG to $REPO..."
gh release create "$TAG" \
    --repo "$REPO" \
    --title "$PRODUCT $VERSION" \
    --generate-notes \
    "${ASSETS[@]}"

echo ""
echo "Released $TAG. Feed: ${DOWNLOAD_PREFIX}appcast.xml"
echo "Installed copies will pick it up within a day (or via Check for Updates…)."
