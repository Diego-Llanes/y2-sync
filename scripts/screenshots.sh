#!/bin/bash
# Makes the readme pictures: light and dark, with a soft shadow, at most 1400 px wide.
# Usage: scripts/screenshots.sh [output folder]   (default: docs/images)
# Runs the app in --demo mode (made-up library, no player needed). Nothing is left behind.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "${1:-docs/images}"
out="$(cd "${1:-docs/images}" && pwd)"
names=(albums album artists songs add fixes found)
only="$(IFS=,; echo "${names[*]}")"

swift build -c release 2>&1 | tail -n 3
[ -x .build/release/Y2Sync ] || { echo "Build failed: .build/release/Y2Sync is missing" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for look in light dark; do
  .build/release/Y2Sync --demo --shots "$tmp/$look" --look "$look" --only "$only" --size 1180x780 --shadow --width 1400 >"$tmp/$look.log" 2>&1 &
  pid=$!
  for _ in $(seq 1 120); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
  if kill -0 "$pid" 2>/dev/null; then kill "$pid"; echo "Timed out making $look pictures" >&2; exit 1; fi
  wait "$pid" || { cat "$tmp/$look.log" >&2; echo "The app failed making $look pictures" >&2; exit 1; }
  if grep -q ^gray "$tmp/$look.log"; then echo "Another app was in front, so the window came out gray. Leave the Mac alone for a minute and run this again." >&2; exit 1; fi
  for n in "${names[@]}"; do
    [ -s "$tmp/$look/$n.png" ] || { echo "Missing picture: $n ($look)" >&2; exit 1; }
    mv "$tmp/$look/$n.png" "$out/$n-$look.png"
  done
done
echo "Wrote ${#names[@]} pictures x 2 looks to $out"
