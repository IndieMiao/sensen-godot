import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from check_export_inputs import check_template
import dynamic_farm_export as farm
import gradle_dist_seed as seeding
from worker_apk import inspect, inspect_zip, worker_preset

ROOT = Path(__file__).resolve().parents[2]
PRESETS = (ROOT / 'export_presets.cfg').read_text()
PROJECT = (ROOT / 'project.godot').read_text()
FILES = ('AndroidManifest.xml', 'classes.dex', 'assets/project.binary', 'assets/mapbox_token.txt',
         'lib/arm64-v8a/libgodot_android.so', 'lib/arm64-v8a/libmapbox-maps.so',
         'lib/arm64-v8a/libmapbox-common.so', 'lib/arm64-v8a/liblkjingle_peerconnection_so.so')
TARGET = farm.APPROVED_TARGETS[0]
# SEN-C-740: aapt dump badging's feature group for the voice hardware declared not required, and (IMPLIED_VOICE_FEATURES)
# for a manifest that leaves it implied by RECORD_AUDIO and BLUETOOTH — both copied from aapt 37.0.0's real output.
VOICE_FEATURES = ["feature-group: label=''", "  uses-gl-es: '0x30000'",
                  "  uses-feature-not-required: name='android.hardware.bluetooth'",
                  "  uses-feature-not-required: name='android.hardware.microphone'",
                  "  uses-feature: name='android.hardware.faketouch'",
                  "  uses-implied-feature: name='android.hardware.faketouch' reason='default feature for all apps'"]
IMPLIED_VOICE_FEATURES = [
    "feature-group: label=''", "  uses-gl-es: '0x30000'", "  uses-feature: name='android.hardware.bluetooth'",
    "  uses-implied-feature: name='android.hardware.bluetooth' reason='requested android.permission.BLUETOOTH permission, "
    "and targetSdkVersion > 4'",
    "  uses-feature: name='android.hardware.faketouch'",
    "  uses-implied-feature: name='android.hardware.faketouch' reason='default feature for all apps'",
    "  uses-feature: name='android.hardware.microphone'",
    "  uses-implied-feature: name='android.hardware.microphone' reason='requested android.permission.RECORD_AUDIO permission'"]


def products(sources, scenes):
    # One imported file (from a source's .import) and one converted scene copy (named by the md5 of its res:// path),
    # as an APK stores them.
    imported = next(re.search(r'"res://(\.godot/imported/[^"]+)"', path.read_text())[1]
                    for path in sorted((ROOT / sources).rglob('*.import')))
    scene = next(path for path in sorted((ROOT / scenes).rglob('*.tscn')))
    digest = hashlib.md5(('res://' + scene.relative_to(ROOT).as_posix()).encode()).hexdigest()
    return ('assets/' + imported, f'assets/.godot/exported/133200997/export-{digest}-{scene.stem}.scn')


def pointers(sources, scenes):
    # The .import and .remap entries that point at products(sources, scenes), as an APK stores them next to the
    # converted files. A release readback (C-422) refuses converted files that nothing remaining points at.
    source = next(path for path in sorted((ROOT / sources).rglob('*.import')))
    scene = next(path for path in sorted((ROOT / scenes).rglob('*.tscn')))
    imported, exported = (p.removeprefix('assets/') for p in products(sources, scenes))
    return {'assets/' + source.relative_to(ROOT).as_posix(): f'dest_files=["res://{imported}"]\n'.encode(),
            'assets/' + scene.relative_to(ROOT).as_posix() + '.remap': f'path="res://{exported}"\n'.encode()}


# SEN-C-429 review (V-1513): the packs' imported products and converted scenes live outside assets/avatar/packs/.
ON_DEMAND_PRODUCTS = products('assets/avatar/packs', 'assets/avatar/packs')
BUILT_IN_PRODUCTS = products('assets/avatar/source', 'assets/avatar/parts')
BUILT_IN_POINTERS = pointers('assets/avatar/source', 'assets/avatar/parts')
SCENES = tuple('assets/scenes/dynamic_farm/' + name + '.tscn.remap'
               for name in ('dynamic_farm_map', 'dynamic_farm_host', 'dynamic_farm'))
# SEN-C-542: party voice in a dynamic farm package too (the friends' voice team): its SDK's native library is there.
FARM_FILES = FILES + SCENES + tuple('assets/' + path for path in farm.RAW_FILES)


def encode_settings(settings):
    # Godot's ECFG layout: pascal key, then the encoded Variant (bool / string) with its length.
    def variant(value):
        if isinstance(value, bool):
            return struct.pack('<II', 1, value)
        if isinstance(value, int):   # SEN-C-749's version code: a 32-bit int
            return struct.pack('<HHi', 2, 0, value)
        data = value.encode()
        return struct.pack('<II', 4, len(data)) + data + b'\0' * (-len(data) % 4)
    out = b'ECFG' + struct.pack('<I', len(settings))
    for key, value in settings.items():
        encoded = variant(value)
        out += struct.pack('<I', len(key.encode())) + key.encode() + struct.pack('<I', len(encoded)) + encoded
    return out


def exported_settings(variant):
    # What an export of the staged project carries, from the same staging code the build script runs.
    from configparser import ConfigParser
    # SEN-C-749: with the Android preset's versionCode, as build_worker_apk.sh stages it.
    text = PROJECT if variant == 'android' else farm.staged_project(
        PROJECT, TARGET if variant == 'dynamic-farm-internal' else None, variant == 'dynamic-farm-release',
        version_code=farm.android_version(PRESETS)[1])
    config = ConfigParser(interpolation=None)
    config.optionxform = str
    config.read_string(text[text.index('[application]'):])
    return {f'{section}/{key}': int(value) if key == farm.VERSION_CODE else
            value == 'true' if value in ('true', 'false') else value.strip('"')
            for section in ('application', 'sensen') for key, value in config[section].items()}


LOCAL_TARGET = 'http://127.0.0.1:4797/v1'
LOCAL_QA_FILES = FARM_FILES + tuple('lib/x86_64/' + library for library in farm.NATIVE_LIBRARIES)


def local_qa_settings():
    # SEN-C-758: what an export of the staged local QA project carries.
    from configparser import ConfigParser
    # SEN-C-749: with the Android preset's versionCode, as build_worker_apk.sh stages it.
    text = farm.staged_project(PROJECT, LOCAL_TARGET, local_qa=True, version_code=farm.android_version(PRESETS)[1])
    config = ConfigParser(interpolation=None)
    config.optionxform = str
    config.read_string(text[text.index('[application]'):])
    return {f'{section}/{key}': int(value) if key == farm.VERSION_CODE else
            value == 'true' if value in ('true', 'false') else value.strip('"')
            for section in ('application', 'sensen') for key, value in config[section].items()}


# SEN-C-881: real `apksigner verify --verbose --print-certs` output of build-tools 36.1.0 and 37.0.0 for one APK signed
# with a throwaway test key (v2+v3 by default, v2 only, v1 only; rotation adds a second key for minSdkVersion 33).
APKSIGNER_FIXTURES = Path(__file__).resolve().parent / 'fixtures/apksigner'
SAMPLE_SIGNER = 'e24a3e15f8e2999f9f0bb8821cabb256726c2c87ea662a20176b97269a79446c'
APKSIGNER_OUTPUT = {version: {sample: (APKSIGNER_FIXTURES / f'{version}-{sample}.txt').read_text()
                              for sample in ('v2-v3', 'v2', 'v1')} for version in ('36.1.0', '37.0.0')}
ROTATED_APKSIGNER_OUTPUT = {version: (APKSIGNER_FIXTURES / f'{version}-rotation.txt').read_text()
                            for version in ('36.1.0', '37.0.0')}


