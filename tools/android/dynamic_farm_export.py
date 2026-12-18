"""Settings for the staged parcel preview builds (never edit the live project).

`dynamic-farm` is the isolated preview: Journey endpoints are disabled. `dynamic-farm-internal` is the
internal test package (C-39): Journey points only at an approved isolated test service, and the map's
internal-only settings (C-32) are on. `dynamic-farm-release` is the release package (C-98): the
preview's package, Journey fixed to the US West dynamic farm production service,
one's own farm and the saved sign-in on, reselect off. Since C-101 its account panel offers email sign-in (invite
accounts included), email sign-up and password reset; since C-172 (owner C-101#206) every dynamic farm package also
offers Google sign-in on a phone with Google Play services. None carries an account or credential.
No package has a guest entry (C-146, owner 11-25: "移除游客模式, 必须要注册/有账号才能玩"): the internal and release
packages open the map only with an account, and the readback refuses C-100's install-and-play switch in every package.

Nothing a player sees carries "sensen" (C-142, the owner's C-101#91): the package names, display names, the
launcher icon (farm-dev's P0 icon, tools/app_icon/android, owner's C-142#7) and the delivered APK file names.
The domains, the `[sensen]` setting section and code identifiers are internal and stay.
"""
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import re
import struct
import sys

ROOT = Path(__file__).resolve().parents[2]

# The owner's package name (C-142#7, Q-171). It replaced com.sensen.dynamicfarm.cardigan, so 0.4.x installs are not
# upgraded in place: testers uninstall the old package once. The internal package keeps its own name so it can sit
# next to the release package on one phone.
PACKAGE = 'com.gensen.mapfarm'
INTERNAL_PACKAGE = 'com.gensen.mapfarm.internal'
PACKAGES = {'dynamic-farm': PACKAGE, 'dynamic-farm-internal': INTERNAL_PACKAGE, 'dynamic-farm-release': PACKAGE}
# The release package shows the owner's Google Play app name (C-283, the owner's C-1#381: "需要使用Gensen这个名字");
# the preview and internal packages keep theirs.
NAMES = {'dynamic-farm': 'Dynamic Farm Preview', 'dynamic-farm-internal': 'Dynamic Farm Internal',
         'dynamic-farm-release': 'Gensen'}
# Delivered file names: <prefix>-<version name>-<version code>-<commit 8>-<unsigned|signed>.apk (C-142).
FILE_PREFIXES = {'dynamic-farm': 'mapfarm-preview', 'dynamic-farm-internal': 'mapfarm-internal',
                 'dynamic-farm-release': 'mapfarm'}
# farm-dev's P0 launcher icon (bcefa351, 0.3.4), the same files as the Android P0 / Play presets.
LAUNCHER_ICONS = {key: f'res://tools/app_icon/android/{key}.png' for key in (
    'main_192x192', 'adaptive_foreground_432x432', 'adaptive_background_432x432', 'adaptive_monochrome_432x432')}
MAP_SCENE = 'res://scenes/dynamic_farm/dynamic_farm_map.tscn'
RAW_FILES = ('modules/dynamic_farm/map/config.json', 'assets/dynamic_farm/499-art-inventory.json',
             'assets/dynamic_farm/499-art-recipe.json', 'assets/dynamic_farm/499-edge-decor-v2.json',
             'assets/avatar/parts_manifest.json', 'assets/avatar/demo_denylist.json', 'assets/avatar/npc_only.json',
             # The on-demand packs' part index (SEN-C-427): which pack a part another player wears comes in.
             'assets/avatar/pack_parts.json',
             # Settings › Licenses (C-128): the main farm's credits and the texts they open.
             'assets/p0/legal/licenses.json', 'assets/p0/legal/mapbox-maps-android-LICENSE.md',
             'assets/p0/legal/odbl-1.0.txt', 'assets/p0/legal/cc-by-4.0.txt', 'assets/p0/legal/unicode-license-v3.txt')
# On-demand content (SEN-C-429): the character part packs converted from sensen-unity (assets/avatar/packs/<pack>/:
# sources, parts and the pack's part manifest). Players get them only as downloadable resource packs (SEN-C-430), so
# every package built from the worker preset leaves them out and its readback refuses any of their entries. Further
# directories a package drops (SEN-C-422's release slimming) go through the same exclude_filter step.
ON_DEMAND = ('assets/avatar/packs/*',)
# The presets exported as they stand in export_presets.cfg (SEN-C-433): the P0 demo and preview APKs
# (tools/p0/build_demo_apk.sh), the Play AAB (tools/p0/play_aab.py) and the iOS game pack (exported by hand,
# docs/qa/release-playbook-android-ios.md). They carry ON_DEMAND in the file itself: `exclude-presets` writes it there,
# their export scripts refuse a preset without it and test_worker_apk keeps the file in step with ON_DEMAND.
# "Android" (SEN-C-442) is also the worker's source preset (excluded_preset() adds ON_DEMAND there anyway, so the
# worker presets do not change), but tools/p0/android_p0.sh and the editor still export it directly
# (docs/qa/local-android-test-steamdeck.md).
DIRECT_PRESETS = ('Android', 'iOS', 'Android P0', 'Android P0 Preview', 'Android Play')
DISABLED = 'http://127.0.0.1:9'
# The isolated Journey test service confirmed in C-38#46 (tailnet only). Anything else is refused:
# production, devserver, P0 and every other address.
APPROVED_TARGETS = ('https://aliyun-sh-plane.taildf0ff5.ts.net:8443/v1',)
# SEN-C-758: the local QA package. The internal package (same package name, settings and user directory) pointed at a
# QA server on the test machine itself (server/tools/dynamicfarm_qa_server.ts), so pure-function cases can run on the
# x86_64 emulators of steamdeck and local as well as on arm64 devices. Only plain HTTP to the device's own loopback
# (with `adb reverse`) or the emulator's alias for the host's loopback, at /v1 on an unprivileged port: nothing reaches
# another machine. It carries x86_64 beside arm64-v8a; every other package stays arm64-v8a only, and the readback
# refuses x86_64 anywhere but here.
LOCAL_QA_TARGET = re.compile(r'http://(?:127\.0\.0\.1|10\.0\.2\.2):([1-9][0-9]{3,4})/v1')
# The native ABIs a package carries (Godot's architectures/<abi> preset options), and the libraries each one needs.
ABIS = ('arm64-v8a',)
LOCAL_QA_ABIS = ('arm64-v8a', 'x86_64')
GODOT_ABIS = ('armeabi-v7a', 'arm64-v8a', 'x86', 'x86_64')
NATIVE_LIBRARIES = ('libgodot_android.so', 'libmapbox-maps.so', 'libmapbox-common.so',
                    # Party voice (LiveKit) in every package: the main farm's, and the dynamic farm's since SEN-C-542.
                    'liblkjingle_peerconnection_so.so')
