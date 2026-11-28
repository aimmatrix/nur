#!/usr/bin/env bash
# Builds build/Nur.app (release) from the Swift package. Signs it with the "Nur Local Signing" identity when it
# exists (scripts/make-signing-identity.sh), so macOS keeps the Accessibility grant across rebuilds; otherwise ad-hoc.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SCRATCH="${NUR_SCRATCH:-.build-app}"
CONFIG="${NUR_CONFIG:-release}"
FINAL="$ROOT/build/Nur.app"
# Assemble + sign outside iCloud/File Provider folders (they add Finder xattrs that codesign rejects).
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/nur-app.XXXXXX")"
APP="$STAGE/Nur.app"
trap 'rm -rf "$STAGE"' EXIT
VERSION="${NUR_VERSION:-0.1.0}"

echo "▸ swift build -c $CONFIG --product NurApp"
swift build -c "$CONFIG" --scratch-path "$SCRATCH" --product NurApp
BIN_DIR="$(swift build -c "$CONFIG" --scratch-path "$SCRATCH" --show-bin-path)"

echo "▸ assembling Nur.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/NurApp" "$APP/Contents/MacOS/Nur"

# SwiftPM resource bundles (if any module adds resources later).
shopt -s nullglob
for b in "$BIN_DIR"/*.bundle; do cp -R "$b" "$APP/Contents/Resources/"; done
shopt -u nullglob

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>dev.deendevelopers.nur</string>
    <key>CFBundleName</key><string>Nur</string>
    <key>CFBundleDisplayName</key><string>Nur</string>
    <key>CFBundleExecutable</key><string>Nur</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M)</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>LSApplicationCategoryType</key><string>public.app-category.lifestyle</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSLocationWhenInUseUsageDescription</key><string>Nur uses your location to calculate accurate prayer times and the Qibla direction, and to check nearby restaurants.</string>
    <key>NSLocationUsageDescription</key><string>Nur uses your location to calculate accurate prayer times and the Qibla direction.</string>
    <key>NSMicrophoneUsageDescription</key><string>Nur listens while you hold the microphone button or after you double-tap Option, so you can ask questions by voice.</string>
    <key>NSSpeechRecognitionUsageDescription</key><string>Nur turns your spoken question into text so it can answer you.</string>
    <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP/Contents/PkgInfo"

SIGN_ID="${NUR_SIGN_IDENTITY:-Nur Local Signing}"
xattr -cr "$APP"
if [[ "$SIGN_ID" != "-" ]] && security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGN_ID\""; then
  echo "▸ codesign with \"$SIGN_ID\" (stable: the Accessibility grant survives rebuilds)"
  codesign --force --deep --sign "$SIGN_ID" "$APP"
else
  echo "▸ ad-hoc codesign (run scripts/make-signing-identity.sh once so permissions survive rebuilds)"
  codesign --force --deep --sign - "$APP"
fi
codesign --verify --deep "$APP"

mkdir -p "$ROOT/build"
rm -rf "$FINAL"
ditto --noextattr --noqtn "$APP" "$FINAL"
codesign --verify --deep "$FINAL" 2>/dev/null || echo "  (note: signature check on the copy failed; run the staged copy if launch is refused)"
echo "✓ Built $FINAL"
