#!/bin/bash
set -e

PRODUCT="Natify"
BUILD_DIR=".build"
APP_BUNDLE="$BUILD_DIR/$PRODUCT.app"
CONFIGURATION="${1:-release}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# DIST=1 produces the distributable, auto-updating bundle: stable self-signed
# (no hardened runtime, so it launches on other Macs), Sparkle.framework
# embedded, packaged as both a .zip (for the Sparkle appcast) and a
# drag-to-Applications .dmg (for first-time manual install). ADHOC=1 is kept as
# a backward-compatible alias — the old name from before updates were signed
# with the stable identity.
if [ "${ADHOC:-0}" = "1" ]; then DIST=1; fi

# Architecture selection. By default `swift build` targets only the host arch
# (arm64 on this Mac), which won't launch on Intel. UNIVERSAL=1 builds a fat
# binary (arm64 + x86_64) that runs on both. DIST=1 is the build shared with
# other Macs, so it implies universal — there's no point sending an arm64-only
# build to someone who might be on Intel.
#
# We can't use `swift build --arch arm64 --arch x86_64`: that multi-arch path
# routes through full Xcode's xcbuild, which a Command Line Tools install lacks
# (same constraint run-tests.sh works around). Instead each slice is built on its
# own with the native build system and the slices are stitched together by lipo.
ARCHS=()
ARCH_DESC="host"
if [ "${UNIVERSAL:-0}" = "1" ] || [ "${DIST:-0}" = "1" ]; then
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

# Stamp the version into the *bundled* Info.plist (the template in Resources/
# stays generic). CFBundleShortVersionString is the marketing version from the
# VERSION file; CFBundleVersion is the monotonic build number Sparkle compares
# to decide "is this newer?" — git's commit count gives a value that only ever
# increases, so there's no manual bookkeeping per release.
SHORT_VERSION="$(tr -d '[:space:]' < "$SCRIPT_DIR/VERSION")"
BUILD_NUMBER="$(git -C "$SCRIPT_DIR" rev-list --count HEAD 2>/dev/null || echo 1)"
plutil -replace CFBundleShortVersionString -string "$SHORT_VERSION" "$APP_BUNDLE/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP_BUNDLE/Contents/Info.plist"
echo "Version $SHORT_VERSION (build $BUILD_NUMBER)"

# Embed Sparkle.framework. This happens for *every* bundle, not just dist: the
# executable links Sparkle with an @executable_path/../Frameworks rpath (see
# Package.swift), so dyld can't launch the app unless the framework is here.
# The SPM binary artifact ships a single universal (arm64+x86_64) slice, so it
# drops in as-is for both host and universal app builds.
SPARKLE_FW="$SCRIPT_DIR/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
if [ ! -d "$SPARKLE_FW" ]; then
    echo "ERROR: Sparkle.framework not found at $SPARKLE_FW" >&2
    echo "       Run 'swift package resolve' (or any build) first." >&2
    exit 1
fi
echo "Embedding Sparkle.framework..."
mkdir -p "$APP_BUNDLE/Contents/Frameworks"
rm -rf "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
# -a preserves the framework's symlinks (Versions/Current) and exec bits.
cp -a "$SPARKLE_FW" "$APP_BUNDLE/Contents/Frameworks/"

chmod +x "$APP_BUNDLE/Contents/MacOS/$PRODUCT"

SIGN_IDENTITY="Natify Self-Signed"

# Pick the signing identity and hardened-runtime policy.
#   - DIST=1: stable identity, NO hardened runtime. The "Natify Self-Signed"
#     identity lives only in this keychain; combined with the hardened runtime
#     (--options runtime) macOS rejects the launch on any other Mac with
#     "Launchd job spawn failed" (RBS error 5 / POSIX 111). Dropping the
#     hardened runtime lets the (untrusted) self-signed signature launch
#     elsewhere once quarantine is cleared, while keeping a *stable* identity —
#     so the Accessibility (TCC) grant, which is keyed to that identity,
#     survives Sparkle updates instead of breaking every release.
#   - local dev: stable identity WITH hardened runtime (unchanged).
#   - no identity: ad-hoc fallback (changes every build → re-grant each rebuild).
HAVE_IDENTITY=0
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$SIGN_IDENTITY"; then
    HAVE_IDENTITY=1
fi

