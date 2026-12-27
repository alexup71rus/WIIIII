#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
args=(-c release --arch arm64 --arch x86_64)
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)"
app="dist/WIIIII.app"
mkdir -p dist
stage="$(mktemp -d .build/bundle.XXXXXX)"
trap 'rm -rf "$stage"' EXIT
contents="$stage/WIIIII.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$stage/AppIcon.iconset"
cp "$bin/WIIIII" "$contents/MacOS/"
cp Info.plist "$contents/"
cp -R Sources/WIIIII/Resources "$contents/Resources/"
swift scripts/icon.swift "$stage/AppIcon.iconset"
iconutil -c icns "$stage/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
codesign --force --sign - "$stage/WIIIII.app"
codesign --verify --strict "$stage/WIIIII.app"
if [[ -e "$app" ]]; then mv "$app" "$stage/previous.app"; fi
mv "$stage/WIIIII.app" "$app"
echo "$PWD/$app"