LOCAL_QA_FILE_PREFIX = 'mapfarm-internal-localqa'
# The dynamic farm production service in US West (C-96 materials, C-97 entry). The release package uses
# exactly this address; it is not a build argument.
RELEASE_TARGET = 'https://farm.sensenjoy.cn/dynamicfarm/v1'
# Read by the map (C-32; own_farm: C-34 Q-72); only the internal package may set all of them. account_restore also makes
# the map require an account (C-146). debug_coins (SEN-C-509, owner's C-497#4 question 6): the farm's "+1000" debug
# button for trying the wardrobe shop; the internal test server takes it (DYNAMIC_FARM_DEBUG_COINS=1), production refuses.
DEBUG_COINS = 'dynamic_farm/debug_coins'
INTERNAL_SETTINGS = ('dynamic_farm/reselect', 'dynamic_farm/account_restore', 'dynamic_farm/own_farm', DEBUG_COINS)
# C-100's install-and-play switch (signing in anonymously when no account was restored). Removed with the guest entry
# (C-146); refused in every package so an old project setting cannot bring it back.
GUEST_PLAY = 'dynamic_farm/guest_play'
# The release package: one's own farm and the saved sign-in, never reselect. It connects only to the address it was
# built with: fixed_server makes Net ignore user://server.txt (C-116). Only the release package may set it.
# C-98 also limited its account panel to invite accounts (account/invite_only); C-101 opened email sign-up and
# hid Google sign-in (account/google_off), which C-172 opened again. No package carries an account/* setting.
FIXED_SERVER = 'network/fixed_server'
# SEN-C-749: the package's versionCode (the Android preset's version/code), staged into every dynamic farm package so the
# client sends it as `x-df-version` (ApiClient.VERSION_SETTING) and the server's minimum version can turn an old build away.
# A script cannot read the Android versionCode; the readback (worker_apk.inspect) requires it equal to the manifest's.
VERSION_CODE = 'dynamic_farm/version_code'
RELEASE_SETTINGS = ('dynamic_farm/account_restore', 'dynamic_farm/own_farm', FIXED_SERVER)
URL_KEYS = ('network/base_url', 'network/mobile_base_url')
# The 0.4.1 preview's user directory, kept by the release package (C-116). Since the package name changed (C-142)
# nothing is upgraded in place any more, but the name is internal (never shown) and stays as it is.
PREVIEW_USER_DIR = 'DynamicFarmCardigan'
USER_DIR_KEYS = ('application/config/use_custom_user_dir', 'application/config/custom_user_dir_name')
VARIANTS = ('android', *PACKAGES)
# Android plugins build_worker_apk.sh installs (tools/android/prepare_<name>_plugin.py). The voice-match WebView and
# crop-ready notifications hang on the main farm's P0Runtime; the dynamic farm uses neither, and their permissions are
# not in its Play data safety form or privacy policy (C-272). SEN-C-542 (the owner's SEN-C-520; SEN-Q-871): its packages
# carry party voice too, for the friends' voice team (the plugin, LiveKit's SDK and the microphone it asks for at the
# first Mic on), beside Google sign-in.
PLUGINS = ('voice', 'webview', 'google_signin', 'notify')
FARM_PLUGINS = ('voice', 'google_signin')
# What the voice plugin adds to the manifest (prepare_voice_plugin.py): required in every dynamic farm package's
# readback since SEN-C-542, so a package without the team voice's microphone is never delivered as one with it.
# SEN-C-740: also LiveKit audioswitch's BLUETOOTH (Bluetooth headsets before Android 12), merged from its library manifest
# with maxSdkVersion 30, which the readback requires to stay (FARM_VOICE_PERMISSION_MAX_SDK).
FARM_VOICE_PERMISSIONS = tuple('android.permission.' + name for name in (
    'RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS', 'BLUETOOTH_CONNECT', 'BLUETOOTH'))
