"""C-421: load_trace_report.py and the load trace switch in the dynamic farm staging/readback."""
import csv
import json
from pathlib import Path
import tempfile
import unittest
import zipfile

import dynamic_farm_export as farm
import load_trace_report as report

ROOT = Path(__file__).resolve().parents[2]
PROJECT = (ROOT / 'project.godot').read_text()
LOGCAT = """--------- beginning of main
12-04 10:00:00.100  4242  4242 I godot   : LOAD_TRACE_BEGIN engine=4.7.2.stable.official app=Dynamic Farm Internal version=
12-04 10:00:00.120  4242  4242 I godot   : LOAD_TRACE 0 3 res://modules/ui/localization.gdc
12-04 10:00:00.130  4242  4250 I godot   : LOAD_TRACE 1 9 res://.godot/exported/133200997/export-aa-dynamic_farm_map.scn PackedScene
12-04 10:00:00.140  4242  4250 I godot   : LOAD_TRACE 2 10 res://assets/farm/art/hen.glb
12-04 10:00:00.150  4242  4250 I godot   : LOAD_TRACE 3 11 res://.godot/imported/hen.glb-0f.scn PackedScene
12-04 10:00:00.160  4242  4250 I godot   : LOAD_TRACE 4 12 res://.godot/global_script_class_cache.cfg
12-04 10:00:00.170  4242  4242 I godot   : something else
"""
SECOND_START = """12-04 10:05:00.000  5151  5151 I godot   : LOAD_TRACE 0 2 res://modules/ui/localization.gdc
12-04 10:05:00.010  5151  5151 I godot   : LOAD_TRACE 1 4 res://assets/rooms/post_office/desk.glb Resource
"""
APK_FILES = {
    'assets/modules/ui/localization.gd.remap': '[remap]\n\npath="res://modules/ui/localization.gdc"\n',
    'assets/scenes/dynamic_farm/dynamic_farm_map.tscn.remap':
        '[remap]\n\npath="res://.godot/exported/133200997/export-aa-dynamic_farm_map.scn"\n',
    'assets/assets/farm/art/hen.glb.import':
        '[remap]\n\nimporter="scene"\ntype="PackedScene"\npath="res://.godot/imported/hen.glb-0f.scn"\n',
    'assets/assets/rooms/post_office/desk.glb.import':
        '[remap]\n\nimporter="scene"\npath="res://.godot/imported/desk.glb-1a.scn"\n',
}
INVENTORY = [
    ('农场建筑和场景', 'assets/farm/art/hen.glb', '.godot/imported/hen.glb-0f.scn', 1000, 800),
    ('农场建筑和场景', 'assets/farm/art/hen.glb', 'assets/farm/art/hen.glb.import', 10, 8),
    ('其它·室内房间', 'assets/rooms/coffee_shop/cup.glb', '.godot/imported/cup.glb-77.scn', 5000, 4000),
    ('其它·室内房间', 'assets/rooms/post_office/desk.glb', '.godot/imported/desk.glb-1a.scn', 3000, 2000),
    ('其它·脚本/场景/数据', '.godot/exported/133200997/export-aa-dynamic_farm_map.scn',
     '.godot/exported/133200997/export-aa-dynamic_farm_map.scn', 300, 200),
    ('其它·脚本/场景/数据', 'modules/ui/localization.gdc', 'modules/ui/localization.gdc', 50, 40),
    ('其它·地标岛', 'assets/landmarks/griffith/dome.glb', '.godot/imported/dome.glb-9.scn', 7000, 6000),
    ('其它·脚本/场景/数据', 'modules/avatar/assembly/assembler.gdc', 'modules/avatar/assembly/assembler.gdc', 70, 60),
    ('农场建筑和场景', 'assets/farm/data/yard.json', 'assets/farm/data/yard.json', 90, 30),
]


class ReportTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='c421-'))
        self.apk = self.tmp / 'walk.apk'
        with zipfile.ZipFile(self.apk, 'w') as z:
            for name, text in APK_FILES.items():
                z.writestr(name, text)
        self.inventory = self.tmp / 'inventory.csv'
        with self.inventory.open('w', newline='') as f:
            w = csv.writer(f)
            w.writerow(['category', 'source_path', 'pck_path', 'raw_bytes', 'deflate6_bytes', 'static_direct_ref'])
            w.writerows([*row, 0] for row in INVENTORY)

    def test_parse_keeps_paths_types_and_starts(self):
        entries = report.parse_traces([LOGCAT, SECOND_START])
        self.assertEqual(len(entries), 7)
        self.assertEqual(entries[1], (1, 9, 'res://.godot/exported/133200997/export-aa-dynamic_farm_map.scn',
                                      'PackedScene'))
        self.assertEqual(entries[2], (2, 10, 'res://assets/farm/art/hen.glb', ''))
        self.assertEqual(sum(1 for e in entries if e[0] == 0), 2)

    def test_runtime_paths_map_back_to_sources(self):
        mapping = report.runtime_map_from_apk(self.apk)
        used, unresolved = report.used_sources(report.parse_traces([LOGCAT, SECOND_START]), mapping)
        self.assertEqual(set(used), {'res://modules/ui/localization.gd', 'res://scenes/dynamic_farm/dynamic_farm_map.tscn',
                                     'res://assets/farm/art/hen.glb', 'res://assets/rooms/post_office/desk.glb'})
        self.assertEqual(used['res://assets/farm/art/hen.glb']['runtime'],
                         ['res://assets/farm/art/hen.glb', 'res://.godot/imported/hen.glb-0f.scn'])
        self.assertEqual(list(unresolved), ['res://.godot/global_script_class_cache.cfg'])

    def test_project_import_files_map_every_destination(self):
        source, targets = report.remap_targets('assets/ui/bg.png.import', '[remap]\nimporter="texture"\n'
                                               'path.s3tc="res://.godot/imported/bg.png-1.s3tc.ctex"\n'
                                               'path.etc2="res://.godot/imported/bg.png-1.etc2.ctex"\n[deps]\n'
                                               'dest_files=["res://.godot/imported/bg.png-1.s3tc.ctex", '
                                               '"res://.godot/imported/bg.png-1.etc2.ctex"]\n')
        self.assertEqual(source, 'res://assets/ui/bg.png')
        self.assertEqual(targets, ['res://.godot/imported/bg.png-1.s3tc.ctex', 'res://.godot/imported/bg.png-1.etc2.ctex'])

    def test_directory_verdicts_against_the_inventory(self):
        out = self.tmp / 'out'
        report.main(['--apk', str(self.apk), '--inventory', str(self.inventory), '--depth', '3', '--out', str(out),
                     *[str(self.write(name, text)) for name, text in (('a.txt', LOGCAT), ('b.txt', SECOND_START))]])
        dirs = {row['directory']: row for row in csv.DictReader((out / 'dirs.csv').open())}
        self.assertEqual(dirs['assets/farm/art']['verdict'], 'keep')
        self.assertEqual(dirs['assets/farm/art']['used_entries'], '2')  # the model and its .import
        self.assertEqual(dirs['assets/rooms/post_office']['verdict'], 'keep')
        self.assertEqual(dirs['assets/rooms/coffee_shop']['verdict'], 'excludable')
        self.assertEqual(dirs['assets/landmarks/griffith']['verdict'], 'excludable')
        self.assertEqual(dirs['scenes/dynamic_farm']['verdict'], 'keep')  # an exported scene, mapped by its remap
        self.assertEqual(dirs['modules/ui']['verdict'], 'keep')  # a compiled script
        # Only scripts or raw data, none loaded: a script loaded by another script and FileAccess reads leave no line.
        self.assertEqual(dirs['modules/avatar/assembly']['verdict'], 'unseen')
        self.assertEqual(dirs['assets/farm/data']['verdict'], 'unseen')
        summary = json.loads((out / 'summary.json').read_text())
        self.assertEqual(summary['unseen_directories'], 2)
        self.assertEqual(summary['excludable_directories'], 2)
        self.assertEqual(summary['excludable_raw_bytes'], 12000)
        self.assertEqual(summary['starts'], 2)
        with self.assertRaises(FileExistsError):  # never overwrite an earlier report
            report.main(['--apk', str(self.apk), '--out', str(out), str(self.tmp / 'a.txt')])

    def test_no_trace_lines_is_an_error(self):
        with self.assertRaises(SystemExit):
            report.main(['--apk', str(self.apk), '--out', str(self.tmp / 'none'), str(self.write('e.txt', 'x\n'))])

    def write(self, name, text):
        path = self.tmp / name
        path.write_text(text)
        return path


def exported(variant, **extra):
    """The exported settings (as project_settings returns them) of a staged package of this variant."""
    settings = {'sensen/network/online_qa': True}
    if variant == 'dynamic-farm-internal':
        settings.update({f'sensen/{key}': True for key in farm.INTERNAL_SETTINGS},
                        **{f'sensen/{key}': farm.APPROVED_TARGETS[0] for key in farm.URL_KEYS})
    elif variant == 'dynamic-farm-release':
        settings.update({f'sensen/{key}': True for key in farm.RELEASE_SETTINGS},
                        **{f'sensen/{key}': farm.RELEASE_TARGET for key in farm.URL_KEYS},
                        **dict(zip(farm.USER_DIR_KEYS, (True, farm.PREVIEW_USER_DIR))))
    else:
        settings.update({f'sensen/{key}': farm.DISABLED for key in farm.URL_KEYS})
    settings.update(extra)
    return settings


