#!/usr/bin/env bash
# C-787 (SEN-C-764, the character style test): the dressing room's four fixed review pictures in one command, drawn by
# dressing_shots.gd (see its header: the default look, the room's framings, the stopped clock):
#
#   tools/dev/dynamic_farm/dressing_shots.sh <new empty dir> [more Godot options]
#
# Writes dress_1_full.png (the whole figure, 1080×2400), dress_2_head.png (head and hair), dress_3_top.png (the top),
# dress_4_feet.png (the lower legs and shoes; the three 1080×1080) and shots.json into the directory and prints each
# picture's SHA-256; two runs on the same build, machine and renderer give the same files. Needs an imported project and
# a window (Forward Mobile, the phones' renderer: Metal on macOS, Vulkan elsewhere; on mac-mini put gui-run in front,
# SEN-C-766#18, and a private HOME after it: gui-run env HOME=... bash ...). Extra options go to Godot after the fixed
# ones (e.g. --headless: the same scene and cameras, shots.json without pictures). No server, no sign-in:
# SENSEN_OFFLINE=1. Exit 0 only when Godot reported every picture and printed no script error.
set -uo pipefail
out=${1:?usage: dressing_shots.sh <new empty dir> [Godot options]}
shift
mkdir -p "$out" || exit 1
out=$(cd "$out" && pwd -P)
if [[ -n $(ls -A "$out") ]]; then
  echo "dressing_shots: $out is not empty" >&2
  exit 2
fi
cd "$(dirname "$0")/../../.." || exit 1
GODOT_BIN=${GODOT_BIN:-$(command -v godot || true)}
if [[ -z $GODOT_BIN ]]; then
  echo "dressing_shots: no godot on PATH (set GODOT_BIN)" >&2
  exit 1
fi
export SENSEN_OFFLINE=1 SENSEN_LANGUAGE=en
log=$(mktemp)
trap 'rm -f "$log"' EXIT
"$GODOT_BIN" --path . --rendering-method mobile "$@" \
  --script res://tools/dev/dynamic_farm/dressing_shots.gd -- "$out" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
# Godot exits 0 after a script's parse error; the summary line and the files are the result.
if grep -q "SCRIPT ERROR" "$log" || ! grep -q "^STYLE_SHOTS ok " "$log"; then
  echo "dressing_shots: FAILED (Godot exit $status)" >&2
  exit 1
fi
headless=0
for arg in "$@"; do [[ $arg == --headless ]] && headless=1; done
if [[ $headless == 0 ]]; then
  for name in dress_1_full dress_2_head dress_3_top dress_4_feet; do
    if [[ ! -s $out/$name.png ]]; then
      echo "dressing_shots: $name.png missing" >&2
      exit 1
    fi
  done
  (cd "$out" && shasum -a 256 dress_1_full.png dress_2_head.png dress_3_top.png dress_4_feet.png)
fi
exit "$status"