FARM_VOICE_PERMISSION_MAX_SDK = {'android.permission.BLUETOOTH': '30'}
# SEN-C-740 (C-737#27): the hardware those permissions imply (RECORD_AUDIO a microphone, BLUETOOTH Bluetooth). Implied, Play
# would offer the package only to devices with both; prepare_voice_plugin.py declares them not required, the readback of
# every dynamic farm package requires them listed as not required. Without a microphone Mic on says so (voice_session.gd).
VOICE_OPTIONAL_FEATURES = ('android.hardware.microphone', 'android.hardware.bluetooth')
# What the notification plugin adds; refused in every dynamic farm package's readback (C-272).
FARM_FORBIDDEN_PERMISSIONS = ('android.permission.POST_NOTIFICATIONS',)
# The party voice SDK's (LiveKit) native library: in the main farm package, and since SEN-C-542 in the dynamic farm's.
VOICE_LIBRARY = 'lib/arm64-v8a/liblkjingle_peerconnection_so.so'
# C-421's runtime load trace (modules/debug/load_trace.gd): a QA-only switch, staged on request in the preview and
# internal packages; refused in the release package at staging and readback (and off there at run time anyway).
LOAD_TRACE = 'debug/load_trace'
# SEN-C-430: a tester's outfit of on-demand pack parts no player can pick yet (C-417#4), worn over the saved look
# (modules/avatar/avatar_service.gd QA_OUTFIT_SETTING): `slot=part,slot=part`. Staged on request in the preview and
# internal packages like LOAD_TRACE; refused in the release package at staging and readback (and off there at run time).
QA_OUTFIT = 'debug/qa_outfit'
QA_OUTFIT_SPEC = re.compile(r'[A-Za-z]+=[a-z0-9_]+(?:,[A-Za-z]+=[a-z0-9_]+)*')
# C-422 (owner's SEN-C-416, plan SEN-C-419 §7 card 2): the release package leaves out the old content the dynamic farm
# cannot reach. These are the 51 directories C-421's real-device load trace marked excludable (docs/plans/C-421.md §3,
# 185.7 MB raw). A directory is C-421's report key (load_trace_report.directory, depth 3): the first three parts of a
# file's folder, so `assets/landmarks/alcatraz_island` holds its `ground/` too, while `assets/ponds` and
# `modules/mining` are only the files directly in them. Only the release package; the preview and internal packages
# and the other presets keep everything. Nothing is deleted from the repository.
RELEASE_EXCLUDED_DIRS = (
    # Old shop and room interiors (P0 rooms, the street).
    'assets/rooms/bakery', 'assets/rooms/blacksmith_shop', 'assets/rooms/burger_shop', 'assets/rooms/clothing_store_a',
    'assets/rooms/clothing_store_b', 'assets/rooms/coffee_shop', 'assets/rooms/coffee_shop_0',
    'assets/rooms/convenience_store', 'assets/rooms/deluxe_room_10', 'assets/rooms/farm_tools_store',
    'assets/rooms/fruit_shop', 'assets/rooms/market_plaza', 'assets/rooms/milk_tea_shop', 'assets/rooms/mine_hut',
    'assets/rooms/poi_church', 'assets/rooms/standard_room_5', 'assets/rooms/tackle_shop', 'assets/rooms/tavern',
    'assets/rooms/tea_house',
    # Landmark islands and the map's POI pin art.
    'assets/landmarks/_shared', 'assets/landmarks/alcatraz_island', 'assets/landmarks/griffith_observatory',
    'assets/map/poi',
    # Old interface art (GameUi falls back to drawn panels and icons when it is missing).
    'assets/ui/farm', 'assets/ui/game', 'assets/ui/loading', 'assets/p0/looks', 'assets/p0/stamps',
    # The starter mine, its monsters and its scripts.
    'assets/mine/backdrop', 'assets/mine/props', 'assets/mine/rocks', 'assets/mine/types',
    'assets/monsters/mob_cave_bat', 'assets/monsters/mob_rock_beetle', 'assets/monsters/mob_shroomling',
    'assets/monsters/slime_king', 'modules/mining', 'modules/mining/monsters',
    # P0 ponds and blueprints, placeholder props.
    'assets/ponds', 'assets/ponds/ground', 'assets/ponds/p0',
    'assets/blueprints/la_a', 'assets/blueprints/la_b', 'assets/blueprints/la_c', 'assets/blueprints/safe_grid',
    'assets/blueprints/sh_a', 'assets/blueprints/sh_b', 'assets/blueprints/sh_c',
    'assets/props/mailbox_placeholder', 'assets/props/workbench_placeholder',
    # Avatar part thumbnails (PartThumbnailer draws them).
    'assets/avatar/thumbs')
# Godot's export filter (EditorExportPlatform._edit_files_with_filter): each pattern is matched case-insensitively
# against every project file's path, and `*` also crosses `/`. A three-part directory is `dir/*`. The two shorter
# ones: every subdirectory of `modules/mining` is excluded as well, so `modules/mining/*` is exactly it; `assets/ponds`
# keeps `art/`, so its own files are named one by one (test_worker_apk checks the patterns against the tree).
# The old entry scenes that preload files from those directories go with them, or they would stay in the package unable
# to compile (C-422's pack smoke): the main farm, the starter mine (offline and online), P0's mine and the two landmark
# islands. Only runtime paths in AppRouter, LandmarkScenes and P0Runtime name them; the dynamic farm calls none of
# those routes, and nothing it compiles (preload, extends, class_name, scene resources) reaches them.
RELEASE_EXCLUDED_SCENES = (
    'scenes/farm/farm.gd', 'scenes/farm/farm.tscn', 'scenes/mine/mine.gd', 'scenes/mine/mine.tscn',
    'scenes/mine/online_mine.gd', 'scenes/mine/online_mine.tscn', 'scenes/p0/p0_mine.gd', 'scenes/p0/p0_mine.tscn',
    'scenes/landmark/alcatraz_island.gd', 'scenes/landmark/alcatraz_island.tscn',
    'scenes/landmark/griffith_observatory.gd', 'scenes/landmark/griffith_observatory.tscn')
