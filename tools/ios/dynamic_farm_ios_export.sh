#!/usr/bin/env bash
# SEN-C-475: the dynamic farm release package as an Xcode project for TestFlight (app.gensen.maps, team XN4Z77ZX73).
# The same content and production service as the Android release package (build_worker_apk.sh --dynamic-farm-release);
# version and build are the Android release preset's (--version overrides the version only, SEN-C-474#3).
# No signing, archive or upload here: docs/qa/ios-testflight-automation.md.
# SEN-C-883: --internal APPROVED_TARGET exports the internal package instead (build_worker_apk.sh --dynamic-farm-internal:
# its content and settings, Journey at the approved test service only) as app.gensen.maps.internal, for the iOS simulator
# (tools/ios/dynamic_farm_ios_simulator.sh); never signed or uploaded.
# SEN-C-884: both packages carry the native map (inject_map_underlay.py).
# SEN-C-892: and Sign in with Apple (inject_apple_sign_in.py: AppleSignIn.swift and its entitlement).
set -euo pipefail
umask 077
fail() { echo "iOS export: $*" >&2; exit 1; }
usage='usage: dynamic_farm_ios_export.sh [--internal APPROVED_TARGET] [--version X.Y.Z] NEW_OUTPUT_DIRECTORY'
version=() target=
while (($# > 1)); do
    case $1 in
    --internal) (($# >= 3)) && [[ -n $2 ]] || fail "$usage"; target=$2; shift 2 ;;
    --version) (($# >= 3)) || fail "$usage"; version=("$2"); shift 2 ;;
    *) break ;;
    esac
done
[[ $# == 1 ]] || fail "$usage"
[[ $1 == /* ]] || fail 'output directory must be an absolute path'
[[ $(uname -s) == Darwin ]] || fail 'macOS required'
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
[[ ! -e "$1" && ! -L "$1" ]] || fail 'output directory must be new'
if [[ -n $target ]]; then
    python3 -B tools/android/dynamic_farm_export.py check-target "$target" || fail 'unapproved internal Journey target'
    variant=internal bundle_id=app.gensen.maps.internal display_name='Dynamic Farm Internal'
else
    variant=release bundle_id=app.gensen.maps display_name=Gensen
fi
templates=${GODOT_TEMPLATES_DIR:-$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable}
[[ -r "$templates/ios.zip" ]] || fail 'missing approved 4.7.2.stable ios.zip'
templates=$(cd "$templates" && pwd)
# Only a platform-supplied file outside source control. Never search for a token.
public_file=${CARDIGAN_MAPBOX_PUBLIC_FILE:-}
[[ $public_file == /* && -f $public_file && -r $public_file && ! -L $public_file ]] ||
    fail 'missing worker-readable managed file: CARDIGAN_MAPBOX_PUBLIC_FILE (res://mapbox_token.txt)'
for dir in "$(dirname "$public_file")" "${TMPDIR:?private TMPDIR required}" "$(dirname "$1")"; do
    [[ -d $dir ]] || fail 'existing parent directory required'
    if git -C "$(cd "$dir" && pwd -P)" rev-parse --git-dir >/dev/null 2>&1; then
        fail 'runtime input, staging and output must be outside any repository'
    fi
done
godot=$(command -v "${GODOT_BIN:-godot}") || fail 'Godot required'
[[ $("$godot" --version) == 4.7.2.stable.* ]] || fail 'Godot 4.7.2 stable required'
rev=$(git rev-parse HEAD)
# build_worker_apk.sh's immutable source, plus the iOS injectors and icon.
project_files=(project.godot export_presets.cfg icon.svg icon.svg.import assets modules scenes addons native tools/android
    tools/ios tools/app_icon/ios)
git ls-tree -rz --name-only "$rev" -- "${project_files[@]}" | python3 "$root/tools/android/check_export_inputs.py" tracked
work=$(mktemp -d "$TMPDIR/ios-export.XXXXXX")
trap 'rm -rf "$work"' EXIT
p=$work/project; home=$work/home; editor=$work/editor; data=$editor/editor_data
mkdir -p "$p" "$home" "$data/export_templates" "$work/tmp" "$work/xcode"
git archive "$rev" -- "${project_files[@]}" | tar -xf - -C "$p"
python3 - "$public_file" "$p/mapbox_token.txt" <<'PY'
from pathlib import Path
import re, sys
pk = Path(sys.argv[1]).read_bytes().strip()
if not re.fullmatch(rb'pk\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+', pk):
    sys.exit('iOS export: expected a public Mapbox pk token')
Path(sys.argv[2]).write_bytes(pk + b'\n')
PY
# SEN-C-749: with the Android preset's versionCode (the iOS build number below), sent as x-df-version.
(cd "$p/tools/android" && python3 -B - "$p/project.godot" "$p/export_presets.cfg" "$target" <<'PYPROJECT'
from pathlib import Path
import sys
from dynamic_farm_export import android_version, staged_project
p, target = Path(sys.argv[1]), sys.argv[3] or None
p.write_text(staged_project(p.read_text(), target, release=target is None,
                            version_code=android_version(Path(sys.argv[2]).read_text())[1]))
PYPROJECT
)
preset_command=ios-preset pack_command=check-ios-pack
if [[ $variant == internal ]]; then preset_command=ios-internal-preset pack_command=check-ios-internal-pack; fi
identity=$(python3 -B "$p/tools/android/dynamic_farm_export.py" "$preset_command" "$p/export_presets.cfg" \
    ${version[@]+"${version[@]}"})
read -r ios_version ios_build < <(python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["version"], d["build"])' \
    <<<"$identity")
# Portable Godot: no access needed to an account's existing editor or signing settings.
bin=$(python3 -c 'import os,sys;print(os.path.realpath(sys.argv[1]))' "$godot")
if [[ $bin == *.app/Contents/MacOS/* ]]; then
    # A detached Mach-O loses the signed Info.plist and macOS kills it (137).
    bundle=${bin%/Contents/MacOS/*}
    ditto "$bundle" "$editor/Godot.app"
    portable="$editor/Godot.app/Contents/MacOS/${bin##*/}"
else
    portable="$editor/Godot"; cp "$bin" "$portable"
fi
touch "$editor/._sc_"
ln -s "$templates" "$data/export_templates/4.7.2.stable"
# No Android SDK: the editor's Android export plugin then never starts adb (mac-resource-rules.md §4).
printf '%s\n' '[gd_resource type="EditorSettings" format=3]' '' '[resource]' \
    'export/android/android_sdk_path = ""' 'export/android/shutdown_adb_on_exit = false' > "$data/editor_settings-4.7.tres"
clean=(env -i "PATH=/usr/bin:/bin:/usr/sbin:/sbin" "HOME=$home" "CFFIXED_USER_HOME=$home" "TMPDIR=$work/tmp"
    LANG=en_US.UTF-8)
# No raw editor logs in receipts or the worktree.
run_editor() {
    local rc=0 pattern='^SCRIPT ERROR:|^ERROR:'
    # As build_worker_apk.sh: a cold scan reports known import noise; export still rejects every editor error.
    if [[ $1 == --import ]]; then
        pattern='SCRIPT ERROR:|ERROR: (Error importing|Failed to import|Failed to (create|instantiate) an autoload)'
    fi
    "${clean[@]}" "$portable" --headless --path "$p" "$@" >"$work/editor.log" 2>&1 || rc=$?
    if ((rc)) || grep -Eq "$pattern" "$work/editor.log"; then
        for diagnostic in 'Error importing' 'Failed to import' 'Failed to create an autoload' 'SCRIPT ERROR:' \
            'Cannot export project' 'No space left on device'; do
            if grep -Fq "$diagnostic" "$work/editor.log"; then echo "iOS export: diagnostic: $diagnostic" >&2; fi
        done
        fail "Godot $1 failed (editor exit=$rc)"
    fi
}
run_editor --import
run_editor --export-release iOS "$work/xcode/sensen.ipa"
x=$work/xcode
[[ -d $x/sensen.xcodeproj && -f $x/sensen.pck ]] || fail 'Godot wrote no Xcode project'
pack=$(python3 -B "$p/tools/android/dynamic_farm_export.py" "$pack_command" "$x/sensen.pck")
tools=$p/tools/ios
# SEN-C-884: the native map (MapUnderlay over loopback UDP, Mapbox's SwiftPM package; xcodebuild fetches it).
python3 -B "$tools/inject_map_underlay.py" --project "$x/sensen.xcodeproj" >/dev/null
# SEN-C-892: Sign in with Apple (AppleSignIn.swift over loopback UDP 46465, started by G3Spike.mm, and the
# com.apple.developer.applesignin entitlement); anchors on MapUnderlay's entries, so after it.
python3 -B "$tools/inject_apple_sign_in.py" --project "$x/sensen.xcodeproj" >/dev/null
python3 -B "$tools/inject_app_icon.py" --project "$x/sensen.xcodeproj" >/dev/null
python3 -B "$tools/inject_launch_screen.py" --project "$x/sensen.xcodeproj" >/dev/null
python3 -B "$tools/inject_store_config.py" --project "$x/sensen.xcodeproj" >/dev/null
# SEN-C-886: party voice (the LiveKit bridge as a local Swift package, and its loopback UDP side for Godot).
python3 -B "$tools/inject_voice.py" --project "$x/sensen.xcodeproj" >/dev/null
python3 -B "$tools/prepare_ios_signing.py" --project "$x/sensen.xcodeproj" --team XN4Z77ZX73 --bundle-id "$bundle_id" \
    --version "$ios_version" --build "$ios_build" --display-name "$display_name" >/dev/null
# SEN-C-885: the injectors hand out fixed object IDs; two files on one ID leave one of them out of the build.
python3 - "$x/sensen.xcodeproj/project.pbxproj" <<'PY' || fail 'one object ID for two entries in the Xcode project'
import collections, re, sys
ids = collections.Counter(re.findall(r'^\t\t([0-9A-F]{24}) /\*.*\*/ = \{', open(sys.argv[1]).read(), re.M))
sys.exit(', '.join(sorted(i for i, n in ids.items() if n > 1)) or None)
PY
mkdir "$1" # Never replace an earlier project or receipt.
mv "$x" "$1/xcode"
python3 - "$1" "$rev" "$identity" "$pack" "$bundle_id" "$variant" <<'PY'
import hashlib, json, sys
from pathlib import Path
out = Path(sys.argv[1])
pck = out / 'xcode' / 'sensen.pck'
h = hashlib.sha256()
with pck.open('rb') as f:
    for block in iter(lambda: f.read(1024 * 1024), b''):
        h.update(block)
record = dict(source_commit=sys.argv[2], bundle_id=sys.argv[5], variant=sys.argv[6], team='XN4Z77ZX73', **json.loads(sys.argv[3]),
              pck=dict(sha256=h.hexdigest(), size=pck.stat().st_size, **json.loads(sys.argv[4])))
(out / 'build.json').write_text(json.dumps(record, indent=2, sort_keys=True) + '\n')
print(json.dumps(record, sort_keys=True))
PY
