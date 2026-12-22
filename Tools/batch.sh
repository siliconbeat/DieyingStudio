#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
out="${1:-$PWD/build}"
mkdir -p "$out"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$out/cache" -O -whole-module-optimization Sources/Dieying/{Model,Disk,Engine,Color,Lettering,Proof,Metadata}.swift Tools/{Batch,Command,Plan}.swift -o "$out/DieyingBatch"