RELEASE_EXCLUDE_FILTER = (
    *(d + '/*' for d in RELEASE_EXCLUDED_DIRS if d.count('/') == 2 and not d.startswith('modules/mining/')),
    'modules/mining/*',
    'assets/ponds/catalog.json', *(f'assets/ponds/{name}{ext}' for name in ('crescent', 'gourd', 'meander')
                                   for ext in ('.svg', '_shore.png')),
    *RELEASE_EXCLUDED_SCENES)
# The iOS release package (SEN-C-475, tools/ios/dynamic_farm_ios_export.sh): the owner's existing App Store Connect app
# Gensen (SEN-C-474#3). The export path's stem names the Xcode project (sensen.xcodeproj, sensen/, sensen.pck), as
# tools/ios's injectors expect. Its version and build are the Android release preset's unless a version is given.
IOS_TEAM = 'XN4Z77ZX73'
IOS_BUNDLE = 'app.gensen.maps'
# SEN-C-883: the iOS internal package, the Android internal package's content and settings (C-39: Journey at the approved
# test service only) for the iOS simulator; its own bundle and name like the Android internal package, never uploaded.
IOS_INTERNAL_BUNDLE = 'app.gensen.maps.internal'
IOS_PROJECT = 'sensen'
IOS_SCENES = tuple(f'scenes/dynamic_farm/{name}.tscn' for name in ('dynamic_farm_map', 'dynamic_farm_host', 'dynamic_farm'))
# A feature-tag override (e.g. `network/base_url.mobile=`) would win at run time over the staged value.
OVERRIDDEN = re.compile(r'^(?:sensen/)?network/(?:online_qa|base_url|mobile_base_url|fixed_server)\.')


def android_plugins(variant):
    """The Android plugins a package of this variant is built with, in build order."""
    if variant not in VARIANTS:
        raise ValueError('unknown package variant')
    return PLUGINS if variant == 'android' else FARM_PLUGINS


def replace_one(text, pattern, replacement):
    text, count = re.subn(pattern, replacement, text, flags=re.M)
    if count != 1:
        raise ValueError('unexpected dynamic farm source settings: ' + pattern)
    return text


def internal_target(url, local_qa=False):
    # Exact match only: no normalisation, so a lookalike host, port, path or userinfo cannot pass.
    if local_qa:
        return local_qa_target(url)
    if url not in APPROVED_TARGETS:
        raise ValueError('unapproved internal Journey target')
    return url


def local_qa_target(url):
    """SEN-C-758: the local QA package's only accepted address, http://127.0.0.1:<port>/v1 or http://10.0.2.2:<port>/v1,
    port 1024–65535 (SEN-C-759: unprivileged ports only, as documented; the pattern alone also admits 1000–1023)."""
    found = LOCAL_QA_TARGET.fullmatch(url) if isinstance(url, str) else None
    if not found or not 1024 <= int(found[1]) <= 65535:
        raise ValueError('not a local QA server address (http://127.0.0.1:<port>/v1 or http://10.0.2.2:<port>/v1)')
    return url


def android_version(presets):
    """The Android release preset's (version name, version code) from an export_presets.cfg."""
    android = [b for b in re.split(r'(?m)(?=^\[preset\.\d+\]$)', presets) if 'name="Android"' in b.splitlines()]
    if len(android) != 1:
        raise ValueError('expected one Android preset')
    name = re.findall(r'^version/name="([^"\n]+)"$', android[0], re.M)
    code = re.findall(r'^version/code=(\d+)$', android[0], re.M)
    if len(name) != 1 or len(code) != 1:
        raise ValueError('missing or ambiguous Android version')
    return name[0], code[0]


def staged_project(text, target=None, release=False, load_trace=False, qa_outfit=None, local_qa=False, version_code=None):
    # Net reads online_qa before the map scene starts, so it never boots or signs in anonymously.
    # Retain the real autoloads.
    if re.search(r'^(?:network/(?:online_qa|fixed_server)|config/(?:use_custom_user_dir|custom_user_dir_name)|dynamic_farm/\w+|'
                 r'account/\w+|debug/(?:load_trace|qa_outfit))[=.]', text, re.M) or any(OVERRIDDEN.match(line) for line in text.splitlines()):
        raise ValueError('unexpected pre-existing QA overrides')
    if qa_outfit is not None and (release or not QA_OUTFIT_SPEC.fullmatch(qa_outfit)):
        raise ValueError('a QA outfit is slot=part,... in a preview or internal package only')
    if local_qa and (release or target is None):
        raise ValueError('the local QA package is the internal package at a local QA server address')
    url, user_dir, extra, variant = DISABLED, PREVIEW_USER_DIR, '', 'dynamic-farm'
    if release:
        # Same package and user directory as the preview; no target can be chosen.
        if target is not None:
            raise ValueError('the release package has a fixed target')
        url, extra = RELEASE_TARGET, ''.join(f'\n{key}=true' for key in RELEASE_SETTINGS)
        variant = 'dynamic-farm-release'
        if load_trace:
            raise ValueError('no load trace in the release package')
    elif target is not None:
        url, user_dir = internal_target(target, local_qa), 'DynamicFarmInternal'
        extra = ''.join(f'\n{key}=true' for key in INTERNAL_SETTINGS)
        variant = 'dynamic-farm-internal'
    # The project's own name (SensenAvatar) would otherwise travel in project.binary (C-142).
    text = replace_one(text, r'^config/name="[^"\n]*"$', f'config/name="{NAMES[variant]}"')
    text = replace_one(text, r'^run/main_scene="[^"]+"$', f'run/main_scene="{MAP_SCENE}"')
    text = replace_one(text, r'^\[application\]$', '[application]\nconfig/use_custom_user_dir=true\n'
                       f'config/custom_user_dir_name="{user_dir}"')
    if load_trace:
        extra += f'\n{LOAD_TRACE}=true'
    if qa_outfit is not None:
        extra += f'\n{QA_OUTFIT}="{qa_outfit}"'
    if version_code is not None:
        if not re.fullmatch(r'[1-9][0-9]{0,9}', str(version_code)) or int(version_code) > 2100000000:
            raise ValueError('the version code is an Android versionCode')
        extra += f'\n{VERSION_CODE}={int(version_code)}'
    text = replace_one(text, r'^\[sensen\]$', '[sensen]\nnetwork/online_qa=true' + extra)
    for key in URL_KEYS:
        text = replace_one(text, rf'^{key}="[^"]+"$', f'{key}="{url}"')
    return text


