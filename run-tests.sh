#!/bin/bash
# Runs the Swift Testing suite.
#
# On a Command Line Tools install (no full Xcode), `swift test` cannot find the
# bundled Swift Testing framework on its own: the Testing.framework and its
# lib_TestingInterop.dylib live under the CLT developer dir but aren't on the
# default search/rpath, and SIP strips DYLD_* env vars from the system test
# helper — so the runtime paths must be baked in as -rpath. We derive those
# dirs from `xcode-select -p` and only add the flags when they actually exist,
# so this is a harmless no-op on a machine where `swift test` already works.
#
# `--no-parallel`: several suites round-trip NSAttributedString through HTML/RTF
# (the pasteboard / list-marker tests). Those AppKit/WebKit text conversions are
# main-thread-affine and crash intermittently (SIGSEGV / uncaught NSException)
# when Swift Testing runs cases concurrently. Serial execution removes the race;
# the whole suite still finishes in well under a second.
set -e

DEV="$(xcode-select -p)"
FW="$DEV/Library/Developer/Frameworks"
LIB="$DEV/Library/Developer/usr/lib"

EXTRA=()
if [ -d "$FW/Testing.framework" ]; then
    EXTRA+=(-Xswiftc -F -Xswiftc "$FW" -Xlinker -F -Xlinker "$FW" -Xlinker -rpath -Xlinker "$FW")
fi
if [ -f "$LIB/lib_TestingInterop.dylib" ]; then
    EXTRA+=(-Xlinker -rpath -Xlinker "$LIB")
fi

exec swift test --no-parallel "${EXTRA[@]}" "$@"
