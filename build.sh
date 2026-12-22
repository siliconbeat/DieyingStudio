#!/bin/zsh
set -eu
cd "$(dirname "$0")"
out="${1:-$PWD/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/叠映.app"
mkdir -p "$app/Contents/"{MacOS,Resources,Helpers}
cp Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
swift -module-cache-path "$tmp/cache" Tools/Icon.swift "$tmp/AppIcon.iconset"
iconutil --convert icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$tmp/cache" -O -whole-module-optimization Sources/Dieying/*.swift -o "$app/Contents/MacOS/Dieying"
./Tools/batch.sh "$tmp"
mv "$tmp/DieyingBatch" "$app/Contents/Helpers/DieyingBatch"
codesign --force --sign - --timestamp=none "$app/Contents/Helpers/DieyingBatch"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$out/叠映.app" ]]; then
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$out/叠映.app/Contents/Info.plist")" == "io.github.siliconbeat.dieying.studio" ]] || exit 2
  mv "$out/叠映.app" "$tmp/old.app"
fi
mv "$app" "$out/"
echo "已生成 $out/叠映.app"
