#!/usr/bin/env bash
# C-766 (SEN-C-764, the flat-toon style test): the four fixed review pictures in one command, drawn by
# style_shots.gd (see its header: the synthetic save, the cameras, the stopped clock):
#
#   tools/dev/dynamic_farm/style_shots.sh <new empty dir> [more Godot options]
#
# Writes farm_1_yard.png, farm_2_wide.png, pier_1_arrival.png, pier_2_bay.png and shots.json into the directory and
# prints each picture's SHA-256; two runs on the same build, machine and renderer give the same files. Needs an imported
# project and a window (Forward Mobile, the phones' renderer: Metal on macOS, Vulkan elsewhere). Extra options go to
# Godot after the fixed ones (e.g. --headless: the same scenes and cameras, shots.json without pictures). No server,
# no sign-in: SENSEN_OFFLINE=1. Exit 0 only when Godot reported every picture and printed no script error.
set -uo pipefail
out=${1:?usage: style_shots.sh <new empty dir> [Godot options]}
shift
mkdir -p "$out" || exit 1
out=$(cd "$out" && pwd -P)
if [[ -n $(ls -A "$out") ]]; then
  echo "style_shots: $out is not empty" >&2
  exit 2
fi
cd "$(dirname "$0")/../../.." || exit 1
GODOT_BIN=${GODOT_BIN:-$(command -v godot || true)}
if [[ -z $GODOT_BIN ]]; then
  echo "style_shots: no godot on PATH (set GODOT_BIN)" >&2
  exit 1
fi
export SENSEN_OFFLINE=1 SENSEN_LANGUAGE=en
log=$(mktemp)
trap 'rm -f "$log"' EXIT
"$GODOT_BIN" --path . --rendering-method mobile "$@" \
  --script res://tools/dev/dynamic_farm/style_shots.gd -- "$out" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
# Godot exits 0 after a script's parse error; the summary line and the files are the result.
if grep -q "SCRIPT ERROR" "$log" || ! grep -q "^STYLE_SHOTS ok " "$log"; then
  echo "style_shots: FAILED (Godot exit $status)" >&2
  exit 1
fi
headless=0
for arg in "$@"; do [[ $arg == --headless ]] && headless=1; done
if [[ $headless == 0 ]]; then
  for name in farm_1_yard farm_2_wide pier_1_arrival pier_2_bay; do
    if [[ ! -s $out/$name.png ]]; then
      echo "style_shots: $name.png missing" >&2
      exit 1
    fi
  done
  (cd "$out" && shasum -a 256 farm_1_yard.png farm_2_wide.png pier_1_arrival.png pier_2_bay.png)
fi
exit "$status"