if [ "${DIST:-0}" = "1" ]; then
    if [ "$HAVE_IDENTITY" != "1" ]; then
        echo "ERROR: DIST=1 needs the stable '$SIGN_IDENTITY' identity, which" >&2
        echo "       isn't in this keychain. Run ./create-signing-cert.sh once." >&2
        echo "       (A stable identity is what keeps the Accessibility grant" >&2
        echo "       alive across auto-updates; an ad-hoc dist build would force" >&2
        echo "       every user to re-grant after each update.)" >&2
        exit 1
    fi
    SIGN_ID="$SIGN_IDENTITY"
    RUNTIME_OPT=""
    echo "Signing for distribution: $SIGN_IDENTITY (no hardened runtime)"
elif [ "$HAVE_IDENTITY" = "1" ]; then
    SIGN_ID="$SIGN_IDENTITY"
    RUNTIME_OPT="--options runtime"
    echo "Signing with stable identity: $SIGN_IDENTITY"
else
    SIGN_ID="-"
    RUNTIME_OPT=""
    echo "WARNING: '$SIGN_IDENTITY' not found — falling back to ad-hoc signature."
    echo "         Ad-hoc signatures change every build, so macOS will re-prompt for"
    echo "         Accessibility access after each rebuild. Run ./create-signing-cert.sh"
    echo "         once to create a stable identity and keep the grant across rebuilds."
fi

# Sign inside-out: every nested Mach-O before its container, container last.
# `--deep` is avoided (Apple discourages it and it doesn't reliably reach
# Sparkle's XPC services). Sparkle's helpers carry their own entitlements, so
# --preserve-metadata=entitlements keeps them when re-signing with our identity.
FW="$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
sign_sparkle_part() {
    codesign --force --preserve-metadata=entitlements $RUNTIME_OPT --sign "$SIGN_ID" "$1"
}
echo "Signing Sparkle.framework (inside-out)..."
sign_sparkle_part "$FW/Versions/B/XPCServices/Installer.xpc"
sign_sparkle_part "$FW/Versions/B/XPCServices/Downloader.xpc"
sign_sparkle_part "$FW/Versions/B/Autoupdate"
sign_sparkle_part "$FW/Versions/B/Updater.app"
sign_sparkle_part "$FW"

echo "Signing $PRODUCT.app..."
codesign --force $RUNTIME_OPT --sign "$SIGN_ID" "$APP_BUNDLE"

echo ""
echo "Done: $APP_BUNDLE"
echo ""
echo "To run: open \"$APP_BUNDLE\""

if [ "${DIST:-0}" = "1" ]; then
    # Two artifacts for a release:
    #   - Natify-<version>.zip  → the archive the Sparkle appcast points at
    #     (Sparkle's preferred format; ditto preserves symlinks + resource forks
    #     and enables binary delta updates between versions).
    #   - Natify.dmg            → the drag-to-Applications installer for the
    #     first-time manual install (before the app can update itself).
    ARTIFACTS_DIR="$BUILD_DIR/dist"
    mkdir -p "$ARTIFACTS_DIR"
    ZIP="$ARTIFACTS_DIR/$PRODUCT-$SHORT_VERSION.zip"
    echo "Packaging $ZIP for the appcast..."
    rm -f "$ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP"

    # Package as a drag-to-Applications DMG, the conventional macOS installer. A
    # DMG is an HFS+ image, so unlike a plain zip it preserves the executable bit
    # on Contents/MacOS/Natify — the "Launchd job spawn failed" (RBS error 5 /
    # POSIX 111) failure from a stripped exec bit can't happen. (Quarantine still
    # applies on download, because the app is self-signed, not notarized.)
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
    DMG="$ARTIFACTS_DIR/$PRODUCT.dmg"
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
    echo "Distribution build ready:"
    echo "    $ZIP   (Sparkle appcast asset)"
    echo "    $DMG   (first-time installer)"
    echo ""
    echo "Cut a release with ./release.sh, or by hand:"
    echo "    1. Run generate_appcast on $ARTIFACTS_DIR to sign + build appcast.xml."
    echo "    2. gh release create v$SHORT_VERSION with the zip, deltas, appcast.xml, dmg."
    echo ""
    echo "First-time install on another Mac:"
    echo "    open Natify.dmg                          # then drag Natify onto Applications"
    echo "    xattr -cr /Applications/Natify.app       # clears the download quarantine"
    echo "    open /Applications/Natify.app"
    echo ""
    echo "Then grant Accessibility access manually in System Settings."
fi