class WorkerAPK(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.apk = self.tmp / 'fixture.apk'
        self.cfg, self.identity = worker_preset(PRESETS)

    def fixture(self, files=FILES, settings=None, contents=None):
        with zipfile.ZipFile(self.apk, 'w') as z:
            for name in files:
                z.writestr(name, encode_settings(settings or exported_settings('android'))
                           if name == 'assets/project.binary' else (contents or {}).get(name, b'fixture'))

    def test_generated_preset_is_unsigned_only_and_keeps_identity(self):
        self.assertEqual(self.cfg.count('[preset.0]'), 1)
        self.assertNotIn('[preset.1', self.cfg)
        self.assertIn('package/signed=false\n', self.cfg)
        self.assertIn('runnable=false\n', self.cfg)
        self.assertNotIn('package/signed=true', self.cfg)
        self.assertEqual(worker_preset(self.cfg), (self.cfg, self.identity))
        self.assertEqual(self.identity['package'], 'com.sensen.journeypreview')

    def test_dynamic_variant_is_standalone_and_idempotent(self):
        preset, identity = worker_preset(PRESETS, 'dynamic-farm')
        self.assertEqual(identity, dict(self.identity, package=farm.PACKAGE))
        self.assertEqual(worker_preset(preset, 'dynamic-farm'), (preset, identity))
        self.assertIn('package/signed=false', preset)
        self.assertIn('runnable=false', preset)
        for path in farm.RAW_FILES:
            self.assertIn(path, preset)
        with self.assertRaises(ValueError):
            worker_preset(PRESETS.replace('mapbox_token.txt', 'absent.txt'), 'dynamic-farm')

    def test_dynamic_project_prevents_journey_boot(self):
        from configparser import ConfigParser
        project = (ROOT / 'project.godot').read_text()
        staged = farm.staged_project(project)
        config = ConfigParser(interpolation=None)
        config.read_string(staged[staged.index('[application]'):])
        self.assertEqual(config['application']['run/main_scene'], '"' + farm.MAP_SCENE + '"')
        self.assertTrue(config['application'].getboolean('config/use_custom_user_dir'))
        self.assertTrue(config['sensen'].getboolean('network/online_qa'))
        self.assertEqual(config['sensen']['network/mobile_base_url'], '"http://127.0.0.1:9"')
        self.assertIn('net', config['autoload'])
        with self.assertRaises(ValueError):
            farm.staged_project(project.replace('[sensen]', '[sensen]\nnetwork/online_qa=false'))

    def test_dynamic_readback_rejects_missing_map_or_scenery_payload(self):
        for missing in ('modules/dynamic_farm/map/config.json', 'assets/dynamic_farm/499-art-recipe.json', None):
            self.fixture(tuple(name for name in FARM_FILES if name != 'assets/' + str(missing)),
                         exported_settings('dynamic-farm'))
            if missing:
                with self.assertRaises(ValueError):
                    inspect_zip(self.apk, True, 'dynamic-farm')
            else:
                inspect_zip(self.apk, True, 'dynamic-farm')

    def test_dynamic_packages_carry_google_sign_in_and_voice_but_no_webview_or_notifications(self):
        # C-272: the main farm keeps its four plugins; every dynamic farm variant Google sign-in and, since SEN-C-542,
        # party voice for the friends' voice team.
        self.assertEqual(farm.android_plugins('android'), ('voice', 'webview', 'google_signin', 'notify'))
        for variant in farm.PACKAGES:
            with self.subTest(variant=variant):
                self.assertEqual(farm.android_plugins(variant), ('voice', 'google_signin'))
                cli = subprocess.run(['python3', '-B', ROOT / 'tools/android/dynamic_farm_export.py', 'plugins', variant],
                                     capture_output=True, text=True, check=True)
                self.assertEqual(cli.stdout.split(), ['voice', 'google_signin'])
        for plugin in farm.PLUGINS:
            self.assertTrue((ROOT / f'tools/android/prepare_{plugin}_plugin.py').is_file())
        with self.assertRaises(ValueError):
            farm.android_plugins('dynamic-farm-play')
        bad = subprocess.run(['python3', '-B', ROOT / 'tools/android/dynamic_farm_export.py', 'plugins', 'other'],
                             capture_output=True)
        self.assertNotEqual(bad.returncode, 0)
        script = (ROOT / 'tools/android/build_worker_apk.sh').read_text()
        self.assertIn('dynamic_farm_export.py plugins "$variant"', script)
        self.assertNotRegex(script, r'for plugin in voice')

    def test_every_package_requires_the_voice_sdk(self):
        # SEN-C-542: a dynamic farm package without LiveKit's native library is refused, as the main farm's is.
        self.fixture(FARM_FILES, exported_settings('dynamic-farm-release'))
        inspect_zip(self.apk, True, 'dynamic-farm-release')
        self.fixture(tuple(name for name in FARM_FILES if name != farm.VOICE_LIBRARY), exported_settings('dynamic-farm-release'))
        with self.assertRaisesRegex(ValueError, 'missing Android'):
            inspect_zip(self.apk, True, 'dynamic-farm-release')
        self.fixture(tuple(name for name in FILES if name != farm.VOICE_LIBRARY))
        with self.assertRaisesRegex(ValueError, 'missing Android'):
            inspect_zip(self.apk, True)   # the main farm package still carries party voice

    def test_every_package_leaves_the_on_demand_packs_out(self):
        # SEN-C-429: the part packs reach players as downloads only. SEN-C-442: the worker's source preset "Android"
        # carries ON_DEMAND itself (android_p0.sh and the editor export it directly); every worker preset is byte for
        # byte the one built from the source without it.
        android = [b for b in re.split(r'(?m)(?=^\[preset\.\d+\]$)', PRESETS) if 'name="Android"' in b.splitlines()]
        self.assertIn(',assets/avatar/packs/*"\n', android[0])
        bare = PRESETS.replace(android[0], android[0].replace(',assets/avatar/packs/*', ''), 1)
        self.assertNotIn('assets/avatar/packs', re.split(r'(?m)(?=^\[preset\.1\]$)', bare)[0])
        for variant in farm.VARIANTS:
            with self.subTest(variant=variant):
                preset, identity = worker_preset(PRESETS, variant)
                self.assertEqual(worker_preset(bare, variant), (preset, identity))
                excludes = re.search(r'^exclude_filter="([^"\n]*)"$', preset, re.M)[1].split(',')
                self.assertIn('assets/avatar/packs/*', excludes)
                self.assertIn('assets/avatar/source/*.fbx', excludes)   # the preset's own patterns stay
                self.assertEqual(len(excludes), len(set(excludes)))
                self.assertEqual(worker_preset(preset, variant), (preset, identity))

    def test_readback_refuses_on_demand_pack_content(self):
        for entry in ('assets/assets/avatar/packs/skin01/parts/cloth1_2.res', *ON_DEMAND_PRODUCTS):
            for variant, files in (('android', FILES), ('dynamic-farm-release', FARM_FILES)):
                with self.subTest(entry=entry, variant=variant):
                    self.fixture(files + (entry,), exported_settings(variant))
                    with self.assertRaisesRegex(ValueError, 'on-demand pack'):
                        inspect_zip(self.apk, True, variant)
        for variant, files in (('android', FILES), ('dynamic-farm-release', FARM_FILES)):
            self.fixture(files + ('assets/assets/avatar/parts/cloth1.res', *BUILT_IN_PRODUCTS, *BUILT_IN_POINTERS),
                         exported_settings(variant), BUILT_IN_POINTERS)
            inspect_zip(self.apk, True, variant)

    def test_direct_presets_carry_the_on_demand_exclusion(self):
        # SEN-C-433: iOS, Android P0, P0 Preview and Play are exported as they stand, and since SEN-C-442 "Android"
        # too (android_p0.sh, the editor); export_presets.cfg is in step with ON_DEMAND, which `exclude-presets` writes
        # into those five presets only.
        self.assertEqual(farm.excluded_presets(PRESETS), PRESETS)
        bare = PRESETS.replace(',assets/avatar/packs/*', '')
        self.assertEqual(bare.count('\n'), PRESETS.count('\n'))
        self.assertEqual(farm.excluded_presets(bare), PRESETS)
        for block in re.split(r'(?m)(?=^\[preset\.\d+\]$)', PRESETS)[1:]:
            name = re.search(r'^name="([^"\n]*)"$', block, re.M)[1]
            excludes = re.search(r'^exclude_filter="([^"\n]*)"$', block, re.M)[1].split(',')
            with self.subTest(preset=name):
                self.assertEqual(set(farm.ON_DEMAND) <= set(excludes), name in farm.DIRECT_PRESETS)
                self.assertEqual(len(excludes), len(set(excludes)))
        with self.assertRaisesRegex(ValueError, 'direct export preset'):
            farm.excluded_presets(PRESETS.replace('name="Android P0 Preview"', 'name="Android P0 Beta"'))
        with self.assertRaisesRegex(ValueError, 'direct export preset'):
            farm.excluded_presets(PRESETS + PRESETS[PRESETS.index('[preset.1]'):PRESETS.index('[preset.2]')])

    def test_cli_writes_the_exclusion_into_a_preset_file(self):
        presets = self.tmp / 'export_presets.cfg'
        presets.write_text(PRESETS.replace(',assets/avatar/packs/*', ''))
        script = Path(farm.__file__)
        subprocess.run(['python3', script, 'exclude-presets', presets], check=True)
        self.assertEqual(presets.read_text(), PRESETS)

    def test_game_pack_readback(self):
        # The iOS game pack (SEN-C-433): Godot 4.7's PCK format 4 file table, read back without the file data.
        def pack(names):
            table = struct.pack('<I', len(names))
            for name in names:
                data = name.encode() + b'\0' * (-len(name) % 4)
                table += struct.pack('<I', len(data)) + data + struct.pack('<QQ', 0, 7) + b'\0' * 20
            header = b'GDPC' + struct.pack('<5IQQ', 4, 4, 7, 2, 2, 104, 104 + 64) + b'\0' * 64
            path = self.tmp / 'fixture.pck'
            path.write_bytes(header + b'x' * 64 + table)
            return path
        base = ['project.binary', 'assets/avatar/parts/cloth1.res',
                *(name[len('assets/'):] for name in BUILT_IN_PRODUCTS)]
        self.assertEqual(farm.check_pack(pack(base)), dict(entries=len(base), bytes=7 * len(base)))
        for entry in ('assets/avatar/packs/skin01/parts/cloth1_2.res', *ON_DEMAND_PRODUCTS):
            with self.subTest(entry=entry), self.assertRaisesRegex(ValueError, 'on-demand pack'):
                farm.check_pack(pack(base + [entry[len('assets/'):] if entry.startswith('assets/.godot') else entry]))
        with self.assertRaisesRegex(ValueError, 'duplicate'):
            farm.check_pack(pack(base + base[:1]))
        path = pack(base)
        path.write_bytes(path.read_bytes()[:-30])
        with self.assertRaisesRegex(ValueError, 'truncated'):
            farm.check_pack(path)
        path.write_bytes(b'GDPC' + struct.pack('<5IQQ', 4, 4, 7, 2, 3, 0, 0))
        with self.assertRaisesRegex(ValueError, 'encrypted'):
            farm.check_pack(path)

    def test_ios_preset_is_the_release_package_in_the_existing_app(self):
        # SEN-C-475: the Android release package's content and the owner's App Store Connect app (SEN-C-474#3).
        preset = farm.ios_preset(PRESETS, '0.4.10', '2026112904')
        self.assertEqual(farm.ios_preset(preset, '0.4.10', '2026112904'), preset)
        self.assertEqual(re.findall(r'^\[preset\.[^\]]+\]$', preset, re.M), ['[preset.0]', '[preset.0.options]'])
        for line in ('name="iOS"', 'platform="iOS"', 'runnable=false', 'export_path="sensen.ipa"',
                     'application/bundle_identifier="app.gensen.maps"', 'application/app_store_team_id="XN4Z77ZX73"',
                     'application/short_version="0.4.10"', 'application/version="2026112904"',
                     'application/export_project_only=true'):
            self.assertIn(line, preset.splitlines())

        def filters(text):
            return [set(re.search(rf'^{key}="([^"\n]*)"$', text, re.M)[1].split(','))
                    for key in ('include_filter', 'exclude_filter')]
        android, _ = worker_preset(PRESETS, 'dynamic-farm-release')
        (include, exclude), (android_include, android_exclude) = filters(preset), filters(android)
        self.assertEqual(include, android_include)
        self.assertLessEqual(set(farm.RAW_FILES) | {'mapbox_token.txt'}, include)
        self.assertLessEqual(android_exclude, exclude)
        self.assertLessEqual(set(farm.ON_DEMAND) | set(farm.RELEASE_EXCLUDE_FILTER), exclude)
        self.assertEqual(farm.ios_preset(PRESETS, '0.17.0', '2026112904').count('short_version="0.17.0"'), 1)
        for version, build in (('0.4', '2026112904'), ('0.4.10', '0'), ('0.4.10', '20261129040'), ('0.4.10', '1.2')):
            with self.subTest(version=version, build=build), self.assertRaises(ValueError):
                farm.ios_preset(PRESETS, version, build)
        with self.assertRaisesRegex(ValueError, 'mapbox_token'):
            farm.ios_preset(PRESETS.replace('mapbox_token.txt', 'absent.txt'), '0.4.10', '2026112904')
        with self.assertRaisesRegex(ValueError, 'one iOS preset'):
            farm.ios_preset(PRESETS.replace('name="iOS"', 'name="iPhone"'), '0.4.10', '2026112904')

    def test_ios_internal_preset_is_the_internal_package_in_its_own_bundle(self):
        # SEN-C-883: the Android internal package's content for the simulator, beside (never as) the store app.
        preset = farm.ios_preset(PRESETS, '0.4.10', '2026112904', internal=True)
        self.assertEqual(farm.ios_preset(preset, '0.4.10', '2026112904', internal=True), preset)
        self.assertIn('application/bundle_identifier="app.gensen.maps.internal"', preset.splitlines())
        self.assertNotIn('application/bundle_identifier="app.gensen.maps"', preset.splitlines())
        include, exclude = [set(re.search(rf'^{key}="([^"\n]*)"$', preset, re.M)[1].split(','))
                            for key in ('include_filter', 'exclude_filter')]
        self.assertLessEqual(set(farm.RAW_FILES) | {'mapbox_token.txt'}, include)
        self.assertLessEqual(set(farm.ON_DEMAND), exclude)
        self.assertFalse(set(farm.RELEASE_EXCLUDE_FILTER) & exclude)

    def test_cli_stages_the_ios_preset_with_the_android_version(self):
        android = re.search(r'(?ms)^name="Android"$.*?^version/code=(\d+)$.*?^version/name="([^"]+)"$', PRESETS)
        presets = self.tmp / 'export_presets.cfg'
        script = Path(farm.__file__)
        for extra, version in (((), android[2]), (('0.17.0',), '0.17.0')):
            presets.write_text(PRESETS)
            out = subprocess.run(['python3', '-B', script, 'ios-preset', presets, *extra], capture_output=True, text=True,
                                 check=True).stdout
            self.assertEqual(json.loads(out), dict(version=version, build=android[1], android_version=android[2]))
            self.assertEqual(presets.read_text(), farm.ios_preset(PRESETS, version, android[1]))
        bad = subprocess.run(['python3', '-B', script, 'ios-preset', presets, '0.17'], capture_output=True)
        self.assertNotEqual(bad.returncode, 0)
        presets.write_text(PRESETS)
        subprocess.run(['python3', '-B', script, 'ios-internal-preset', presets], capture_output=True, check=True)
        self.assertEqual(presets.read_text(), farm.ios_preset(PRESETS, android[2], android[1], internal=True))

    def test_ios_game_pack_readback(self):
        # SEN-C-475: the iOS game pack is read back like a release APK, from the entries' own bytes.
        def pack(files):
            data, table = b'', struct.pack('<I', len(files))
            for name, content in files.items():
                encoded = name.encode() + b'\0' * (-len(name) % 4)
                table += struct.pack('<I', len(encoded)) + encoded + struct.pack('<QQ', len(data), len(content)) + b'\0' * 20
                data += content
            header = b'GDPC' + struct.pack('<5IQQ', 3, 4, 7, 2, 2, 104, 104 + len(data)) + b'\0' * 64
            path = self.tmp / 'ios.pck'
            path.write_bytes(header + data + table)
            return path
        kept = {'assets/ponds/art/caustic_web.png.import': b'[remap]\npath="res://.godot/imported/caustic_web.png-1.ctex"\n',
                '.godot/imported/caustic_web.png-1.ctex': b'texture'}
        base = {'project.binary': encode_settings(exported_settings('dynamic-farm-release')), 'mapbox_token.txt': b'pk',
                **{path: b'{}' for path in farm.RAW_FILES}, **{s + '.remap': b'[remap]\n' for s in farm.IOS_SCENES},
                **kept}
        record = farm.check_ios_pack(pack(base))
        self.assertEqual(record['entries'], len(base))
        self.assertEqual(record['bytes'], sum(map(len, base.values())))
        self.assertEqual(record['config']['journey_base_url'], farm.RELEASE_TARGET)
        self.assertEqual(record['release_exclusion']['converted_entries'], 1)
        for change, message in (({'assets/avatar/packs/skin01/parts/cloth1_2.res': b'x'}, 'on-demand pack'),
                                ({'assets/rooms/bakery/room.glb.import': b'x'}, 'excluded'),
                                ({'.godot/imported/orphan.ctex': b'x'}, 'no remaining'),
                                ({farm.RAW_FILES[0]: None}, 'missing'),
                                ({farm.IOS_SCENES[0] + '.remap': None}, 'missing'),
                                ({'project.binary': encode_settings(exported_settings('dynamic-farm'))}, 'release')):
            files = {k: v for k, v in {**base, **change}.items() if v is not None}
            with self.subTest(change=list(change)), self.assertRaisesRegex(ValueError, message):
                farm.check_ios_pack(pack(files))
        # SEN-C-883: the internal pack keeps C-422's directories and must carry the internal package's settings.
        internal = {**base, 'project.binary': encode_settings(exported_settings('dynamic-farm-internal')),
                    'assets/rooms/bakery/room.glb.import': b'x'}
        record = farm.check_ios_pack(pack(internal), internal=True)
        self.assertEqual(record['config']['journey_base_url'], farm.APPROVED_TARGETS[0])
        self.assertNotIn('release_exclusion', record)
        for change, message in (({'project.binary': base['project.binary']}, 'release package'),
                                ({'assets/avatar/packs/skin01/parts/cloth1_2.res': b'x'}, 'on-demand pack'),
                                ({farm.RAW_FILES[0]: None}, 'missing')):
            files = {k: v for k, v in {**internal, **change}.items() if v is not None}
            with self.subTest(internal=list(change)), self.assertRaisesRegex(ValueError, message):
                farm.check_ios_pack(pack(files), internal=True)

    def test_dynamic_readback_records_requires_voice_and_refuses_unused_permissions(self):
        preset, identity = worker_preset(PRESETS, 'dynamic-farm-release')
        badging = "package: name='{package}' versionCode='{version_code}' versionName='{version_name}'\n".format(**identity)
        used = ["uses-permission: name='android.permission.INTERNET'",
                "uses-permission: name='android.permission.ACCESS_NETWORK_STATE'"] + [
                f"uses-permission: name='{p}'" + (" maxSdkVersion='30'" if p == 'android.permission.BLUETOOTH' else '')
                for p in farm.FARM_VOICE_PERMISSIONS] + VOICE_FEATURES
        self.fixture(FARM_FILES, exported_settings('dynamic-farm-release'))
        with patch('worker_apk.checked_output', side_effect=['', badging + '\n'.join(used)]):
            result = inspect(self.apk, identity, self.tmp, variant='dynamic-farm-release')
        self.assertEqual(result['permissions'], sorted(['android.permission.ACCESS_NETWORK_STATE', 'android.permission.INTERNET',
                                                        *farm.FARM_VOICE_PERMISSIONS]))
        self.assertEqual(result['optional_features'], ['android.hardware.bluetooth', 'android.hardware.microphone'])
        # SEN-C-542: a dynamic farm package without the voice plugin's permissions is refused (SEN-C-740: BLUETOOTH too).
        self.assertIn('android.permission.BLUETOOTH', farm.FARM_VOICE_PERMISSIONS)
        for permission in farm.FARM_VOICE_PERMISSIONS:
            with self.subTest(missing=permission), \
                 patch('worker_apk.checked_output',
                       side_effect=['', badging + '\n'.join(u for u in used if f"name='{permission}'" not in u)]), \
                 self.assertRaisesRegex(ValueError, 'voice permission missing'):
                inspect(self.apk, identity, self.tmp, variant='dynamic-farm-release')
        for permission in farm.FARM_FORBIDDEN_PERMISSIONS:
            with self.subTest(permission=permission), \
                 patch('worker_apk.checked_output',
                       side_effect=['', badging + '\n'.join(used + [f"uses-permission: name='{permission}'"])]), \
                 self.assertRaisesRegex(ValueError, 'not used by the dynamic farm'):
                inspect(self.apk, identity, self.tmp, variant='dynamic-farm-release')
        # SEN-C-740: BLUETOOTH only up to Android 11 (LiveKit audioswitch's maxSdkVersion 30).
        bluetooth = "uses-permission: name='android.permission.BLUETOOTH' maxSdkVersion='30'"
        for line in ("uses-permission: name='android.permission.BLUETOOTH'",
                     "uses-permission: name='android.permission.BLUETOOTH' maxSdkVersion='31'"):
            with self.subTest(bluetooth=line), \
                 patch('worker_apk.checked_output',
                       side_effect=['', badging + '\n'.join(line if u == bluetooth else u for u in used)]), \
                 self.assertRaisesRegex(ValueError, 'not limited to maxSdkVersion 30'):
                inspect(self.apk, identity, self.tmp, variant='dynamic-farm-release')
        # SEN-C-740 (C-737#27): the microphone and Bluetooth are not required. Left implied (aapt's own lines for a
        # manifest without the declarations), declared required, or not listed at all: refused.
        for feature in farm.VOICE_OPTIONAL_FEATURES:
            optional = f"  uses-feature-not-required: name='{feature}'"
            for change in ([f"  uses-feature: name='{feature}'",
                            f"  uses-implied-feature: name='{feature}' reason='requested a permission'"],
                           [f"  uses-feature: name='{feature}'"], []):
                lines = [x for u in used for x in (change if u == optional else [u])]
                with self.subTest(feature=feature, change=change), \
                     patch('worker_apk.checked_output', side_effect=['', badging + '\n'.join(lines)]), \
                     self.assertRaisesRegex(ValueError, 'voice hardware not marked not required.*' + re.escape(feature)):
                    inspect(self.apk, identity, self.tmp, variant='dynamic-farm-release')
        # The real aapt output of a manifest with the voice permissions and no declarations (aapt 37.0.0, SEN-C-740).
        with patch('worker_apk.checked_output', side_effect=['', badging + '\n'.join(
                [u for u in used if u not in VOICE_FEATURES] + IMPLIED_VOICE_FEATURES)]), \
             self.assertRaisesRegex(ValueError, 'voice hardware not marked not required'):
            inspect(self.apk, identity, self.tmp, variant='dynamic-farm-release')
        # The main farm package keeps voice and notifications: recorded, not refused.
        self.fixture()
        badging = "package: name='{package}' versionCode='{version_code}' versionName='{version_name}'\n".format(**self.identity)
        record = "uses-permission: name='android.permission.RECORD_AUDIO'"
        with patch('worker_apk.checked_output', side_effect=['', badging + record]):
            self.assertEqual(inspect(self.apk, self.identity, self.tmp)['permissions'], ['android.permission.RECORD_AUDIO'])

    def test_voice_manifest_marks_the_implied_hardware_not_required(self):
        # SEN-C-740: prepare_voice_plugin declares the microphone and Bluetooth not required, once, before <application>.
        from prepare_voice_plugin import voice_manifest
        manifest = (ROOT / 'tools/android/overlay/AndroidManifest.xml').read_text()   # setup_android_build.sh's
        once = voice_manifest(manifest)
        self.assertEqual(voice_manifest(once), once)
        head = once[:once.index('    <application\n')]
        for feature in farm.VOICE_OPTIONAL_FEATURES:
            self.assertEqual(head.count(f'<uses-feature android:name="{feature}" android:required="false" />'), 1)
            self.assertEqual(once.count(f'android:name="{feature}"'), 1)
        for permission in ('RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS', 'BLUETOOTH_CONNECT'):
            self.assertEqual(head.count(f'<uses-permission android:name="android.permission.{permission}" />'), 1)
        self.assertEqual(once.count('org.godotengine.plugin.v2.GodotVoice'), 1)

    def test_internal_target_is_the_approved_test_service_only(self):
        self.assertEqual(farm.internal_target(TARGET), 'https://aliyun-sh-plane.taildf0ff5.ts.net:8443/v1')
        for bad in ['https://farm.sensenjoy.cn/v1', 'https://farm.sensenjoy.cn/preview/journey/v1',  # production
                    'https://sub.sensenjoy.cn/v1', 'http://192.168.124.53:3150/v1',  # other / devserver P0
                    'http://127.0.0.1:3110/v1', farm.DISABLED, '', TARGET + '/', TARGET + ' ', ' ' + TARGET,
                    TARGET.replace('https', 'http'), TARGET.replace(':8443', ''), TARGET.replace(':8443', ':443'),
                    TARGET.replace('/v1', '/v2'), TARGET.replace('https://', 'https://user@'),
                    TARGET.replace('.ts.net', '.ts.net.example.com'), TARGET.upper(), TARGET + '?x=1', TARGET + '#v']:
            with self.subTest(url=bad), self.assertRaisesRegex(ValueError, 'unapproved'):
                farm.internal_target(bad)
            with self.subTest(url=bad), self.assertRaisesRegex(ValueError, 'unapproved'):
                farm.staged_project(PROJECT, bad)

    def test_internal_settings_only_in_the_explicit_internal_project(self):
        internal, isolated = exported_settings('dynamic-farm-internal'), exported_settings('dynamic-farm')
        release = exported_settings('android')
        for key in ('sensen/network/base_url', 'sensen/network/mobile_base_url'):
            self.assertEqual(internal[key], TARGET)
            self.assertEqual(isolated[key], farm.DISABLED)
            self.assertNotIn(release[key], (TARGET, farm.DISABLED))
        self.assertIs(internal['sensen/network/online_qa'], True)  # Net never boots; the map reloads only a saved account.
        self.assertIs(isolated['sensen/network/online_qa'], True)
        self.assertNotIn('sensen/network/online_qa', release)
        for key in ('sensen/dynamic_farm/reselect', 'sensen/dynamic_farm/account_restore', 'sensen/dynamic_farm/own_farm',
                    'sensen/dynamic_farm/debug_coins'):
            self.assertIs(internal[key], True)
            self.assertNotIn(key, isolated)
            self.assertNotIn(key, release)
        # No guest entry (C-146): C-100's install-and-play switch is in no package.
        for settings in (internal, isolated, release, exported_settings('dynamic-farm-release')):
            self.assertNotIn('sensen/dynamic_farm/guest_play', settings)
        self.assertNotIn('sensen/dynamic_farm/fake_claims', internal)
        # The device stand-in save (C-34; the market and carpenter use it too, C-59) never ships in any package.
        for settings in (internal, isolated, release):
            self.assertNotIn('sensen/dynamic_farm/local_farm_save', settings)
        self.assertEqual(internal['application/config/custom_user_dir_name'], 'DynamicFarmInternal')
        for setting in ('dynamic_farm/reselect=false', 'dynamic_farm/fake_claims=true', 'dynamic_farm/local_farm_save=true',
                        'dynamic_farm/reselect.mobile=true',
                        'network/base_url.android="https://farm.sensenjoy.cn/v1"', 'network/online_qa.mobile=false'):
            source = PROJECT.replace('[sensen]', '[sensen]\n' + setting)
            for target, release in ((None, False), (TARGET, False), (None, True)):
                with self.subTest(setting=setting, target=target), self.assertRaisesRegex(ValueError, 'pre-existing'):
                    farm.staged_project(source, target, release)

    def test_release_project_is_fixed_to_production_with_own_farm_and_the_email_account_panel(self):
        release = exported_settings('dynamic-farm-release')
        self.assertEqual(farm.RELEASE_TARGET, 'https://farm.sensenjoy.cn/dynamicfarm/v1')
        for key in ('sensen/network/base_url', 'sensen/network/mobile_base_url'):
            self.assertEqual(release[key], farm.RELEASE_TARGET)
        # Net never boots, so nothing signs in anonymously; the map reloads only a saved account sign-in.
        self.assertIs(release['sensen/network/online_qa'], True)
        for key in ('sensen/dynamic_farm/own_farm', 'sensen/dynamic_farm/account_restore', 'sensen/network/fixed_server'):
            self.assertIs(release[key], True)
        # No account/* setting: email sign-up, password reset (C-101) and Google sign-in (C-172) are all offered.
        self.assertEqual([key for key in release if key.startswith('sensen/account/')], [])
        # No guest entry (C-146): install-and-play (C-100) is gone.
        for key in ('sensen/dynamic_farm/reselect', 'sensen/dynamic_farm/fake_claims', 'sensen/dynamic_farm/local_farm_save',
                    'sensen/dynamic_farm/guest_play', 'sensen/dynamic_farm/debug_coins'):
            self.assertNotIn(key, release)
        # The 0.4.1 preview's user directory, which this package replaces in place.
        self.assertEqual(release['application/config/custom_user_dir_name'],
                         exported_settings('dynamic-farm')['application/config/custom_user_dir_name'])
        for variant in ('dynamic-farm', 'dynamic-farm-internal', 'android'):
            settings = exported_settings(variant)
            self.assertNotIn('sensen/network/fixed_server', settings)
            self.assertNotIn(farm.RELEASE_TARGET, settings.values())
        # No target can be chosen for it, approved or not.
        for target in (TARGET, farm.RELEASE_TARGET, 'https://farm.sensenjoy.cn/preview/p0/v1'):
            with self.subTest(target=target), self.assertRaises(ValueError):
                farm.staged_project(PROJECT, target, True)
        for setting in ('account/invite_only=true', 'account/invite_only=false', 'network/fixed_server=true',
                        'network/fixed_server.mobile=false'):
            for release_build in (False, True):
                with self.subTest(setting=setting, release=release_build), self.assertRaisesRegex(ValueError, 'pre-existing'):
                    farm.staged_project(PROJECT.replace('[sensen]', '[sensen]\n' + setting), None, release_build)

    def test_release_google_web_client_is_an_audience_of_the_production_server(self):
        # V-315: the package asks Google for ID tokens issued to this web client, so it is the token's aud;
        # the production compose must accept it or Google sign-in fails with GOOGLE_TOKEN_BAD_AUDIENCE.
        staged = farm.staged_project(PROJECT, None, True)
        self.assertNotRegex(staged, r'(?m)^auth/google_web_client_id\.')
        web_client = exported_settings('dynamic-farm-release')['sensen/auth/google_web_client_id']
        self.assertRegex(web_client, r'\.apps\.googleusercontent\.com$')
        compose = (ROOT / 'server' / 'deploy' / 'dynamicfarm' / 'compose.yml').read_text()
        audiences = re.search(r'(?m)^ {6}GOOGLE_CLIENT_IDS: (.+)$', compose).group(1)
        self.assertIn(web_client, [audience.strip() for audience in audiences.split(',')])

    def test_no_package_hides_google_sign_in(self):
        # C-101 hid Google in the dynamic farm packages until it was scheduled; C-172 opens it (owner C-101#206).
        for variant in farm.VARIANTS:
            with self.subTest(variant=variant):
                self.assertNotIn('sensen/account/google_off', exported_settings(variant))
        self.assertNotRegex(PROJECT, r'(?m)^account/google_off')
        for setting in ('account/google_off=true', 'account/google_off=false', 'account/google_off.android=false'):
            for target, release in ((None, False), (TARGET, False), (None, True)):
                with self.subTest(setting=setting, target=target, release=release), \
                        self.assertRaisesRegex(ValueError, 'pre-existing'):
                    farm.staged_project(PROJECT.replace('[sensen]', '[sensen]\n' + setting), target, release)

    def test_release_preset_upgrades_the_preview_package_with_the_same_version(self):
        preset, identity = worker_preset(PRESETS, 'dynamic-farm-release')
        self.assertEqual(identity, dict(self.identity, package=farm.PACKAGE))
        self.assertEqual(identity['package'], 'com.gensen.mapfarm')  # The owner's name (C-142#7, Q-171).
        self.assertEqual(worker_preset(preset, 'dynamic-farm-release'), (preset, identity))
        self.assertIn('package/name="Gensen"', preset)  # The owner's Google Play app name (C-283, C-1#381).
        self.assertIn('package/signed=false', preset)
        self.assertIn('runnable=false', preset)
        # Only the package name, the display name and (C-422) the left-out old content differ from the preview's preset.
        preview, _ = worker_preset(PRESETS, 'dynamic-farm')
        excluded = re.search(r'^exclude_filter="([^"]*)"$', preset, re.M)[1]
        preview_excluded = re.search(r'^exclude_filter="([^"]*)"$', preview, re.M)[1]
        self.assertEqual(excluded, ','.join([preview_excluded, *farm.RELEASE_EXCLUDE_FILTER]))
        self.assertEqual(preset.replace('package/name="Gensen"', 'package/name="Dynamic Farm Preview"')
                         .replace(excluded, preview_excluded), preview)
        for path in farm.RAW_FILES:
            self.assertIn(path, preset)

    def test_release_excludes_exactly_the_directories_c421_marked_excludable(self):
        # C-422: the 51 directories of docs/plans/C-421.md §3 marked 能排除, nothing more or less.
        plan = (ROOT / 'docs/plans/C-421.md').read_text()
        marked = re.findall(r'^\| [^|]+ \| `([^`]+)` \|[^|]+\|[^|]+\|[^|]+\| 能排除 \|', plan, re.M)
        self.assertEqual(len(marked), 51)
        self.assertEqual(sorted(farm.RELEASE_EXCLUDED_DIRS), sorted(marked))
        self.assertEqual(len(set(farm.RELEASE_EXCLUDED_DIRS)), 51)
        # Godot's filter (String.matchn): case-insensitive, `*` crosses `/`. Matched against every tracked project file,
        # the patterns pick exactly the files whose C-421 directory is excluded.
        tracked = subprocess.run(['git', '-C', ROOT, 'ls-files', '-z'], capture_output=True, check=True).stdout
        files = [f for f in tracked.decode().split('\0') if f and not f.endswith(('.import', '.uid'))]
        import fnmatch
        matched = {f for f in files if any(fnmatch.fnmatchcase(f.lower(), p.lower()) for p in farm.RELEASE_EXCLUDE_FILTER)}
        expected = {f for f in files if farm.report_directory(f) in farm.RELEASE_EXCLUDED_DIRS}
        # ... and the old entry scenes that preload from them (C-422's pack smoke), nothing else.
        self.assertEqual(sorted(matched - expected), sorted(farm.RELEASE_EXCLUDED_SCENES))
        self.assertEqual(sorted(expected - matched), [])
        self.assertTrue(set(farm.RELEASE_EXCLUDED_SCENES) <= set(files))
        self.assertEqual({farm.report_directory(f) for f in expected}, set(farm.RELEASE_EXCLUDED_DIRS))
        # What the dynamic farm needs stays: the pond water art, the room the cottage borrows, the raw files.
        self.assertEqual({farm.report_directory(f) for f in matched} & {
            'assets/ponds/art', 'assets/rooms/basic_room', 'assets/map', 'assets/map/cities', 'assets/monsters',
            'assets/p0/art', 'assets/avatar/parts'}, set())
        self.assertEqual(matched & set(farm.RAW_FILES), set())

    def test_only_the_release_preset_leaves_old_content_out(self):
        # C-422: the export_presets.cfg presets and the other dynamic farm packages keep everything.
        def exclusions(text):
            return {p for line in re.findall(r'^exclude_filter="([^"]*)"$', text, re.M) for p in line.split(',')}

        self.assertEqual(len(re.findall(r'^exclude_filter=', PRESETS, re.M)), 5)
        self.assertEqual(exclusions(PRESETS) & set(farm.RELEASE_EXCLUDE_FILTER), set())
        for variant in ('android', 'dynamic-farm', 'dynamic-farm-internal'):
            preset, _ = worker_preset(PRESETS, variant)
            with self.subTest(variant=variant):
                self.assertEqual(exclusions(preset) & set(farm.RELEASE_EXCLUDE_FILTER), set())
        preset, _ = worker_preset(PRESETS, 'dynamic-farm-release')
        excluded = re.search(r'^exclude_filter="([^"]*)"$', preset, re.M)[1].split(',')
        self.assertEqual(excluded[-len(farm.RELEASE_EXCLUDE_FILTER):], list(farm.RELEASE_EXCLUDE_FILTER))
        self.assertIn('tests/*', excluded)   # the Android preset's own exclusions stay

    def test_release_readback_refuses_excluded_or_orphaned_content(self):
        settings = exported_settings('dynamic-farm-release')
        kept = ('assets/assets/ponds/art/caustic_web.png.import', 'assets/.godot/imported/caustic_web.png-1.etc2.ctex',
                'assets/scenes/dynamic_farm/dynamic_farm.tscn.remap', 'assets/.godot/exported/1/export-2-dynamic_farm.scn')
        remaps = {kept[0]: b'[remap]\npath.etc2="res://.godot/imported/caustic_web.png-1.etc2.ctex"\n',
                  kept[2]: b'[remap]\npath="res://.godot/exported/1/export-2-dynamic_farm.scn"\n'}

        def build(extra=()):
            with zipfile.ZipFile(self.apk, 'w') as z:
                for name in dict.fromkeys(FARM_FILES + kept + tuple(extra)):
                    z.writestr(name, encode_settings(settings) if name == 'assets/project.binary'
                               else remaps.get(name, b'fixture'))

        build()
        record = inspect_zip(self.apk, True, 'dynamic-farm-release')['release_exclusion']
        self.assertEqual(record['directories'], 51)
        self.assertEqual(record['converted_entries'], 2)
        for extra in ('assets/assets/rooms/bakery/room.glb.import', 'assets/modules/mining/mine_art.gdc',
                      'assets/modules/mining/monsters/placeholder/boss_slime_king.json',
                      'assets/assets/ponds/catalog.json', 'assets/assets/landmarks/alcatraz_island/ground/x.tres.remap',
                      'assets/.godot/imported/room_albedo.png-9.etc2.ctex', 'assets/scenes/mine/online_mine.gd.remap',
                      'assets/scenes/landmark/griffith_observatory.tscn.remap', 'assets/scenes/farm/farm.gdc'):
            build((extra,))
            with self.subTest(extra=extra), self.assertRaisesRegex(ValueError, 'excluded|no remaining'):
                inspect_zip(self.apk, True, 'dynamic-farm-release')
        # The preview and internal packages keep the old content.
        self.fixture(FARM_FILES + ('assets/assets/rooms/bakery/room.glb.import',), exported_settings('dynamic-farm'))
        self.assertNotIn('release_exclusion', inspect_zip(self.apk, True, 'dynamic-farm'))

    def test_exported_entries_map_back_to_their_project_file(self):
        for entry, source in (('assets/assets/rooms/bakery/a.png.import', 'assets/rooms/bakery/a.png'),
                              ('assets/scenes/dynamic_farm/dynamic_farm.tscn.remap', 'scenes/dynamic_farm/dynamic_farm.tscn'),
                              ('assets/modules/mining/mine_art.gdc', 'modules/mining/mine_art.gd'),
                              ('assets/modules/mining/mine_art.gd.remap', 'modules/mining/mine_art.gd'),
                              ('assets/assets/ponds/catalog.json', 'assets/ponds/catalog.json')):
            self.assertEqual(farm.exported_source(entry), source)
        self.assertEqual(farm.report_directory('assets/landmarks/alcatraz_island/ground/a.tres'),
                         'assets/landmarks/alcatraz_island')
        self.assertEqual(farm.report_directory('assets/ponds/catalog.json'), 'assets/ponds')
        self.assertEqual(farm.report_directory('assets/ponds/art/foam/a.png'), 'assets/ponds/art')

    def test_internal_preset_is_a_separate_unsigned_package_with_the_same_version(self):
        preset, identity = worker_preset(PRESETS, 'dynamic-farm-internal')
        self.assertEqual(identity, dict(self.identity, package=farm.INTERNAL_PACKAGE))
        self.assertEqual(worker_preset(preset, 'dynamic-farm-internal'), (preset, identity))
        self.assertIn('package/name="Dynamic Farm Internal"', preset)
        self.assertIn('package/signed=false', preset)
        self.assertIn('runnable=false', preset)
        self.assertNotEqual(farm.INTERNAL_PACKAGE, farm.PACKAGE)
        for variant in (True, 'android-internal'):  # A bool is an old caller's signature.
            with self.subTest(variant=variant), self.assertRaisesRegex(ValueError, 'unknown package variant'):
                worker_preset(PRESETS, variant)

    def test_dynamic_packages_show_no_sensen_and_use_the_p0_launcher_icon(self):
        # C-142 (owner's C-101#91): package, display name, project name, icon and file name carry no "sensen".
        self.assertEqual((farm.PACKAGE, farm.INTERNAL_PACKAGE), ('com.gensen.mapfarm', 'com.gensen.mapfarm.internal'))
        # C-283 (owner's C-1#381): only the release package is named Gensen; the others keep their names.
        self.assertEqual(farm.NAMES, {'dynamic-farm': 'Dynamic Farm Preview', 'dynamic-farm-internal': 'Dynamic Farm Internal',
                                      'dynamic-farm-release': 'Gensen'})
        self.assertEqual(exported_settings('dynamic-farm-release')['application/config/name'], 'Gensen')
        for variant in farm.PACKAGES:
            preset, identity = worker_preset(PRESETS, variant)
            options = preset.split('[preset.0.options]')[1]
            with self.subTest(variant=variant):
                self.assertNotIn('sensen', identity['package'].lower())
                self.assertNotIn('sensen', farm.NAMES[variant].lower())
                for key, path in farm.LAUNCHER_ICONS.items():
                    self.assertIn(f'launcher_icons/{key}="{path}"', options.splitlines())
                    self.assertTrue((ROOT / path.removeprefix('res://')).is_file(), path)
                settings = exported_settings(variant)
                self.assertEqual(settings['application/config/name'], farm.NAMES[variant])
                name = farm.apk_filename(variant, identity['version_name'], identity['version_code'], 'ab' * 20)
                self.assertNotIn('sensen', name.lower())
                self.assertTrue(name.endswith('-abababab-unsigned.apk'), name)
        # The tracked Android preset itself (Journey) is untouched: no icon, its own name.
        self.assertIn('launcher_icons/main_192x192=""', self.cfg.splitlines())
        self.assertEqual(farm.apk_filename('dynamic-farm-release', '0.4.4', '2026112501', '7607d38f' * 5, True),
                         'mapfarm-0.4.4-2026112501-7607d38f-signed.apk')
        self.assertEqual(farm.apk_filename('dynamic-farm-internal', '0.4.4', 2026112501, '7607d38f'),
                         'mapfarm-internal-0.4.4-2026112501-7607d38f-unsigned.apk')
        for bad in [('android', '0.4.4', '1', 'ab' * 20), ('dynamic-farm', '0.4.4', '1', 'HEAD'),
                    ('dynamic-farm', '0.4/../x', '1', 'ab' * 20), ('dynamic-farm', '0.4.4', '1x', 'ab' * 20)]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                farm.apk_filename(*bad)

    def test_dynamic_packages_carry_their_own_version_code(self):
        # SEN-C-749: the client sends the package's versionCode (x-df-version) so the server's minimum version can turn an
        # old build away; a script cannot read the Android versionCode, so the build stages the preset's.
        name, code = farm.android_version(PRESETS)
        self.assertEqual(code, self.identity['version_code'])
        self.assertEqual(name, self.identity['version_name'])
        for variant in farm.PACKAGES:
            with self.subTest(variant=variant):
                self.assertEqual(exported_settings(variant)['sensen/' + farm.VERSION_CODE], int(code))
                self.fixture(FARM_FILES, exported_settings(variant))
                self.assertEqual(inspect_zip(self.apk, True, variant)['version_code'], int(code))
        self.assertNotIn('sensen/' + farm.VERSION_CODE, exported_settings('android'))
        self.assertNotIn(farm.VERSION_CODE, farm.staged_project(PROJECT))
        for bad in ('0', '-1', '1x', '05', '2200000000', ''):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                farm.staged_project(PROJECT, version_code=bad)
        with self.assertRaises(ValueError):   # already in the project: refused as every other staged setting
            farm.staged_project(PROJECT.replace('[sensen]', '[sensen]\n' + farm.VERSION_CODE + '=1'), version_code=code)
        # the readback: present and equal to the manifest's versionCode in every dynamic farm package, never in Journey's
        preset, identity = worker_preset(PRESETS, 'dynamic-farm-release')
        badging = "package: name='{package}' versionCode='{version_code}' versionName='{version_name}'\n".format(**identity)
        used = '\n'.join(["uses-permission: name='android.permission.INTERNET'"] + [
            f"uses-permission: name='{p}'" + (" maxSdkVersion='30'" if p == 'android.permission.BLUETOOTH' else '')
            for p in farm.FARM_VOICE_PERMISSIONS] + VOICE_FEATURES)
        release = exported_settings('dynamic-farm-release')
        self.fixture(FARM_FILES, release)
        with patch('worker_apk.checked_output', side_effect=['', badging + used]):
            self.assertEqual(inspect(self.apk, identity, self.tmp, variant='dynamic-farm-release')['config']['version_code'], int(code))
        key = 'sensen/' + farm.VERSION_CODE
        for settings in ({k: v for k, v in release.items() if k != key}, dict(release, **{key: int(code) - 1})):
            self.fixture(FARM_FILES, settings)
            with self.subTest(version=settings.get(key)), patch('worker_apk.checked_output', side_effect=['', badging + used]), \
                    self.assertRaisesRegex(ValueError, 'staged version code differs'):
                inspect(self.apk, identity, self.tmp, variant='dynamic-farm-release')
        for variant, settings in (('android', dict(exported_settings('android'), **{key: int(code)})),
                                  ('dynamic-farm-release', dict(release, **{key: 0})),
                                  ('dynamic-farm-release', dict(release, **{key: code}))):
            self.fixture(FARM_FILES if variant != 'android' else FILES, settings)
            with self.subTest(variant=variant, value=settings[key]), self.assertRaisesRegex(ValueError, 'version code outside'):
                inspect_zip(self.apk, True, variant)

    def test_readback_checks_each_variants_exported_configuration(self):
        for variant, files in [('android', FILES), ('dynamic-farm', FARM_FILES), ('dynamic-farm-internal', FARM_FILES),
                               ('dynamic-farm-release', FARM_FILES)]:
            self.fixture(files, exported_settings(variant))
            with self.subTest(variant=variant):
                config = inspect_zip(self.apk, True, variant)
                self.assertEqual(config['variant'], variant)
                internal, release = variant == 'dynamic-farm-internal', variant == 'dynamic-farm-release'
                self.assertEqual(config['reselect'], internal)
                self.assertEqual(config['debug_coins'], internal)   # SEN-C-509: the debug coins button, internal only
                self.assertNotIn('guest_play', config)
                self.assertEqual((config['account_restore'], config['own_farm']), (internal or release,) * 2)
                self.assertEqual(config['fixed_server'], release)
                self.assertEqual(config['journey_mobile_base_url'] == TARGET, internal)
                self.assertEqual(config['journey_mobile_base_url'] == farm.RELEASE_TARGET, release)
        internal = exported_settings('dynamic-farm-internal')
        release = exported_settings('dynamic-farm-release')
        bad = [('dynamic-farm', internal), ('android', internal),
               ('dynamic-farm-internal', exported_settings('dynamic-farm')),
               ('dynamic-farm-internal', exported_settings('android')),
               ('android', dict(exported_settings('android'), **{'sensen/dynamic_farm/reselect': True})),
               ('android', dict(exported_settings('android'), **{'sensen/network/mobile_base_url': TARGET})),
               ('android', dict(exported_settings('android'), **{'sensen/network/online_qa': True})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'), **{'sensen/dynamic_farm/reselect': False})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'), **{'sensen/network/base_url': TARGET})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/network/base_url': 'https://farm.sensenjoy.cn/v1'})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/network/online_qa': False})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/dynamic_farm/account_restore': False})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/dynamic_farm/own_farm': False})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/dynamic_farm/guest_play': True})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/dynamic_farm/guest_play': False})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'), **{'sensen/dynamic_farm/guest_play': True})),
               ('android', dict(exported_settings('android'), **{'sensen/dynamic_farm/guest_play': True})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'), **{'sensen/dynamic_farm/own_farm': True})),
               ('android', dict(exported_settings('android'), **{'sensen/dynamic_farm/own_farm': True})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/dynamic_farm/fake_claims': True})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/dynamic_farm/local_farm_save': True})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'), **{'sensen/dynamic_farm/local_farm_save': True})),
               ('android', dict(exported_settings('android'), **{'sensen/dynamic_farm/local_farm_save': True})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/dynamic_farm/reselect.mobile': False})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/network/online_qa.mobile': False})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'),
                                     **{'sensen/network/mobile_base_url.android': 'https://farm.sensenjoy.cn/v1'})),
               ('android', dict(exported_settings('android'), **{'sensen/network/base_url.mobile': TARGET})),
               (True, exported_settings('dynamic-farm')), ('android-internal', internal),
               ('dynamic-farm-release', internal), ('dynamic-farm-release', exported_settings('dynamic-farm')),
               ('dynamic-farm-release', exported_settings('android')), ('dynamic-farm', release),
               ('dynamic-farm-internal', release), ('android', release),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/reselect': False})),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/reselect': True})),
               # SEN-C-509: the debug coins button is in the internal package only, never the release one.
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/debug_coins': True})),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/debug_coins': False})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'), **{'sensen/dynamic_farm/debug_coins': True})),
               ('android', dict(exported_settings('android'), **{'sensen/dynamic_farm/debug_coins': True})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/dynamic_farm/debug_coins': False})),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/guest_play': True})),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/guest_play': False})),
               ('dynamic-farm-release', dict(release, **{'sensen/network/fixed_server': False})),
               ('dynamic-farm-release', {k: v for k, v in release.items() if k != 'sensen/network/fixed_server'}),
               # The C-98 invite-only switch is gone from every package, the release included.
               ('dynamic-farm-release', dict(release, **{'sensen/account/invite_only': True})),
               ('dynamic-farm-release', dict(release, **{'sensen/account/invite_only': False})),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/own_farm': False})),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/account_restore': False})),
               ('dynamic-farm-release', dict(release, **{'sensen/network/online_qa': False})),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/fake_claims': True})),
               ('dynamic-farm-release', dict(release, **{'sensen/dynamic_farm/local_farm_save': True})),
               ('dynamic-farm-release', dict(release, **{'sensen/account/other': True})),
               ('dynamic-farm-release', dict(release, **{'sensen/network/base_url': TARGET})),
               ('dynamic-farm-release', dict(release, **{'sensen/network/mobile_base_url': 'https://farm.sensenjoy.cn/v1'})),
               ('dynamic-farm-release', dict(release, **{'sensen/network/mobile_base_url': farm.RELEASE_TARGET + '/'})),
               ('dynamic-farm-release', dict(release, **{'sensen/network/mobile_base_url':
                                                          'https://farm.sensenjoy.cn/preview/p0/v1'})),
               ('dynamic-farm-release', dict(release, **{'sensen/network/mobile_base_url.android': TARGET})),
               ('dynamic-farm-release', dict(release, **{'sensen/network/fixed_server.mobile': False})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/network/fixed_server': True})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'), **{'sensen/network/fixed_server': True})),
               ('android', dict(exported_settings('android'), **{'sensen/network/fixed_server': True})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/account/invite_only': True})),
               # C-101's switch that hid Google sign-in is refused everywhere since C-172.
               ('dynamic-farm-release', dict(release, **{'sensen/account/google_off': True})),
               ('dynamic-farm-release', dict(release, **{'sensen/account/google_off': False})),
               ('dynamic-farm-internal', dict(internal, **{'sensen/account/google_off': True})),
               ('dynamic-farm', dict(exported_settings('dynamic-farm'), **{'sensen/account/google_off': True})),
               ('android', dict(exported_settings('android'), **{'sensen/account/google_off': True})),
               ('dynamic-farm-release', dict(release, **{'sensen/account/google_off.android': True})),
               ('android', dict(exported_settings('android'), **{'sensen/account/invite_only': True})),
               ('android', dict(exported_settings('android'), **{'sensen/network/mobile_base_url': farm.RELEASE_TARGET}))]
        for variant, settings in bad:
            self.fixture(FILES if variant == 'android' else FARM_FILES, settings)
            with self.subTest(variant=variant, settings=settings), self.assertRaises(ValueError):
                inspect_zip(self.apk, True, variant)

    def test_release_readback_requires_the_preview_user_directory(self):
        # It installs over 0.4.1 in place: another user directory would leave the local data and sign-in behind.
        release = exported_settings('dynamic-farm-release')
        self.assertEqual(farm.PREVIEW_USER_DIR, 'DynamicFarmCardigan')
        self.assertEqual(exported_settings('dynamic-farm')['application/config/custom_user_dir_name'],
                         farm.PREVIEW_USER_DIR)
        self.fixture(FARM_FILES, release)
        self.assertEqual(inspect_zip(self.apk, True, 'dynamic-farm-release')['variant'], 'dynamic-farm-release')
        name, enabled = 'application/config/custom_user_dir_name', 'application/config/use_custom_user_dir'
        without = {key: value for key, value in release.items() if key != name}
        unenabled = {key: value for key, value in release.items() if key != enabled}
        for settings in (dict(release, **{name: 'DynamicFarmInternal'}), dict(release, **{name: 'DynamicFarm'}),
                         dict(release, **{name: 'dynamicfarmcardigan'}), dict(release, **{name: ''}),
                         dict(release, **{name: farm.PREVIEW_USER_DIR + ' '}), dict(release, **{enabled: False}),
                         without, unenabled):
            self.fixture(FARM_FILES, settings)
            with self.subTest(settings={k: settings.get(k) for k in (name, enabled)}), \
                    self.assertRaisesRegex(ValueError, 'preview user directory'):
                inspect_zip(self.apk, True, 'dynamic-farm-release')
        # The preview and internal readbacks are unchanged: they do not check the user directory.
        for variant in ('dynamic-farm', 'dynamic-farm-internal'):
            self.fixture(FARM_FILES, dict(exported_settings(variant), **{name: 'Elsewhere'}))
            with self.subTest(variant=variant):
                self.assertEqual(inspect_zip(self.apk, True, variant)['variant'], variant)

    def test_project_binary_reader_rejects_malformed_input(self):
        good = encode_settings({'sensen/network/online_qa': True, 'sensen/network/base_url': TARGET})
        self.assertEqual(farm.project_settings(good), {'sensen/network/online_qa': True, 'sensen/network/base_url': TARGET})
        twice = encode_settings({'a': True})[8:]
        long_string = b'ECFG' + struct.pack('<IIsII', 1, 1, b'k', 12, 4) + struct.pack('<I', 9) + b'abcd'
        for blob in [b'', b'fixture', good[:-1], good + b'\0', b'ECFG' + struct.pack('<I', 2) + twice + twice,
                     long_string]:
            with self.subTest(blob=blob), self.assertRaises(ValueError):
                farm.project_settings(blob)

    def test_build_script_refuses_an_unapproved_target_before_staging(self):
        env = {k: v for k, v in os.environ.items() if k not in ('ANDROID_HOME', 'ANDROID_ADB_SERVER_PORT')}
        script = ROOT / 'tools/android/build_worker_apk.sh'
        out = self.tmp / 'candidate'
        for args, message in [(['https://farm.sensenjoy.cn/v1', out], b'unapproved'),
                              (['http://192.168.124.53:3150/v1', out], b'unapproved'),
                              ([TARGET + '/', out], b'unapproved'), ([out], b'usage'), ([], b'usage'),
                              ([TARGET, out], b'shared Android SDK required')]:  # Approved: passes to the next check.
            with self.subTest(args=args):
                result = subprocess.run(['bash', script, '--dynamic-farm-internal', *args],
                                        cwd=self.tmp, capture_output=True, env=env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertFalse(out.exists())

    # SEN-C-758: the local QA package, the internal package at a QA server on the test machine with x86_64 beside arm64.
    def test_local_qa_target_is_a_local_qa_server_only(self):
        for good in (LOCAL_TARGET, 'http://10.0.2.2:3975/v1', 'http://127.0.0.1:1024/v1', 'http://127.0.0.1:65535/v1',
                     'http://10.0.2.2:1024/v1', 'http://10.0.2.2:65535/v1'):
            with self.subTest(url=good):
                self.assertEqual(farm.local_qa_target(good), good)
                self.assertEqual(farm.internal_target(good, local_qa=True), good)
                with self.assertRaisesRegex(ValueError, 'unapproved'):   # never an ordinary internal package's target
                    farm.internal_target(good)
        for bad in [TARGET, farm.RELEASE_TARGET, farm.DISABLED, 'http://127.0.0.1:9/v1', 'http://127.0.0.1:80/v1',
                    'http://127.0.0.1:1000/v1', 'http://127.0.0.1:1023/v1', 'http://10.0.2.2:1023/v1',   # SEN-C-759
                    'http://127.0.0.1:65536/v1', 'http://10.0.2.2:65536/v1', 'http://127.0.0.1:99999/v1', 'http://127.0.0.1:04797/v1', 'http://127.0.0.1/v1',
                    'https://127.0.0.1:4797/v1', 'http://localhost:4797/v1', 'http://127.0.0.2:4797/v1',
                    'http://10.0.2.3:4797/v1', 'http://192.168.124.53:3150/v1', 'http://0.0.0.0:4797/v1',
                    LOCAL_TARGET + '/', LOCAL_TARGET + ' ', ' ' + LOCAL_TARGET, LOCAL_TARGET.replace('/v1', '/v2'),
                    LOCAL_TARGET + '?x=1', LOCAL_TARGET + '#v', 'http://user@127.0.0.1:4797/v1',
                    'http://127.0.0.1:4797.example.com/v1', 'http://127.0.0.1:4797/v1\n', '', None]:
            with self.subTest(url=bad), self.assertRaisesRegex(ValueError, 'local QA server address'):
                farm.local_qa_target(bad)
            with self.subTest(url=bad), self.assertRaises(ValueError):
                farm.staged_project(PROJECT, bad, local_qa=True)

    def test_local_qa_project_is_the_internal_project_at_the_local_server(self):
        internal, local = exported_settings('dynamic-farm-internal'), local_qa_settings()
        for key in farm.URL_KEYS:
            self.assertEqual(local['sensen/' + key], LOCAL_TARGET)
        self.assertEqual({k: v for k, v in local.items() if not k.endswith('base_url')},
                         {k: v for k, v in internal.items() if not k.endswith('base_url')})
        for target, release in ((None, False), (TARGET, True), (LOCAL_TARGET, True)):
            with self.subTest(target=target, release=release), self.assertRaisesRegex(ValueError, 'local QA'):
                farm.staged_project(PROJECT, target, release, local_qa=True)

    def test_local_qa_preset_adds_x86_64_and_changes_nothing_else(self):
        internal, identity = worker_preset(PRESETS, 'dynamic-farm-internal')
        local, local_identity = worker_preset(PRESETS, 'dynamic-farm-internal', local_qa=True)
        self.assertEqual(local_identity, identity)   # the same package, version name and code
        self.assertEqual(worker_preset(local, 'dynamic-farm-internal', local_qa=True), (local, identity))
        self.assertEqual(local, internal.replace('architectures/x86_64=false\n', 'architectures/x86_64=true\n'))
        options = local.split('[preset.0.options]')[1].splitlines()
        self.assertEqual([line for line in options if line.startswith('architectures/')],
                         ['architectures/armeabi-v7a=false', 'architectures/arm64-v8a=true', 'architectures/x86=false',
                          'architectures/x86_64=true'])
        for variant in ('android', 'dynamic-farm', 'dynamic-farm-release'):
            with self.subTest(variant=variant), self.assertRaisesRegex(ValueError, 'local QA'):
                worker_preset(PRESETS, variant, local_qa=True)

    def test_every_other_package_stays_arm64_only(self):
        # SEN-C-758 leaves export_presets.cfg alone: every Android preset and every other worker preset is arm64-v8a only.
        for block in re.split(r'(?m)(?=^\[preset\.\d+\]$)', PRESETS)[1:]:
            if 'platform="Android"' not in block.splitlines():
                continue
            name = re.search(r'^name="([^"\n]*)"$', block, re.M)[1]
            with self.subTest(preset=name):
                self.assertEqual(re.findall(r'^architectures/([^=]+)=true$', block, re.M), ['arm64-v8a'])
        for variant in farm.VARIANTS:
            preset, _ = worker_preset(PRESETS, variant)
            with self.subTest(variant=variant):
                self.assertEqual(re.findall(r'^architectures/([^=]+)=true$', preset, re.M), ['arm64-v8a'])

    def test_local_qa_readback_requires_both_abis_and_the_local_server(self):
        local = local_qa_settings()
        self.fixture(LOCAL_QA_FILES, local)
        config = inspect_zip(self.apk, True, 'dynamic-farm-internal', True)
        self.assertEqual((config['variant'], config['local_qa'], config['abis']),
                         ('dynamic-farm-internal', True, ['arm64-v8a', 'x86_64']))
        self.assertEqual(config['journey_base_url'], LOCAL_TARGET)
        self.assertIs(config['debug_coins'], True)
        bad = [(FARM_FILES, local, 'native ABIs'),   # arm64 only
               (LOCAL_QA_FILES, exported_settings('dynamic-farm-internal'), 'local QA server'),   # the C-38 service
               (LOCAL_QA_FILES, dict(local, **{'sensen/network/base_url': 'http://192.168.124.53:3150/v1'}), 'local QA'),
               (LOCAL_QA_FILES, dict(local, **{'sensen/network/mobile_base_url': 'http://10.0.2.2:4797/v1'}), 'local QA'),
               (LOCAL_QA_FILES, dict(local, **{'sensen/dynamic_farm/own_farm': False}), 'internal settings'),
               (LOCAL_QA_FILES + ('lib/x86/libgodot_android.so',), local, 'native ABIs')]
        for library in farm.NATIVE_LIBRARIES:
            bad.append((tuple(n for n in LOCAL_QA_FILES if n != 'lib/x86_64/' + library), local, 'missing Android'))
        for files, settings, message in bad:
            self.fixture(files, settings)
            with self.subTest(message=message, files=len(files)), self.assertRaisesRegex(ValueError, message):
                inspect_zip(self.apk, True, 'dynamic-farm-internal', True)

    def test_x86_64_is_refused_in_every_other_package(self):
        x86 = tuple('lib/x86_64/' + library for library in farm.NATIVE_LIBRARIES)
        for variant, files in [('android', FILES), ('dynamic-farm', FARM_FILES), ('dynamic-farm-internal', FARM_FILES),
                               ('dynamic-farm-release', FARM_FILES)]:
            self.fixture(files, exported_settings(variant))
            with self.subTest(variant=variant):
                self.assertEqual(inspect_zip(self.apk, True, variant)['abis'], ['arm64-v8a'])
            self.fixture(files + x86, exported_settings(variant))
            with self.subTest(variant=variant), self.assertRaisesRegex(ValueError, 'native ABIs'):
                inspect_zip(self.apk, True, variant)
        # Even at a local QA address, an ordinary internal package is refused (that address is not an approved target).
        self.fixture(FARM_FILES, local_qa_settings())
        with self.assertRaisesRegex(ValueError, 'approved target'):
            inspect_zip(self.apk, True, 'dynamic-farm-internal')
        for variant in ('android', 'dynamic-farm', 'dynamic-farm-release'):
            with self.subTest(variant=variant), self.assertRaisesRegex(ValueError, 'unknown package variant'):
                farm.exported_config(exported_settings(variant), variant, local_qa=True)

    def test_local_qa_file_name(self):
        self.assertEqual(farm.apk_filename('dynamic-farm-internal', '0.4.13', 2026112907, 'ab' * 20, local_qa=True),
                         'mapfarm-internal-localqa-0.4.13-2026112907-abababab-unsigned.apk')
        for variant in ('android', 'dynamic-farm', 'dynamic-farm-release'):
            with self.subTest(variant=variant), self.assertRaises(ValueError):
                farm.apk_filename(variant, '0.4.13', 2026112907, 'ab' * 20, local_qa=True)

    def test_build_script_local_qa_takes_a_local_qa_server_only(self):
        env = {k: v for k, v in os.environ.items() if k not in ('ANDROID_HOME', 'ANDROID_ADB_SERVER_PORT')}
        script = ROOT / 'tools/android/build_worker_apk.sh'
        out = self.tmp / 'candidate'
        for args, message in [([TARGET, out], b'local QA server address'),
                              ([farm.RELEASE_TARGET, out], b'local QA server address'),
                              (['http://192.168.124.53:3150/v1', out], b'local QA server address'),
                              (['http://localhost:4797/v1', out], b'local QA server address'),
                              ([out], b'usage'), ([], b'usage'),
                              ([LOCAL_TARGET, out], b'shared Android SDK required'),   # valid: on to the next check
                              (['http://10.0.2.2:3975/v1', out], b'shared Android SDK required'),
                              ([LOCAL_TARGET, '--load-trace', out], b'shared Android SDK required')]:
            with self.subTest(args=args):
                result = subprocess.run(['bash', script, '--dynamic-farm-local-qa', *args],
                                        cwd=self.tmp, capture_output=True, env=env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertFalse(out.exists())
        text = script.read_text()
        self.assertIn('[[ ! $local_qa ]] || apk_tool+=(--local-qa)', text)
        self.assertIn('sys.argv[6] == \'1\'', text)

    def test_cli_generates_the_local_qa_preset(self):
        out = self.tmp / 'local.cfg'
        subprocess.run(['python3', '-B', ROOT / 'tools/android/worker_apk.py', '--variant', 'dynamic-farm-internal',
                        '--local-qa', '--presets', ROOT / 'export_presets.cfg', 'generate', out], check=True)
        self.assertEqual(out.read_text(), worker_preset(PRESETS, 'dynamic-farm-internal', local_qa=True)[0])
        refused = subprocess.run(['python3', '-B', ROOT / 'tools/android/worker_apk.py', '--variant', 'dynamic-farm',
                                  '--local-qa', '--presets', ROOT / 'export_presets.cfg', 'generate', self.tmp / 'x.cfg'],
                                 capture_output=True)
        self.assertNotEqual(refused.returncode, 0)
        self.assertFalse((self.tmp / 'x.cfg').exists())

    def test_build_script_release_takes_no_target(self):
        env = {k: v for k, v in os.environ.items() if k not in ('ANDROID_HOME', 'ANDROID_ADB_SERVER_PORT')}
        script = ROOT / 'tools/android/build_worker_apk.sh'
        out = self.tmp / 'candidate'
        for args, message in [([TARGET, out], b'usage'), ([farm.RELEASE_TARGET, out], b'usage'), ([], b'usage'),
                              ([out], b'shared Android SDK required')]:  # Valid: passes to the next check.
            with self.subTest(args=args):
                result = subprocess.run(['bash', script, '--dynamic-farm-release', *args],
                                        cwd=self.tmp, capture_output=True, env=env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertFalse(out.exists())

    def test_build_script_takes_the_runs_adb_port(self):
        # C-212: any private port (a Run's own adb slot) is accepted; unset falls back to 5137; 5037 is refused.
        base = {k: v for k, v in os.environ.items() if k not in ('ANDROID_HOME', 'ANDROID_ADB_SERVER_PORT')}
        script = ROOT / 'tools/android/build_worker_apk.sh'
        out = self.tmp / 'candidate'
        for port, message in [(None, b'shared Android SDK required'), ('5137', b'shared Android SDK required'),
                              ('5201', b'shared Android SDK required'), ('5037', b'private adb port'),
                              ('', b'shared Android SDK required'), ('05201', b'private adb port'),
                              ('70000', b'private adb port'), ('tcp:5201', b'private adb port')]:
            env = dict(base) if port is None else dict(base, ANDROID_ADB_SERVER_PORT=port)
            with self.subTest(port=port):
                result = subprocess.run(['bash', script, '--dynamic-farm', out], cwd=self.tmp, capture_output=True,
                                        env=env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertFalse(out.exists())

    def test_cli_generates_the_internal_preset(self):
        out = self.tmp / 'internal.cfg'
        subprocess.run(['python3', '-B', ROOT / 'tools/android/worker_apk.py', '--variant', 'dynamic-farm-internal',
                        '--presets', ROOT / 'export_presets.cfg', 'generate', out], check=True)
        self.assertEqual(worker_preset(out.read_text(), 'dynamic-farm-internal')[1]['package'], farm.INTERNAL_PACKAGE)

    def test_reject_ambiguous_or_non_apk_or_credentialed_preset(self):
        for bad in [PRESETS + PRESETS, PRESETS.replace('package/signed=true', ''),
                    PRESETS.replace('gradle_build/export_format=0', 'gradle_build/export_format=1'),
                    PRESETS.replace('custom_template/release=""', 'custom_template/release="another.apk"'),
                    PRESETS.replace('package/signed=true', 'package/signed=true\nkeystore/release=""')]:
            with self.subTest(), self.assertRaises(ValueError):
                worker_preset(bad)

    def test_reject_v1_signature_and_signing_material_and_incomplete_game(self):
        for names in [FILES + ('META-INF/SIGNER.SF',), FILES + ('assets/temp.jks',), FILES[:-1]]:
            self.fixture(names)
            with self.assertRaises(ValueError):
                inspect_zip(self.apk, True)

    def test_signing_material_rejected_without_opening_any_apk_entry(self):
        for name in ('export_credentials.cfg', '.godot/EXPORT_CREDENTIALS.CFG', 'assets/sample.jks',
                     'sample.keystore', 'sample.p12', 'sample.pk8'):
            self.fixture(FILES + (name,))  # ordinary placeholder bytes, never a key
            for unsigned in (True, False):
                with self.subTest(name=name, unsigned=unsigned), \
                     patch.object(zipfile.ZipFile, 'open', side_effect=AssertionError('entry opened')) as opened:
                    with self.assertRaisesRegex(ValueError, 'signing material'):
                        inspect_zip(self.apk, unsigned)
                    opened.assert_not_called()

    def test_template_setup_rejects_credentials_before_extraction(self):
        # Run the real setup entrypoint in a disposable project, not the checkout.
        tools = self.tmp / 'project/tools/android'
        tools.mkdir(parents=True)
        for script in ('setup_android_build.sh', 'check_export_inputs.py'):
            shutil.copyfile(ROOT / 'tools/android' / script, tools / script)
        for name in ('export_credentials.cfg', '.godot/EXPORT_CREDENTIALS.CFG', 'nested/sample.keystore'):
            with self.subTest(name=name):
                with zipfile.ZipFile(self.tmp / 'android_source.zip', 'w') as z:
                    z.writestr('first-marker', b'unit-test-only')
                    z.writestr(name, b'unit-test-only')
                result = subprocess.run(['bash', tools / 'setup_android_build.sh'], capture_output=True,
                                        env=dict(os.environ, GODOT_TEMPLATES_DIR=str(self.tmp)))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(b'signing material', result.stderr)
                self.assertFalse((self.tmp / 'project/android').exists())

    def test_template_name_check_never_opens_members(self):
        for name, forbidden in [('src/main/AndroidManifest.xml', False), ('nested/export_credentials.cfg', True)]:
            self.fixture(('first-marker', name))
            with self.subTest(name=name), patch.object(zipfile.ZipFile, 'open') as opened:
                if forbidden:
                    with self.assertRaisesRegex(ValueError, 'signing material'):
                        check_template(self.apk)
                else:
                    check_template(self.apk)
                opened.assert_not_called()

    def test_tracked_inputs_use_same_name_guard_but_public_runtime_file_must_be_untracked(self):
        for name, allowed in [('assets/input.json', True), ('export_credentials.cfg', False),
                              ('.godot/export_credentials.cfg', False), ('assets/mapbox_token.txt', False)]:
            with self.subTest(name=name):
                result = subprocess.run(['python3', ROOT / 'tools/android/check_export_inputs.py', 'tracked'],
                                        input=b'first-marker\0' + name.encode() + b'\0', capture_output=True)
                self.assertEqual(result.returncode == 0, allowed)

    def test_worker_rejects_relative_output(self):
        result = subprocess.run(['bash', ROOT / 'tools/android/build_worker_apk.sh', 'relative-output'],
                                cwd=self.tmp, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b'absolute path', result.stderr)
        self.assertFalse((self.tmp / 'relative-output').exists())

    def test_reject_signing_block_even_without_jar_entries(self):
        self.fixture()
        with zipfile.ZipFile(self.apk) as z:
            offset = z.start_dir
        data = self.apk.read_bytes()
        eocd = data.rindex(b'PK\x05\x06')
        block = struct.pack('<QQ', 24, 24) + b'APK Sig Block 42'
        self.apk.write_bytes(data[:offset] + block + data[offset:eocd+16] +
                             struct.pack('<I', offset + len(block)) + data[eocd+20:])
        with self.assertRaisesRegex(ValueError, 'APK Signing Block'):
            inspect_zip(self.apk, True)

    def test_unapproved_service_signer_rejected(self):
        self.fixture()
        manifest = "package: name='{package}' versionCode='{version_code}' versionName='{version_name}'".format(**self.identity)
        with patch('worker_apk.checked_output', side_effect=['', manifest, 'Signer #1 certificate SHA-256 digest: ' + 'a'*64]), \
             self.assertRaisesRegex(ValueError, 'unexpected APK signer'):
            inspect(self.apk, self.identity, self.tmp, 'b'*64)

    def test_signer_from_apksigner_36_and_37_output(self):
        # SEN-C-881: build-tools 37 names signers by scheme; 36 numbers them. Both are the approved signer.
        self.fixture()
        manifest = "package: name='{package}' versionCode='{version_code}' versionName='{version_name}'".format(**self.identity)
        for version, certs in APKSIGNER_OUTPUT.items():
            for name, text in certs.items():
                with self.subTest(version=version, sample=name):
                    with patch('worker_apk.checked_output', side_effect=['', manifest, text]):
                        self.assertEqual(inspect(self.apk, self.identity, self.tmp, SAMPLE_SIGNER.upper())['signer_sha256'],
                                         SAMPLE_SIGNER.upper())
                    with patch('worker_apk.checked_output', side_effect=['', manifest, text]), \
                         self.assertRaisesRegex(ValueError, 'unexpected APK signer'):
                        inspect(self.apk, self.identity, self.tmp, 'b'*64)

    def test_signer_output_that_is_not_one_approved_signer_rejected(self):
        self.fixture()
        manifest = "package: name='{package}' versionCode='{version_code}' versionName='{version_name}'".format(**self.identity)
        two_signers = {'36.1.0': 'Signer #1 certificate SHA-256 digest: {}\nSigner #2 certificate SHA-256 digest: {}\n',
                       '37.0.0': 'V2 Signer: certificate SHA-256 digest: {}\nV2 Signer: certificate SHA-256 digest: {}\n'}
        for version, text in ROTATED_APKSIGNER_OUTPUT.items():
            rejected = {
                # Key rotation lists two certificates, the approved one among them.
                'rotation': text,
                'two signers': two_signers[version].format(SAMPLE_SIGNER, 'c'*64),
                'no signer': 'Verifies\nNumber of signers: 0\n',
                'unknown format': f'Signer certificate SHA-256 digest: {SAMPLE_SIGNER}\n',
                'other digest only': APKSIGNER_OUTPUT[version]['v2-v3'].replace(SAMPLE_SIGNER, 'c'*64),
            }
            for name, certs in rejected.items():
                with self.subTest(version=version, sample=name), \
                     patch('worker_apk.checked_output', side_effect=['', manifest, certs]), \
                     self.assertRaisesRegex(ValueError, 'unexpected APK signer'):
                    inspect(self.apk, self.identity, self.tmp, SAMPLE_SIGNER)

    def test_actual_apksigner_36_and_37_accept_only_the_signing_certificate(self):
        sdk = Path(os.environ.get('ANDROID_HOME', '.'))
        jar = sdk / 'platforms/android-36/android.jar'
        versions = [v for v in ('36.1.0', '37.0.0') if (sdk / 'build-tools' / v / 'apksigner').is_file()]
        if not (jar.is_file() and versions and shutil.which('keytool')):
            self.skipTest('SDK build-tools 36.1.0/37.0.0, platform and keytool required to sign a fixture')
        bt = sdk / 'build-tools' / versions[0]
        manifest = self.tmp / 'AndroidManifest.xml'
        manifest.write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                            'package="{package}" android:versionCode="{version_code}" android:versionName="{version_name}">'
                            '<uses-sdk android:minSdkVersion="24"/><application/></manifest>'.format(**self.identity))
        subprocess.run([bt / 'aapt', 'package', '-M', manifest, '-I', jar, '-F', self.apk], check=True)
        with zipfile.ZipFile(self.apk, 'a') as z:
            for name in FILES[1:]:
                z.writestr(name, encode_settings(exported_settings('android'))
                           if name == 'assets/project.binary' else b'fixture')
        aligned, signed = self.tmp / 'aligned.apk', self.tmp / 'signed.apk'
        subprocess.run([bt / 'zipalign', '-P', '16', '4', self.apk, aligned], check=True)
        # A throwaway key made for this test only.
        store = self.tmp / 'throwaway.p12'
        subprocess.run(['keytool', '-genkeypair', '-keystore', store, '-storetype', 'PKCS12', '-storepass', 'fixture',
                        '-alias', 'fixture', '-keyalg', 'RSA', '-keysize', '2048', '-validity', '2',
                        '-dname', 'CN=fixture'], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        cert = subprocess.run(['keytool', '-exportcert', '-keystore', store, '-storepass', 'fixture', '-alias', 'fixture'],
                              check=True, stdout=subprocess.PIPE).stdout
        subprocess.run([bt / 'apksigner', 'sign', '--ks', store, '--ks-pass', 'pass:fixture', '--out', signed, aligned],
                       check=True, stdout=subprocess.DEVNULL)
        digest = hashlib.sha256(cert).hexdigest()
        for version in versions:
            with self.subTest(build_tools=version):
                tools = sdk / 'build-tools' / version
                self.assertEqual(inspect(signed, self.identity, tools, digest)['signer_sha256'], digest)
                with self.assertRaisesRegex(ValueError, 'unexpected APK signer'):
                    inspect(signed, self.identity, tools, 'a'*64)

    def test_actual_sdk_manifest_digest_and_unsigned_rejection_by_apksigner(self):
        sdk = Path(os.environ.get('ANDROID_HOME', '.'))
        bt = Path(os.environ.get('ANDROID_BUILD_TOOLS', sdk / 'build-tools/36.1.0'))
        jar = sdk / 'platforms/android-36/android.jar'
        if not (jar.is_file() and (bt / 'aapt').is_file()):
            self.skipTest('SDK build-tools and platform required for binary manifest fixture')
        manifest = self.tmp / 'AndroidManifest.xml'
        manifest.write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                            'package="{package}" android:versionCode="{version_code}" android:versionName="{version_name}">'
                            '<uses-sdk android:minSdkVersion="24"/><application/></manifest>'.format(**self.identity))
        subprocess.run([bt / 'aapt', 'package', '-M', manifest, '-I', jar, '-F', self.apk], check=True)
        with zipfile.ZipFile(self.apk, 'a') as z:
            for name in FILES[1:]:
                z.writestr(name, encode_settings(exported_settings('android'))
                           if name == 'assets/project.binary' else b'fixture')
        aligned = self.tmp / 'aligned.apk'
        subprocess.run([bt / 'zipalign', '-P', '16', '4', self.apk, aligned], check=True)
        result = inspect(aligned, self.identity, bt)
        self.assertEqual(result['sha256'], hashlib.sha256(aligned.read_bytes()).hexdigest())
        self.assertNotIn('filename', result)
        # Only a dynamic farm APK with its source commit gets a delivered file name (C-142).
        self.assertNotIn('filename', inspect(aligned, self.identity, bt, commit='ab' * 20))
        with self.assertRaisesRegex(ValueError, 'identity differ'):
            inspect(aligned, dict(self.identity, version_code='1'), bt)
        subprocess.run([bt / 'apksigner', 'version'], check=True, stdout=subprocess.DEVNULL)
        with self.assertRaisesRegex(ValueError, 'apksigner failed'):
            inspect(aligned, self.identity, bt, 'a'*64)


TEMPLATE_WRAPPER = ('#Wed Jan 17 12:08:26 PST 2024\ndistributionBase=GRADLE_USER_HOME\ndistributionPath=wrapper/dists\n'
                    'distributionUrl=https\\://services.gradle.org/distributions/gradle-8.11.1-bin.zip\n'
                    'zipStoreBase=GRADLE_USER_HOME\nzipStorePath=wrapper/dists\n')
WRAPPER_DIR = 'gradle-8.11.1-bin/bpt9gzteqjrbo1mjrsomdt32c'
OFFICIAL_GRADLE_SHA256 = dict(seeding.OFFICIAL_SHA256)  # Before any test patches the table.


class GradleDistSeed(unittest.TestCase):
    """C-64: the disposable Gradle home reuses only a verified wrapper distribution zip."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.props = self.tmp / 'gradle-wrapper.properties'
        self.home = self.tmp / 'home/.gradle'
        self.home.mkdir(parents=True)
        self.state = self.tmp / 'gradle-seed.json'
        self.seed = self.tmp / 'seed'
        self.payload = b'fixture distribution bytes'
        # A fixture zip cannot match the official digest; pin the fixture's own digest via the
        # official table entry instead, so the real table is exercised separately below.
        patcher = patch.dict(seeding.OFFICIAL_SHA256,
                             {'gradle-8.11.1-bin.zip': hashlib.sha256(self.payload).hexdigest()})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.props.write_text(TEMPLATE_WRAPPER)

    def put_seed(self, data):
        (self.seed / WRAPPER_DIR).mkdir(parents=True, exist_ok=True)
        (self.seed / WRAPPER_DIR / 'gradle-8.11.1-bin.zip').write_bytes(data)

    def run_cli(self, *args, env=None):
        return subprocess.run(['python3', '-B', ROOT / 'tools/android/gradle_dist_seed.py', *args],
                              capture_output=True, env=env)

    def gradle_home_files(self):
        return sorted(str(path.relative_to(self.home)) for path in self.home.rglob('*'))

    def test_official_digest_and_wrapper_layout_of_the_template(self):
        self.assertEqual(OFFICIAL_GRADLE_SHA256['gradle-8.11.1-bin.zip'],
                         'f397b287023acdba1e9f6fc5ea72d22dd63669d59ed4a289a29b1a76eee151c6')
        self.assertEqual(seeding.url_hash('https://services.gradle.org/distributions/gradle-8.11.1-bin.zip'),
                         'bpt9gzteqjrbo1mjrsomdt32c')
        name, relative, _ = seeding.plan(TEMPLATE_WRAPPER)
        self.assertEqual((name, str(relative)), ('gradle-8.11.1-bin.zip', WRAPPER_DIR))

    def test_no_seed_directory_leaves_the_build_unchanged(self):
        self.assertFalse(seeding.seed(self.props, self.home, self.state, self.seed))
        self.assertEqual(self.gradle_home_files(), [])
        self.assertFalse(self.state.exists())
        self.assertIsNone(seeding.check(self.state))
        # Through the CLI and the default path under $HOME: silent, nothing written.
        env = {'PATH': os.environ['PATH'], 'HOME': str(self.tmp / 'empty-home')}
        result = self.run_cli('seed', self.props, self.home, self.state, env=env)
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, b'', b''))
        result = self.run_cli('check', self.state, env=env)
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, b'', b''))
        self.assertEqual(self.gradle_home_files(), [])

    def test_verified_seed_is_copied_where_the_wrapper_looks(self):
        self.put_seed(self.payload)
        with patch('sys.stderr') as err:
            self.assertTrue(seeding.seed(self.props, self.home, self.state, self.seed))
        self.assertIn('sha256 verified', ''.join(call.args[0] for call in err.write.call_args_list))
        target = self.home / 'wrapper/dists' / WRAPPER_DIR / 'gradle-8.11.1-bin.zip'
        self.assertEqual(target.read_bytes(), self.payload)
        self.assertEqual(self.gradle_home_files(), ['wrapper', 'wrapper/dists', 'wrapper/dists/gradle-8.11.1-bin',
                                                    'wrapper/dists/' + WRAPPER_DIR, 'wrapper/dists/' + WRAPPER_DIR +
                                                    '/gradle-8.11.1-bin.zip'])
        with patch('sys.stderr'):
            self.assertFalse(seeding.check(self.state))  # The wrapper has not unpacked it yet.
            target.with_name(target.name + '.ok').touch()  # Wrapper marks the unpacked seed.
            self.assertTrue(seeding.check(self.state))
            target.unlink()
            target.write_bytes(self.payload)  # A downloaded replacement is a new file.
            self.assertFalse(seeding.check(self.state))

    def test_seed_path_override_through_the_environment(self):
        self.put_seed(self.payload)
        env = {'PATH': os.environ['PATH'], 'HOME': str(self.tmp / 'empty-home'),
               seeding.SEED_ENV: str(self.seed)}
        self.assertEqual(seeding.seed_dir(env), self.seed)
        self.assertEqual(seeding.seed_dir({'HOME': '/h'}), Path('/h/.local/share/sensen-godot/gradle-wrapper-dists'))
        self.assertEqual(seeding.seed_dir({'HOME': '/h', seeding.SEED_ENV: ''}),
                         Path('/h/.local/share/sensen-godot/gradle-wrapper-dists'))
        # The CLI uses the real official digest: the fixture is rejected, proving the override was read.
        result = self.run_cli('seed', self.props, self.home, self.state, env=env)
        self.assertEqual(result.returncode, 0)
        self.assertIn(b'sha256 mismatch', result.stderr)

    def test_wrong_digest_is_not_used_and_falls_back_to_download(self):
        self.put_seed(self.payload + b'tampered')
        with patch('sys.stderr') as err:
            self.assertFalse(seeding.seed(self.props, self.home, self.state, self.seed))
        message = ''.join(call.args[0] for call in err.write.call_args_list)
        self.assertIn('sha256 mismatch', message)
        self.assertIn('will download', message)
        self.assertFalse(self.state.exists())
        self.assertEqual(self.gradle_home_files(), ['wrapper', 'wrapper/dists', 'wrapper/dists/gradle-8.11.1-bin',
                                                    'wrapper/dists/' + WRAPPER_DIR])  # Empty: wrapper downloads.

    def test_unverifiable_or_incomplete_seed_falls_back_to_download(self):
        self.seed.mkdir()
        cases = [(TEMPLATE_WRAPPER, 'no gradle-8.11.1-bin.zip in seed'),  # Seed holds another version only.
                 (TEMPLATE_WRAPPER.replace('8.11.1', '8.12'), 'no official sha256'),
                 # A digest pinned in the template is not trusted in place of the built-in official one.
                 (TEMPLATE_WRAPPER.replace('8.11.1', '8.12') + 'distributionSha256Sum=' + 'b' * 64 + '\n',
                  'no official sha256'),
                 (TEMPLATE_WRAPPER + 'distributionSha256Sum=' + 'a' * 64 + '\n', 'differs from the official'),
                 (TEMPLATE_WRAPPER.replace('distributionPath=wrapper/dists', 'distributionPath=x'), 'non-default'),
                 (TEMPLATE_WRAPPER.replace('https', 'http'), 'no https distributionUrl')]
        for text, reason in cases:
            self.props.write_text(text)
            with self.subTest(reason=reason), patch('sys.stderr') as err:
                self.assertFalse(seeding.seed(self.props, self.home, self.state, self.seed))
                message = ''.join(call.args[0] for call in err.write.call_args_list)
                self.assertIn(reason, message)
                self.assertIn('will download', message)
                self.assertFalse(self.state.exists())
                self.assertEqual([path for path in self.home.rglob('*') if path.is_file()], [])

    def test_install_failure_after_verification_falls_back_to_download(self):
        self.put_seed(self.payload)
        state = self.tmp / 'absent-directory/gradle-seed.json'  # The state file cannot be written.
        with patch('sys.stderr') as err:
            self.assertFalse(seeding.seed(self.props, self.home, state, self.seed))
        message = ''.join(call.args[0] for call in err.write.call_args_list)
        self.assertIn('cannot install', message)
        self.assertIn('will download', message)
        self.assertEqual([path for path in self.home.rglob('*') if path.is_file()], [])

    def test_build_script_seeds_after_template_setup_and_checks_after_export(self):
        script = (ROOT / 'tools/android/build_worker_apk.sh').read_text()
        order = [script.index(marker) for marker in (
            'setup_android_build.sh"', '"${seed_tool[@]}" seed "$p/android/build/gradle/wrapper/gradle-wrapper.properties" '
            '"$home/.gradle"', 'run_editor --export-release', '"${seed_tool[@]}" check')]
        self.assertEqual(order, sorted(order))
        self.assertIn('"GRADLE_USER_HOME=$home/.gradle"', script)


if __name__ == '__main__':
    unittest.main()
