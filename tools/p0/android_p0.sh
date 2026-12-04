#!/usr/bin/env bash
# P0 prototype on an Android emulator/device, isolated from the Journey app:
#   tools/p0/android_p0.sh [SERIAL]        (default emulator-5570; build + install + launch)
#   SKIP_BUILD=1 tools/p0/android_p0.sh    (reinstall the last APK)
#   ADB_PORT=5039 tools/p0/android_p0.sh 10AFAF162200319   (the vivo phone sits on the 5039 adb server;
#                                          5037 gets restarted by other sessions)
# Exports preset "Android" with package com.sensen.p0proto (export_presets.cfg is restored afterwards; Godot's import and
# export logs go to P0_LOG_DIR, default /tmp). The preset must exclude the on-demand part packs and the APK is read back
# without them (SEN-C-442, ON_DEMAND in tools/android/dynamic_farm_export.py); a refused APK is deleted.
# reverses tcp:3110 to the local P0 server (cd server && node --import tsx tools/p0_server.ts),
# drops the user://p0_boot marker so the app opens the P0 farm, then launches it.
# Godot runs from a copy whose editor settings keep the adb server up after the export (godot_keep_adb.sh, C-79),
# so the export does not drop emulators on a shared adb port.
set -euo pipefail
cd "$(dirname "$0")/../.."
# A Cardigan Run's own device when no serial is given (C-212; a SERIAL outside the Run is ignored, C-216),
# else the local default.
source tools/android/run_serial.sh
SERIAL="${1:-$(run_serial SERIAL)}"
SERIAL="${SERIAL:-emulator-5570}"
adb() { command adb ${ADB_PORT:+-P "$ADB_PORT"} "$@"; }
PKG=com.sensen.p0proto
APK=build/p0-debug.apk
LOGS="${P0_LOG_DIR:-/tmp}"
if [[ "${SKIP_BUILD:-0}" != 1 ]]; then
  GODOT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/p0_godot.XXXXXX")"
  cp export_presets.cfg "$GODOT_DIR/export_presets.cfg.bak"
  trap 'cp "$GODOT_DIR/export_presets.cfg.bak" export_presets.cfg; rm -rf "$GODOT_DIR"' EXIT
  source tools/p0/godot_keep_adb.sh
  p0_godot_keep_adb "${GODOT_BIN:-godot}" "$GODOT_DIR"
  python3 - <<'PY'
import re, sys
p = 'export_presets.cfg'; s = open(p).read()
i = s.index('name="Android"'); j = s.index('[preset.1]') if '[preset.1]' in s else len(s)
seg = s[i:j].replace('package/unique_name="com.sensen.journeypreview"', 'package/unique_name="com.sensen.p0proto"')
seg = re.sub(r'package/name="[^"]*"', 'package/name="P0 Proto"', seg)
# The on-demand part packs reach players as downloads only (SEN-C-429, SEN-C-442): the preset leaves them out.
sys.path.insert(0, 'tools/android'); import dynamic_farm_export as farm
excludes = re.search(r'^exclude_filter="([^"\n]*)"$', seg, re.M)
if not excludes or not set(farm.ON_DEMAND) <= set(excludes.group(1).split(',')):
    sys.exit('android_p0: the "Android" preset must exclude the on-demand packs'
             ' (tools/android/dynamic_farm_export.py exclude-presets)')
open(p, 'w').write(s[:i] + seg + s[j:])
PY
  mkdir -p build
  rm -f "$APK"
  "$P0_GODOT" --headless --path . --import > "$LOGS/p0_import.log" 2>&1 || true
  "$P0_GODOT" --headless --path . --export-debug "Android" "$APK" > "$LOGS/p0_export.log" 2>&1
  # Readback: no part pack, imported product or converted scene of one in the APK; a refused APK is not kept.
  python3 - "$APK" <<'PY' || { rm -f "$APK"; exit 1; }
import sys, zipfile
sys.path.insert(0, 'tools/android'); import dynamic_farm_export as farm
found = farm.on_demand_entries(zipfile.ZipFile(sys.argv[1]).namelist())
if found:
    sys.exit(f'android_p0: on-demand pack content in the APK: {len(found)} entries, e.g. {found[0]}')
PY
  cp "$GODOT_DIR/export_presets.cfg.bak" export_presets.cfg; rm -rf "$GODOT_DIR"
  trap - EXIT
fi
adb start-server > /dev/null 2>&1 || true
if adb -s "$SERIAL" shell dumpsys SurfaceFlinger 2>/dev/null | grep -m1 "GLES:" | grep -qi "swiftshader"; then
  echo "WARNING: $SERIAL renders in software (SwiftShader). Restart it with tools/p0/start_emulator.sh (-gpu host):" >&2
  echo "         slow space loads and a white, untextured avatar are emulator artefacts in this mode." >&2
fi
adb -s "$SERIAL" install -r "$APK"
adb -s "$SERIAL" reverse tcp:3110 tcp:3110
adb -s "$SERIAL" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1 || true
sleep 6
adb -s "$SERIAL" shell run-as "$PKG" mkdir -p files
adb -s "$SERIAL" shell run-as "$PKG" touch files/p0_boot
adb -s "$SERIAL" shell am force-stop "$PKG"
adb -s "$SERIAL" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
echo "P0 launched on $SERIAL ($PKG); server must be on host :3110"
