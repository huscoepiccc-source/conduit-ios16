#!/usr/bin/env bash
# conduit-ios16: build an unsigned Release Conduit.app for iOS 16.4+ and
# package it as a TrollStore .tipa. Runs on any Mac with Xcode, xcodegen and
# ldid (brew install xcodegen ldid). The GitHub workflow
# (.github/workflows/trollstore-ipa.yml) runs this same script.
#
#   scripts/ios16/build_tipa.sh             # full: codemod check, generate, build, sign, package
#   scripts/ios16/build_tipa.sh --no-build  # sign + package an existing build only
#
# Output: build/Conduit-ios16-<version>-<build>-<commit>.tipa
#         build/xcodebuild.log, build/build-errors.txt (on failure)
# See docs/fork/构建与安装.md and docs/fork/工具链.md.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
BUILD_DIR="${BUILD_DIR:-$ROOT/build}"
DERIVED="$BUILD_DIR/DerivedData"
mkdir -p "$BUILD_DIR"

DO_BUILD=1
[ "${1:-}" = "--no-build" ] && DO_BUILD=0

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing tool: $1 ($2)"; exit 2; }; }
need python3 "Xcode command line tools"
need ldid "brew install ldid"

if [ "$DO_BUILD" = 1 ]; then
  need xcodebuild "install Xcode"
  need xcodegen "brew install xcodegen"
  xcodebuild -version

  echo "== codemod check"
  python3 scripts/ios16/codemod.py --check
  python3 scripts/ios16/appshortcuts_strings.py --check

  echo "== xcodegen"
  xcodegen generate

  echo "== xcodebuild (unsigned, Release, iphoneos)"
  set +e
  xcodebuild build \
    -project Conduit.xcodeproj \
    -scheme Conduit \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED" \
    -IDEBuildingContinueBuildingAfterErrors=YES \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGN_ENTITLEMENTS="" \
    PROVISIONING_PROFILE_SPECIFIER="" \
    DEVELOPMENT_TEAM="" \
    > "$BUILD_DIR/xcodebuild.log" 2>&1
  status=$?
  set -e
  grep -E "error:" "$BUILD_DIR/xcodebuild.log" | sed -E "s|$ROOT/||" | sort -u > "$BUILD_DIR/build-errors.txt" || true
  if [ $status -ne 0 ] || ! grep -q "BUILD SUCCEEDED" "$BUILD_DIR/xcodebuild.log"; then
    echo "BUILD FAILED: $(wc -l < "$BUILD_DIR/build-errors.txt") unique error lines in $BUILD_DIR/build-errors.txt"
    head -100 "$BUILD_DIR/build-errors.txt"
    exit 1
  fi
  echo "BUILD SUCCEEDED"
fi

echo "== fake-sign"
APP="$(find "$DERIVED/Build/Products/Release-iphoneos" -maxdepth 1 -name "Conduit.app" | head -1)"
[ -d "$APP" ] || { echo "Conduit.app not found under $DERIVED"; exit 1; }
STAGE="$BUILD_DIR/ipa"
rm -rf "$STAGE" && mkdir -p "$STAGE/Payload"
cp -R "$APP" "$STAGE/Payload/"
APP="$STAGE/Payload/Conduit.app"

python3 scripts/ios16/make_entitlements.py --out "$BUILD_DIR/entitlements"
rm -rf "$APP/Watch"   # no Watch app in this fork (D-003)

# Inner code first: frameworks, dylibs, extensions; the app last.
if [ -d "$APP/Frameworks" ]; then
  for fw in "$APP"/Frameworks/*.framework; do
    [ -d "$fw" ] || continue
    exe=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$fw/Info.plist" 2>/dev/null || basename "$fw" .framework)
    ldid -S "$fw/$exe"; echo "signed framework $(basename "$fw")"
  done
  for lib in "$APP"/Frameworks/*.dylib; do
    [ -f "$lib" ] || continue
    ldid -S "$lib"; echo "signed $(basename "$lib")"
  done
fi
for appex in "$APP"/PlugIns/*.appex; do
  [ -d "$appex" ] || continue
  name=$(basename "$appex" .appex)
  exe=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$appex/Info.plist")
  ents="$BUILD_DIR/entitlements/$name.plist"
  if [ -f "$ents" ]; then ldid -S"$ents" "$appex/$exe"; else ldid -S "$appex/$exe"; fi
  echo "signed extension $name"
done
ldid -S"$BUILD_DIR/entitlements/Conduit.plist" "$APP/Conduit"
echo "== app entitlements"
ldid -e "$APP/Conduit"

echo "== package"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Info.plist")
BUILDNUM=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Info.plist")
COMMIT=$(git rev-parse --short=7 HEAD 2>/dev/null || echo local)
OUT="$BUILD_DIR/Conduit-ios16-${VERSION}-${BUILDNUM}-${COMMIT}.tipa"
rm -f "$OUT"
(cd "$STAGE" && zip -qry "$OUT" Payload)
ls -lh "$OUT"
echo "TIPA=$OUT"
[ -n "${GITHUB_ENV:-}" ] && echo "TIPA=$OUT" >> "$GITHUB_ENV"
exit 0
