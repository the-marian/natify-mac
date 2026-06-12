#!/bin/bash
set -e

PRODUCT="Natify"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$PRODUCT.app"
CONFIGURATION="${1:-release}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Architecture selection. By default `swift build` targets only the host arch
# (arm64 on this Mac), which won't launch on Intel. UNIVERSAL=1 builds a fat
# binary (arm64 + x86_64) that runs on both. ADHOC=1 is the build shared with
# other Macs, so it implies universal — there's no point sending an arm64-only
# zip to someone who might be on Intel.
#
# We can't use `swift build --arch arm64 --arch x86_64`: that multi-arch path
# routes through full Xcode's xcbuild, which a Command Line Tools install lacks
# (same constraint run-tests.sh works around). Instead each slice is built on its
# own with the native build system and the slices are stitched together by lipo.
ARCHS=()
ARCH_DESC="host"
if [ "${UNIVERSAL:-0}" = "1" ] || [ "${ADHOC:-0}" = "1" ]; then
    ARCHS=(arm64 x86_64)
    ARCH_DESC="universal (arm64 + x86_64)"
elif [ -n "${ARCH:-}" ]; then
    # A single explicit slice: ARCH=x86_64 for an Intel-only build, or
    # ARCH=arm64 to force Apple Silicon. Smaller than universal, but you have to
    # match the artifact to the recipient's CPU yourself.
    ARCHS=("$ARCH")
    ARCH_DESC="$ARCH"
fi

# Gate the build on the test suite so a regression can't be bundled. Set
# SKIP_TESTS=1 to bypass (e.g. a quick local build). `set -e` aborts on failure.
if [ "${SKIP_TESTS:-0}" != "1" ]; then
    echo "Running tests..."
    "$SCRIPT_DIR/run-tests.sh"
else
    echo "Skipping tests (SKIP_TESTS=1)."
fi

echo "Building $PRODUCT ($CONFIGURATION, $ARCH_DESC)..."

mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

DEST="$APP_BUNDLE/Contents/MacOS/$PRODUCT"

if [ ${#ARCHS[@]} -eq 0 ]; then
    # Host-arch build: native build system, product copied straight across.
    # --show-bin-path reports the dir the build just populated, so we never
    # hardcode .build/<config>/.
    swift build -c "$CONFIGURATION"
    cp "$(swift build -c "$CONFIGURATION" --show-bin-path)/$PRODUCT" "$DEST"
else
    # One or more explicit slices, each built on its own (the native build
    # system handles single-arch cross builds; the multi-arch `swift build
    # --arch a --arch b` path needs full Xcode's xcbuild, which we avoid).
    SLICES=()
    for slice in "${ARCHS[@]}"; do
        echo "  building $slice slice..."
        swift build -c "$CONFIGURATION" --arch "$slice"
        SLICES+=("$(swift build -c "$CONFIGURATION" --arch "$slice" --show-bin-path)/$PRODUCT")
    done
    if [ ${#SLICES[@]} -eq 1 ]; then
        # Single arch — nothing to merge.
        cp "${SLICES[0]}" "$DEST"
    else
        echo "  merging slices with lipo..."
        lipo -create "${SLICES[@]}" -output "$DEST"
    fi
fi

echo "Creating .app bundle..."

cp "Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "Resources/Natify.icns" "$APP_BUNDLE/Contents/Resources/"
cp "Resources/MenuBarIcon.png" "Resources/MenuBarIcon@2x.png" "$APP_BUNDLE/Contents/Resources/"

chmod +x "$APP_BUNDLE/Contents/MacOS/$PRODUCT"

SIGN_IDENTITY="Natify Self-Signed"
if [ "${ADHOC:-0}" = "1" ]; then
    # Shareable build for other machines. The "Natify Self-Signed" identity lives
    # only in this keychain, and combined with the hardened runtime (--options
    # runtime) macOS rejects the launch on any other Mac with "Launchd job spawn
    # failed" (RBS error 5 / POSIX 111). An ad-hoc signature references no identity
    # and validates everywhere; we also omit the hardened runtime. Recipients still
    # have to clear the quarantine attribute after copying — see the note below.
    echo "Ad-hoc signing for distribution (ADHOC=1)..."
    codesign --force --deep --sign - "$APP_BUNDLE"
elif security find-identity -v -p codesigning 2>/dev/null | grep -q "$SIGN_IDENTITY"; then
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

if [ "${ADHOC:-0}" = "1" ]; then
    # Package as a drag-to-Applications DMG, the conventional macOS installer. A
    # DMG is an HFS+ image, so unlike a plain zip it preserves the executable bit
    # on Contents/MacOS/Natify — the "Launchd job spawn failed" (RBS error 5 /
    # POSIX 111) failure from a stripped exec bit can't happen. (Quarantine still
    # applies on download, because the app is only ad-hoc signed, not notarized.)
    #
    # The window layout (icon positions, drop link) is matched by the arrow drawn
    # into Resources/dmg-background.png — regenerate it with
    # `swift make-dmg-background.swift` if you move the coordinates below.
    if ! command -v create-dmg >/dev/null 2>&1; then
        echo "ERROR: create-dmg not found. Install it once with:" >&2
        echo "    brew install create-dmg" >&2
        exit 1
    fi

    # create-dmg images the *contents* of its source folder, so the .app has to
    # sit alone in a staging dir — pointing it at the bundle itself would copy
    # Contents/ into the DMG root instead of Natify.app.
    DMG="$BUILD_DIR/$PRODUCT.dmg"
    STAGING="$BUILD_DIR/dmg-staging"
    echo "Packaging $DMG with create-dmg..."
    rm -f "$DMG"
    rm -rf "$STAGING"
    mkdir -p "$STAGING"
    cp -a "$APP_BUNDLE" "$STAGING/"
    create-dmg \
        --volname "$PRODUCT" \
        --background "$SCRIPT_DIR/Resources/dmg-background.png" \
        --window-pos 200 120 \
        --window-size 600 400 \
        --icon-size 100 \
        --icon "$PRODUCT.app" 150 200 \
        --hide-extension "$PRODUCT.app" \
        --app-drop-link 450 200 \
        "$DMG" \
        "$STAGING"
    rm -rf "$STAGING"

    echo ""
    echo "Distribution build ready: $DMG"
    echo ""
    echo "Send that .dmg. On the other Mac, the recipient should:"
    echo ""
    echo "    open Natify.dmg                          # then drag Natify onto Applications"
    echo "    xattr -cr /Applications/Natify.app       # clears the download quarantine"
    echo "    open /Applications/Natify.app"
    echo ""
    echo "Then grant Accessibility access manually in System Settings."
fi
