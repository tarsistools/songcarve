#!/bin/zsh
# Builds Songcarve.app (by Tarsis Tools) from a compiled Songcarve binary.
# Usage: bundle.sh /path/to/Songcarve [output.app]
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$SRC/.." && pwd)"
BIN="${1:?usage: bundle.sh /path/to/Songcarve [output.app]}"
APP="${2:-$ROOT/Songcarve.app}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Translations" "$APP/Contents/Resources/Legal" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/Songcarve"
chmod +x "$APP/Contents/MacOS/Songcarve"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Songcarve" 2>/dev/null || true
cp "$SRC/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -d "$SRC/Vendor/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" ]; then
  ditto "$SRC/Vendor/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
fi
cp "$SRC/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp -R "$SRC/Resources/Spleeter4Model.mlmodelc" "$APP/Contents/Resources/Spleeter4Model.mlmodelc"
cp "$SRC/Resources/Translations/"*.json "$APP/Contents/Resources/Translations/"
cp "$SRC/Resources/Legal/"*.md "$APP/Contents/Resources/Legal/"
printf 'APPL????' > "$APP/Contents/PkgInfo"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || codesign --force --deep --sign - "$APP"
echo "Built $APP"