def raw_included(header):
    """The preset header with RAW_FILES added to its include_filter (which must already carry mapbox_token.txt)."""
    if 'export_filter="all_resources"' not in header.splitlines():
        raise ValueError('dynamic inventory needs all imported resources')

    def add_files(match):
        items = match[1].split(',')
        if 'mapbox_token.txt' not in items:
            raise ValueError('missing mapbox_token.txt in include_filter')
        return 'include_filter="' + ','.join(dict.fromkeys([*items, *RAW_FILES])) + '"'
    return replace_one(header, r'^include_filter="([^"\n]*)"$', add_files)


def staged_preset(header, options, variant):
    if variant not in PACKAGES:
        raise ValueError('unknown package variant')
    package, name = PACKAGES[variant], NAMES[variant]
    header = raw_included(header)
    options = replace_one(options, r'^package/unique_name="[^"\n]+"$', f'package/unique_name="{package}"')
    options = replace_one(options, r'^package/name="[^"\n]*"$', f'package/name="{name}"')
    for key, path in LAUNCHER_ICONS.items():
        options = replace_one(options, rf'^launcher_icons/{key}="[^"\n]*"$', f'launcher_icons/{key}="{path}"')
    return header, options


def report_directory(path):
    """C-421's directory key for a project file (load_trace_report.directory, depth 3)."""
    return '/'.join(path.split('/')[:-1][:3]) or '.'


def exported_source(entry):
    """The project file an APK `assets/` entry carries: Godot exports `x.png` as `x.png.import`, `x.tscn` as
    `x.tscn.remap` and a script as `x.gd` or `x.gdc` with `x.gd.remap`."""
    path = entry.removeprefix('assets/').removesuffix('.import').removesuffix('.remap')
    return path[:-1] if path.endswith('.gdc') else path


def release_exclusion(names, read):
    """C-422's readback of a release APK: no entry from an excluded directory or old entry scene, and no imported or exported file
    (`.godot/imported`, `.godot/exported`) that no remaining `.import` or `.remap` points at, which is where an excluded
    file's converted data would be. Returns what was checked, for the build record."""
    excluded = set(RELEASE_EXCLUDED_DIRS)
    assets = [n for n in names if n.startswith('assets/') and not n.endswith('/')]
    found = sorted(n for n in assets if not n.startswith('assets/.godot/') and (
        report_directory(exported_source(n)) in excluded or exported_source(n) in RELEASE_EXCLUDED_SCENES))
    if found:
        raise ValueError(f'{len(found)} entries from release-excluded directories or scenes, e.g. ' + ', '.join(found[:3]))
    referenced = set()
    for n in assets:
        if n.endswith(('.import', '.remap')):
            referenced.update(re.findall(r'"res://(\.godot/(?:imported|exported)/[^"]+)"', read(n).decode('utf-8', 'replace')))
    converted = [n for n in assets if n.startswith(('assets/.godot/imported/', 'assets/.godot/exported/'))]
    orphans = sorted(n for n in converted if n.removeprefix('assets/') not in referenced)
    if orphans:
        raise ValueError(f'{len(orphans)} converted files no remaining resource points at, e.g. ' + ', '.join(orphans[:3]))
    return dict(directories=len(excluded), scene_files=len(RELEASE_EXCLUDED_SCENES), asset_entries=len(assets),
                converted_entries=len(converted))


def excluded_preset(header, variant='android'):
    """The preset header with ON_DEMAND, and for the release package (C-422) RELEASE_EXCLUDE_FILTER, added to its
    exclude_filter, each pattern once (so it is idempotent). Godot applies the exclude filter after the include filter,
    so it wins over the Android preset's raw files there."""
    if variant not in VARIANTS:
        raise ValueError('unknown package variant')
    extra = (*ON_DEMAND, *(RELEASE_EXCLUDE_FILTER if variant == 'dynamic-farm-release' else ()))

    def add(match):
        items = [item for item in match[1].split(',') if item]
        return 'exclude_filter="' + ','.join(dict.fromkeys([*items, *extra])) + '"'
    return replace_one(header, r'^exclude_filter="([^"\n]*)"$', add)


def excluded_presets(text):
    """export_presets.cfg with ON_DEMAND added to each DIRECT_PRESETS exclude_filter; every other preset as it is."""
    blocks = re.split(r'(?m)(?=^\[preset\.\d+\]$)', text)
    found = []
    for i, block in enumerate(blocks):
        name = re.findall(r'^name="([^"\n]*)"$', block, re.M)
        if name and name[0] in DIRECT_PRESETS:
            header, options = re.split(r'(?m)(?=^\[preset\.\d+\.options\]$)', block, maxsplit=1)
            blocks[i] = excluded_preset(header) + options
            found.append(name[0])
    if sorted(found) != sorted(DIRECT_PRESETS):
        raise ValueError('expected each direct export preset once')
    return ''.join(blocks)


