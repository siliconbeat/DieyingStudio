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
"$batch" create "$tmp/Burst.dieying" "$samples/sample-1.heic" "$samples/sample-1.heic" "$samples/sample-4.heic"
"$batch" cull "$tmp/Burst.dieying" --level strict > "$tmp/cull.json"
[[ "$(plutil -extract preview raw "$tmp/cull.json")" == true ]]
[[ "$(plutil -extract changedPages raw "$tmp/cull.json")" == 1 ]]
[[ "$(plutil -extract groups.0.keep raw "$tmp/cull.json")" == 1 ]]
"$batch" cull "$tmp/Burst.dieying" --keep 2 --output "$tmp/Picks.dieying" > "$tmp/picks.json"
[[ "$(plutil -extract selectedPages.0 raw "$tmp/picks.json")" == 2 ]]
"$batch" inspect "$tmp/Burst.dieying" > "$tmp/unchanged.json"
[[ "$(plutil -extract pages.0.selected raw "$tmp/unchanged.json")" == true ]]
"$batch" match "$sourceBook" --assets 1,2,3 --strength 80 --reference 1 --output "$tmp/Set.dieying" > "$tmp/tones.json"
[[ "$(plutil -extract changedSlots raw "$tmp/tones.json")" == 2 ]]
[[ "$(plutil -extract adjustments.0.shift.ev raw "$tmp/tones.json")" == 0 ]]
"$batch" suggest "$tmp/Set.dieying" --assets 1,2,4 --ratio 3:4 --hero 1 --pick all --output "$tmp/Options.dieying" > "$tmp/montage.json"
[[ "$(plutil -extract suggestions.0.ratio raw "$tmp/montage.json")" == 3:4 ]]
[[ "$(plutil -extract newPages.0 raw "$tmp/montage.json")" == 2 ]]
"$batch" export "$tmp/Options.dieying" "$tmp/out" --scope current --edge 480 > "$tmp/publish.json"
[[ "$(plutil -extract audit.collages raw "$tmp/publish.json")" == 1 ]]
[[ "$(plutil -extract audit.withGPS raw "$tmp/publish.json")" == 0 ]]
"$batch" suggest "$tmp/Burst.dieying" > "$tmp/auto.json"
[[ "$(plutil -extract chosenAssets.0 raw "$tmp/auto.json") $(plutil -extract chosenAssets.1 raw "$tmp/auto.json")" == "1 3" || "$(plutil -extract chosenAssets.0 raw "$tmp/auto.json") $(plutil -extract chosenAssets.1 raw "$tmp/auto.json")" == "3 1" ]]
if grep -E 'Originals|sample-[0-9]|Latitude|Longitude|\.heic|/Users/' "$tmp/cull.json" "$tmp/auto.json"; then exit 1; fi
for input in 'cull --level invalid' 'cull --keep 1,2' 'match --assets 2,2' 'match --strength 101' 'match --reference 3 --assets 1,2' 'suggest --assets 1' 'suggest --count 10' 'suggest --ratio invalid' 'suggest --hero 3 --assets 1,2' 'suggest --pick 0'; do
  op="${input%% *}"
  flags="${input#* }"
  if "$batch" "$op" "$tmp/Burst.dieying" ${=flags} --output "$tmp/Invalid.dieying" 2>/dev/null; then exit 1; fi
done
[[ ! -e "$tmp/Invalid.dieying" ]]
if "$batch" match "$sourceBook" --output "$book" 2>/dev/null; then exit 1; fi
echo 'PASS Smart CLI · non-destructive culling, color match, layout ranking and validation'
echo 'PASS CLI · create, inspect, compose, proof, dry run, export, error handling'
