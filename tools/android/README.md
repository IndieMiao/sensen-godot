# Android Test Sessions

Run installed Sensen apps through `run_test.sh`. The script force-stops the
target before launch and on normal exit, test failure, Ctrl-C, SIGTERM or SIGHUP.
It stops the test command's process group too. It keeps the emulator and saves.

```sh
# Manual session: press Enter when finished.
tools/android/run_test.sh com.sensen.journeycombatqa

# Bounded launch smoke check.
tools/android/run_test.sh --wait 10 com.sensen.journeycombatqa

# Run a whole scenario, including all navigation, inside one session.
tools/android/run_test.sh com.sensen.journeycombatqa -- node path/to/scenario.mjs

# Stop only this project's apps, leaving the emulator running.
tools/android/run_test.sh --clean-all
```

The target is `--serial`, else `JOURNEY_SERIAL`, `DEV`, then the Run's own device
(see below), else `emulator-5560`. `--device` picks the Run's physical device
(`CARDIGAN_DEVICE_SERIAL`). `ADB` selects the adb executable. The scenario
inherits `JOURNEY_SERIAL` and `JOURNEY_PACKAGE`, and `ANDROID_SERIAL` set to the same device. Build and install the APK before
starting the session. Use one session for the entire multi-step test, rather
than restarting the app for individual taps.

`--clean-all` can also precede a package to clean old apps before a new session.
The script does not uninstall packages, clear data, stop adb, or close emulators.
Cleanup failure makes an otherwise successful run fail. SIGKILL and host failure
cannot run shell traps; the next session's pre-launch stop handles that residue.

Verify runner behavior with `node --test tools/android/run_test.test.mjs`.

## adb port and device serial in a Cardigan Run (C-212)

A machine with per-Run adb slots gives each Run its own adb server and devices through these variables.
The scripts read them and fall back to the old defaults when they are not set, so manual runs are unchanged:

| Variable | Meaning |
| --- | --- |
| `ANDROID_ADB_SERVER_PORT` | the Run's adb server port (adb itself reads it too) |
| `ANDROID_SERIAL` | the Run's device (adb itself uses it when no `-s` is given) |
| `CARDIGAN_EMULATOR_SERIAL` | the Run's emulator, `emulator-<port>` |
| `CARDIGAN_EMULATOR_PORT` | the console port to start that emulator on (`emulator -port …`) |
| `SENSEN_EMULATOR_GPU` | the GPU mode to start that emulator with (`emulator -gpu …`); default `host` |
| `CARDIGAN_DEVICE_SERIAL` | the physical device the Run holds |

