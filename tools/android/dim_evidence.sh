#!/usr/bin/env bash
# C-451: one full export of the screen as it is now, for a dimmed (or a normal) dynamic farm screen (C-450).
# Read-only on the phone: no pm clear, no force-stop, no input. Steps and how to read it: docs/plans/C-451.md.
#
#   tools/android/dim_evidence.sh [--serial SERIAL] [--package PACKAGE] dark|bright NEW_OUTPUT_DIRECTORY
#
# Writes into the new directory: sf.txt (dumpsys SurfaceFlinger), window.txt (dumpsys window windows),
# activity.txt (dumpsys activity activities), screen.png, presentation.txt (every DYNAMIC_MAP_PRESENTATION line
# in logcat.txt), logcat.txt (the game process's logcat; the whole buffer when no game process is found or
# logcat --pid fails, C-452), device.txt (model, Android, package version, time, which logcat) and sf_check.txt
# (tools/android/sf_dim_check.py on sf.txt).
# The serial is --serial, else the Run's device (run_serial.sh), else adb's only device. adb uses
# ANDROID_ADB_SERVER_PORT when it is set; in a Cardigan Run (CARDIGAN_DEVICE_SERIAL or CARDIGAN_EMULATOR_SERIAL set)
# it must be set and not 5037, else the script stops before any adb call (C-452, same rule as crash_repro.sh).
set -euo pipefail
fail() { echo "dim evidence: $*" >&2; exit 1; }
usage='usage: dim_evidence.sh [--serial SERIAL] [--package PACKAGE] dark|bright NEW_OUTPUT_DIRECTORY'
here=$(cd "$(dirname "$0")" && pwd)
serial= package=com.gensen.mapfarm.internal
while (($#)); do
    case $1 in
        --serial) (($# >= 2)) || fail "$usage"; serial=$2; shift 2 ;;
        --package) (($# >= 2)) || fail "$usage"; package=$2; shift 2 ;;
        *) break ;;
    esac
done
(($# == 2)) || fail "$usage"
label=$1 out=$2
[[ $label == dark || $label == bright ]] || fail "$usage"
[[ ! -e $out && ! -L $out ]] || fail 'output directory must be new'
# Project machine rule: a Run never uses the default adb server (5037). Outside a Run nothing changes.
if [[ -n ${CARDIGAN_DEVICE_SERIAL:-}${CARDIGAN_EMULATOR_SERIAL:-} ]]; then
    port=${ANDROID_ADB_SERVER_PORT:-}
    [[ $port =~ ^[0-9]+$ && $port != 5037 ]] ||
        fail "in a Cardigan Run ANDROID_ADB_SERVER_PORT must be the Run's adb port, not '${port:-unset}' (never 5037)"
fi
if [[ -z $serial ]]; then
    # shellcheck source=tools/android/run_serial.sh
    source "$here/run_serial.sh"
    serial=$(run_serial)
fi
adb=(adb)
[[ -n $serial ]] && adb+=(-s "$serial")
"${adb[@]}" get-state >/dev/null || fail 'no device (adb get-state failed)'
mkdir -p "$out"
# The screen first and the layers right after it, before anything on the phone can change.
"${adb[@]}" exec-out screencap -p >"$out/screen.png"
"${adb[@]}" shell dumpsys SurfaceFlinger >"$out/sf.txt"
"${adb[@]}" shell dumpsys window windows >"$out/window.txt"
"${adb[@]}" shell dumpsys activity activities >"$out/activity.txt"
# Only the game's own lines, so other apps' logs on the phone do not end up on the card.
pid=$("${adb[@]}" shell pidof "$package" | tr -d '\r' | awk '{print $1}') || pid=
logcat="pid $pid"
if [[ -z $pid ]] || ! "${adb[@]}" logcat -d --pid="$pid" >"$out/logcat.txt"; then
    logcat=whole
    "${adb[@]}" logcat -d >"$out/logcat.txt"
fi
grep -F 'DYNAMIC_MAP_PRESENTATION' "$out/logcat.txt" >"$out/presentation.txt" || true
{
    echo "label: $label"
    echo "serial: $("${adb[@]}" get-serialno)"
    echo "model: $("${adb[@]}" shell getprop ro.product.model | tr -d '\r')"
    echo "device: $("${adb[@]}" shell getprop ro.product.device | tr -d '\r')"
    echo "android: $("${adb[@]}" shell getprop ro.build.version.release | tr -d '\r')"
    echo "build: $("${adb[@]}" shell getprop ro.build.display.id | tr -d '\r')"
    echo "package: $package"
    "${adb[@]}" shell dumpsys package "$package" | grep -E '^ +(versionName|versionCode)=' | sed 's/^ *//' || true
    echo "pid: $pid"
    echo "logcat: $logcat"
    # vivo keeps only errors by default (log.tag=E): without log.tag.godot=I the presentation lines are not in logcat.
    echo "log.tag: $("${adb[@]}" shell getprop log.tag | tr -d '\r') log.tag.godot: $("${adb[@]}" shell getprop log.tag.godot | tr -d '\r')"
    echo "time: $("${adb[@]}" shell date '+%Y-%m-%dT%H:%M:%S%z' | tr -d '\r')"
} >"$out/device.txt"
python3 "$here/sf_dim_check.py" --package "$package" "$out/sf.txt" >"$out/sf_check.txt" || true
lines=$(wc -l <"$out/presentation.txt" | tr -d ' ')
echo "dim evidence ($label): $out"
echo "  presentation lines: $lines"
[[ $logcat != whole ]] ||
    echo "  logcat.txt is the whole logcat, not only $package: it has other apps' logs, look through it before attaching it"
((lines > 0)) || echo '  no DYNAMIC_MAP_PRESENTATION in logcat: run `adb shell setprop log.tag.godot I`, then Home and back (docs/plans/C-451.md)'
cat "$out/sf_check.txt"