# An export's converted copy of a text resource (.tscn -> .scn): .godot/exported/<n>/export-<md5 of res:// path>-<file>.
EXPORTED = re.compile(r'\.godot/exported/[^/]+/export-([0-9a-f]{32})-')


@lru_cache(maxsize=None)
def on_demand_products(root=ROOT):
    """What an export makes of the ON_DEMAND sources outside their own directories: the imported files (.godot/imported,
    named in each source's .import file) and the md5 of every source's res:// path, which names its converted copy."""
    imported, hashes = set(), set()
    for pattern in ON_DEMAND:
        for path in (Path(root) / pattern.rstrip('*')).rglob('*'):
            if not path.is_file():
                continue
            hashes.add(hashlib.md5(('res://' + path.relative_to(root).as_posix()).encode()).hexdigest())
            if path.suffix == '.import':
                for line in path.read_text().splitlines():
                    if line.startswith('dest_files='):
                        imported.update(re.findall(r'"res://(\.godot/imported/[^"]+)"', line))
    return frozenset(imported), frozenset(hashes)


def on_demand_entries(names, prefix='assets/'):
    """The package entries that come from ON_DEMAND directories or are their imported or converted products. A package
    stores res://x under prefix: assets/x in an APK, base/assets/x in a Play AAB, x in a game pack."""
    sources = tuple(prefix + pattern.rstrip('*') for pattern in ON_DEMAND)
    imported, hashes = on_demand_products()
    imported = {prefix + path for path in imported}

    def product(name):
        converted = EXPORTED.match(name, len(prefix)) if name.startswith(prefix) else None
        return name in imported or bool(converted and converted[1] in hashes)
    return [name for name in names if name.startswith(sources) or product(name)]


def pck_files(path):
    """The file table of an exported Godot 4 game pack (PCK format 3 or 4, Godot 4.7):
    {res-relative path: (offset in the file, size)}."""
    with open(path, 'rb') as f:
        header = f.read(40)
        if len(header) < 40 or header[:4] != b'GDPC':
            raise ValueError('not a Godot game pack')
        version, _, _, _, flags, base, table = struct.unpack('<5IQQ', header[4:])
        if version not in (3, 4) or flags & 1:
            raise ValueError('unsupported or encrypted game pack directory')
        f.seek(table)
        blob = f.read()
    base = base if flags & 2 else 0   # PACK_REL_FILEBASE: offsets count from the file data's start

    def take(size):
        nonlocal at
        if at + size > len(blob):
            raise ValueError('truncated game pack')
        at += size
        return blob[at - size:at]

    at = 0
    entries = {}
    for _ in range(struct.unpack('<I', take(4))[0]):
        name = take(struct.unpack('<I', take(4))[0]).rstrip(b'\0').decode().removeprefix('res://')
        offset, size = struct.unpack('<QQ', take(16))
        take(20)   # md5, file flags
        if name in entries:
            raise ValueError('duplicate game pack entry')
        entries[name] = (base + offset, size)
    return entries


def pck_entries(path):
    """The file table of an exported Godot 4 game pack: {res-relative path: size}."""
    return {name: size for name, (_, size) in pck_files(path).items()}


def pck_reader(path):
    """read(name): one game pack entry's bytes (entries are stored whole, never compressed)."""
    files = pck_files(path)

    def read(name):
        if name not in files:
            raise ValueError('missing game pack entry: ' + name)
        offset, size = files[name]
        with open(path, 'rb') as f:
            f.seek(offset)
            data = f.read(size)
        if len(data) != size:
            raise ValueError('truncated game pack')
        return data
    return read


def check_pack(path):
    """Read back a game pack exported from a DIRECT_PRESETS preset (the iOS game pack): no on-demand content."""
    entries = pck_entries(path)
    found = on_demand_entries(entries, '')
    if found:
        raise ValueError(f'on-demand pack content in a game pack: {len(found)} entries, e.g. {found[0]}')
    return dict(entries=len(entries), bytes=sum(entries.values()))


def ios_preset(text, short_version, build, internal=False):
    """export_presets.cfg's iOS preset staged as the dynamic farm release package (SEN-C-475), alone as preset 0: the
    Android release package's content (RAW_FILES in, ON_DEMAND and RELEASE_EXCLUDE_FILTER out), the owner's existing
    App Store Connect app (SEN-C-474#3) and an Xcode project only (signing, archive and upload are separate steps).
    internal (SEN-C-883): the Android internal package's content instead (only ON_DEMAND out) as IOS_INTERNAL_BUNDLE."""
    if not re.fullmatch(r'\d+\.\d+\.\d+', short_version):
        raise ValueError('the iOS version is three numbers')
    if not re.fullmatch(r'[1-9]\d{0,9}', build):
        raise ValueError('the iOS build is one number (the Android version code)')
    blocks = [b for b in re.split(r'(?m)(?=^\[preset\.\d+\]$)', text) if 'name="iOS"' in b.splitlines()]
    if len(blocks) != 1:
        raise ValueError('expected one iOS preset')
    header, options = re.split(r'(?m)^\[preset\.\d+\.options\]$', blocks[0])
    if 'platform="iOS"' not in header.splitlines():
        raise ValueError('expected an iOS preset')
    header = excluded_preset(raw_included(header), 'dynamic-farm-internal' if internal else 'dynamic-farm-release')
    header = re.sub(r'^\[preset\.\d+\]', '[preset.0]', header)
    header = replace_one(header, r'^runnable=(?:true|false)$', 'runnable=false')
    header = replace_one(header, r'^export_path="[^"\n]*"$', f'export_path="{IOS_PROJECT}.ipa"')
    bundle = IOS_INTERNAL_BUNDLE if internal else IOS_BUNDLE
    for key, value in (('application/app_store_team_id', IOS_TEAM), ('application/bundle_identifier', bundle),
                       ('application/short_version', short_version), ('application/version', build)):
        options = replace_one(options, rf'^{re.escape(key)}="[^"\n]*"$', f'{key}="{value}"')
    options = replace_one(options, r'^application/export_project_only=(?:true|false)$',
                          'application/export_project_only=true')
    return header + '[preset.0.options]' + options


