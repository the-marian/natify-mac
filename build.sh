#!/bin/bash
set -e

PRODUCT="Natify"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$PRODUCT.app"
CONFIGURATION="${1:-release}"

echo "Building $PRODUCT ($CONFIGURATION)..."

swift build -c "$CONFIGURATION"

echo "Creating .app bundle..."

mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$CONFIGURATION/$PRODUCT" "$APP_BUNDLE/Contents/MacOS/$PRODUCT"
cp "Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

chmod +x "$APP_BUNDLE/Contents/MacOS/$PRODUCT"

echo "Signing with ad-hoc signature..."
codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

echo ""
echo "Done: $APP_BUNDLE"
echo ""
echo "To run: open \"$APP_BUNDLE\""
