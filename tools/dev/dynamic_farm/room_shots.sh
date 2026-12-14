#!/usr/bin/env bash
# C-834 (SEN-C-764, the indoor style test): the six fixed review pictures of the farmhouse, its kitchen and the
# Washington Square Travel Post in one command, drawn by room_shots.gd (see its header: the synthetic saves, the
# cameras, the stopped clock):
#
#   tools/dev/dynamic_farm/room_shots.sh <new empty dir> [more Godot options]
#
# Writes cottage_1_entry.png, kitchen_1_stove.png, cottage_2_whole.png, kitchen_2_range.png, post_1_entry.png,
# post_2_whole.png and shots.json into the directory and prints each picture's SHA-256; two runs on the same build,
# machine and renderer give the same files. Needs an imported project and a window (Forward Mobile, the phones'
# renderer: Metal on macOS, Vulkan elsewhere; on mac-mini put gui-run in front, SEN-C-766#18, and a private HOME after
# it: gui-run env HOME=... bash ...). Extra options go to Godot after the fixed ones (e.g. --headless: the same rooms
# and cameras, shots.json without pictures). No server, no sign-in: SENSEN_OFFLINE=1. Exit 0 only when Godot reported
# every picture and printed no script error.
set -uo pipefail
out=${1:?usage: room_shots.sh <new empty dir> [Godot options]}
shift
mkdir -p "$out" || exit 1
out=$(cd "$out" && pwd -P)
if [[ -n $(ls -A "$out") ]]; then
  echo "room_shots: $out is not empty" >&2
  exit 2
fi
cd "$(dirname "$0")/../../.." || exit 1
GODOT_BIN=${GODOT_BIN:-$(command -v godot || true)}
if [[ -z $GODOT_BIN ]]; then
  echo "room_shots: no godot on PATH (set GODOT_BIN)" >&2
  exit 1
fi
export SENSEN_OFFLINE=1 SENSEN_LANGUAGE=en
log=$(mktemp)
trap 'rm -f "$log"' EXIT
"$GODOT_BIN" --path . --rendering-method mobile "$@" \
  --script res://tools/dev/dynamic_farm/room_shots.gd -- "$out" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
# Godot exits 0 after a script's parse error; the summary line and the files are the result.
if grep -q "SCRIPT ERROR" "$log" || ! grep -q "^STYLE_SHOTS ok " "$log"; then
  echo "room_shots: FAILED (Godot exit $status)" >&2
  exit 1
fi
names=(cottage_1_entry kitchen_1_stove cottage_2_whole kitchen_2_range post_1_entry post_2_whole)
headless=0
for arg in "$@"; do [[ $arg == --headless ]] && headless=1; done
if [[ $headless == 0 ]]; then
  for name in "${names[@]}"; do
    if [[ ! -s $out/$name.png ]]; then
      echo "room_shots: $name.png missing" >&2
      exit 1
    fi
  done
  (cd "$out" && shasum -a 256 "${names[@]/%/.png}")
fi
exit "$status"
