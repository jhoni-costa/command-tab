#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release "$@"
binary_dir="$(swift build -c release --show-bin-path "$@")"
app="$PWD/dist/Command Tab.app"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 644 Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
install -m 755 "$binary_dir/CommandTab" "$app/Contents/MacOS/CommandTab"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign "${COMMAND_TAB_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
