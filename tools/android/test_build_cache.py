"""Tests for build_cache.py (C-517): the worker APK build's import and Gradle caches."""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import build_cache as cache

ROOT = Path(__file__).resolve().parents[2]
PATHS = ['project.godot', 'export_presets.cfg', 'assets', 'scripts', 'addons', 'tools/android']
PRESETS = ('[preset.0]\nname="Android"\n\n[preset.0.options]\nversion/code=1\nversion/name="0.1.0"\n'
           '[preset.1]\nname="iOS"\n\n[preset.1.options]\napplication/short_version="0.1"\napplication/version="1"\n')


def git(repo, *args):
    subprocess.run(['git', '-C', str(repo), *args], check=True, stdout=subprocess.DEVNULL)


class ImportKey(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.repo, self.project = base / 'repo', base / 'project'
        files = {
            'project.godot': '[application]\n', 'export_presets.cfg': PRESETS,
            'assets/a.png': 'png', 'assets/a.png.import': '[remap]\n', 'assets/m.tres': '[gd_resource]\n',
            'assets/post_import.gd': '@tool\nextends EditorScenePostImport\n',
            'scripts/game.gd': 'extends Node\n# extends EditorPlugin\n', 'scripts/x.tscn': '[gd_scene]\n',
            'addons/p/plugin.cfg': '[plugin]\n', 'tools/android/prepare.py': 'print()\n', 'docs/readme.md': 'doc\n',
        }
        for name, text in files.items():
            path = self.repo / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        git(self.repo, 'init', '-q')
        git(self.repo, 'add', '-A')
        git(self.repo, '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'base')
        self.godot, self.driver = base / 'godot', base / 'build.sh'
        self.godot.write_bytes(b'godot')
        self.driver.write_text('build\n')
        self.base = self.key()

    def tearDown(self):
        self.tmp.cleanup()

    def key(self):
        # The staged project carries the commit's project.godot / export_presets.cfg, as build_worker_apk.sh does.
        self.project.mkdir(exist_ok=True)
        for name in ('project.godot', 'export_presets.cfg'):
            (self.project / name).write_bytes(subprocess.run(['git', '-C', str(self.repo), 'show', f'HEAD:{name}'],
                                                             check=True, stdout=subprocess.PIPE).stdout)
        key = cache.import_key(self.repo, 'HEAD', PATHS, self.project, self.godot, [self.driver])
        self.assertRegex(key, r'^godot-import-v1-[0-9a-f]{64}$')
        return key

    def change(self, name, text, append=True):
        path = self.repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text((path.read_text() if append and path.exists() else '') + text)
        git(self.repo, 'add', '-A')
        git(self.repo, '-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', name)
        return self.key()

    def test_stable(self):
        self.assertEqual(self.key(), self.base)

    def test_import_inputs_move_the_key(self):
        for name, text in [('assets/a.png', 'x'), ('assets/a.png.import', 'x'), ('assets/m.tres', 'x'),
                           ('assets/post_import.gd', 'x'), ('addons/p/new.gd', 'x'), ('tools/android/new.py', 'x'),
                           ('scripts/importer.gd', '@tool\nextends EditorImportPlugin\n'),
                           ('project.godot', 'x=1\n'), ('export_presets.cfg', 'x=1\n')]:
            with self.subTest(name=name):
                key = self.change(name, text)
                self.assertNotEqual(key, self.base)
                git(self.repo, 'reset', '-q', '--hard', 'HEAD~1')
        # A new source counts with its .import file (as in the merge check); without one Godot imports it anyway.
        self.change('assets/new.wav', 'x')
        self.assertNotEqual(self.change('assets/new.wav.import', '[remap]\n'), self.base)

    def test_staged_settings_godot_and_driver_move_the_key(self):
        (self.project / 'project.godot').write_text('[application]\nstaged=true\n')
        self.assertNotEqual(cache.import_key(self.repo, 'HEAD', PATHS, self.project, self.godot, [self.driver]),
                            self.base)
        self.key()
        self.godot.write_bytes(b'other godot')
        self.assertNotEqual(self.key(), self.base)
        self.godot.write_bytes(b'godot')
        self.driver.write_text('changed\n')
        self.assertNotEqual(self.key(), self.base)

    def test_game_code_scenes_docs_and_versions_keep_the_key(self):
        for name, text, append in [('scripts/game.gd', 'x', True), ('scripts/x.tscn', 'x', True),
                                   ('docs/readme.md', 'x', True),
                                   ('export_presets.cfg', PRESETS.replace('code=1', 'code=2').replace(
                                       '"0.1.0"', '"0.1.1"').replace('"0.1"', '"0.2"').replace(
                                       'version="1"', 'version="2"'), False)]:
            with self.subTest(name=name):
                self.assertEqual(self.change(name, text, append), self.base)
                git(self.repo, 'reset', '-q', '--hard', 'HEAD~1')

    def test_version_like_text_elsewhere_moves_the_key(self):
        self.assertNotEqual(self.change('export_presets.cfg', 'xversion/code=2\n'), self.base)

    def test_real_repository_finds_the_import_scripts(self):
        rev = subprocess.run(['git', '-C', str(ROOT), 'rev-parse', 'HEAD'], check=True, stdout=subprocess.PIPE,
                             text=True).stdout.strip()
        lines = cache.import_inputs(ROOT, rev, ['assets', 'modules', 'scenes', 'addons'])
        scripts = [line for line in lines if line.endswith('.gd') and ' addons/' not in line]
        self.assertTrue(scripts)
        for line in scripts:
            self.assertRegex(subprocess.run(['git', '-C', str(ROOT), 'cat-file', '-p', line.split()[2]], check=True,
                                            stdout=subprocess.PIPE, text=True).stdout,
                             r'(?m)^extends (EditorScenePostImport|EditorScenePostImportPlugin|EditorImportPlugin|'
                             r'EditorPlugin)\b')


class Entries(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        base = Path(self.tmp.name)
        self.root, self.source = base / 'cache', base / 'source'
        (self.source / 'sub/empty').mkdir(parents=True)
        (self.source / 'a.ctex').write_bytes(b'A' * 3000000)
        (self.source / 'sub/b.md5').write_text('source_md5="x"\n')
        os.chmod(self.source / 'sub/b.md5', 0o700)
        os.utime(self.source / 'sub/b.md5', ns=(1_000_000_000, 1_000_000_000))
        self.key = 'godot-import-v1-' + 'a' * 64
        self.messages = []
        patcher = patch.object(cache, 'note', self.messages.append)
        patcher.start()
        self.addCleanup(patcher.stop)

    def tearDown(self):
        self.tmp.cleanup()

    def restore(self, key=None, name='restored'):
        destination = Path(self.tmp.name) / name
        return cache.restore(self.root, key or self.key, destination), destination

    def assertSame(self, a, b):
        self.assertEqual(cache.walk(a, 'godot-import'), cache.walk(b, 'godot-import'))
        for relative in cache.walk(a, 'godot-import')[0]:
            self.assertEqual((a / relative).read_bytes(), (b / relative).read_bytes())

    def test_miss_then_hit_restores_identical_files(self):
        hit, destination = self.restore()
        self.assertFalse(hit)
        self.assertFalse(destination.exists())
        self.assertTrue(cache.save(self.root, self.key, self.source))
        hit, destination = self.restore()
        self.assertTrue(hit)
        self.assertSame(self.source, destination)
        self.assertTrue((destination / 'sub/empty').is_dir())
        info = (destination / 'sub/b.md5').stat()
        self.assertEqual((info.st_mode & 0o777, info.st_mtime_ns), (0o700, 1_000_000_000))

    def test_another_key_never_restores(self):
        cache.save(self.root, self.key, self.source)
        self.assertFalse(self.restore('godot-import-v1-' + 'b' * 64)[0])

    def test_existing_entry_is_not_rewritten(self):
        cache.save(self.root, self.key, self.source)
        (self.source / 'late').write_text('x')
        self.assertFalse(cache.save(self.root, self.key, self.source))
        self.assertTrue(self.restore()[0])

    def damage(self, how):
        cache.save(self.root, self.key, self.source)
        entry = self.root / 'godot-import' / self.key
        how(entry)
        hit, destination = self.restore()
        self.assertFalse(hit)
        self.assertFalse(destination.exists())
        return entry

    def test_damaged_entries_build_cold_and_are_removed(self):
        cases = {
            'changed byte': lambda e: (e / 'data/a.ctex').write_bytes(b'B' + b'A' * 2999999),
            'truncated': lambda e: (e / 'data/a.ctex').write_bytes(b'A' * 10),
            'missing file': lambda e: (e / 'data/sub/b.md5').unlink(),
            'extra file': lambda e: (e / 'data/sub/extra').write_text('x'),
            'missing dir': lambda e: (e / 'data/sub/empty').rmdir(),
            'symlink': lambda e: ((e / 'data/sub/b.md5').unlink(), (e / 'data/sub/b.md5').symlink_to('/etc/hosts')),
            'manifest json': lambda e: (e / cache.MANIFEST).write_text('{'),
            'manifest key': lambda e: (e / cache.MANIFEST).write_text(
                (e / cache.MANIFEST).read_text().replace(self.key, 'godot-import-v1-' + 'c' * 64)),
            'manifest escape': lambda e: (e / cache.MANIFEST).write_text(json.dumps(
                {**json.loads((e / cache.MANIFEST).read_text()), 'dirs': ['../out']})),
            'no manifest': lambda e: (e / cache.MANIFEST).unlink(),
        }
        for name, how in cases.items():
            with self.subTest(name=name):
                entry = self.damage(how)
                self.assertFalse(entry.exists(), 'a damaged entry is removed')
                self.assertTrue(any('building cold' in m for m in self.messages))
                self.assertFalse((Path(self.tmp.name) / 'out').exists())

    def test_unreadable_entry_builds_cold_but_is_kept(self):
        cache.save(self.root, self.key, self.source)
        entry = self.root / 'godot-import' / self.key
        with patch.object(cache, 'copy_hashed', side_effect=OSError('No space left on device')):
            hit, destination = self.restore()
        self.assertFalse(hit)
        self.assertFalse(destination.exists())
        self.assertTrue(entry.exists())
        self.assertTrue(self.restore(name='again')[0])

    def test_off_or_relative_setting_disables_the_cache(self):
        for value in ('off', 'relative/dir'):
            with self.subTest(value=value):
                self.assertIsNone(cache.cache_root({cache.CACHE_ENV: value, 'HOME': '/home/x'}))
        self.assertEqual(cache.cache_root({'HOME': '/home/x'}), Path('/home/x') / cache.DEFAULT_ROOT)
        self.assertEqual(cache.cache_root({cache.CACHE_ENV: '/srv/c', 'HOME': '/home/x'}), Path('/srv/c'))
        self.assertFalse(cache.restore(None, self.key, Path(self.tmp.name) / 'r'))
        self.assertFalse(cache.save(None, self.key, self.source))
        self.assertFalse(self.root.exists())

    def test_existing_destination_is_left_alone(self):
        cache.save(self.root, self.key, self.source)
        destination = Path(self.tmp.name) / 'restored'
        destination.mkdir()
        (destination / 'mine').write_text('x')
        self.assertFalse(cache.restore(self.root, self.key, destination))
        self.assertEqual(os.listdir(destination), ['mine'])

    def test_malformed_key_is_refused(self):
        for key in ('../x', 'godot-import-v1-' + 'a' * 63, 'gradle-v1-' + 'A' * 64):
            with self.subTest(key=key), self.assertRaises(ValueError):
                cache.entry_dir(self.root, key)
        self.assertFalse(cache.save(self.root, '../x', self.source))

    def test_prune_keeps_the_most_recently_used(self):
        keys = ['godot-import-v1-' + c * 64 for c in '0123456']
        for i, key in enumerate(keys):
            cache.save(self.root, key, self.source)
            os.utime(self.root / 'godot-import' / key, (1000 + i, 1000 + i))
        cache.prune(self.root, 'godot-import')
        self.assertEqual(sorted(p.name for p in (self.root / 'godot-import').iterdir()),
                         sorted(keys[-cache.KEEP['godot-import']:]))
        # A restore counts as use.
        cache.restore(self.root, keys[-4], Path(self.tmp.name) / 'used')
        cache.prune(self.root, 'godot-import', keep=1)
        self.assertEqual([p.name for p in (self.root / 'godot-import').iterdir()], [keys[-4]])

    def test_gradle_entry_skips_locks_and_updates_only_with_new_files(self):
        home = Path(self.tmp.name) / 'caches'
        for name in ('modules-2/files-2.1/g/a/1/sha/a.jar', 'modules-2/modules-2.lock', 'modules-2/gc.properties',
                     '8.11.1/fileHashes/fileHashes.bin', 'journal-1/journal-1.lock', '8.11.1/transforms/x/out.jar'):
            (home / name).parent.mkdir(parents=True, exist_ok=True)
            (home / name).write_text(name)
        key = 'gradle-v1-' + 'd' * 64
        self.assertTrue(cache.save(self.root, key, home, only_if_new=True))
        stored = json.loads((self.root / 'gradle' / key / cache.MANIFEST).read_text())['files']
        self.assertEqual(sorted(stored), ['8.11.1/transforms/x/out.jar', 'modules-2/files-2.1/g/a/1/sha/a.jar'])
        (home / 'modules-2/files-2.1/g/a/1/sha/a.jar').write_text('touched')
        self.assertFalse(cache.save(self.root, key, home, only_if_new=True))
        # Each build's own compiled scripts / project transforms do not replace the entry; new dependencies do.
        (home / 'jars-9/abc/proj.jar').parent.mkdir(parents=True)
        (home / 'jars-9/abc/proj.jar').write_text('per build')
        self.assertFalse(cache.save(self.root, key, home, only_if_new=True))
        (home / 'modules-2/files-2.1/g/b/1/sha/b.jar').parent.mkdir(parents=True)
        (home / 'modules-2/files-2.1/g/b/1/sha/b.jar').write_text('new')
        self.assertTrue(cache.save(self.root, key, home, only_if_new=True))
        hit, destination = self.restore(key)
        self.assertTrue(hit)
        self.assertEqual((destination / 'modules-2/files-2.1/g/b/1/sha/b.jar').read_text(), 'new')
        self.assertFalse((destination / 'modules-2/modules-2.lock').exists())

    def test_gradle_key_follows_wrapper_and_jdk(self):
        properties = Path(self.tmp.name) / 'gradle-wrapper.properties'
        properties.write_text('distributionUrl=https\\://services.gradle.org/distributions/gradle-8.11.1-bin.zip\n')
        java = Path(os.environ.get('JAVA_HOME', '/usr'))
        if not (java / 'bin/java').exists():
            self.skipTest('no JDK')
        key = cache.gradle_key(properties, java)
        self.assertRegex(key, r'^gradle-v1-[0-9a-f]{64}$')
        self.assertEqual(cache.gradle_key(properties, java), key)
        properties.write_text(properties.read_text().replace('8.11.1', '8.12'))
        self.assertNotEqual(cache.gradle_key(properties, java), key)


class CommandLine(unittest.TestCase):
    """The build script calls the CLI under set -e: no problem may fail the build."""

    def run_cli(self, *args, env=None):
        p = subprocess.run(['python3', '-B', str(ROOT / 'tools/android/build_cache.py'), *args], text=True,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           env={**os.environ, cache.CACHE_ENV: self.root, **(env or {})})
        self.assertEqual(p.returncode, 0, p.stderr)
        return p.stdout.strip(), p.stderr

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = str(Path(self.tmp.name) / 'cache')

    def tearDown(self):
        self.tmp.cleanup()

    def test_failed_keys_build_without_the_cache(self):
        out, err = self.run_cli('import-key', '--repo', self.tmp.name, '--rev', 'HEAD', '--project', self.tmp.name,
                                '--godot', '/nonexistent', 'assets')
        self.assertEqual(out, cache.NO_KEY)
        self.assertIn('building without the cache', err)
        out, _ = self.run_cli('gradle-key', '/nonexistent/gradle-wrapper.properties', '/nonexistent')
        self.assertEqual(out, cache.NO_KEY)
        destination = Path(self.tmp.name) / 'imported'
        self.assertEqual(self.run_cli('restore', cache.NO_KEY, str(destination))[0], 'miss')
        self.assertEqual(self.run_cli('save', cache.NO_KEY, self.tmp.name)[0], '')
        self.assertEqual(self.run_cli('restore', '../bad', str(destination))[0], 'miss')
        self.assertFalse(destination.exists())
        self.assertFalse(Path(self.root).exists())

    def test_root(self):
        self.assertEqual(self.run_cli('root')[0], self.root)
        self.assertEqual(self.run_cli('root', env={cache.CACHE_ENV: 'off'})[0], 'off')
        self.assertEqual(self.run_cli('root', env={cache.CACHE_ENV: 'relative'})[0], 'off')


class BuildScript(unittest.TestCase):
    def test_release_package_never_uses_the_cache(self):
        # V-1860: the cache is writable by every Run of the build account and its manifests prove integrity, not
        # origin, so the release package (signed for players) builds cold. Run the real script with stub tools up to
        # the output-directory check, just after the cache decision: only the preview creates the cache directory.
        with tempfile.TemporaryDirectory() as name:
            base = Path(name)
            bt, java, templates = base / 'sdk/build-tools/36.1.0', base / 'jdk', base / 'templates'
            for tool in (bt / 'zipalign', bt / 'aapt', java / 'bin/java'):
                tool.parent.mkdir(parents=True, exist_ok=True)
                tool.write_text('#!/bin/sh\nexit 0\n')
                tool.chmod(0o755)
            templates.mkdir()
            import zipfile
            zipfile.ZipFile(templates / 'android_source.zip', 'w').close()
            (base / 'runtime').mkdir()
            (base / 'runtime/mapbox_token.txt').write_text('pk.a.b\n')
            (base / 'tmp').mkdir()
            def build(variant, root):
                env = {**os.environ, 'ANDROID_HOME': str(base / 'sdk'), 'JAVA_HOME': str(java),
                       'GODOT_TEMPLATES_DIR': str(templates), 'TMPDIR': str(base / 'tmp'),
                       'CARDIGAN_MAPBOX_PUBLIC_FILE': str(base / 'runtime/mapbox_token.txt'),
                       cache.CACHE_ENV: str(root), 'ANDROID_ADB_SERVER_PORT': '5201'}
                result = subprocess.run(['bash', str(ROOT / 'tools/android/build_worker_apk.sh'), variant,
                                         str(base / 'missing/out')], cwd=base, capture_output=True, env=env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(b'existing parent directory required', result.stderr)
                return result.stderr

            for variant, created in (('--dynamic-farm', True), ('--dynamic-farm-release', False)):
                with self.subTest(variant=variant, cache='new directory'):
                    root = base / f'cache{variant}'
                    build(variant, root)
                    self.assertEqual(root.exists(), created)
                with self.subTest(variant=variant, cache='unusable path'):
                    # Only a build that uses the cache tries to create it (and then builds cold with a warning).
                    (base / 'a-file').write_text('x')
                    warned = b'cannot create its directory' in build(variant, base / 'a-file/cache')
                    self.assertEqual(warned, created)
            # A cache already holding an entry stays untouched by the release package: nothing added or used.
            root = base / 'populated'
            key = 'godot-import-v1-' + 'e' * 64
            (base / 'src').mkdir()
            (base / 'src/a.ctex').write_text('A')
            cache.save(root, key, base / 'src')
            os.utime(root / 'godot-import' / key, (1000, 1000))
            before = sorted((p.relative_to(root).as_posix(), p.stat().st_mtime_ns) for p in root.rglob('*'))
            build('--dynamic-farm-release', root)
            self.assertEqual(sorted((p.relative_to(root).as_posix(), p.stat().st_mtime_ns) for p in root.rglob('*')),
                             before)

    def test_cache_is_written_only_after_the_readback_and_restored_into_the_fresh_build(self):
        text = (ROOT / 'tools/android/build_worker_apk.sh').read_text()
        verify = text.index('"${apk_tool[@]}" verify')
        for save in re.finditer(r'"\$\{cache_tool\[@\]\}" save', text):
            self.assertGreater(save.start(), verify)
        self.assertLess(text.index('restore "$import_key" "$p/.godot/imported"'), text.index('run_editor --import\n'))
        self.assertLess(text.index('restore "$gradle_key" "$home/.gradle/caches"'), text.index('run_editor --import\n'))
        # The cache directory is checked like the other runtime directories: outside any repository.
        self.assertIn('${cache_dirs[@]+"${cache_dirs[@]}"}; do', text)
        # An unusable cache directory builds cold instead of failing.
        self.assertIn('export CARDIGAN_APK_BUILD_CACHE=off', text)


if __name__ == '__main__':
    unittest.main()
