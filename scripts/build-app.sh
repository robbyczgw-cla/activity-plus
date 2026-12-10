#!/bin/zsh
# Builds dist/Activity+.app (release, ad-hoc signed) and optionally launches it.
#   scripts/build-app.sh              native build (fast local dev)
#   scripts/build-app.sh --universal  universal build (arm64 + x86_64) with lipo check
#   scripts/build-app.sh --run        build, quit the running copy, launch
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

UNIVERSAL=0
RUN=0
for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=1 ;;
    --run) RUN=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

ARCH_FLAGS=()
if [[ "$UNIVERSAL" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c release "${ARCH_FLAGS[@]}" --product ActivityPlus
swift build -c release "${ARCH_FLAGS[@]}" --product aplus
swift build -c release "${ARCH_FLAGS[@]}" --product ActivityPlusHelper
swift build -c release "${ARCH_FLAGS[@]}" --product ActivityPlusWidgets
BIN="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

APP="dist/Activity+.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ActivityPlus" "$APP/Contents/MacOS/"
cp "$BIN/aplus" "$APP/Contents/Resources/"
# Privileged helper, registered on demand through SMAppService (Settings → General).
cp "$BIN/ActivityPlusHelper" "$APP/Contents/MacOS/"
mkdir -p "$APP/Contents/Library/LaunchDaemons"
cp Resources/LaunchDaemons/at.hifiteam.activityplus.helper.plist "$APP/Contents/Library/LaunchDaemons/"
cp Resources/Info.plist "$APP/Contents/"
# Test builds get their own identity, so they never collide with the installed app: no shared settings, privacy
# answers, notifications or helper registration. release.sh sets RELEASE_BUILD=1 and keeps the real one.
if [[ "${RELEASE_BUILD:-}" != "1" ]]; then
  /usr/libexec/PlistBuddy -c "Set CFBundleIdentifier at.hifiteam.activityplus.dev" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add CFBundleDisplayName string Activity+ Dev" "$APP/Contents/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Set CFBundleDisplayName Activity+ Dev" "$APP/Contents/Info.plist"
fi
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Translations: the string catalog compiles to <lang>.lproj/Localizable.strings(dict) next to the app's resources.
[[ -f Resources/Localizable.xcstrings ]] && xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$APP/Contents/Resources" >/dev/null
# Sparkle ships as a binary framework; the executable finds it through @executable_path/../Frameworks.
mkdir -p "$APP/Contents/Frameworks"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$APP/Contents/Frameworks/Sparkle.framework"
# Desktop / Notification Center widgets: a WidgetKit app extension with its own Info.plist (versions follow
# the app's), the app's translations and the App Intents metadata for its configuration.
APPEX="$APP/Contents/PlugIns/ActivityPlusWidgets.appex"
mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
cp "$BIN/ActivityPlusWidgets" "$APPEX/Contents/MacOS/"
cp Resources/Widgets/Info.plist "$APPEX/Contents/"
for key in CFBundleShortVersionString CFBundleVersion; do
  /usr/libexec/PlistBuddy -c "Set $key $(/usr/libexec/PlistBuddy -c "Print $key" Resources/Info.plist)" "$APPEX/Contents/Info.plist"
done
plutil -replace CFBundleLocalizations -json "$(plutil -extract CFBundleLocalizations json -o - Resources/Info.plist)" "$APPEX/Contents/Info.plist"
# An extension's id must start with its app's id, so test builds use the .dev one here too.
[[ "${RELEASE_BUILD:-}" != "1" ]] && /usr/libexec/PlistBuddy -c "Set CFBundleIdentifier at.hifiteam.activityplus.dev.widgets" "$APPEX/Contents/Info.plist"
[[ -f Resources/Localizable.xcstrings ]] && xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$APPEX/Contents/Resources" >/dev/null
scripts/widget-metadata.sh "$BIN" "$APPEX/Contents/Resources"
# SIGN_IDENTITY="Apple Development" signs with your team instead of ad hoc: only then does macOS let the app
# and the widget share the App Group container, so use it to try the widgets locally.
SIGN="${SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN" --timestamp=none --entitlements Resources/Widgets/ActivityPlusWidgets.entitlements "$APPEX"
codesign --force --sign "$SIGN" --timestamp=none --identifier at.hifiteam.activityplus.helper "$APP/Contents/MacOS/ActivityPlusHelper"
if [[ "$SIGN" == "-" ]]; then
  codesign --force --sign - --timestamp=none "$APP"
else
  codesign --force --sign "$SIGN" --timestamp=none --entitlements Resources/ActivityPlus.entitlements "$APP"
fi
if [[ "$UNIVERSAL" == "1" ]]; then
  for binary in \
    "$APP/Contents/MacOS/ActivityPlus" \
    "$APP/Contents/Resources/aplus" \
    "$APP/Contents/MacOS/ActivityPlusHelper" \
    "$APPEX/Contents/MacOS/ActivityPlusWidgets" \
    "$APP/Contents/Frameworks/Sparkle.framework/Sparkle"; do
    archs="$(lipo -archs "$binary")"
    if [[ " $archs " != *" arm64 "* || " $archs " != *" x86_64 "* ]]; then
      echo "✗ Expected universal (arm64 + x86_64) binary, got '$archs': $binary" >&2
      exit 1
    fi
  done
  echo "Verified universal (arm64 + x86_64) binaries in $APP"
fi
echo "Built $APP"

if [[ "$RUN" == "1" ]]; then
  # Only the copy in dist/, never the installed app.
  pkill -f "^$PWD/dist/Activity\+\.app/Contents/MacOS/ActivityPlus" 2>/dev/null || true
  sleep 0.5
  open "$APP"
fi