- adb port: `build_worker_apk.sh` uses `ANDROID_ADB_SERVER_PORT`, else **5137** (until the slots are on, the
  workers' shared server); it refuses 5037 and anything that is not a port. `dynamic_farm/crash_repro.sh` takes
  it as the `--port` default. `gather_qa_apk.sh` already passed it on with the same fallback. The scripts below run `adb`
  without `-P` (`android_p0.sh` unless `ADB_PORT` is set), so adb uses the variable itself.
- Serial, any device (`run_test.sh`, `tools/dev/online_android_qa.mjs`, `tools/p0/android_p0.sh`,
  `--serial` default of `crash_repro.sh`): the script's own option or variable, then `ANDROID_SERIAL`,
  `CARDIGAN_EMULATOR_SERIAL`, `CARDIGAN_DEVICE_SERIAL`, then the old default (`emulator-5560`, `emulator-5570` in
  P0). `run_test.sh --device` takes `CARDIGAN_DEVICE_SERIAL` and fails when it is not set.
- Serial, emulator only (`tools/dev/combat_emulator_qa.mjs`, `combat_latency_emulator_qa.mjs`,
  `movement_emulator_qa.mjs`): `JOURNEY_SERIAL`, then `CARDIGAN_EMULATOR_SERIAL`, then `emulator-5560`. They
  refuse any serial that does not start with `emulator-` (C-216), e.g. a phone picked by `run_test.sh --device`.
  `emulator-5560` is only the default outside a Run: in a Run the host gave only a physical device
  (`CARDIGAN_DEVICE_SERIAL` without `CARDIGAN_EMULATOR_SERIAL`) they stop with `This Run holds no emulator …`
  before any adb call, since that emulator is not the Run's (C-217). `tools/dev/mine_routes_emulator_qa.mjs`
  (started by `run_test.sh` only) refuses a `JOURNEY_SERIAL` that is not `emulator-*` as well.
  `farm_pond_removal_android_qa.py` accepts any `emulator-*` session, no longer only `emulator-5580`.
- In a Run (`CARDIGAN_EMULATOR_SERIAL` or `CARDIGAN_DEVICE_SERIAL` is set), a `JOURNEY_SERIAL`, `DEV` or P0 `SERIAL`
  variable naming none of the Run's devices is ignored with a warning (`… is not a device of this Run; ignoring
  it.`), so one left in the login environment cannot move the Run to another device (C-216). Serials given on the
  command line (`--serial`, P0's argument) are used as given. The rule lives in `tools/android/run_serial.sh` and
  `tools/dev/run_serial.mjs`; test with `node --test tools/dev/run_serial.test.mjs`.
- Scenarios started by `run_test.sh` use the `JOURNEY_SERIAL` it exports, so they follow the same order.

Scripts with their own private adb server and SDK for a laptop or gs66 (`pond_art_adb.sh`,
`start_pond_art_emulator.sh`, `tools/dev/pond_art_godot.sh` on 5041; `tools/dev/basic_room/adb.sh` on 5061;
`tools/p0/build_demo_apk.sh`, `play_aab.py` and `start_emulator.sh`) keep their ports: they never use 5137, and
are not for Cardigan Runs. In a Run, start an emulator with `-port "$CARDIGAN_EMULATOR_PORT"` and never kill the
Run's adb server yourself; the host closes it when the Run ends.

GPU mode (C-240, renamed in C-244): `start_pond_art_emulator.sh` and the gs66 command below pass
`-gpu "${SENSEN_EMULATOR_GPU:-host}"`. Unset or empty keeps the old `-gpu host`, so mac-mini, cardigan-ci and manual
runs are unchanged. The Steam Deck's machine binding sets `SENSEN_EMULATOR_GPU=host` with `DISPLAY=:0` (its hardware
GPU through the desktop session); another value such as `swiftshader_indirect` selects software rendering. The
variable is not `CARDIGAN_`-prefixed because that prefix is reserved and cannot go into a binding. The script refuses
a value that is not a single mode name starting with a letter or digit (`^[A-Za-z0-9][A-Za-z0-9_-]*$`), so a value
such as `-wipe-data` or one with spaces stops it before the emulator starts. Port, AVD and the other arguments do not
depend on it.

Background CPU measurements and limitations are recorded in
[`docs/qa/android-background-cpu-2026-09-15.md`](../../docs/qa/android-background-cpu-2026-09-15.md).

## Godot editor runs and the shared adb server (C-210)

Godot's editor setting `export/android/shutdown_adb_on_exit` defaults to `true`. Every editor-mode
run (`--import`, `--export-*`, `--editor`; an iOS export too) of a project with a runnable Android
preset then ends with `adb kill-server`. Its adb is `$ANDROID_HOME/platform-tools/adb` unless the
settings name another SDK, and it honours `ANDROID_ADB_SERVER_PORT`, so on the Cardigan workers it
stops the shared server on **5137** (on mac-mini that drops the owner's tablet and every session's
emulator). The hosts set the key to `false` in the account's settings, but a run under a private
`HOME` reads other settings (on Linux also a private `XDG_CONFIG_HOME`; macOS reads
`$HOME/Library/Application Support/Godot` whatever `XDG_*` says), where the default applies.
Script-mode runs (`--script`, running a scene, gdUnit, `tools/ci/dynamic_farm_tests.sh`) open no
editor settings and never call adb.

The same runnable preset also makes the editor poll `adb devices` every few seconds, whatever the
key says. While the shared server is up that is only a client call; if it is down at that moment,
adb starts a new one under the run's `HOME`, with that `HOME`'s adb keys, and the devices show as
`unauthorized` (SEN-C-186#16). Presets a script generates for its own staging project are therefore
not runnable (a command-line export does not need it): then the editor makes no adb call at all.

Before an editor-mode run, with the same environment and Godot binary, run

```sh
python3 -I tools/godot_keep_adb_settings.py "$GODOT_BIN"   # default: $GODOT_BIN, else godot on PATH
```

It sets the key to `false` in the settings that Godot will read when they are private (creating
them if needed), and never writes the account's own settings or a self-contained Godot's; there it
only prints a note when the key is not `false`. Do this for any manual `HOME=... godot --import`
or export as well. Repository scripts already do it:

- `tools/run_tests.sh` (`--ci-import` and the local import), `tools/dev/pond_art_godot.sh` (so
  `open_pond_art.command`), `tools/dev/open_basic_room.sh`, `tools/dev/open_landmark_art.command`,
  `tools/dev/run_journey.mjs` (the `open_*.command` playtests), `tools/ios/setup_ios_g3.sh`;
- `tools/android/build_worker_apk.sh` and `tools/dev/dynamic_farm/gather_qa_apk.sh` run a portable
  editor copy whose own settings say `false`, with a generated non-runnable preset (so no adb call);
  `tools/dev/basic_room/prepare_basic_room.py` also generates a non-runnable preset;
  `tools/p0/build_demo_apk.sh`, `android_p0.sh` and `play_aab.py` use a portable copy whose settings
  say `false` through `tools/p0/godot_keep_adb.sh`.

The repository's own `export_presets.cfg` keeps its runnable presets, so an import or export of the
game project still polls `adb devices`, and if the shared server is down at that moment the editor's
adb starts one under the private `HOME` (C-213). adb takes its keys only from `$HOME/.android`
(`ANDROID_USER_HOME` is ignored, checked with platform-tools 37), so the same helper also makes
`$HOME/.android/adbkey` and `adbkey.pub` of a private `HOME` symlinks to the account's own
`~/.android` keys: a server restarted there offers the account's key and the devices stay
authorized. The account's `~/.android` is only read, and a `HOME` whose `.android` is the account's
is left alone (also when `SENSEN_ADB_KEY_DIR` names another directory). `SENSEN_ADB_KEY_DIR=<directory>`
links another key pair instead and `SENSEN_ADB_KEY_DIR=none` turns the links off.

Hardening (C-217). The key links never stop the caller (`run_tests.sh` and the others go on with exit status 0);
in these cases the helper only prints a `godot_keep_adb_settings: note: …` line on stderr, and an adb server
Godot starts there would use keys of its own:

- the private `HOME` (or its `.android`) cannot be written: nothing is changed;
- the key directory has no `adbkey` and `adbkey.pub` (e.g. the account's keys were deleted): links made there
  earlier are removed, because adb, finding no key, would write a new one through a dangling link into the
  account's `~/.android`; a private key file that is not such a link stays. Keys deleted while Godot is already
  running are not caught;
- `$HOME/.android`, or `$HOME` when it has none yet, belongs to another user (e.g. `sudo` keeping someone's
  `HOME`): their keys are left alone.

A private `adbkey` or `adbkey.pub` file (not a link) that a link replaces is kept beside it as
`<name>.<first 12 hex digits of its SHA-256>.bak` (a hard link; the same key is kept only once), so a device that
authorized it can be given it back. Temporary names carry a random suffix, so two runs on the same private
`HOME` at once (keys or editor settings) do not trip over each other.
Symlinks rather than `ADB_VENDOR_KEYS` because every caller already hands Godot the `HOME` it ran
the helper with, whereas an environment variable would have to be exported into each Godot process.

Tests: `python3 -m unittest tools/test_godot_keep_adb_settings.py` (its last case runs the real
Godot against a stub adb: without the helper the import calls `kill-server`, with it it does not).

## Test build version

Android test builds take `version/name` and `version/code` from the `Android`
preset (`com.sensen.journeypreview`) in `export_presets.cfg`; Cardigan's
test-build tooling swaps only the package and display name. Keep the name in
the 0.4.x series (started at 0.4.1 on 2026-11-23, q(337)); moving to 0.5.x
waits for the owner to ask. The previous 0.16.x line was this preset's own Journey numbering,
which had grown from the 0.4.0 local device builds of 2026-09-14.

`version/code` only goes up: each new version is the previous version's code
+1, and it must be greater than the previous version's code so installed phones
can upgrade in place (`docs/plans/C-518.md` §3.3). The current codes still look
like dates because they continue from an old date-based scheme; do not reset
them to today's date. It must also stay above 2026092405 (the 0.16.37 test
build). `tests/journey/test_journey_export_preset.gd` checks the 0.4.x name and
the 2026092405 floor; +1 over the previous version is checked in review.

## Tailscale remote ADB

The user requested a stable remote connection on 2026-09-25. V2509A was verified
as serial `10AFAF162200319`; its current Tailscale endpoint is
`100.114.132.11:5555`. TCP mode was enabled through the already-authorized
connection using `adb -s "$PHONE_ADB_SERIAL" tcpip 5555`. Disconnect/reconnect
passed and `ro.adb.secure` remains `1`; existing ADB authorization is retained.

Check the live Tailscale peer before using a recorded address, then connect to
port 5555 and verify the physical serial. Do not select an emulator or shut down
other ADB servers while reconnecting.

```sh
adb connect 100.114.132.11:5555
adb -s 100.114.132.11:5555 shell getprop ro.serialno
```

Android's Wireless debugging page shows a separate automatically assigned TLS
port, which can change whenever that service restarts or the network changes.
It need not match 5555. The TCP setting is for the current boot and may need to
be enabled again after reboot or disabling debugging. If 5555 is unavailable,
discover the current TLS endpoint with `adb mdns services` on the same LAN or
the phone's current Wireless debugging page, connect through that authorized
endpoint, and enable TCP mode again. This does not configure persistent/root
settings or require changing the game or its data.

## Linux x86_64 emulator (gs66)

A manual setup on gs66 with a fixed private port (5071) and emulator (`emulator-5594`); a Cardigan Run uses its own
adb port and emulator instead (see "adb port and device serial" above).

Verified on 2026-10-10 on gs66-ubuntu (SGODOT-276): Pixel_API_36, Android 16 x86_64, P0 QA package. Mapbox
(Core Maps 11.29) and LiveKit load from `lib/x86_64`, the map renders, and the app reaches a local P0 server.
This is an emulator for map and UI tests only. It never touches a USB or remote phone, and it does not replace
phone acceptance.

**Display and GPU.** A shell over SSH has no display: `-gpu host` fails with `Failed to get EGL display`, and
SwiftShader is too slow for P0. Someone must stay logged in to a desktop session on the machine
(`loginctl list-sessions` shows a `wayland` session on a seat). Borrow its display:

```sh
export DISPLAY=:0 WAYLAND_DISPLAY=wayland-0 XDG_RUNTIME_DIR=/run/user/$(id -u)
export XAUTHORITY="$(ls /run/user/$(id -u)/.mutter-Xwaylandauth.* | head -1)"   # without it -gpu host fails
```

**Guest Vulkan must be off.** With the guest's Vulkan on, Godot's render thread blocks in
`vkAcquireNextImageKHR` after a few `Couldn't present to Vulkan queue (VkResult error 5)`. The main loop stops,
so `HTTPRequest` connects and then never sends (`Can't reach the farm server`). A bare Godot 4.7.2 project
does the same, so this is not game code. `-feature -Vulkan` makes Godot fall back to GLES3 Compatibility on
the host GPU:

```sh
lsusb   # no phone may be plugged in: a newly started adb server takes over any USB phone it finds
export ANDROID_ADB_SERVER_PORT=5071   # a private adb server; leave 5037 and other sessions' servers alone
# Don't scan 5555+ for other people's emulators; an emulator started with the variable above registers itself.
export ADB_LOCAL_TRANSPORT_MAX_PORT=5553
nohup ~/Android/Sdk/emulator/emulator -avd Pixel_API_36 -port 5594 -no-window -no-audio -no-boot-anim \
  -no-snapshot-save -gpu "${SENSEN_EMULATOR_GPU:-host}" -feature -Vulkan -memory 4096 -cores 4 > /tmp/emu-5594.log 2>&1 &
adb -P 5071 start-server
adb -P 5071 -s emulator-5594 shell dumpsys SurfaceFlinger | grep -m1 GLES:   # expect the host GPU, not SwiftShader
adb -P 5071 -s emulator-5594 shell settings put secure immersive_mode_confirmations confirmed
```

Record the qemu PID. Stop the emulator with `adb -P 5071 -s emulator-5594 emu kill` (its data is kept), then
`adb -P 5071 kill-server`. Godot's Android export stops "its" adb server on exit unless its editor settings say
otherwise (see "Godot editor runs and the shared adb server" above); if it did, restart the private one with
`ADB_LOCAL_TRANSPORT_MAX_PORT=5553` set again.

**QA package.** The P0 presets build arm64 only. For the emulator, export `Android P0` with `x86_64` turned on
in a temporary copy of `export_presets.cfg`, and restore the file afterwards, as `tools/p0/build_demo_apk.sh`
does. Use a package of its own, e.g. `com.sensen.p0demo.gs66qa`, never `com.sensen.p0demo` or the Journey
package. Sign it with the machine's own debug keystore (Godot editor settings), never the release certificate.
`mapbox_token.txt` must be in the repo root (git-ignored).

**Server address.** Run the local P0 server (`cd server && node --import tsx tools/p0_server.ts`, port 3110)
and point the app at the host through the emulator's NAT. `files/p0_scene` = `map` opens the map directly:

```sh
P=com.sensen.p0demo.gs66qa
adb -P 5071 -s emulator-5594 shell "run-as $P sh -c 'echo http://10.0.2.2:3110/v1 > files/p0_server.txt'"
adb -P 5071 -s emulator-5594 shell "run-as $P sh -c 'echo map > files/p0_scene'"
```

Delete both files afterwards. `adb reverse tcp:3110 tcp:3110` with `127.0.0.1` was unreliable here.

Known on this emulator: a cold start straight into the farm takes about 9 s to its first frame. That exceeds
the 8 s request timeout, so the app shows one `Can't reach`, then recovers on the next refresh (SGODOT-276).

## In-app WebView (voice-match H5)

After `setup_android_build.sh` (and `prepare_voice_plugin.py`), run
`python3 tools/android/prepare_webview_plugin.py` to install `GodotWebView`
from `native/webview/android/`. Godot 4.7 ignores `onMainBackPressed()` return
values, so GDScript must swallow the back press that closed the page
(`VoiceMatchLink.blocks_back_navigation()`).

Debug builds can point the page at a local dev server:
`adb reverse tcp:5173 tcp:5173`, then write `http://localhost:5173/` into the
app's `files/voice_match_base_url.txt` via `run-as`. Delete it afterwards.

## Cardigan worker: unsigned standalone APK (not Play)

Use `build_worker_apk.sh` for the tracked **Android** APK preset, not the demo
publisher or Play AAB scripts. It uses the package, version name and version code
from the selected commit unchanged in the default mode. `--dynamic-farm` instead
selects the isolated preview package `com.gensen.mapfarm` (same version).
This does not allocate a release version,
choose a production signing identity, install an app or authorize publication.

1. Have the host owner provision and register Godot **4.7.2 stable** export
   templates (including `android_source.zip`) and a shared Android SDK. Use
   `GODOT_TEMPLATES_DIR` for a non-default version directory, `ANDROID_HOME` for
   the SDK, `JAVA_HOME` for the JDK, and optionally `ANDROID_BUILD_TOOLS` for
   the build-tools directory (default `36.1.0`). Provision **only** the approved
   public runtime file via `CARDIGAN_MAPBOX_PUBLIC_FILE`: a worker-readable absolute
   path outside any repository. Do not put a copy, link or value in the checkout. Never copy an
   account's `.android`, Godot settings, Gradle home, keystore or passwords.
2. Confirm the **exclusive host Godot import/export window** with scheduling
   first. C-14 serializes with C-9: check ACASIS is mounted and at least 1.5 GB
   free+inactive+speculative memory is available before starting. In the worker Run, at the committed source
   revision, use an absolute path to a new output directory with an existing parent:

   ```sh
   tools/android/build_worker_apk.sh --dynamic-farm "$TMPDIR/candidate"
   ```

   The preview launches the existing parcel map, sets `online_qa` before autoload
   startup, isolates the user directory and disables Journey endpoints in staging only.
   It keeps the committed read-only dataset config and includes the raw map, scenery
   and avatar JSON needed for 3D preview. Do not change the production project/presets.

   **Internal test package (C-39).** Only when explicitly selected,
   `--dynamic-farm-internal TARGET` builds `com.gensen.mapfarm.internal` from the same
   staging, but points both Journey URLs at `TARGET` and sets
   `sensen/dynamic_farm/reselect`, `sensen/dynamic_farm/account_restore` (C-32),
   `sensen/dynamic_farm/own_farm` (C-34: "Enter my farm" opens the farmable own parcel) and
   `sensen/dynamic_farm/debug_coins` (SEN-C-509: the farm's `+1000` debug coins button for trying the wardrobe
   shop; the readback refuses it in every other package, the release package included). `TARGET`
   must exactly equal an entry of `APPROVED_TARGETS` in `dynamic_farm_export.py`: today only
   the isolated C-38 test service `https://aliyun-sh-plane.taildf0ff5.ts.net:8443/v1`
   (tailnet only). Production, devserver, P0 and any other address are refused before staging.
   `online_qa` stays on, so `Net` never boots. The map reloads a token the tester saved by signing in
   on the device; without one it shows only the sign-in panel (no ✕) until the tester signs in or signs up:
   there is no guest entry in any package (C-146), and the readback refuses C-100's `guest_play`.
   No account or credential goes into the package. Use it for internal testing only: no signing or distribution.

   ```sh
   tools/android/build_worker_apk.sh --dynamic-farm-internal \
     https://aliyun-sh-plane.taildf0ff5.ts.net:8443/v1 "$TMPDIR/internal"
   ```

   **Load trace (C-421).** `--load-trace` after the preview or internal variant (e.g.
   `--dynamic-farm-internal TARGET --load-trace DIR`) stages `sensen/debug/load_trace=true`: the
   `LoadTrace` autoload (`modules/debug/load_trace.gd`) prints each resource path the game loads once to
   logcat as `LOAD_TRACE <n> <ms> <path>`, and `load_trace_report.py` maps a capture back to source files
   and C-419's inventory (`docs/plans/C-421.md`). The release and main packages refuse it at staging and
   readback, and the release package's `fixed_server` turns it off at run time. `unsigned.json` records
   `config.load_trace`.

   **QA outfit (SEN-C-430).** `--qa-outfit SLOT=PART,…` after the preview or internal variant (and after
   `--load-trace` when both are given) stages `sensen/debug/qa_outfit`: the tester's own figure wears those
   on-demand pack parts (no player can pick them yet) over the saved look, downloading their packs as another
   player's would; only a QA server with `APPEARANCE_PACK_PARTS=1` takes the look. Only pack parts in their own
   slot count. The release and main packages refuse it at staging and readback, and the release package's
   `fixed_server` turns it off at run time. `unsigned.json` records `config.qa_outfit` (`docs/plans/C-430.md`).

   **Local QA package with x86_64 (SEN-C-758).** `--dynamic-farm-local-qa LOCAL_QA_TARGET` builds the
   internal package (same package `com.gensen.mapfarm.internal`, display name, user directory, version and
   internal settings, `+1000` coins included) pointed at an in-memory QA server on the test machine itself
   (`server/tools/dynamicfarm_qa_server.ts`), with **x86_64 beside arm64-v8a**, so the same APK installs on
   the x86_64 emulators of steamdeck and local and on the arm64 devices. `LOCAL_QA_TARGET` is only
   `http://127.0.0.1:<port>/v1` (the device reaches it through `adb reverse tcp:<port> tcp:<port>`) or
   `http://10.0.2.2:<port>/v1` (an emulator's alias for the host's loopback), port 1024–65535 (unprivileged
   ports; staging and readback both refuse 1000–1023, SEN-C-759); the C-38 service,
   production and any other address are refused before staging. It replaces adding a local address to
   `APPROVED_TARGETS` in a staging copy. Only the generated staging preset turns `architectures/x86_64` on:
   `export_presets.cfg` and every other package (main farm, preview, internal, release, P0, Play) stay arm64-v8a
   only, and their readback refuses x86_64 libraries. The readback of this package (`worker_apk.py --variant
   dynamic-farm-internal --local-qa verify`) requires both ABIs, each with Godot, Mapbox and LiveKit, and both
   Journey URLs at a local QA address; `unsigned.json` records `config.abis` (`["arm64-v8a", "x86_64"]`),
   `config.local_qa` and the file name `mapfarm-internal-localqa-<version>-<code>-<commit 8>-unsigned.apk`.
   `--load-trace` and `--qa-outfit` work as for the internal package. It is a test package only: sign it with
   a one-time certificate for installation (project note managed-signing), never the release certificate; it
   does not enter the release flow.

   ```sh
   tools/android/build_worker_apk.sh --dynamic-farm-local-qa http://127.0.0.1:4797/v1 "$TMPDIR/localqa"
   ```

   Before building and installing it (SEN-C-759):

   - **Temporary directory on disk.** With both ABIs the staging and Gradle build need several GB under
     `TMPDIR`. A build started through the private launcher inherits a `TMPDIR` on the small `/tmp` tmpfs
     (7.3 GB on steamdeck) and stops with `No space left on device`. Point `TMPDIR` explicitly at a new
     subdirectory of this Run's temporary directory on disk, outside any repository, e.g.
     `mkdir "<disk temp dir>/localqa-tmp" && TMPDIR="<disk temp dir>/localqa-tmp" tools/android/build_worker_apk.sh ...`.
   - **Same package as the real internal package.** It is `com.gensen.mapfarm.internal` with the same user
     directory as the internal package for the C-38 service, so a device holds only one of them: switching
     means uninstalling the other, with its sign-in and local data (signed with a different certificate, the
     install over it fails, `INSTALL_FAILED_UPDATE_INCOMPATIBLE`). Use it only on a device without the real
     internal package; check first (`adb shell pm list packages com.gensen.mapfarm.internal`) and confirm there
     is no data to keep. Never uninstall someone else's internal package to make room.
   - **`10.0.2.2` is for emulators only.** It reaches the host only from inside an Android emulator. On a phone
     build with `http://127.0.0.1:<port>/v1` and run `adb reverse tcp:<port> tcp:<port>`; use `10.0.2.2` only
     on an emulator where `adb reverse` does not work.

   Which cases use it: pure-function cases against the local QA server (gameplay, UI, account flows on the
   in-memory server, two clients on one QA server) can run on any device, so their test items need no
   `arch: arm64` and may be dispatched to the steamdeck or local emulators. Still on arm64 devices (mac-mini's
   emulator or a phone) with the ordinary packages: install-over of the signed release package (the release
   certificate, `com.gensen.mapfarm`), phone-only checks (real performance, GPU, sensors, the real install
   prompt), and cases against the C-38 service (`--dynamic-farm-internal`, arm64 only).

   **Release package (C-98, C-101).** `--dynamic-farm-release` builds the release of the
   dynamic farm from the same staging. It keeps the preview's package `com.gensen.mapfarm`,
   its user directory and the `Android` preset's version; only the display name becomes `Gensen`
   (the owner's app name on Google Play, C-283). It takes no target: both Journey URLs are always
   `RELEASE_TARGET` in `dynamic_farm_export.py`, the US West dynamic farm production service
   `https://farm.sensenjoy.cn/dynamicfarm/v1` (C-96 materials, C-97 entry). It sets
   `sensen/dynamic_farm/own_farm` and `sensen/dynamic_farm/account_restore`, never `reselect`, and adds
   `sensen/network/fixed_server`, which makes `Net` ignore `user://server.txt` (C-116): the release only
   ever connects to the address it was built with. Every other package still reads the override.
   Since C-101 the account panel offers email sign-in (which invite accounts use too), email sign-up
   and password reset. C-98's `sensen/account/invite_only` is refused in every package. C-101 hid Sign
   in with Google behind `sensen/account/google_off`; C-172 (owner C-101#206) removed that switch, so
   every dynamic farm package shows the Google button on a phone with Google Play services, and the
   readback refuses any `sensen/account/*` setting, `google_off` included.
   If the server still takes no new accounts (`ACCOUNT_SIGNUP=closed`), sign-up says so. Google
   sign-in needs an Android OAuth client for `com.gensen.mapfarm` (and one for
   `com.gensen.mapfarm.internal` with the certificate the internal package is signed with)
   and the signing certificate's SHA-1 in the same Google Cloud project as the web client id the
   package asks tokens for (`sensen/auth/google_web_client_id` in `project.godot`, the owner's
   production project starting 870347303349, not gensen-preview). The production compose's
   `GOOGLE_CLIENT_IDS` must contain that id; `test_worker_apk.py` and
   `server/test/ops/dynamicfarm.test.ts` check it.
   `online_qa` stays on, so `Net` never signs in anonymously; without an account the map does not open
   at all: only the sign-in panel (no ✕) shows until the player signs in or signs up (C-146).
   Building it does not sign or publish it: signing with the 0.4.1 certificate and distribution are C-99.

   ```sh
   tools/android/build_worker_apk.sh --dynamic-farm-release "$TMPDIR/release"
   ```

   **No "sensen" for players (C-142).** The owner's rule (C-101#91) is that nothing players see carries
   "sensen". All dynamic farm packages therefore use the owner's package name `com.gensen.mapfarm`
   (`.internal` for the internal package; C-142#7, Q-171), which replaced `com.sensen.dynamicfarm.cardigan` /
   `com.sensen.dynamicfarm.internal`: a phone with a 0.4.x package must uninstall it once, its saved sign-in
   and local data do not carry over (accounts and farms on the server are unaffected), and the Google
   sign-in Android client must be registered for the new package. The staging also renames the project
   (`config/name`, otherwise `SensenAvatar`) to the display name and sets the launcher icon to farm-dev's
   P0 icon in `tools/app_icon/android` (from bcefa351, the Android P0 / Play presets' files). Deliver the
   APK under the name in `unsigned.json`'s `filename`
   (`mapfarm[-internal|-internal-localqa|-preview]-<version>-<code>-<commit 8>-unsigned.apk`; a signed copy ends
   `-signed.apk`). The domains, the `[sensen]` setting section and code identifiers (Kotlin packages
   `com.sensen.*` of the plugins) are internal and unchanged.

   Readback (`verify`, `check-unsigned`) parses the exported `assets/project.binary` and
   rejects a package whose Journey settings do not match its variant: internal settings or
   the internal target in any other package, a reachable Journey in the isolated preview,
   QA isolation in the release-configuration (default) package, or a dynamic farm release that
   is not exactly the production target with its three settings and no reselect, or whose user
   directory is no longer `DynamicFarmCardigan` (an in-place upgrade of 0.4.1 would leave its local
   data and sign-in behind; C-116), and invite-only sign-in or the production target anywhere
   else. `unsigned.json` records the
   result under `config`.

   **Voice and Google sign-in, no WebView or notification plugin in a dynamic farm package (C-272,
   SEN-C-542).** The voice-match WebView and crop-ready notifications belong to the main farm (P0Runtime);
   the dynamic farm packages are built with the voice and Google sign-in plugins
   (`dynamic_farm_export.py plugins <variant>`). Their readback refuses `POST_NOTIFICATIONS` and requires
   the voice SDK's `liblkjingle_peerconnection_so.so` and `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`,
   `BLUETOOTH_CONNECT` and `BLUETOOTH` (LiveKit audioswitch's, `maxSdkVersion` exactly 30). Since SEN-C-740
   `prepare_voice_plugin.py` declares the microphone and Bluetooth those permissions imply not required, and
   the readback refuses a package whose badging does not list `android.hardware.microphone` and
   `android.hardware.bluetooth` as `uses-feature-not-required` (Play would hide it from devices without them).
   `unsigned.json` lists the manifest's permissions under `permissions` and the hardware it does not require
   under `optional_features` (for the Play data safety form and device filter).

   The script stages committed game sources in a disposable project, generates
   one non-runnable, `package/signed=false` APK preset, prepares the Gradle template + native
   plugins, then imports and exports **release** serially in a fresh portable
   editor. It points ADB at `ANDROID_ADB_SERVER_PORT` (default 5137, see "adb port and device serial"
   above), disables editor ADB shutdown and needs no
   device or emulator. Gradle may need to download build dependencies; there
   is no artifact upload step in the build script.

   **Gradle distribution seed (C-64).** The Gradle home is disposable, so the wrapper
   would download its distribution on every build. If the host keeps the official zip in
   `$HOME/.local/share/sensen-godot/gradle-wrapper-dists` (override with
   `CARDIGAN_GRADLE_DIST_SEED`; layout as `~/.gradle/wrapper/dists`, e.g.
   `gradle-8.11.1-bin/bpt9gzteqjrbo1mjrsomdt32c/gradle-8.11.1-bin.zip`),
   `gradle_dist_seed.py` copies only that zip into the temporary Gradle home after its
   SHA-256 matches the official value (pinned in `OFFICIAL_SHA256`). A mismatched,
   missing or unverifiable seed is reported on stderr and the wrapper downloads as before;
   with no seed directory nothing changes. After export it reports whether the seeded zip
   was used. `gradle-wrapper.properties` is unchanged.
   When the Android template moves to another Gradle version, add that version's official
   digest to `OFFICIAL_SHA256`; until then builds fall back to downloading.

   **Import and Gradle caches (C-517, `build_cache.py`).** The staged project and Gradle home
   are still fresh for every build, but the script restores two kinds of entries from a managed
   directory, `$HOME/.local/share/sensen-godot/apk-build-cache` (override with an absolute
   `CARDIGAN_APK_BUILD_CACHE`; `CARDIGAN_APK_BUILD_CACHE=off` builds cold without reading or
   writing it; it must be outside any repository):
   - `godot-import/<key>`: `.godot/imported` of an earlier build. The key is the content of every
     import input of this commit (as in the merge check: `*.import` files and their sources,
     resources, shaders, glTF buffers, `addons/`, import scripts), the staged `project.godot` and
     preset without its version fields, the Godot binary, the staged `tools/android` and this
     script with `build_cache.py`. Only an exact key restores, so a changed asset, import script,
     setting or variant imports cold; Godot still compares every source and output MD5.
   - `gradle/<key>`: the Gradle home's `caches/` (dependencies, transforms, compiled build
     scripts) without lock files, keyed by the wrapper settings and the JDK. Gradle downloads or
     transforms whatever the snapshot lacks; after a hit the entry is replaced only when the
     build downloaded new dependencies (new files under `modules-2/`).
   Each entry has a manifest of every file's size and SHA-256 (and its directories). A restore
   copies and hashes every file; any missing, extra, changed or unreadable file discards the copy
   (and a damaged entry) and the build runs cold. Entries are written only after the import,
   export and readback passed, into a temporary directory renamed into place; the 4 most recently
   used import and 2 Gradle entries are kept. Everything here is advisory: a cache problem is
   reported on stderr and never fails the build. The output directory also gets `build-cache.json`
   (each cache's key and `hit`/`miss`/`off`, seconds per step, and the Gradle part of the export).

   **Not for the release package.** Every Run of the build account (including Runs of unreviewed
   branches) can write the managed directory, the keys come from public inputs, and a manifest is
   written by whoever wrote the entry: it detects damage, not tampering. The readback does not check
   `classes.dex` or imported content, so a planted dependency, transform or import would pass it.
   The other build inputs (templates, SDK, Godot, JDK) are not writable by that account, and the
   Gradle distribution seed is pinned to the official SHA-256. `--dynamic-farm-release` therefore
   always builds cold and neither reads nor writes the cache, whatever `CARDIGAN_APK_BUILD_CACHE`
   says (C-517 V-1860). The preview and internal test packages use it. A release cache would need a
   location only a trusted writer can write (for example written by the host, read-only for Runs).

   Template and APK directory
   entries are screened for keystores and `export_credentials.cfg` before any
   member is opened for extraction or CRC checks. It refuses signing metadata
   **before** alignment as well as afterwards. Success produces `unsigned.apk`,
   `unsigned.json` (manifest identity, size, SHA-256, permissions; for a dynamic farm package also the
   delivered `filename`), `source-commit.txt` and `build-cache.json`.
3. For **C-496 only**, use the configured Card MCP `upload_attachment` large
   artifact flow (`artifact_size`, `sha256`, `kind=artifact`, no inline `file`).
   Stream only the verified APK to the one-use **internal** destination on the
   configured MCP endpoint. Do not log the ticket or follow off-origin redirects.
   Verify stored size/digest or download and re-hash. Record the attachment ID,
   unsigned SHA-256, source commit, card and Run. A locally computed hash or an
   issued upload ticket is **not** proof of storage.
4. Sign only when the **Android C-500** route and approved package/certificate
   identity are confirmed. Submit the stored unsigned artifact by ID/digest;
   never use local signing as a fallback. Obtain the signed artifact and audit
   receipt. Read back its manifest against the **original source revision** and
   verify it against the approved **public certificate** fingerprint (not a
   value inferred from the APK itself):

   ```sh
   python3 tools/android/worker_apk.py --variant dynamic-farm --presets export_presets.cfg verify \
     "$SIGNED_APK" --build-tools "$ANDROID_BUILD_TOOLS" --signer-sha256 "$APPROVED_CERT_SHA256"
   ```

   Match the unsigned input SHA-256, signed output SHA-256, signer, card, Run
   and audit ID to the service receipt before recording success. Do not realign
   or otherwise rewrite the signed APK. If provisioning, internal storage or
   signing is unavailable, report the missing step; no external mirrors, manual
   signing, installation or distribution.

Local checks: `python3 -m unittest discover -s tools/android -p test_worker_apk.py -v`.
With SDK platform 36 and its build-tools/JDK configured, the fixture test uses
real `aapt`, `zipalign` and `apksigner`. Fixture bytes are **not** a game export.
`verify --signer-sha256` reads both apksigner output formats (SEN-C-881): build-tools
36 prints `Signer #1 certificate SHA-256 digest:`, 37 prints it per scheme
(`V3.0 Signer:`, `V2 Signer:`, `V1 Signer:`). Exactly one such certificate
must be listed and equal the approved one; key rotation or any other format
fails as `unexpected APK signer`. `fixtures/apksigner/` holds real 36.1.0 and
37.0.0 output for a throwaway test key; with both build-tools installed a test
also signs a fixture and verifies it with each.

## On-demand resource packs (SEN-C-424)

`build_resource_packs.sh` builds downloadable art packs from HEAD: one pack per directory under the on-demand
directories (`ON_DEMAND` in `dynamic_farm_export.py`, today `assets/avatar/packs/<pack>`), each a Godot game pack with
art only, a `manifest.json` listing every pack and every file's SHA-256, and `manifest.json.sig`. It needs Godot 4.7.2
and a new output directory outside any repository; it uploads, publishes and installs nothing.

```sh
SENSEN_PACK_SIGNING_KEY=<managed key file> bash tools/android/build_resource_packs.sh --content-version 1 \
  "$TMPDIR/packs" assets/avatar/packs/skin01 assets/avatar/packs/hairhat
python3 tools/android/resource_packs.py verify "$TMPDIR/packs" --public-key <public key PEM>
```

Without `SENSEN_PACK_SIGNING_KEY` the build stops before exporting; `--unsigned` builds without a signature for local
checks only. Design, Godot 4.7.2 measurements (UID cache, `replace_files=false`) and the checks:
`docs/plans/C-424.md`. Local checks: `python3 -m unittest discover -s tools/android -p test_resource_packs.py -v`.
Publishing a signed build on the US download host (`/farm/packs/`): `server/deploy/downloads/packs.md` (SEN-C-426).

When only files the export carries as they are (a part's binary `.res`, a pack's `.json`) changed since the published
batch, `resource_packs.py update` makes the next content version without Godot: it verifies the published (signed)
batch, carries every unchanged pack as it is (same file name, so players download nothing again) and replaces the
changed files in the others, byte for byte the published pack otherwise. Anything else is refused (build the batch).
Reading packs needs Python 3.14 (`compression.zstd`); details and the first use in `docs/plans/C-560.md`.

```sh
python3 tools/android/resource_packs.py update <published signed batch> \
  --public-key server/deploy/downloads/pack-signing-public.pem --content-version 6 --source-commit <commit> "$TMPDIR/packs-6"
```
