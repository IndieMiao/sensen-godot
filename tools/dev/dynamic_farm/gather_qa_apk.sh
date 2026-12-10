#!/usr/bin/env bash
# Emulator QA package for one's own parcel on the device save (C-60 outer gathering).
# One ABI, signed with a throwaway debug key made here, package com.sensen.dynamicfarm.gatherqa,
# main scene tools/dev/dynamic_farm/own_parcel_qa.tscn. No map, Mapbox, plugin, account or server:
# Net stays off (online_qa) and both Journey URLs point at a closed local port. Never deliver it.
#
#   [GATHER_QA_ABI=x86_64|arm64-v8a] tools/dev/dynamic_farm/gather_qa_apk.sh NEW_OUTPUT_DIR [PARCEL] [IMPORTED_CHECKOUT]
#
# PARCEL is an r4 fixture name (default p-3139010; with GATHER_QA_ENTRY=yard a fixtures/yard/ one). IMPORTED_CHECKOUT, a checkout of the same
# commit already imported headless, lends its .godot cache so the import only checks changes.
# GATHER_QA_ABI follows the emulator image; by default it is the host's own architecture
# (x86_64 on x86_64 hosts such as cardigan-ci, arm64-v8a on Apple silicon such as mac-mini).
# GATHER_QA_WET_SOIL=1 turns on the development switch that draws tilled soil wet (C-138).
# GATHER_QA_REDUCED_MOTION=1 (C-211) starts the QA entry with the design's 减少动效 on (UiMotion.reduced, as the player's
# Settings › Reduce motion does since C-678; for that run only, nothing saved).
# GATHER_QA_TIME_SCALE=0.2 (C-211) runs the QA entry in slow motion (Engine.time_scale) for frame-by-frame recordings.
# GATHER_QA_ENTRY=trade (C-149) makes the main scene tools/dev/dynamic_farm/trade_loop_qa.tscn instead, package
# com.sensen.dynamicfarm.tradeqa: a stand-in for the map opening the Washington Square room and the parcel on one save.
# GATHER_QA_ENTRY=level (C-152): tools/dev/dynamic_farm/level_loop_qa.tscn, package com.sensen.dynamicfarm.levelqa: the same
# stand-in, its save starting with Lv2's price and Lv3's one Timber short, for Scott's farm upgrade.
# GATHER_QA_ENTRY=board (C-191): tools/dev/dynamic_farm/board_loop_qa.tscn, package com.sensen.dynamicfarm.boardqa: the same
# stand-in, its save starting with 3 carrots, 2 eggs and a carrot and an egg request on the Request Board.
# GATHER_QA_ENTRY=catch (C-237): tools/dev/dynamic_farm/catch_loop_qa.tscn, package com.sensen.dynamicfarm.catchqa: the same
# stand-in, its save a farm that fishes and cooks (5 each, the last just now) with fish and dishes in the bag and a fish and
# a dish request on the Request Board.
# GATHER_QA_ENTRY=aid (C-197): tools/dev/dynamic_farm/aid_loop_qa.tscn, package com.sensen.dynamicfarm.aidqa: the same
# stand-in, its save starting broke (the hoe and 3 eggs) for Jasmine's seed aid, with a carrot and an egg request.
# GATHER_QA_ENTRY=pen (C-182): tools/dev/dynamic_farm/pen_loop_qa.tscn, package com.sensen.dynamicfarm.penqa: the same
# stand-in, its save one request and one level short of the sheep pen's blueprint, with the coins and materials after.
# GATHER_QA_ENTRY=book (C-228): tools/dev/dynamic_farm/book_loop_qa.tscn, package com.sensen.dynamicfarm.bookqa: the parcel
# straight away, its save starting cleared with the cottage, coop, well and barn blueprints (the barn short of Stone).
# GATHER_QA_ENTRY=arrange (C-229): tools/dev/dynamic_farm/arrange_loop_qa.tscn, package com.sensen.dynamicfarm.arrangeqa: the
# book's entry with the cottage, coop, sheep pen and well blueprints, the pen's materials, carrots and Wild Herbs (level 3).
# GATHER_QA_ENTRY=kitchen (C-224): tools/dev/dynamic_farm/kitchen_loop_qa.tscn, package com.sensen.dynamicfarm.kitchenqa: the
# parcel with the cottage standing and what Carrot Cake, Herbal Tea and Cabbage Stew take; GATHER_QA_COOK_AUTOPLAY=0.0
# (0 sharp … 1 sloppy) has the cooking rounds play themselves for a recording (sensen/dev/cook_autoplay, debug only).
# GATHER_QA_ENTRY=upgrades (SEN-C-225): tools/dev/dynamic_farm/kitchen_upgrade_loop_qa.tscn, package
# com.sensen.dynamicfarm.kitchenupqa: the trading loop's stand-in map (Washington Square, Enter my farm) with the kitchen
# entry's parcel at Lv3 with the coins, Timber and Stone for the three kitchen upgrades and Lv4–5 (100 coins short until ten
# eggs are sold), and a rack and a wing dish's food.
# GATHER_QA_ENTRY=kitchenbuilt (SEN-C-271): tools/dev/dynamic_farm/kitchen_built_loop_qa.tscn, package
# com.sensen.dynamicfarm.kitchenbuiltqa: the upgrades entry with the three kitchen upgrades built and two dishes in the
# warming cabinet, for the cottage's opening shot and the cabinet's push-in.
# GATHER_QA_ENTRY=yard (C-253): tools/dev/dynamic_farm/yard_loop_qa.tscn, package com.sensen.dynamicfarm.yardqa: PARCEL from
# tests/dynamic_farm/fixtures/yard/ (default p-0178001, 711 PACIFIC AVE), its yard uncleared with the cottage, level 3,
# and the coop and sheep pen blueprints with the pen's materials: where the placement preview starts on a crowded yard.
# GATHER_QA_ENTRY=sway (C-141): tools/dev/dynamic_farm/crop_sway_qa.tscn, package com.sensen.dynamicfarm.swayqa: the core
# planted full of carrots, the player walked round it with crop sway switched off and on. GATHER_QA_SWAY_MODE picks the
# run baked into the build: measure (default; frame rates, release export), baseline (no carrots, release), split
# (C-265: the measure field's GPU time split between the crop layers, release), options (C-267: the GPU-load options
# measured one after another, release), scene_split (C-269: the GPU time without one part of the rest of the scene at
# a time, release), record (frames for the review video, debug export so run-as can pull them),
# shots (C-208: stills to compare two builds, debug) or option_shots (C-267: a still per GPU-load option, debug).
# GATHER_QA_ENTRY=pizza (C-438): tools/dev/dynamic_farm/pizzeria_loop_qa.tscn, package com.sensen.dynamicfarm.pizzaqa: a
# stand-in for the map's North Beach Pizzeria Go, its save at farm Lv2 (the pizzaiolo's greeting and Work, the door back).
# GATHER_QA_ENTRY=pizzatrays (SEN-C-449): tools/dev/dynamic_farm/pizza_trays_qa.tscn, package com.sensen.dynamicfarm.pizzatraysqa:
# one key straight into the pizza shift on a stand-in whose bell brings an order asking for 11 trays (the rules' most).
# GATHER_QA_ENTRY=icons (SEN-C-681): tools/dev/dynamic_farm/icons_681_qa.tscn, package com.sensen.dynamicfarm.iconsqa: the
# kitchen entry with a bag of every SEN-C-680 icon (egg, milk, wool, the ten seeds and their crops, dishes); with
# user://icons_681_friends on the device, Washington Square's people drawer with one person in each friend state.
# GATHER_QA_ENTRY=settings (SEN-C-677): tools/dev/dynamic_farm/settings_page_qa.tscn, package com.sensen.dynamicfarm.settingsqa:
# the dynamic farm's profile, signed in with a stand-in account in memory (no server), for Settings' v3 page.
# GATHER_QA_SWAY_HITCH_MS=100 (C-269) bakes in the sway QA's `hitch_ms`: every measured frame that long is logged as it happens.
# GATHER_QA_SWAY_VSYNC=0 (C-269) bakes in `vsync` false: the sway QA renders uncapped, so a phase's GPU time is not
# stretched by the device lowering the GPU clock to the capped frame rate.
# On macOS the copied editor is re-signed ad hoc (the copy's signature is otherwise invalid and
# the system kills it) and templates default to ~/Library/Application Support/Godot.
# Staging is a disposable copy under $TMPDIR (committed sources at HEAD); nothing in the
# checkout, the editor settings or ~/.android is touched.
set -euo pipefail
fail() { echo "gather QA APK: $*" >&2; exit 1; }
(($# >= 1)) || fail 'usage: gather_qa_apk.sh NEW_OUTPUT_DIR [PARCEL] [IMPORTED_CHECKOUT]'
fixtures=tests/dynamic_farm/fixtures/r4 default_parcel=p-3139010
[[ ${GATHER_QA_ENTRY:-parcel} != yard ]] || fixtures=tests/dynamic_farm/fixtures/yard default_parcel=p-0178001
out=$1 parcel=${2:-$default_parcel} cache=${3:-}
[[ $out == /* && ! -e $out ]] || fail 'output directory must be a new absolute path'
[[ $parcel =~ ^p-[A-Za-z0-9*-]+$ ]] || fail "parcel must be a fixture name in $fixtures"
root=$(cd "$(dirname "$0")/../../.." && pwd)
cd "$root"
[[ -f $fixtures/$parcel.json ]] || fail "no fixture $parcel in $fixtures"
os=$(uname -s)
case $(uname -m) in arm64 | aarch64) host_abi=arm64-v8a ;; *) host_abi=x86_64 ;; esac
abi=${GATHER_QA_ABI:-$host_abi}
case ${GATHER_QA_ENTRY:-parcel} in
parcel) entry=own_parcel_qa qa_id=gatherqa qa_ver=gather-qa qa_name='Gather QA' qa_dir=DynamicFarmGatherQa ;;
trade) entry=trade_loop_qa qa_id=tradeqa qa_ver=trade-qa qa_name='Trade QA' qa_dir=DynamicFarmTradeQa ;;
level) entry=level_loop_qa qa_id=levelqa qa_ver=level-qa qa_name='Level QA' qa_dir=DynamicFarmLevelQa ;;
board) entry=board_loop_qa qa_id=boardqa qa_ver=board-qa qa_name='Board QA' qa_dir=DynamicFarmBoardQa ;;
aid) entry=aid_loop_qa qa_id=aidqa qa_ver=aid-qa qa_name='Aid QA' qa_dir=DynamicFarmAidQa ;;
catch) entry=catch_loop_qa qa_id=catchqa qa_ver=catch-qa qa_name='Catch QA' qa_dir=DynamicFarmCatchQa ;;
pen) entry=pen_loop_qa qa_id=penqa qa_ver=pen-qa qa_name='Pen QA' qa_dir=DynamicFarmPenQa ;;
book) entry=book_loop_qa qa_id=bookqa qa_ver=book-qa qa_name='Book QA' qa_dir=DynamicFarmBookQa ;;
arrange) entry=arrange_loop_qa qa_id=arrangeqa qa_ver=arrange-qa qa_name='Arrange QA' qa_dir=DynamicFarmArrangeQa ;;
kitchen) entry=kitchen_loop_qa qa_id=kitchenqa qa_ver=kitchen-qa qa_name='Kitchen QA' qa_dir=DynamicFarmKitchenQa ;;
upgrades) entry=kitchen_upgrade_loop_qa qa_id=kitchenupqa qa_ver=kitchen-up-qa qa_name='Kitchen Upgrade QA' qa_dir=DynamicFarmKitchenUpQa ;;
kitchenbuilt) entry=kitchen_built_loop_qa qa_id=kitchenbuiltqa qa_ver=kitchen-built-qa qa_name='Kitchen Built QA' qa_dir=DynamicFarmKitchenBuiltQa ;;
yard) entry=yard_loop_qa qa_id=yardqa qa_ver=yard-qa qa_name='Yard QA' qa_dir=DynamicFarmYardQa ;;
sway) entry=crop_sway_qa qa_id=swayqa qa_ver=sway-qa qa_name='Sway QA' qa_dir=DynamicFarmSwayQa ;;
pizza) entry=pizzeria_loop_qa qa_id=pizzaqa qa_ver=pizza-qa qa_name='Pizza QA' qa_dir=DynamicFarmPizzaQa ;;
pizzatrays) entry=pizza_trays_qa qa_id=pizzatraysqa qa_ver=pizza-trays-qa qa_name='Pizza Trays QA' qa_dir=DynamicFarmPizzaTraysQa ;;
icons) entry=icons_681_qa qa_id=iconsqa qa_ver=icons-qa qa_name='Icons QA' qa_dir=DynamicFarmIconsQa ;;
settings) entry=settings_page_qa qa_id=settingsqa qa_ver=settings-qa qa_name='Settings QA' qa_dir=DynamicFarmSettingsQa ;;
*) fail 'GATHER_QA_ENTRY must be parcel, trade, level, board, catch, aid, pen, book, arrange, kitchen, upgrades, kitchenbuilt, yard, sway, pizza, pizzatrays, icons or settings' ;;
esac
sway_mode=${GATHER_QA_SWAY_MODE:-measure}
case $sway_mode in measure | baseline | split | options | scene_split | record | shots | option_shots) ;; *) fail 'GATHER_QA_SWAY_MODE must be measure, baseline, split, options, scene_split, record, shots or option_shots' ;; esac
# Only the sway's frame-rate runs use the release template; everything else stays a debug export.
export_mode=--export-debug
[[ $entry != crop_sway_qa || $sway_mode == record || $sway_mode == shots || $sway_mode == option_shots ]] || export_mode=--export-release
case $abi in
x86_64) x86_64=true arm64=false ;;
arm64-v8a) x86_64=false arm64=true ;;
*) fail 'GATHER_QA_ABI must be x86_64 or arm64-v8a' ;;
esac
godot=$(command -v "${GODOT_BIN:-godot}") || fail 'Godot required'
[[ $("$godot" --version) == 4.7.2.stable.* ]] || fail 'Godot 4.7.2 stable required'
sdk=${ANDROID_HOME:?Android SDK required}
java=${JAVA_HOME:?JDK required}
if [[ $os == Darwin ]]; then
    templates=${GODOT_TEMPLATES_DIR:-$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable}
else
    templates=${GODOT_TEMPLATES_DIR:-$HOME/.local/share/godot/export_templates/4.7.2.stable}
fi
[[ -r $templates/android_debug.apk ]] || fail 'missing 4.7.2.stable android_debug.apk template'
rev=$(git rev-parse HEAD)
work=$(mktemp -d "${TMPDIR:?private TMPDIR required}/gather-qa.XXXXXX")
trap 'rm -rf "$work"' EXIT
p=$work/project editor=$work/editor home=$work/home
mkdir -p "$p" "$editor/editor_data/export_templates" "$home"
git archive "$rev" -- project.godot icon.svg icon.svg.import assets modules scenes addons \
    tools/dev/dynamic_farm tests/dynamic_farm/fixtures/r4 tests/dynamic_farm/fixtures/yard | tar -xf - -C "$p"
if [[ -n $cache ]]; then
    [[ -d $cache/.godot/imported ]] || fail 'IMPORTED_CHECKOUT has no .godot/imported'
    cp -a "$cache/.godot" "$p/.godot"
    rm -f "$p/.godot/export_credentials.cfg"
fi
python3 -I - "$p/project.godot" "$fixtures/$parcel" "${GATHER_QA_WET_SOIL:-}" "$entry" "$qa_dir" "$sway_mode" "${GATHER_QA_REDUCED_MOTION:-}" "${GATHER_QA_TIME_SCALE:-}" "${GATHER_QA_COOK_AUTOPLAY:-}" "${GATHER_QA_SWAY_HITCH_MS:-}" "${GATHER_QA_SWAY_VSYNC:-}" <<'PY'
import re, sys
from pathlib import Path
path, parcel, wet, entry, qa_dir, sway_mode = Path(sys.argv[1]), sys.argv[2], sys.argv[3] == '1', sys.argv[4], sys.argv[5], sys.argv[6]
reduced = sys.argv[7] == '1'
scale = sys.argv[8]
autoplay = sys.argv[9]
hitch = sys.argv[10]
vsync = sys.argv[11]
if scale and not re.fullmatch(r'(0\.[0-9]+|1(\.0+)?)', scale): sys.exit('gather QA APK: GATHER_QA_TIME_SCALE must be in (0, 1]')
if autoplay and not re.fullmatch(r'(0(\.[0-9]+)?|1(\.0+)?)', autoplay): sys.exit('gather QA APK: GATHER_QA_COOK_AUTOPLAY must be in [0, 1]')
if vsync not in ('', '0', '1'): sys.exit('gather QA APK: GATHER_QA_SWAY_VSYNC must be 0 or 1')
if hitch and not re.fullmatch(r'[1-9][0-9]{0,3}', hitch): sys.exit('gather QA APK: GATHER_QA_SWAY_HITCH_MS must be whole milliseconds, 1 to 9999')
text = path.read_text()
def one(pattern, repl):
    global text
    text, n = re.subn(pattern, repl, text, flags=re.M)
    if n != 1: sys.exit('gather QA APK: unexpected project setting ' + pattern)
one(r'^run/main_scene="[^"]+"$', f'run/main_scene="res://tools/dev/dynamic_farm/{entry}.tscn"')
one(r'^\[application\]$', f'[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="{qa_dir}"')
one(r'^\[sensen\]$', '[sensen]\nnetwork/online_qa=true\ndynamic_farm/local_farm_save=true\n'
    f'dynamic_farm/qa_parcel="res://{parcel}.json"'
    + ('\ndynamic_farm/preview_wet_soil=true' if wet else '') + ('\ndev/reduced_motion=true' if reduced else '') + (f'\ndev/time_scale={scale}' if scale else '')
    + (f'\ndynamic_farm/crop_sway_qa_mode="{sway_mode}"' if entry == 'crop_sway_qa' else '')
    + (f'\ndynamic_farm/crop_sway_qa_hitch_ms={hitch}.0' if entry == 'crop_sway_qa' and hitch else '')
    + (f'\ndynamic_farm/crop_sway_qa_vsync={"true" if vsync == "1" else "false"}' if entry == 'crop_sway_qa' and vsync else '')
    + (f'\ndev/cook_autoplay={autoplay}' if autoplay else ''))
for key in ('network/base_url', 'network/mobile_base_url'):
    one(rf'^{key}="[^"]+"$', f'{key}="http://127.0.0.1:9"')
path.write_text(text)
PY
# Not runnable (C-210): an editor with a runnable Android preset polls `adb devices`, which starts the
# shared adb server under this staging HOME (wrong keys, devices unauthorized) whenever it is down.
cat > "$p/export_presets.cfg" <<CFG
[preset.0]

name="Android QA"
platform="Android"
runnable=false
advanced_options=false
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter="assets/farm/data/*.json,assets/p0/*.json,assets/dynamic_farm/*.json,assets/avatar/*.json,modules/dynamic_farm/map/config.json,tests/dynamic_farm/fixtures/r4/*.json,tests/dynamic_farm/fixtures/yard/*.json,assets/localization/*.json,assets/ui/fonts/*.txt"
exclude_filter="addons/gdUnit4/*,assets/avatar/source/*.fbx"
export_path=""
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
seed=0
encrypt_pck=false
encrypt_directory=false
script_export_mode=2

[preset.0.options]

custom_template/debug=""
custom_template/release=""
gradle_build/use_gradle_build=false
architectures/armeabi-v7a=false
architectures/arm64-v8a=$arm64
architectures/x86=false
architectures/x86_64=$x86_64
version/code=1
version/name="$qa_ver"
package/unique_name="com.sensen.dynamicfarm.$qa_id"
package/name="$qa_name"
package/signed=true
package/retain_data_on_uninstall=false
screen/immersive_mode=true
permissions/internet=false
CFG
PATH="$java/bin:$PATH" keytool -genkeypair -keystore "$work/qa.keystore" -alias gatherqa -storepass android -keypass android \
    -dname CN=GatherQA -keyalg RSA -keysize 2048 -validity 30 >/dev/null 2>&1 || fail 'keytool failed'
# Portable editor: its own settings, never the account's.
cp "$(python3 -c 'import os,sys;print(os.path.realpath(sys.argv[1]))' "$godot")" "$editor/Godot"
[[ $os != Darwin ]] || codesign --force --sign - "$editor/Godot" >/dev/null 2>&1 || fail 'codesign of the editor copy failed'
touch "$editor/._sc_"
ln -s "$templates" "$editor/editor_data/export_templates/4.7.2.stable"
cat > "$editor/editor_data/editor_settings-4.7.tres" <<TRES
[gd_resource type="EditorSettings" format=3]

[resource]
export/android/android_sdk_path = "$sdk"
export/android/java_sdk_path = "$java"
export/android/shutdown_adb_on_exit = false
TRES
run() {
    env -i "PATH=$java/bin:$PATH" "HOME=$home" "TMPDIR=$work" LANG=en_US.UTF-8 "ANDROID_HOME=$sdk" \
        "JAVA_HOME=$java" "ANDROID_ADB_SERVER_PORT=${ANDROID_ADB_SERVER_PORT:-5137}" \
        GODOT_ANDROID_KEYSTORE_DEBUG_PATH="$work/qa.keystore" GODOT_ANDROID_KEYSTORE_DEBUG_USER=gatherqa \
        GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD=android GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$work/qa.keystore" \
        GODOT_ANDROID_KEYSTORE_RELEASE_USER=gatherqa GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=android \
        "$editor/Godot" --headless --path "$p" "$@" >>"$work/editor.log" 2>&1
}
run --import || { tail -20 "$work/editor.log" >&2; fail 'import failed'; }
run "$export_mode" "Android QA" "$work/gather-qa.apk" || { tail -30 "$work/editor.log" >&2; fail 'export failed'; }
grep -q 'SCRIPT ERROR' "$work/editor.log" && { grep 'SCRIPT ERROR' -A2 "$work/editor.log" >&2; fail 'script errors'; }
mkdir "$out"
mv "$work/gather-qa.apk" "$out/"
printf '%s\n' "$rev" > "$out/source-commit.txt"
if command -v sha256sum >/dev/null; then sha=(sha256sum); else sha=(shasum -a 256); fi
(cd "$out" && "${sha[@]}" gather-qa.apk > gather-qa.apk.sha256)
echo "gather QA APK: ABI $abi" >&2
cat "$out/gather-qa.apk.sha256"