def check_ios_pack(path, internal=False):
    """Read back the iOS game pack of ios_preset like a release APK (worker_apk.inspect_zip): the dynamic farm's raw
    files and scenes in, no on-demand content, C-422's exclusion, and the release package's exported settings.
    internal (SEN-C-883): the internal package's exported settings instead, and no C-422 exclusion (it keeps everything)."""
    entries = pck_entries(path)
    read = pck_reader(path)
    found = on_demand_entries(entries, '')
    if found:
        raise ValueError(f'on-demand pack content in a game pack: {len(found)} entries, e.g. {found[0]}')
    missing = [p for p in ('project.binary', 'mapbox_token.txt', *RAW_FILES) if p not in entries]
    missing += [s for s in IOS_SCENES if s not in entries and s + '.remap' not in entries]
    if missing:
        raise ValueError('missing dynamic farm payload in the game pack: ' + ', '.join(missing))
    if internal:
        config = exported_config(project_settings(read('project.binary')), 'dynamic-farm-internal')
        return dict(entries=len(entries), bytes=sum(entries.values()), config=config)
    # release_exclusion reads names as an APK stores them (assets/<res path>).
    exclusion = release_exclusion(['assets/' + n for n in entries], lambda n: read(n.removeprefix('assets/')))
    config = exported_config(project_settings(read('project.binary')), 'dynamic-farm-release')
    return dict(entries=len(entries), bytes=sum(entries.values()), config=config, release_exclusion=exclusion)


def apk_filename(variant, version_name, version_code, commit, signed=False, local_qa=False):
    """The delivered file name of a dynamic farm APK; never carries "sensen" (C-142)."""
    if variant not in FILE_PREFIXES or (local_qa and variant != 'dynamic-farm-internal'):
        raise ValueError('unknown package variant')
    if not re.fullmatch(r'[0-9]+(?:\.[0-9]+)*', str(version_name)) or not re.fullmatch(r'[0-9]+', str(version_code)):
        raise ValueError('unexpected version')
    if not re.fullmatch(r'[0-9a-f]{8,40}', commit):
        raise ValueError('expected a commit SHA')
    state = 'signed' if signed else 'unsigned'
    prefix = LOCAL_QA_FILE_PREFIX if local_qa else FILE_PREFIXES[variant]
    return f'{prefix}-{version_name}-{version_code}-{commit[:8]}-{state}.apk'


def project_settings(blob):
    """Read Godot's exported `project.binary` (ECFG). Bool, int and string values; others are None."""
    def take(size):
        nonlocal at
        if at + size > len(blob):
            raise ValueError('truncated project.binary')
        at += size
        return blob[at - size:at]

    at = 0
    if take(4) != b'ECFG':
        raise ValueError('not an exported project.binary')
    settings = {}
    for _ in range(struct.unpack('<I', take(4))[0]):
        key = take(struct.unpack('<I', take(4))[0]).decode()
        value = take(struct.unpack('<I', take(4))[0])
        kind, flags = struct.unpack('<HH', value[:4]) if len(value) >= 4 else (None, 0)
        if key in settings:
            raise ValueError('duplicate project setting')
        if kind == 1 and len(value) == 8:
            settings[key] = struct.unpack('<I', value[4:])[0] != 0
        elif kind == 2 and len(value) in (8, 12):
            settings[key] = struct.unpack('<q' if flags & 1 else '<i', value[4:])[0]
        elif kind == 4 and len(value) >= 8:
            size = struct.unpack('<I', value[4:8])[0]
            if len(value) != 8 + size + -size % 4:
                raise ValueError('malformed project.binary string')
            settings[key] = value[8:8 + size].decode()
        else:
            settings[key] = None
    if at != len(blob):
        raise ValueError('trailing data in project.binary')
    return settings


