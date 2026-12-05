#!/usr/bin/env bash
# On-demand resource packs (owner's SEN-C-416, plan SEN-C-419 §2.3, SEN-C-424): from HEAD, in a private staging copy,
# export a base game pack (the Android preset, every on-demand directory left out) and a patch against it with the
# chosen pack directories put back; cut the patch into one pack per directory, check that each carries art only,
# write the manifest and sign it (tools/android/resource_packs.py). No upload, publish or device.
#
# Signing needs SENSEN_PACK_SIGNING_KEY (a managed key file a person provides); without it the build stops before
# exporting. --unsigned builds without a signature for local checks; such a directory must not be published.
# --private-dir: the licensed originals the public repository leaves out (Q-684, SEN-C-460), put back over their
# placeholders in the staged copy before the import (resource_packs.py private). A signed build of a pack that needs
# them fails without it; an unsigned one keeps the placeholders. build.json's `private_files` records, per pack that needs
# them, how many the staged copy carried; `resource_packs.py sign` refuses a batch built with placeholders (SEN-C-462).
set -euo pipefail
umask 077
fail() { echo "resource packs: $*" >&2; exit 1; }
usage='usage: build_resource_packs.sh [--unsigned] [--private-dir DIR] --content-version N NEW_OUTPUT_DIRECTORY PACK_DIRECTORY...'
unsigned= version= private=
while (($#)); do
    case $1 in
        --unsigned) unsigned=1; shift ;;
        --content-version) (($# >= 2)) || fail "$usage"; version=$2; shift 2 ;;
        --private-dir) (($# >= 2)) || fail "$usage"; private=$2; shift 2 ;;
        *) break ;;
    esac
done
[[ $version =~ ^[1-9][0-9]{0,8}$ ]] && (($# >= 2)) || fail "$usage"
out=$1
shift
[[ $out == /* ]] || fail 'output directory must be an absolute path'
[[ ! -e $out && ! -L $out ]] || fail 'output directory must be new'
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
if [[ -z $unsigned ]]; then
    python3 -B "$root/tools/android/resource_packs.py" sign-check
fi
if [[ -n $private ]]; then
    [[ $private == /* && -d $private ]] || fail 'private directory must be an existing absolute path'
    if git -C "$(cd "$private" && pwd -P)" rev-parse --git-dir >/dev/null 2>&1; then
        fail 'private directory must be outside any repository'
    fi
fi
for dir in "${TMPDIR:?private TMPDIR required}" "$(dirname "$out")"; do
    [[ -d $dir ]] || fail 'existing parent directory required'
    if git -C "$(cd "$dir" && pwd -P)" rev-parse --git-dir >/dev/null 2>&1; then
        fail 'staging and output must be outside any repository'
    fi
done
godot=$(command -v "${GODOT_BIN:-godot}") || fail 'Godot required'
[[ $("$godot" --version) == 4.7.2.stable.* ]] || fail 'Godot 4.7.2 stable required'
rev=$(git rev-parse HEAD)
project_files=(project.godot export_presets.cfg icon.svg icon.svg.import assets modules scenes addons native tools/android)
git ls-tree -rz --name-only "$rev" -- "${project_files[@]}" | python3 "$root/tools/android/check_export_inputs.py" tracked
work=$(mktemp -d "$TMPDIR/resource-packs.XXXXXX")
trap 'rm -rf "$work"' EXIT
p=$work/project
mkdir -p "$p" "$work/home" "$work/tmp"
git archive "$rev" -- "${project_files[@]}" | tar -xf - -C "$p"
tool=(python3 -B "$p/tools/android/resource_packs.py")
"${tool[@]}" presets "$p" "$@"
private_args=()
[[ -z $private ]] || private_args+=(--private-dir "$private")
[[ -z $unsigned ]] || private_args+=(--allow-placeholders)
"${tool[@]}" private "$p" ${private_args[@]+"${private_args[@]}"} "$@"
# A private HOME: no account's editor settings, export credentials or caches.
clean=(env -i "PATH=$PATH" "HOME=$work/home" "CFFIXED_USER_HOME=$work/home" "TMPDIR=$work/tmp" LANG=en_US.UTF-8)
run_editor() {
    local rc=0 pattern='^SCRIPT ERROR:|^ERROR:'
    # As build_worker_apk.sh: a cold import reports legacy FBX textures it cannot find; only import failures count.
    if [[ $1 == --import ]]; then
        pattern='SCRIPT ERROR:|ERROR: (Error importing|Failed to import|Failed to (create|instantiate) an autoload)'
    fi
    "${clean[@]}" "$godot" --headless --path "$p" "$@" >"$work/editor.log" 2>&1 || rc=$?
    # Packs with particle effects (SEN-C-461) leave the headless editor's particle shader cache to be reported as a
    # leak once the export is done; that line alone is not a failure.
    local leak="^ERROR: [0-9]+ RID allocations of type '[A-Za-z0-9_]*DummyShaderE' were leaked at exit\.$"
    grep -Ev "$leak" "$work/editor.log" >"$work/editor.checked" || true
    if ((rc)) || grep -Eq "$pattern" "$work/editor.checked"; then
        grep -E "$pattern" "$work/editor.checked" | head -20 >&2 || true
        fail "Godot $1 failed (editor exit=$rc)"
    fi
}
run_editor --import
run_editor --export-pack 'Resource Pack Base' "$work/base.pck"
run_editor --export-patch 'Resource Pack Patch' "$work/patch.pck" --patches "$work/base.pck"
"${tool[@]}" cut --base "$work/base.pck" --patch "$work/patch.pck" --project "$p" --source-commit "$rev" \
    --content-version "$version" "$work/packs" "$@"
if [[ -z $unsigned ]]; then
    "${tool[@]}" sign "$work/packs"
fi
mv "$work/packs" "$out" # Never replace an earlier build.
cat "$out/build.json"
