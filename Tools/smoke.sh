#!/bin/zsh
# Run the shipping helper against the synthetic inputs created by test.sh.
set -eu
cd "$(dirname "$0")/.."
batch="${1:-$PWD/build/叠映.app/Contents/Helpers/DieyingBatch}"
samples="${2:?Pass a Fixtures directory from Tools/test.sh as argument 2}"
[[ -x "$batch" && -d "$samples" ]] || { echo 'Missing helper or fixtures' >&2; exit 2; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
sourceBook="$tmp/Source.dieying"
book="$tmp/Story.dieying"
"$batch" create "$sourceBook" "$samples"
"$batch" inspect "$sourceBook" > "$tmp/assets.json"
[[ "$(plutil -extract assets.0.gps raw "$tmp/assets.json")" == "true" ]]
"$batch" compose "$sourceBook" Examples/story.json "$book"
if "$batch" compose "$sourceBook" Examples/story.json "$book" 2>/dev/null; then exit 1; fi
"$batch" compose "$book" Examples/adjust.json "$tmp/Revision.dieying"
"$batch" inspect "$tmp/Revision.dieying" --details > "$tmp/changes.json"
[[ "$(plutil -extract pages.0.slots.1.grade.highlights raw "$tmp/changes.json")" == -33 ]]
[[ "$(plutil -extract pages.1.slots.0.grade.vibrance raw "$tmp/changes.json")" == 8 ]]
"$batch" inspect "$book" --details > "$tmp/base.json"
[[ "$(plutil -extract pages.0.slots.1.grade.highlights raw "$tmp/base.json")" == -26 ]]
"$batch" proof "$book" "$tmp/proof" pages
"$batch" proof "$book" "$tmp/proof" assets
"$batch" export "$book" "$tmp/dry" --scope 3,1 --dry-run > "$tmp/plan.json"
[[ ! -e "$tmp/dry" ]]
[[ "$(plutil -extract audit.withGPS raw "$tmp/plan.json")" == 0 ]]
[[ "$(plutil -extract pages.0 raw "$tmp/plan.json")" == 3 ]]
"$batch" export "$book" "$tmp/out" --scope all --edge 640 > "$tmp/social.json"
"$batch" export "$book" "$tmp/out" --scope all --edge 640 --format heic --metadata original > "$tmp/original.json"
"$batch" export "$book" "$tmp/out" --scope all --edge 640 --format png --metadata clean --p3 > "$tmp/clean.json"
for type in social original clean; do
  [[ "$(plutil -extract verified raw "$tmp/$type.json")" == true ]]
done
[[ "$(plutil -extract audit.withGPS raw "$tmp/original.json")" == 1 ]]
[[ "$(plutil -extract audit.withCapture raw "$tmp/clean.json")" == 0 ]]
[[ "$(plutil -extract metadata raw "$tmp/social.json")" == social ]]
for opt in '--scope 0' '--scope 1,1' '--metadata invalid' '--edge 99999' '--format unknown'; do
  if "$batch" export "$book" "$tmp/bad" ${=opt} 2>/dev/null; then exit 1; fi
done
[[ ! -e "$tmp/bad" ]]
echo 'PASS CLI · create, inspect, compose, proof, dry run, export, error handling'
