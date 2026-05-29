#!/bin/bash
set -e

PRODUCT="Natify"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$PRODUCT.app"
CONFIGURATION="${1:-release}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Gate the build on the test suite so a regression can't be bundled. Set
# SKIP_TESTS=1 to bypass (e.g. a quick local build). `set -e` aborts on failure.
if [ "${SKIP_TESTS:-0}" != "1" ]; then
    echo "Running tests..."
    "$SCRIPT_DIR/run-tests.sh"
else
    echo "Skipping tests (SKIP_TESTS=1)."
fi

echo "Building $PRODUCT ($CONFIGURATION)..."

swift build -c "$CONFIGURATION"

echo "Creating .app bundle..."

mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$CONFIGURATION/$PRODUCT" "$APP_BUNDLE/Contents/MacOS/$PRODUCT"
cp "Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

chmod +x "$APP_BUNDLE/Contents/MacOS/$PRODUCT"

SIGN_IDENTITY="Natify Self-Signed"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$SIGN_IDENTITY"; then
    echo "Signing with stable identity: $SIGN_IDENTITY"
    codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
    echo "WARNING: '$SIGN_IDENTITY' not found — falling back to ad-hoc signature."
    echo "         Ad-hoc signatures change every build, so macOS will re-prompt for"
    echo "         Accessibility access after each rebuild. Run ./create-signing-cert.sh"
    echo "         once to create a stable identity and keep the grant across rebuilds."
    codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true
fi

echo ""
echo "Done: $APP_BUNDLE"
echo ""
echo "To run: open \"$APP_BUNDLE\""
