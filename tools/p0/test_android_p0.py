"""tools/p0/android_p0.sh leaves the on-demand part packs out of its direct "Android" export (SEN-C-442).

The script runs in a scratch copy of the files it uses, with a stand-in Godot that writes a small APK and an adb whose
`install` fails, so nothing reaches a device: the run stops at the install, after the export and its readback.
"""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools/android'))
import dynamic_farm_export as farm  # noqa: E402

FILES = ('tools/p0/android_p0.sh', 'tools/p0/godot_keep_adb.sh', 'tools/android/run_serial.sh',
         'tools/android/dynamic_farm_export.py', 'export_presets.cfg')
# Writes the APK named after --export-debug "Android": project.binary plus the entries in FAKE_ENTRIES.
GODOT = '''#!/usr/bin/env python3
import os, sys, zipfile
if sys.argv[1:] == ['--version']:
    print('4.7.2.stable.official.test'); sys.exit()
if '--export-debug' in sys.argv:
    at = sys.argv.index('--export-debug')
    assert sys.argv[at + 1] == 'Android', sys.argv
    with zipfile.ZipFile(sys.argv[at + 2], 'w') as z:
        for name in ['assets/project.binary', *filter(None, os.environ.get('FAKE_ENTRIES', '').split(','))]:
            z.writestr(name, b'x')
'''
ADB = '''#!/bin/sh
echo "$*" >> "$ADB_LOG"
case " $* " in *" install "*) exit 1 ;; esac
exit 0
'''


class AndroidP0Export(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.repo = self.tmp / 'repo'
        for name in FILES:
            (self.repo / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / name, self.repo / name)
        # The readback finds the packs' imported and converted products from the sources (read only).
        (self.repo / 'assets').symlink_to(ROOT / 'assets', target_is_directory=True)
        bin_dir = self.tmp / 'bin'
        bin_dir.mkdir()
        for name, text in (('godot', GODOT), ('adb', ADB)):
            (bin_dir / name).write_text(text)
            (bin_dir / name).chmod(0o755)
        home = self.tmp / 'home'
        (home / '.config/godot').mkdir(parents=True)
        (home / '.config/godot/editor_settings-4.7.tres').write_text('[gd_resource type="EditorSettings"]\n\n[resource]\n')
        (self.tmp / 'logs').mkdir()
        self.env = {'PATH': f'{bin_dir}:/usr/bin:/bin', 'HOME': str(home), 'TMPDIR': str(self.tmp),
                    'P0_LOG_DIR': str(self.tmp / 'logs'), 'ADB_LOG': str(self.tmp / 'adb.log'),
                    'XDG_CONFIG_HOME': str(home / '.config'), 'XDG_DATA_HOME': str(home / '.local/share')}
        if sys.platform == 'darwin':
            settings = home / 'Library/Application Support/Godot'
            settings.mkdir(parents=True)
            shutil.copy2(home / '.config/godot/editor_settings-4.7.tres', settings)
        self.presets = (self.repo / 'export_presets.cfg').read_text()

    def run_script(self, entries=()):
        env = dict(self.env, FAKE_ENTRIES=','.join(entries))
        return subprocess.run(['bash', 'tools/p0/android_p0.sh', 'emulator-5570'], cwd=self.repo, env=env,
                              capture_output=True, text=True, timeout=60)

    def adb_calls(self):
        log = self.tmp / 'adb.log'
        return log.read_text().splitlines() if log.exists() else []

    def assert_restored(self):
        self.assertEqual((self.repo / 'export_presets.cfg').read_text(), self.presets)
        self.assertEqual(sorted(p.name for p in self.tmp.glob('p0_godot.*')), [])

    def test_clean_export_reaches_the_install(self):
        run = self.run_script(['assets/assets/avatar/parts/cloth1.res'])
        self.assertNotEqual(run.returncode, 0)   # the stand-in adb refuses the install
        self.assertTrue((self.repo / 'build/p0-debug.apk').is_file(), run.stderr)
        self.assertIn('-s emulator-5570 install -r build/p0-debug.apk', self.adb_calls())
        self.assert_restored()

    def test_on_demand_content_is_refused_before_the_install(self):
        imported, hashes = farm.on_demand_products()
        scene = 'assets/.godot/exported/133200997/export-%s-cloth1_2.scn' % sorted(hashes)[0]
        for entry in ('assets/assets/avatar/packs/skin01/parts/cloth1_2.res', 'assets/' + sorted(imported)[0], scene):
            with self.subTest(entry=entry):
                (self.tmp / 'adb.log').unlink(missing_ok=True)
                run = self.run_script(['assets/assets/avatar/parts/cloth1.res', entry])
                self.assertNotEqual(run.returncode, 0)
                self.assertIn('on-demand pack content in the APK: 1 entries', run.stderr)
                self.assertFalse((self.repo / 'build/p0-debug.apk').exists())
                self.assertEqual(self.adb_calls(), [])
                self.assert_restored()

    def test_a_preset_without_the_exclusion_is_refused_before_the_export(self):
        bare = self.presets.replace('.playwright-mcp/*,assets/avatar/packs/*"\nexport_path="build/sensen-demo-debug.apk"',
                                    '.playwright-mcp/*"\nexport_path="build/sensen-demo-debug.apk"', 1)
        self.assertNotEqual(bare, self.presets)
        (self.repo / 'export_presets.cfg').write_text(bare)
        self.presets = bare
        run = self.run_script()
        self.assertNotEqual(run.returncode, 0)
        self.assertIn('the "Android" preset must exclude the on-demand packs', run.stderr)
        self.assertFalse((self.repo / 'build/p0-debug.apk').exists())
        self.assertFalse((self.tmp / 'logs/p0_export.log').exists())
        self.assertEqual(self.adb_calls(), [])
        self.assert_restored()


if __name__ == '__main__':
    unittest.main()
