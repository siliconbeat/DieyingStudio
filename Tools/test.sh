#!/bin/zsh
set -e
cd "$(dirname "$0")/.."
qa="${1:-$(mktemp -d)}"
mkdir -p "$qa"
swiftc -swift-version 5 -target $(uname -m)-apple-macosx14.0 -module-cache-path "$qa/cache" -O Sources/Dieying/{Model,Disk,Engine,Color,Lettering,Proof,Metadata,SampleArt,PhotoAnalysis,Similarity,ToneMatch,CollageAdvice}.swift Tools/{Verify,Fixtures,Plan,SmartTests}.swift -o "$qa/Verify"
"$qa/Verify" "$qa"