class SwitchTest(unittest.TestCase):
    def test_off_by_default(self):
        self.assertNotIn('\n' + farm.LOAD_TRACE + '=', PROJECT)
        for kwargs in ({}, {'target': farm.APPROVED_TARGETS[0]}, {'release': True}):
            self.assertNotIn('\n' + farm.LOAD_TRACE + '=', farm.staged_project(PROJECT, **kwargs))
        self.assertNotIn('load_trace', farm.exported_config(exported('dynamic-farm-internal'), 'dynamic-farm-internal'))

    def test_staged_only_when_asked_and_never_in_release(self):
        for target in (None, farm.APPROVED_TARGETS[0]):
            staged = farm.staged_project(PROJECT, target, load_trace=True)
            self.assertIn('\n' + farm.LOAD_TRACE + '=true\n', staged)
        with self.assertRaises(ValueError):
            farm.staged_project(PROJECT, release=True, load_trace=True)
        with self.assertRaises(ValueError):  # a committed switch is refused, like the other QA settings
            farm.staged_project(PROJECT.replace('[sensen]', '[sensen]\ndebug/load_trace=true'))

    def test_readback_refuses_it_in_release_and_main_packages(self):
        on = {'sensen/' + farm.LOAD_TRACE: True}
        for variant in ('dynamic-farm', 'dynamic-farm-internal'):
            self.assertTrue(farm.exported_config(exported(variant, **on), variant)['load_trace'])
        with self.assertRaises(ValueError):
            farm.exported_config(exported('dynamic-farm-release', **on), 'dynamic-farm-release')
        with self.assertRaises(ValueError):
            farm.exported_config({'sensen/' + farm.LOAD_TRACE: True}, 'android')
        self.assertTrue(farm.exported_config(exported('dynamic-farm-release'), 'dynamic-farm-release')['fixed_server'])

    def test_build_script_limits_the_flag(self):
        script = (ROOT / 'tools/android/build_worker_apk.sh').read_text()
        self.assertIn("[[ $variant == dynamic-farm || $variant == dynamic-farm-internal ]]", script)
        self.assertIn("sys.argv[4] == '1'", script)

    def test_qa_outfit_staged_only_when_asked_and_never_in_release(self):
        # SEN-C-430: a tester's outfit of on-demand pack parts, the same switch rules as the load trace.
        spec = 'cloth=cloth1_2,hairHat=hairhat21'
        self.assertNotIn(farm.QA_OUTFIT, PROJECT)
        for target in (None, farm.APPROVED_TARGETS[0]):
            self.assertNotIn(farm.QA_OUTFIT, farm.staged_project(PROJECT, target))
            staged = farm.staged_project(PROJECT, target, qa_outfit=spec)
            self.assertIn(f'\n{farm.QA_OUTFIT}="{spec}"\n', staged)
        for bad in ('cloth=x"\nnetwork/fixed_server=true', 'cloth=', 'cloth=X', '=x', 'cloth=x,', 'cloth=x;y'):
            with self.assertRaises(ValueError):
                farm.staged_project(PROJECT, farm.APPROVED_TARGETS[0], qa_outfit=bad)
        with self.assertRaises(ValueError):
            farm.staged_project(PROJECT, release=True, qa_outfit=spec)
        with self.assertRaises(ValueError):
            farm.staged_project(PROJECT.replace('[sensen]', f'[sensen]\n{farm.QA_OUTFIT}="{spec}"'))
        on = {'sensen/' + farm.QA_OUTFIT: spec}
        for variant in ('dynamic-farm', 'dynamic-farm-internal'):
            self.assertEqual(farm.exported_config(exported(variant, **on), variant)['qa_outfit'], spec)
            with self.assertRaises(ValueError):
                farm.exported_config(exported(variant, **{'sensen/' + farm.QA_OUTFIT: True}), variant)
        with self.assertRaises(ValueError):
            farm.exported_config(exported('dynamic-farm-release', **on), 'dynamic-farm-release')
        with self.assertRaises(ValueError):
            farm.exported_config(on, 'android')
        script = (ROOT / 'tools/android/build_worker_apk.sh').read_text()
        self.assertIn("the QA outfit is for the dynamic farm preview or internal package only", script)

    def test_autoload_first(self):
        autoloads = PROJECT[PROJECT.index('[autoload]'):].split('\n\n')[0].splitlines()[1:]
        self.assertEqual(autoloads[0], 'LoadTrace="*res://modules/debug/load_trace.gd"')


if __name__ == '__main__':
    unittest.main()
