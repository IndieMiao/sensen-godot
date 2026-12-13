#!/usr/bin/env bash
# Cardigan: non-store unsigned APK only. No device, signing, upload or publish command.
set -euo pipefail
umask 077
fail() { echo "worker APK: $*" >&2; exit 1; }
usage='usage: build_worker_apk.sh [--dynamic-farm | --dynamic-farm-internal APPROVED_TARGET | --dynamic-farm-local-qa LOCAL_QA_TARGET | --dynamic-farm-release] [--load-trace] [--qa-outfit SLOT=PART,...] NEW_OUTPUT_DIRECTORY'
variant=android target= load_trace= qa_outfit= local_qa=
case ${1:-} in
    --dynamic-farm) variant=dynamic-farm; shift ;;
    # Internal test package only: Journey at an approved isolated test service (C-39).
    --dynamic-farm-internal) (($# >= 2)) || fail "$usage"; variant=dynamic-farm-internal target=$2; shift 2 ;;
    # SEN-C-758: the internal package at a QA server on the test machine itself (http://127.0.0.1:<port>/v1 through
    # adb reverse, or the emulator's http://10.0.2.2:<port>/v1), with x86_64 beside arm64-v8a for the x86_64 emulators.
    --dynamic-farm-local-qa)
        (($# >= 2)) || fail "$usage"
        variant=dynamic-farm-internal target=$2 local_qa=1
        shift 2
        ;;
    # Invite-only release package (C-98): the preview's package, Journey fixed to the production service.
    --dynamic-farm-release) variant=dynamic-farm-release; shift ;;
esac
# C-421: the runtime load trace (modules/debug/load_trace.gd), for the preview and internal packages only.
if [[ ${1:-} == --load-trace ]]; then
    [[ $variant == dynamic-farm || $variant == dynamic-farm-internal ]] ||
        fail 'the load trace is for the dynamic farm preview or internal package only'
    load_trace=1
    shift
fi
# SEN-C-430: a tester's outfit of on-demand pack parts (AvatarService.QA_OUTFIT_SETTING), for the preview and internal
# packages only; dynamic_farm_export.staged_project checks the spec.
if [[ ${1:-} == --qa-outfit ]]; then
    [[ $variant == dynamic-farm || $variant == dynamic-farm-internal ]] ||
        fail 'the QA outfit is for the dynamic farm preview or internal package only'
    (($# >= 2)) || fail "$usage"
    qa_outfit=$2
    shift 2
fi
[[ $# == 1 ]] || fail "$usage"
[[ $1 == /* ]] || fail 'output directory must be an absolute path'
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
if [[ $local_qa ]]; then
    # Refuse anything but a local QA server address before any staging, tool or network use.
    python3 -B "$root/tools/android/dynamic_farm_export.py" check-local-target "$target" || exit 1
elif [[ $variant == dynamic-farm-internal ]]; then
    # Refuse an unapproved target before any staging, tool or network use.
    python3 -B "$root/tools/android/dynamic_farm_export.py" check-target "$target" || exit 1
fi
[[ ! -e "$1" && ! -L "$1" ]] || fail 'output directory must be new'
# The Run's own adb port when the host assigns one (C-212), else the workers' shared 5137. Never 5037.
adb_port=${ANDROID_ADB_SERVER_PORT:-5137}
[[ $adb_port =~ ^[1-9][0-9]{3,4}$ ]] && ((adb_port <= 65535 && adb_port != 5037)) ||
    fail 'ANDROID_ADB_SERVER_PORT must be a private adb port (1000..65535, not 5037)'
sdk=${ANDROID_HOME:?shared Android SDK required}
java=${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}
bt=${ANDROID_BUILD_TOOLS:-$sdk/build-tools/36.1.0}
[[ -x "$bt/zipalign" && -x "$bt/aapt" && -x "$java/bin/java" ]] || fail 'Android build-tools and JDK required'
templates=${GODOT_TEMPLATES_DIR:-$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable}
[[ -r "$templates/android_source.zip" ]] || fail 'missing approved 4.7.2.stable android_source.zip'
templates=$(cd "$templates" && pwd)
# Inspect names only; never unpack a template carrying local signing credentials.
python3 "$root/tools/android/check_export_inputs.py" template "$templates/android_source.zip"
# Only a platform-supplied file outside source control. Never search for a token.
public_file=${CARDIGAN_MAPBOX_PUBLIC_FILE:-}
[[ $public_file == /* && -f $public_file && -r $public_file && ! -L $public_file ]] ||
    fail 'missing worker-readable managed file: CARDIGAN_MAPBOX_PUBLIC_FILE (res://mapbox_token.txt)'
# C-517: the managed import / Gradle cache (build_cache.py; CARDIGAN_APK_BUILD_CACHE=off builds cold).
# Every Run of the build account can write that directory and its manifests are written by the writer, so an entry
# proves integrity, not origin; the readback does not check dex or imported content (C-517 V-1860). The release
# package, signed and delivered to players, therefore never reads or writes it: always a cold build, no override.
if [[ $variant == dynamic-farm-release ]]; then
    export CARDIGAN_APK_BUILD_CACHE=off
fi
cache_tool=(python3 -B "$root/tools/android/build_cache.py")
cache_root=$("${cache_tool[@]}" root)
cache_dirs=()
if [[ $cache_root != off ]] && ! mkdir -p "$cache_root"; then
    echo 'worker APK: build cache: cannot create its directory; building cold' >&2
    cache_root=off
    export CARDIGAN_APK_BUILD_CACHE=off
fi
[[ $cache_root == off ]] || cache_dirs=("$cache_root")
# Reject the checkout (including alternative paths to it) and other Git worktrees.
for dir in "$(dirname "$public_file")" "${TMPDIR:?private TMPDIR required}" "$(dirname "$1")" \
    ${cache_dirs[@]+"${cache_dirs[@]}"}; do
    [[ -d $dir ]] || fail 'existing parent directory required'
    if git -C "$(cd "$dir" && pwd -P)" rev-parse --git-dir >/dev/null 2>&1; then
        fail 'runtime input, staging and output must be outside any repository'
    fi
done
godot=$(command -v "${GODOT_BIN:-godot}") || fail 'Godot required'
[[ $("$godot" --version) == 4.7.2.stable.* ]] || fail 'Godot 4.7.2 stable required'
rev=$(git rev-parse HEAD)
# Use immutable source. Do not copy the checkout, .godot/export_credentials.cfg,
# android/build, ~/.android, existing editor settings, or Gradle signing properties.
# tools/app_icon/android: farm-dev's P0 launcher icon, used by the dynamic farm packages (C-142).
project_files=(project.godot export_presets.cfg icon.svg icon.svg.import assets modules scenes addons native tools/android
    tools/app_icon/android)
git ls-tree -rz --name-only "$rev" -- "${project_files[@]}" | python3 "$root/tools/android/check_export_inputs.py" tracked
work=$(mktemp -d "${TMPDIR:?private TMPDIR required}/worker-apk.XXXXXX")
trap 'rm -rf "$work"' EXIT
# Seconds per step, kept next to the APK in build-cache.json (C-517). Bash 3.2 has no EPOCHREALTIME.
clock() { python3 -c 'import time; print(f"{time.time():.3f}")'; }
step_started=$(clock) timings=
step() {
    local now
    now=$(clock)
    timings+="$1 $(python3 -c 'import sys; print(f"{float(sys.argv[2]) - float(sys.argv[1]):.1f}")' "$step_started" "$now")"$'\n'
    step_started=$now
}
p=$work/project; home=$work/home; editor=$work/editor; data=$editor/editor_data
mkdir -p "$p" "$home" "$data/export_templates" "$work/tmp"
git archive "$rev" -- "${project_files[@]}" | tar -xf - -C "$p"
python3 - "$public_file" "$p/mapbox_token.txt" <<'PY'
from pathlib import Path
import re, sys
pk = Path(sys.argv[1]).read_bytes().strip()
if not re.fullmatch(rb'pk\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+', pk):
    sys.exit('worker APK: expected a public Mapbox pk token')
Path(sys.argv[2]).write_bytes(pk + b'\n')
PY
step stage
if [[ $variant == dynamic-farm* ]]; then
    # SEN-C-749: the Android preset's versionCode goes in too (the client's x-df-version; the readback checks it).
    (cd "$p/tools/android" && python3 -B - "$p/project.godot" "$target" "$variant" "$load_trace" "$qa_outfit" "$local_qa" \
        "$p/export_presets.cfg" <<'PYPROJECT'
from pathlib import Path
import sys
from dynamic_farm_export import android_version, staged_project
p = Path(sys.argv[1])
p.write_text(staged_project(p.read_text(), sys.argv[2] or None, sys.argv[3] == 'dynamic-farm-release', sys.argv[4] == '1',
                            sys.argv[5] or None, sys.argv[6] == '1', android_version(Path(sys.argv[7]).read_text())[1]))
PYPROJECT
    )
fi
apk_tool=(python3 -B "$p/tools/android/worker_apk.py" --variant "$variant" --presets "$p/export_presets.cfg")
[[ ! $local_qa ]] || apk_tool+=(--local-qa)
"${apk_tool[@]}" generate "$work/unsigned.cfg"
mv "$work/unsigned.cfg" "$p/export_presets.cfg"
# Portable Godot: no access needed to an account's existing editor or signing settings.
bin=$(python3 -c 'import os,sys;print(os.path.realpath(sys.argv[1]))' "$godot")
if [[ $(uname -s) == Darwin && $bin == *.app/Contents/MacOS/* ]]; then
    # A detached Mach-O loses the signed Info.plist and macOS kills it (137).
    bundle=${bin%/Contents/MacOS/*}
    ditto "$bundle" "$editor/Godot.app"
    portable="$editor/Godot.app/Contents/MacOS/${bin##*/}"
else
    portable="$editor/Godot"; cp "$bin" "$portable"
fi
touch "$editor/._sc_"
ln -s "$templates" "$data/export_templates/4.7.2.stable"
# The import inputs of exactly this staged project (C-517): another key never restores.
import_key=$("${cache_tool[@]}" import-key --repo "$root" --rev "$rev" --project "$p" --godot "$portable" \
    --driver "$root/tools/android/build_worker_apk.sh" --driver "$root/tools/android/build_cache.py" "${project_files[@]}")
import_cache=$("${cache_tool[@]}" restore "$import_key" "$p/.godot/imported")
[[ $cache_root != off ]] || import_cache=off
step import_restore
python3 - "$data/editor_settings-4.7.tres" "$sdk" "$java" <<'PY'
import json, sys
from pathlib import Path
Path(sys.argv[1]).write_text('[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
    + 'export/android/android_sdk_path = ' + json.dumps(sys.argv[2]) + '\n'
    + 'export/android/java_sdk_path = ' + json.dumps(sys.argv[3]) + '\n'
    + 'export/android/shutdown_adb_on_exit = false\n')
PY
clean=(env -i "PATH=$java/bin:$PATH" "HOME=$home" "CFFIXED_USER_HOME=$home" "TMPDIR=$work/tmp" LANG=en_US.UTF-8
    "ANDROID_HOME=$sdk" "ANDROID_SDK_ROOT=$sdk" "JAVA_HOME=$java" "GODOT_TEMPLATES_DIR=$templates"
    "ANDROID_USER_HOME=$home/.android" "GRADLE_USER_HOME=$home/.gradle" 'GRADLE_OPTS=-Dorg.gradle.daemon=false'
    "JAVA_TOOL_OPTIONS=-Duser.home=\"$home\"" "ANDROID_ADB_SERVER_PORT=$adb_port" "ADB_SERVER_SOCKET=tcp:localhost:$adb_port")
"${clean[@]}" bash "$p/tools/android/setup_android_build.sh"
# The dynamic farm packages carry Google sign-in and, since SEN-C-542, party voice (the friends' voice team): no WebView
# or notification plugin, so no notification permission (C-272). The readback below refuses it in those packages and
# requires the voice plugin's microphone, audio and Bluetooth permissions and its native library, and (SEN-C-740) the
# microphone and Bluetooth hardware listed as not required.
plugins=$(cd "$p/tools/android" && python3 -B dynamic_farm_export.py plugins "$variant") || fail 'unknown plugin set'
for plugin in $plugins; do
    "${clean[@]}" python3 "$p/tools/android/prepare_${plugin}_plugin.py"
done
step android_setup
# Reuse a host-provided, sha256-verified Gradle wrapper distribution (C-64); otherwise download as before.
seed_tool=(python3 -B "$p/tools/android/gradle_dist_seed.py")
"${seed_tool[@]}" seed "$p/android/build/gradle/wrapper/gradle-wrapper.properties" "$home/.gradle" "$work/gradle-seed.json"
# Dependencies, transforms and build-script caches of an earlier build (C-517); Gradle downloads what is missing.
gradle_key=$("${cache_tool[@]}" gradle-key "$p/android/build/gradle/wrapper/gradle-wrapper.properties" "$java")
gradle_cache=$("${cache_tool[@]}" restore "$gradle_key" "$home/.gradle/caches")
[[ $cache_root != off ]] || gradle_cache=off
# Only to time the Gradle part of the export: records when each Gradle invocation starts.
mkdir -p "$home/.gradle/init.d"
python3 - "$home/.gradle/init.d/worker-apk-timing.gradle" "$work/gradle-started" <<'PY'
import json, sys
from pathlib import Path
Path(sys.argv[1]).write_text(f'new File({json.dumps(sys.argv[2])}) << "${{System.currentTimeMillis()}}\\n"\n')
PY
step gradle_restore
# No raw editor / Gradle logs in receipts or the worktree.
run_editor() {
    local rc=0 pattern='^SCRIPT ERROR:|^ERROR:'
    # A cold scan opens the theme before its font has been imported and legacy
    # FBX assets can report missing optional textures. Use the reviewed CI
    # import gate for that phase; export still rejects every editor error.
    if [[ $1 == --import ]]; then
        pattern='SCRIPT ERROR:|ERROR: (Error importing|Failed to import|Failed to (create|instantiate) an autoload)'
    fi
    "${clean[@]}" "$portable" --headless --path "$p" "$@" >"$work/editor.log" 2>&1 || rc=$?
    if ((rc)) || grep -Eq "$pattern" "$work/editor.log"; then
        # Never echo Gradle / editor lines: they can contain runtime configuration.
        for diagnostic in 'Error importing' 'Failed to import' 'Failed to create an autoload' 'SCRIPT ERROR:' \
            'UnknownHostException' 'SSLHandshakeException' 'ConnectException' 'Could not resolve' \
            'Could not find' 'Could not download' 'Could not GET' 'Gradle build failed' 'Execution failed for task' \
            'Unresolved reference' 'Could not install Gradle distribution' 'No space left on device'; do
            if grep -Fq "$diagnostic" "$work/editor.log"; then echo "worker APK: diagnostic: $diagnostic" >&2; fi
        done
        fail "Godot $1 failed (editor exit=$rc)"
    fi
}
run_editor --import
step import
run_editor --export-release Android "$work/unaligned.apk"
step export
"${seed_tool[@]}" check "$work/gradle-seed.json"
"${clean[@]}" "${apk_tool[@]}" check-unsigned "$work/unaligned.apk"
"$bt/zipalign" -P 16 4 "$work/unaligned.apk" "$work/unsigned.apk"
"${clean[@]}" "${apk_tool[@]}" verify --source-commit "$rev" \
    --build-tools "$bt" "$work/unsigned.apk" > "$work/unsigned.json"
step verify
# Only a build whose import, export and readback all passed writes the cache.
if [[ $cache_root != off ]]; then
    [[ $import_cache == hit ]] || "${cache_tool[@]}" save "$import_key" "$p/.godot/imported"
    "${cache_tool[@]}" save --only-if-new "$gradle_key" "$home/.gradle/caches"
fi
step cache_save
mkdir "$1" # Never replace an earlier candidate or receipt.
mv "$work/unsigned.apk" "$work/unsigned.json" "$1/"
printf '%s\n' "$rev" > "$1/source-commit.txt"
python3 - "$1/build-cache.json" "$import_key" "$import_cache" "$gradle_key" "$gradle_cache" "$timings" \
    "$work/gradle-started" "$p/android/build/build/outputs/apk" <<'PY'
import json, sys
from pathlib import Path
out, import_key, import_cache, gradle_key, gradle_cache, timings, started, outputs = sys.argv[1:]
steps = {name: float(seconds) for name, seconds in (line.split() for line in timings.splitlines())}
try:  # First Gradle start to its last APK output: the Gradle part of the export.
    first = int(Path(started).read_text().split()[0]) / 1000
    last = max(path.stat().st_mtime for path in Path(outputs).rglob('*.apk'))
    steps['gradle_in_export'] = round(last - first, 1)
except (OSError, ValueError, IndexError):
    pass
Path(out).write_text(json.dumps({'import_cache': {'key': import_key, 'result': import_cache},
                                 'gradle_cache': {'key': gradle_key, 'result': gradle_cache},
                                 'seconds': steps}, indent=2) + '\n')
PY
cat "$1/unsigned.json"
