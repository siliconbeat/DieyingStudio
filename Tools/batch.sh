#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
out="${1:-$PWD/build}"
mkdir -p "$out"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$out/cache" -O -whole-module-optimization Sources/Dieying/{Model,Disk,Engine,Color,Lettering,Proof,Metadata,PhotoAnalysis,Similarity,ToneMatch,CollageAdvice}.swift Tools/{Batch,Command,Plan,SmartCommand}.swift -o "$out/DieyingBatch"
