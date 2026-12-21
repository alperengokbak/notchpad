#!/bin/bash
# Builds Notchpad. Signs with your "Apple Development" certificate if you have one
# (so macOS keeps permissions between builds), otherwise signs ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
mkdir -p build
# SIGN_IDENTITY overrides the choice ("-" = ad hoc, used by scripts/release.sh).
IDENTITY=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development/{print $2; exit}')}
IDENTITY=${IDENTITY:--}
xcodebuild -project Notchpad.xcodeproj -scheme Notchpad -configuration "${CONFIG:-Debug}" \
  -derivedDataPath build CODE_SIGN_IDENTITY="$IDENTITY" build > build/xcodebuild.log 2>&1 \
  || { grep -E " error:" build/xcodebuild.log | head -20; echo "** BUILD FAILED ** (see build/xcodebuild.log)"; exit 1; }
grep -E "\*\* BUILD" build/xcodebuild.log | tail -1

# Security check: a Release build must not let other programs attach to it or load code into it.
if [ "${CONFIG:-Debug}" = Release ]; then
  APP=build/Build/Products/Release/Notchpad.app
  ENTITLEMENTS=$(codesign -d --entitlements - "$APP" 2>&1)
  FLAGS=$(codesign -dv "$APP" 2>&1 | sed -n 's/.*flags=\([^ ]*\).*/\1/p')
  if [[ "$ENTITLEMENTS" == *get-task-allow* ]]; then echo "STOP: the app has get-task-allow"; exit 1; fi
  if [[ "$ENTITLEMENTS" != *device.camera* ]]; then echo "STOP: the app's entitlements are missing"; exit 1; fi
  if [[ "$FLAGS" != *runtime* ]]; then echo "STOP: Hardened Runtime is not on ($FLAGS)"; exit 1; fi
fi
