#!/usr/bin/env bash
# SEN-C-883: the iOS internal package (dynamic_farm_ios_export.sh --internal) on an iOS simulator: build the exported Xcode
# project for the simulator, install it on a new simulator of its own, launch it and, with --sign-in, sign in by email
# with a test account (C-38 test service), screenshot the map page, drag and pinch it (SEN-C-884: the native map under
# Godot follows; SEN-C-885: or the steps in IOS_SIM_WALK), screenshot the profile, then sign out again.
# Godot 4.7.2's simulator library is x86_64 only, so the app runs under Rosetta. The simulator is deleted at the end
# unless --keep. Screenshots and simulator.json go to the new output directory; the account never does.
set -euo pipefail
umask 077
fail() { echo "iOS simulator: $*" >&2; exit 1; }
usage='usage: dynamic_farm_ios_simulator.sh [--sign-in ACCOUNT_KEY] [--keep] EXPORT_DIRECTORY NEW_OUTPUT_DIRECTORY'
account= keep=
while (($# > 2)); do
    case $1 in
    --sign-in) account=$2; shift 2 ;;
    --keep) keep=1; shift ;;
    *) fail "$usage" ;;
    esac
done
(($# == 2)) || fail "$usage"
[[ $(uname -s) == Darwin ]] || fail 'macOS required'
[[ $1 == /* && $2 == /* ]] || fail 'directories must be absolute paths'
export_dir=$1 out=$2
root=$(cd "$(dirname "$0")/../.." && pwd)
bundle=app.gensen.maps.internal
# Only the internal package: the release package would sign in to the production service.
python3 -c 'import json,sys; sys.exit(json.load(open(sys.argv[1])).get("bundle_id") != sys.argv[2])' \
    "$export_dir/build.json" "$bundle" || fail 'expected an internal export (dynamic_farm_ios_export.sh --internal)'
[[ -d $export_dir/xcode/sensen.xcodeproj ]] || fail 'no Xcode project in the export'
[[ ! -e $out && ! -L $out ]] || fail 'output directory must be new'
[[ -d $(dirname "$out") ]] || fail 'existing parent directory required'
! git -C "$(dirname "$out")" rev-parse --git-dir >/dev/null 2>&1 || fail 'output must be outside any repository'
accounts=${JOURNEY_TEST_ACCOUNTS_FILE:-$HOME/.config/sensen-godot/journey-test-accounts.json}
if [[ -n $account ]]; then
    [[ -r $accounts ]] || fail 'test accounts file not readable (JOURNEY_TEST_ACCOUNTS_FILE)'
    ruby -rxcodeproj -e '' 2>/dev/null || fail 'the UI runner needs the xcodeproj gem (GEM_HOME may point at it)'
fi
runtime=${IOS_SIM_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-18-6}
device_type=${IOS_SIM_DEVICE:-iPhone 16}
mkdir "$out"

# SEN-C-892: signed ad hoc (no team, no certificate) rather than not at all: the simulator only grants the app's
# entitlements, Sign in with Apple's among them, from a signed build; unsigned, Apple's sign-in fails at once.
xcodebuild -project "$export_dir/xcode/sensen.xcodeproj" -scheme sensen -configuration Release -sdk iphonesimulator \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$out/derived" ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
    build >"$out/xcodebuild.log" 2>&1 || fail "simulator build failed ($out/xcodebuild.log)"
app=$out/derived/Build/Products/Release-iphonesimulator/sensen.app

udid=$(xcrun simctl create "sensen-ios-sim-$(date +%s)" "$device_type" "$runtime")
cleanup() {
    # The walk's recordings and logs hold the keyboard taps (the account): only the screenshots stay, also on failure.
    rm -rf "$out/ui"
    if [[ -z $keep ]]; then
        xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
        xcrun simctl delete "$udid" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT
# English and the plain keyboard: the walk taps keys by their labels; no prediction or onboarding over the keys.
# Written on the booted simulator, then in effect from its next boot.
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b >/dev/null
sim() { xcrun simctl spawn "$udid" defaults write "$@"; }
sim -g AppleLanguages -array en
sim -g AppleLocale en_US
sim -g AppleKeyboards -array 'en_US@sw=QWERTY;hw=Automatic'
sim com.apple.Preferences KeyboardAutocorrection -bool false
sim com.apple.Preferences KeyboardPrediction -bool false
xcrun simctl shutdown "$udid"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl install "$udid" "$app"
xcrun simctl launch "$udid" "$bundle" >/dev/null
running() { [[ $(xcrun simctl spawn "$udid" launchctl list) == *"UIKitApplication:$bundle["* ]]; }
sleep "${IOS_SIM_LAUNCH_WAIT:-30}"
running || fail 'the app is not running after launch'
xcrun simctl io "$udid" screenshot "$out/launch.png" >/dev/null 2>&1

shots=()
if [[ -n $account ]]; then
    ruby "$root/tools/ios/create_device_ui_project.rb" "$out/ui" XN4Z77ZX73 >/dev/null
    # Normalized taps on the 393 x 852 pt layout of the sign-in panel, the account chip, the profile's settings and
    # Sign out with its confirmation (iPhone 16). type: taps the account in on the on-screen keyboard. Between the
    # map's and the profile's screenshots one drag and two pinches (in, then out) move the map.
    # SEN-C-885: IOS_SIM_WALK replaces the drag and pinches with steps of one's own (the same tap:/wait:/shot:/drag:/pinch:
    # steps, ending back on the map), e.g. taps on parcels and a farm visit.
    walk=${IOS_SIM_WALK:-drag:0.5,0.62,0.3,0.42;wait:4;shot:dragged-map;pinch:2.5;wait:4;shot:pinched-in-map;pinch:0.4;wait:4;shot:pinched-out-map}
    [[ $walk != *JOURNEY_* ]] || fail 'IOS_SIM_WALK cannot type the account'
    steps='tap:0.5,0.24;wait:2;type:JOURNEY_EMAIL;tap:0.43,0.314;wait:2;type:JOURNEY_PASSWORD;wait:1;tap:0.5,0.514'
    steps+=";wait:20;shot:signed-in-map;$walk"
    steps+=';tap:0.85,0.107;wait:6;shot:profile;tap:0.913,0.108;wait:3;tap:0.5,0.82'
    steps+=';wait:3;tap:0.5,0.487;wait:8;shot:signed-out'
    (
        eval "$(python3 - "$accounts" "$account" <<'PY'
import json, shlex, sys
a = json.load(open(sys.argv[1]))['accounts'][sys.argv[2]]
print('export TEST_RUNNER_JOURNEY_EMAIL=' + shlex.quote(a['email']))
print('export TEST_RUNNER_JOURNEY_PASSWORD=' + shlex.quote(a['password']))
PY
)"
        TEST_RUNNER_JOURNEY_BUNDLE_ID=$bundle TEST_RUNNER_JOURNEY_STEPS=$steps xcodebuild test \
            -project "$out/ui/JourneyDeviceQA.xcodeproj" -scheme JourneyDeviceQA -destination "id=$udid" \
            -derivedDataPath "$out/ui/derived" -resultBundlePath "$out/ui/walk.xcresult" CODE_SIGNING_ALLOWED=NO \
            -only-testing:JourneyDeviceUITests/JourneyDeviceUITests/testScriptedSteps >"$out/ui/walk.log" 2>&1
    ) || fail 'sign-in walk failed (--keep leaves the simulator to look at)'
    xcrun xcresulttool export attachments --path "$out/ui/walk.xcresult" --output-path "$out/ui/attachments" >/dev/null
    while IFS= read -r name; do shots+=("$name"); done < <(python3 - "$out/ui/attachments" "$out" <<'PY'
import json, os, sys
src, dst = sys.argv[1:]
for test in json.load(open(os.path.join(src, 'manifest.json'))):
    for a in test['attachments']:
        if a['exportedFileName'].endswith('.png'):
            name = a['suggestedHumanReadableName'].split('_0_')[0]
            os.replace(os.path.join(src, a['exportedFileName']), os.path.join(dst, name + '.png'))
            print(name)
PY
)
    running || fail 'the app is not running after the sign-in walk'
fi

python3 - "$out/simulator.json" "$udid" "$device_type" "$runtime" "${shots[@]+"${shots[@]}"}" <<'PY'
import json, platform, subprocess, sys
out, udid, device, runtime, *shots = sys.argv[1:]
xcode = subprocess.run(['xcodebuild', '-version'], capture_output=True, text=True).stdout.split()
record = dict(device=device, runtime=runtime, udid=udid, xcode=' '.join(xcode[:2] + xcode[-1:]), macos=platform.mac_ver()[0],
              arch=platform.machine(), app_arch='x86_64', running_after_launch=True, screenshots=['launch', *shots])
open(out, 'w').write(json.dumps(record, indent=2, sort_keys=True) + '\n')
print(json.dumps(record, sort_keys=True))
PY
