#!/usr/bin/env bash
# Builds the image the GitHub test job uses: starcraft:game plus the bots and map test-linux.sh needs.
# It contains StarCraft and other people's bots, so only push it to a private package.
set -euo pipefail
tag=${1:?usage: make-test-image.sh <image tag>}
scbw=${SCBW_DIR:-$HOME/.scbw}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/scbw/maps/replays" "$tmp/scbw/maps/sscai"
cp "$scbw/maps/sscai/(2)Benzene.scx" "$tmp/scbw/maps/sscai/"
cp -r "$scbw/bwapi-data" "$tmp/scbw/"
for bot in "Martin Rooijackers" "Andrew Smith" "Iron bot" NiteKatT BananaBrain; do
  mkdir -p "$tmp/scbw/bots/$bot/read"
  cp -r "$scbw/bots/$bot/AI" "$scbw/bots/$bot/BWAPI.dll" "$tmp/scbw/bots/$bot/"
done
chmod -R a+rX "$tmp"
docker build -t "$tag" -f - "$tmp" <<<$'FROM starcraft:game\nCOPY scbw /scbw'