def exported_config(settings, variant, local_qa=False):
    """Check the exported Journey settings for a variant (local_qa: SEN-C-758's local QA package, an internal package at
    a local QA server address) and return them for the build record."""
    if variant not in VARIANTS or (local_qa and variant != 'dynamic-farm-internal'):
        raise ValueError('unknown package variant')
    if any(OVERRIDDEN.match(key) for key in settings):
        raise ValueError('feature-tag override of a Journey setting in export')
    s = {key[len('sensen/'):]: value for key, value in settings.items() if key.startswith('sensen/')}
    unknown = ({key for key in s if key.startswith('dynamic_farm/')} - set(INTERNAL_SETTINGS) - {VERSION_CODE} |
               {key for key in s if key.startswith('account/')})
    urls = [s.get(key) for key in URL_KEYS]
    config = dict(variant=variant, online_qa=s.get('network/online_qa', False), journey_base_url=urls[0],
                  journey_mobile_base_url=urls[1], fixed_server=s.get(FIXED_SERVER, False),
                  **{key.split('/')[1]: s.get(key, False) for key in INTERNAL_SETTINGS})
    if LOAD_TRACE in s:
        if variant not in ('dynamic-farm', 'dynamic-farm-internal') or s[LOAD_TRACE] is not True:
            raise ValueError('load trace outside a preview or internal package')
        config['load_trace'] = True
    if QA_OUTFIT in s:
        if (variant not in ('dynamic-farm', 'dynamic-farm-internal') or not isinstance(s[QA_OUTFIT], str)
                or not QA_OUTFIT_SPEC.fullmatch(s[QA_OUTFIT])):
            raise ValueError('QA outfit outside a preview or internal package')
        config['qa_outfit'] = s[QA_OUTFIT]
    if VERSION_CODE in s:
        if variant == 'android' or type(s[VERSION_CODE]) is not int or s[VERSION_CODE] <= 0:
            raise ValueError('version code outside a dynamic farm package, or not a versionCode')
        config['version_code'] = s[VERSION_CODE]
    if GUEST_PLAY in s:
        raise ValueError('guest entry (install-and-play) in a package; there is none since C-146')
    if unknown:
        raise ValueError('unexpected dynamic farm setting in export')
    if variant == 'dynamic-farm-release':
        if config['online_qa'] is not True or any(s.get(key) is not True for key in RELEASE_SETTINGS):
            raise ValueError('release package must keep Net from signing in anonymously and enable its settings')
        if 'dynamic_farm/reselect' in s:
            raise ValueError('reselect in the release package')
        if DEBUG_COINS in s:
            raise ValueError('debug coins in the release package')
        if urls != [RELEASE_TARGET, RELEASE_TARGET]:
            raise ValueError('release package must point only at the production service')
        if [settings.get(key) for key in USER_DIR_KEYS] != [True, PREVIEW_USER_DIR]:
            raise ValueError('release package must keep the preview user directory')
        return config
    if FIXED_SERVER in s:
        raise ValueError('fixed server outside the release package')
    if RELEASE_TARGET in urls:
        raise ValueError('production dynamic farm service outside the release package')
    internal = variant == 'dynamic-farm-internal'
    if internal:
        if config['online_qa'] is not True or any(s.get(key) is not True for key in INTERNAL_SETTINGS):
            raise ValueError('internal package must keep Net isolated and enable its internal settings')
        if local_qa:
            if urls[0] != urls[1]:
                raise ValueError('local QA package must point both Journey URLs at one local QA server address')
            local_qa_target(urls[0])
            config['local_qa'] = True
            return config
        if urls[0] != urls[1] or urls[0] not in APPROVED_TARGETS:
            raise ValueError('internal package must point only at the approved target')
        return config
    if any(key in s for key in INTERNAL_SETTINGS):
        raise ValueError('internal-only settings in a non-internal package')
    if any(url in APPROVED_TARGETS for url in urls):
        raise ValueError('internal target in a non-internal package')
    if variant == 'dynamic-farm' and (config['online_qa'] is not True or urls != [DISABLED, DISABLED]):
        raise ValueError('isolated preview must keep Journey disabled')
    if variant == 'android' and config['online_qa'] is not False:
        raise ValueError('release-configuration package must not be isolated for QA')
    return config


if __name__ == '__main__':
    # Early check for build_worker_apk.sh, before any staging or tool start.
    # `plugins VARIANT`: the Android plugins to prepare for that variant, one per line.
    # `exclude-presets FILE`: add ON_DEMAND to the DIRECT_PRESETS in an export_presets.cfg, in place.
    # `check-pack PCK`: read back a game pack (the iOS one) and print its entry count and bytes.
    try:
        if len(sys.argv) == 3 and sys.argv[1] == 'plugins':
            print('\n'.join(android_plugins(sys.argv[2])))
        elif len(sys.argv) == 3 and sys.argv[1] == 'check-target':
            internal_target(sys.argv[2])
        elif len(sys.argv) == 3 and sys.argv[1] == 'check-local-target':
            local_qa_target(sys.argv[2])
        elif len(sys.argv) == 3 and sys.argv[1] == 'exclude-presets':
            presets = Path(sys.argv[2])
            presets.write_text(excluded_presets(presets.read_text()))
        elif len(sys.argv) == 3 and sys.argv[1] == 'check-pack':
            print(json.dumps(check_pack(sys.argv[2]), sort_keys=True))
        # `ios-preset FILE [VERSION]`: FILE becomes the staged iOS preset alone, with the Android release preset's
        # version name (or VERSION) and version code as the iOS version and build; prints them.
        # `ios-internal-preset FILE [VERSION]`: the same as the iOS internal package (SEN-C-883).
        elif len(sys.argv) in (3, 4) and sys.argv[1] in ('ios-preset', 'ios-internal-preset'):
            presets = Path(sys.argv[2])
            text = presets.read_text()
            name, code = android_version(text)
            version = sys.argv[3] if len(sys.argv) == 4 else name
            presets.write_text(ios_preset(text, version, code, sys.argv[1] == 'ios-internal-preset'))
            print(json.dumps(dict(version=version, build=code, android_version=name), sort_keys=True))
        # `check-ios-pack PCK` / `check-ios-internal-pack PCK`: read back the iOS release / internal game pack; prints
        # what was checked.
        elif len(sys.argv) == 3 and sys.argv[1] in ('check-ios-pack', 'check-ios-internal-pack'):
            print(json.dumps(check_ios_pack(sys.argv[2], sys.argv[1] == 'check-ios-internal-pack'), sort_keys=True))
        else:
            raise ValueError('usage: dynamic_farm_export.py check-target URL | check-local-target URL | plugins VARIANT'
                             ' | exclude-presets FILE | check-pack PCK | ios-preset FILE [VERSION]'
                             ' | ios-internal-preset FILE [VERSION] | check-ios-pack PCK | check-ios-internal-pack PCK')
    except ValueError as exc:
        raise SystemExit(str(exc))
