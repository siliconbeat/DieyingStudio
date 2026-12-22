#!/bin/zsh
# Requires a macOS graphical login session. All data is synthetic and disposable.
set -eu
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
swiftc -swift-version 5 -DSTUDIO_TEST -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
  -module-cache-path "$dir/cache" -whole-module-optimization Sources/Dieying/*.swift \
  Tools/{Fixtures,ReviewTests}.swift -o "$dir/ReviewTests"
"$dir/ReviewTests" "$dir"
