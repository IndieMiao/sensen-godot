import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import re
import tempfile
import unittest
from unittest.mock import patch
import zlib

import dynamic_farm_export as farm
import resource_packs as packs

try:
    from compression import zstd   # Python 3.14; Godot writes compressed resources with zstd
    COMPRESSIONS = (None, 1, 2)
except ImportError:
    zstd, COMPRESSIONS = None, (None, 1)

ROOT = Path(__file__).resolve().parents[2]
PRESETS = (ROOT / 'export_presets.cfg').read_text()
PACK = 'assets/avatar/packs/skin01'
OTHER = 'assets/avatar/packs/skin02'
PART_DEF = packs.ALLOWED_SCRIPTS[0]
COMMIT = 'a' * 40


def string(text):
    data = text.encode() + b'\0'
    return struct.pack('<I', len(data)) + data


def resource(main_type, external=(), internal=(), script_class='', compress=None, uids=(), data=b''):
    """A binary resource as ResourceFormatSaverBinary (format 6) writes one, down to the resource table and each
    embedded resource's type; compress = None (RSRC), 1 (deflate) or 2 (zstd), as RSCC. uids: the external resources'
    UIDs (none by default); data: property data after the main resource's type."""
    head = struct.pack('<5I', 0, 0, 4, 7, 6) + string(main_type) + struct.pack('<QI', 0, 2 | (8 if script_class else 0))
    head += struct.pack('<Q', 2 ** 64 - 1) + (string(script_class) if script_class else b'') + b'\0' * 44
    head += struct.pack('<I', 1) + string('resource_name')
    uids = list(uids) + [2 ** 64 - 1] * (len(external) - len(uids))
    head += struct.pack('<I', len(external)) + b''.join(string(t) + string(p) + struct.pack('<Q', u)
                                                         for (t, p), u in zip(external, uids))
    types = [*internal, main_type]
    paths = [string(f'local://{i}') for i in range(len(types))]
    start = (0 if compress else 4) + len(head) + 4 + sum(len(p) + 8 for p in paths)
    bodies, offsets = b'', []
    for kind in types:
        offsets.append(start + len(bodies))
        bodies += string(kind) + struct.pack('<I', 0)
    stream = head + struct.pack('<I', len(types)) + b''.join(p + struct.pack('<Q', o) for p, o in zip(paths, offsets))
    stream += bodies + data
    if not compress:
        return b'RSRC' + stream
    block = 64
    deflate = zstd.compress if compress == 2 else zlib.compress
    chunks = [deflate(stream[i:i + block]) for i in range(0, len(stream) // block * block + 1, block)]
    return b'RSCC' + struct.pack(f'<3I{len(chunks)}I', compress, block, len(stream), *map(len, chunks)) + b''.join(chunks)


def art_pack(directory=PACK):
    """A pack as the export cuts it: a texture (.import + .ctex), a model (.import + .scn), a text scene (.remap + .scn),
    a binary part definition naming the base's part class and shader, and the pack's JSON."""
    tag = directory.rsplit('/', 1)[1]
    tex, model = f'{directory}/source/T_D.png', f'{directory}/source/SK.fbx'
    ctex, scn = f'.godot/imported/T_D.png-{tag}.etc2.ctex', f'.godot/imported/SK.fbx-{tag}.scn'
    exported = f'.godot/exported/133200997/export-{tag}-cloth_scene.scn'
    return {
        tex + '.import': f'[remap]\n\nimporter="texture"\npath.etc2="res://{ctex}"\n'.encode(),
        ctex: b'GST2' + b'\0' * 12,
        model + '.import': (f'[remap]\n\nimporter="scene"\npath="res://{scn}"\n\n'
                            f'[deps]\n\nsource_file="res://{model}"\n').encode(),
        scn: resource('PackedScene', [('Texture2D', 'res://' + tex)], ['StandardMaterial3D', 'ArrayMesh']),
        f'{directory}/parts/cloth_scene.tscn.remap': f'[remap]\n\npath="res://{exported}"\n'.encode(),
        exported: resource('PackedScene', [('Shader', 'res://modules/avatar/shaders/avatar_toon.gdshader')],
                           ['ShaderMaterial', 'ArrayMesh']),
        f'{directory}/parts/cloth.res': resource(
            'Resource', [('Script', PART_DEF), ('Shader', 'res://modules/avatar/shaders/avatar_toon.gdshader'),
                         ('Texture2D', 'res://' + tex)], ['ShaderMaterial', 'ArrayMesh', 'Skin'], 'AvatarPartDef',
            compress=1),
        f'{directory}/parts_manifest.json': json.dumps({'pack': directory.rsplit('/', 1)[1]}).encode(),
    }


BASE = {'project.binary': b'ECFG', 'modules/avatar/assembly/part_def.gd.remap': b'[remap]\n',
        'modules/ui/app_router.gd.remap': b'[remap]\n',
        'modules/avatar/shaders/avatar_toon.gdshader': b'shader_type spatial;'}


def uid_cache(pairs):
    blob = struct.pack('<I', len(pairs))
    for uid, path in pairs:
        blob += struct.pack('<QI', uid, len(path.encode())) + path.encode()
    return blob


class GamePackTest(unittest.TestCase):
    def test_round_trip_and_layout(self):
        files = {'b/two.json': b'{}', 'a/one.res': b'RSRC' + bytes(range(37))}
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'p.pck'
            path.write_bytes(packs.pck_bytes(files))
            self.assertEqual(packs.pck_files(path), files)
            blob = path.read_bytes()
            # Godot 4.7: format 4, engine 4.7.2, offsets relative to the file base; data aligned to 16 bytes.
            self.assertEqual(struct.unpack('<5I', blob[4:24]), (4, 4, 7, 2, packs.PACK_REL_FILEBASE))
            entries, _ = packs.read_pck(path)
            self.assertTrue(all(e.offset % 16 == 0 for e in entries.values()))
        self.assertEqual(packs.pck_bytes(files), packs.pck_bytes(dict(reversed(files.items()))))

    def test_encrypted_removed_and_truncated_packs_are_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'p.pck'
            blob = bytearray(packs.pck_bytes({'a.json': b'{}'}))
            entry_flags = len(blob) - 4
            for offset, value, message in ((20, 3, 'encrypted'), (entry_flags, 1, 'encrypted'),
                                           (entry_flags, 2, 'removal')):
                changed = bytearray(blob)
                changed[offset:offset + 4] = struct.pack('<I', value)
                path.write_bytes(changed)
                with self.assertRaisesRegex(ValueError, message):
                    packs.pck_files(path)
            path.write_bytes(blob[:-10])
            with self.assertRaisesRegex(ValueError, 'truncated'):
                packs.pck_files(path)
            path.write_bytes(b'PK\3\4' + blob[4:])
            with self.assertRaisesRegex(ValueError, 'not a Godot game pack'):
                packs.pck_files(path)

    def test_uid_text_matches_godot(self):
        # Pairs from a Godot 4.7.2 export's .godot/uid_cache.bin and the scene files that named them.
        self.assertEqual(packs.uid_text(2991442883161536491), 'uid://bivcvlcws74ih')
        self.assertEqual(packs.uid_text(5613747175942060962), 'uid://cl8lui0xckh1c')
        self.assertEqual(packs.uid_cache(uid_cache([(5387387787149110188, 'res://pack/scene.tscn')])),
                         {'uid://ci0xqwfay62tc': 'res://pack/scene.tscn'})
        with self.assertRaisesRegex(ValueError, 'trailing'):
            packs.uid_cache(uid_cache([]) + b'x')


class ResourceTest(unittest.TestCase):
    def test_reads_types_and_references(self):
        external = [('Script', PART_DEF), ('Texture2D', 'res://x.png')]
        for compress in COMPRESSIONS:
            info = packs.resource_info(resource('Resource', external, ['ArrayMesh'], 'AvatarPartDef', compress))
            self.assertEqual((info.type, info.script_class, info.external, info.internal),
                             ('Resource', 'AvatarPartDef', tuple(external), ('ArrayMesh', 'Resource')))

    def test_malformed_resources_are_refused(self):
        good = resource('Resource', [], ['ArrayMesh'])
        for data in (good[:40], b'RSXX' + good[4:], good[:4] + struct.pack('<I', 1) + good[8:],
                     resource('Resource', compress=1)[:-3]):
            with self.assertRaises(ValueError):
                packs.resource_info(data)
        with self.assertRaisesRegex(ValueError, 'compression mode'):
            packs.resource_info(b'RSCC' + struct.pack('<4I', 0, 64, 0, 0))

    def test_scripts_and_shader_code(self):
        def problems(external=(), internal=()):
            return packs.resource_problems('r.res', packs.resource_info(resource('Resource', external, internal)))
        self.assertEqual(problems([('Script', PART_DEF), ('Shader', 'res://modules/x.gdshader')]), [])
        self.assertEqual(problems(internal=['GDScript']), ['r.res: embedded GDScript'])
        self.assertEqual(problems(internal=['CSharpScript', 'Shader']),
                         ['r.res: embedded CSharpScript', 'r.res: embedded Shader'])
        self.assertEqual(problems([('Script', 'res://modules/net/net_service.gd')]),
                         ['r.res: references script res://modules/net/net_service.gd'])
        self.assertEqual(problems([('Resource', 'res://modules/x.gdc')]), ['r.res: references script res://modules/x.gdc'])
        # Godot recognises extensions case-insensitively (V-1558).
        self.assertEqual(problems([('Resource', 'res://modules/x.GD')]), ['r.res: references script res://modules/x.GD'])


class CraftedInputTest(unittest.TestCase):
    """Inputs Godot's exporter does not write but a hand-made file could: each must still be refused."""

    def check(self, changes):
        return packs.check_pack(PACK, {**art_pack(), **changes}, set(BASE))

    def test_nul_and_control_bytes(self):
        name = f'{PACK}/parts/cloth.res'
        for data in (resource('Resource', internal=['GDScript\0pad']),
                     resource('Resource', [('Script\0x', 'res://modules/ui/app_router.gd\0.png')])):
            self.assertEqual(self.check({name: data}), [f'{name}: control or NUL byte in resource string'])
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'p.pck'
            for bad in (f'{PACK}/evil.gd\0.remap', f'{PACK}/../../modules/x.res', f'/{PACK}/x.json', 'user://x.json'):
                with self.subTest(bad=bad):
                    path.write_bytes(packs.pck_bytes({bad: b'{}'}))
                    with self.assertRaises(ValueError):
                        packs.pck_files(path)
                    self.assertEqual(len(self.check({bad: b'{}'})), 1)

    def test_a_mapping_may_end_with_the_exports_nul_only(self):
        # SEN-C-427: Godot's export writes .import / .remap with one NUL after the text; the client reads to a NUL.
        name = f'{PACK}/source/T_D.png.import'
        text = art_pack()[name]
        self.assertEqual(self.check({name: text + b'\0'}), [])
        for bad in (text[:8] + b'\0' + text[9:] + b'\0', text + b'\0\0'):
            with self.subTest(bad=bad):
                self.assertEqual(self.check({name: bad}), [f'{name}: not text'])

    def test_redirects_must_stay_in_res(self):
        name = f'{PACK}/parts/x.tscn.remap'
        self.assertEqual(self.check({name: b'[remap]\n\npath="user://evil.scn"\n'}),
                         [f'{name}: redirects to "user://evil.scn", not a res:// path', f'{name}: names a user:// path'])
        imported = f'{PACK}/source/T_D.png.import'
        self.assertEqual(self.check({imported: b'[remap]\n\npath.etc2=res://x.ctex\n'}),
                         [f'{imported}: redirects to res://x.ctex, not a res:// path'])
        scn = '.godot/imported/SK.fbx-skin01.scn'
        self.assertEqual(self.check({scn: resource('PackedScene', [('Texture2D', 'user://x.png')])}),
                         [f'{scn}: depends on user://x.png, not a res:// path'])

    def test_uid_must_name_the_checked_path(self):
        # Godot loads a known UID's path, not the path written next to it.
        scn = '.godot/imported/SK.fbx-skin01.scn'
        data = resource('PackedScene', [('Resource', f'res://{PACK}/source/T_D.png')], uids=[7])
        files, uid, router = {**art_pack(), scn: data}, packs.uid_text(7), 'res://modules/ui/app_router.gd'
        self.assertEqual(packs.check_pack(PACK, files, set(BASE), {uid: router}),
                         [f'{scn}: {uid} names {router}, not res://{PACK}/source/T_D.png'])
        self.assertEqual(packs.check_pack(PACK, files, set(BASE), {uid: f'res://{PACK}/source/T_D.png'}), [])

    def test_script_strings_in_property_data(self):
        name = f'{PACK}/parts/cloth.res'
        legacy = struct.pack('<I', 24) + string('Script') + string('res://modules/x.gd')
        self.assertEqual(self.check({name: resource('Resource', data=legacy)}),
                         [f'{name}: script reference in property data (Script)',
                          f'{name}: script reference in property data (res://modules/x.gd)'])
        self.assertEqual(self.check({name: resource('Resource', data=string('a.gd is fine as a name? no'))}), [])
        self.assertEqual(self.check({name: resource('Resource', data=string('res://modules/x.Gd'))}),
                         [f'{name}: script reference in property data (res://modules/x.Gd)'])
        self.assertEqual(self.check({name: resource('Resource', script_class='Evil')}),
                         [f'{name}: script class Evil without an allowed script'])


class CheckPackTest(unittest.TestCase):
    def check(self, changes=(), drop=(), base=BASE):
        files = art_pack()
        for name in drop:
            del files[name]
        files.update(changes)
        return packs.check_pack(PACK, files, set(base))

    def test_art_pack_passes(self):
        self.assertEqual(self.check(), [])
        self.assertEqual(packs.check_pack(PACK, art_pack()), [])

    def test_code_and_non_art_are_refused(self):
        cases = {
            f'{PACK}/logic.gd': b'extends Node',
            f'{PACK}/logic.gdc': b'GDSC',
            f'{PACK}/scene.tscn': b'[gd_scene format=3]',
            f'{PACK}/look.gdshader': b'shader_type spatial;',
            f'{PACK}/source/T_D.png': b'\x89PNG',
            '.godot/imported/x.gdc': b'GDSC',
            '.godot/exported/1/export-x.gd': b'extends Node',
            'project.binary': b'ECFG',
            '.godot/uid_cache.bin': uid_cache([]),
            '.godot/global_script_class_cache.cfg': b'list=[]',
        }
        for name, data in cases.items():
            with self.subTest(name=name):
                self.assertEqual(len(self.check({name: data})), 1, name)

    def test_script_sub_resources_are_refused(self):
        name = f'{PACK}/parts/cloth.res'
        embedded = self.check({name: resource('Resource', internal=['GDScript'], compress=COMPRESSIONS[-1])})
        self.assertEqual(embedded, [f'{name}: embedded GDScript'])
        attached = self.check({name: resource('Resource', [('Script', 'res://modules/ui/app_router.gd')])})
        self.assertEqual(attached, [f'{name}: references script res://modules/ui/app_router.gd'])
        shader = self.check({'.godot/imported/SK.fbx-skin01.scn': resource('PackedScene', internal=['Shader'])})
        self.assertEqual(shader, ['.godot/imported/SK.fbx-skin01.scn: embedded Shader'])

    def test_broken_files_are_refused(self):
        self.assertEqual(self.check({f'{PACK}/parts_manifest.json': b'{'}), [f'{PACK}/parts_manifest.json: not JSON'])
        self.assertEqual(self.check({'.godot/imported/T_D.png-skin01.etc2.ctex': b'RIFF'}),
                         ['.godot/imported/T_D.png-skin01.etc2.ctex: not a compressed texture'])
        self.assertEqual(self.check({f'{PACK}/parts/cloth.res': b'RSRC\0'}),
                         [f'{PACK}/parts/cloth.res: truncated binary resource'])

    def test_pointers_and_dependencies(self):
        outside = f'{PACK}/source/X.png.import'
        self.assertEqual(self.check({outside: b'[remap]\n\npath="res://.godot/imported/elsewhere.ctex"\n'}),
                         [f'{outside}: points outside the pack at .godot/imported/elsewhere.ctex'])
        scn = '.godot/imported/SK.fbx-skin01.scn'
        cases = {
            f'res://{OTHER}/source/T.png': f'{scn}: depends on another pack ({OTHER}/source/T.png)',
            f'res://{PACK}/source/missing.png': f'{scn}: depends on {PACK}/source/missing.png, which is not in the pack',
            f'res://{PACK}/source/t_d.png': f'{scn}: depends on {PACK}/source/t_d.png, which is not in the pack (the '
                                            f'pack has {PACK}/source/T_D.png; Android paths are case-sensitive)',
            'res://assets/gone.png': f'{scn}: depends on assets/gone.png, which is not in the base package',
        }
        for path, message in cases.items():
            with self.subTest(path=path):
                self.assertEqual(self.check({scn: resource('PackedScene', [('Texture2D', path)])}), [message])
        # Without the base's file list (verifying a downloaded pack), base dependencies are not checked.
        self.assertEqual(packs.check_pack(PACK, {**art_pack(), scn: resource('PackedScene', [('Texture2D',
                                                                                               'res://gone.png')])}), [])

    def test_entries_the_base_already_has_are_refused(self):
        name = f'{PACK}/parts_manifest.json'
        self.assertEqual(self.check(base={**BASE, name: b'{}'}), [f'{name}: already in the base package'])


class CutTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)

    def cut(self, patch_files, base_files=BASE, directories=(PACK,), **kwargs):
        (self.tmp / 'base.pck').write_bytes(packs.pck_bytes(base_files))
        (self.tmp / 'patch.pck').write_bytes(packs.pck_bytes(patch_files))
        return packs.cut(self.tmp / 'patch.pck', self.tmp / 'base.pck', list(directories), **kwargs)

    def patch(self):
        # Two packs, one re-exported base scene and the patch's caches, as --export-patch writes them.
        cache = uid_cache([(11, f'res://{PACK}/source/T_D.png'), (12, f'res://{OTHER}/source/T_D.png'),
                           (13, 'res://modules/x.tscn')])
        return {**art_pack(), **art_pack(OTHER),
                '.godot/exported/1/export-ffff-base_scene.scn': resource('PackedScene'),
                '.godot/uid_cache.bin': cache, '.godot/global_script_class_cache.cfg': b'list=[]'}

    def test_cuts_one_pack_per_directory(self):
        files, uids, receipt = self.cut(self.patch(), directories=(PACK, OTHER))
        self.assertEqual(sorted(files['skin01']), sorted(art_pack()))
        self.assertEqual(uids['skin01'], {packs.uid_text(11): f'res://{PACK}/source/T_D.png'})
        self.assertEqual(uids['skin02'], {packs.uid_text(12): f'res://{OTHER}/source/T_D.png'})
        self.assertEqual(receipt['dropped'], ['.godot/exported/1/export-ffff-base_scene.scn',
                                              '.godot/global_script_class_cache.cfg', '.godot/uid_cache.bin'])
        self.assertIs(receipt['signed'], False)   # until `sign` runs; an --unsigned build stays so (V-1559)
        files, _, receipt = self.cut(self.patch())
        self.assertEqual(list(files), ['skin01'])
        self.assertEqual(receipt['dropped_entries'], 3 + len(art_pack(OTHER)))

    def test_refusals(self):
        with self.assertRaisesRegex(ValueError, 'nothing exported'):
            self.cut(self.patch(), directories=('assets/avatar/packs/skin99',))
        evil = {**self.patch(), f'{PACK}/logic.gdc': b'GDSC'}
        with self.assertRaisesRegex(ValueError, r'refusing to build resource packs:\n  .*logic\.gdc: not art'):
            self.cut(evil)
        with self.assertRaisesRegex(ValueError, 'over the 100-byte pack limit'):
            self.cut(self.patch(), max_bytes=100)
        clash = {**BASE, '.godot/uid_cache.bin': uid_cache([(11, 'res://modules/y.tres')])}
        with self.assertRaisesRegex(ValueError, "already the base package's res://modules/y.tres"):
            self.cut(self.patch(), base_files=clash)
        dangling = {**self.patch(), '.godot/uid_cache.bin': uid_cache([(14, f'res://{PACK}/gone.png')])}
        with self.assertRaisesRegex(ValueError, 'which is not in the pack'):
            self.cut(dangling)
        remap = {**self.patch(), f'{PACK}/x.tscn.remap': b'[remap]\n\npath="res://.godot/exported/1/none.scn"\n'}
        with self.assertRaisesRegex(ValueError, 'which the export did not produce'):
            self.cut(remap)

    def test_manifest_lists_every_file_hash(self):
        files, uids, _ = self.cut(self.patch())
        out = self.tmp / 'out'
        out.mkdir()
        manifest = packs.write_packs(out, files, uids, [PACK], COMMIT, 3)
        self.assertEqual(json.loads((out / 'manifest.json').read_text()), manifest)
        (pack,) = manifest['packs']
        blob = (out / pack['file']).read_bytes()
        self.assertEqual((pack['bytes'], pack['sha256']), (len(blob), hashlib.sha256(blob).hexdigest()))
        self.assertEqual(pack['file'], f'skin01-{pack["sha256"][:12]}.pck')
        self.assertEqual({f['path']: f['sha256'] for f in pack['files']},
                         {name: hashlib.sha256(data).hexdigest() for name, data in art_pack().items()})
        self.assertEqual((manifest['engine'], manifest['platform'], manifest['content_version'],
                          manifest['source_commit']), ('4.7.2', 'android', 3, COMMIT))
        with self.assertRaisesRegex(ValueError, 'full source commit'):
            packs.write_packs(out, files, uids, [PACK], 'abc', 3)


class PresetTest(unittest.TestCase):
    def test_base_and_patch_presets(self):
        text = packs.pack_presets(PRESETS, [PACK], [PACK, OTHER])
        blocks = text.split('[preset.1]')
        self.assertEqual(len(blocks), 2)
        base, patch_preset = blocks
        self.assertIn(f'name="{packs.BASE_PRESET}"', base.splitlines())
        self.assertIn(f'name="{packs.PATCH_PRESET}"', patch_preset.splitlines())

        def items(block, key):
            line = next(line for line in block.splitlines() if line.startswith(key + '='))
            return line.split('=', 1)[1].strip('"').split(',')
        self.assertTrue(set(farm.ON_DEMAND) <= set(items(base, 'exclude_filter')))
        self.assertFalse(set(farm.ON_DEMAND) & set(items(patch_preset, 'exclude_filter')))
        self.assertIn(OTHER + '/*', items(patch_preset, 'exclude_filter'))
        self.assertNotIn(PACK + '/*', items(patch_preset, 'exclude_filter'))
        self.assertIn(PACK + '/*.json', items(patch_preset, 'include_filter'))
        # Same export options (texture formats) for both; never signing material.
        self.assertEqual(base.split('[preset.0.options]')[1], patch_preset.split('[preset.1.options]')[1])
        self.assertNotRegex(text, r'(?mi)^keystore/')

    def test_pack_directories(self):
        self.assertEqual(packs.pack_directory(PACK + '/'), PACK)
        for bad in ('assets/avatar/source', 'assets/avatar/packs', f'{PACK}/parts', 'assets/avatar/packs/Skin01',
                    'assets/rooms/bakery'):
            with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, 'pack directory must be'):
                packs.pack_directory(bad)
        self.assertIn(PACK, packs.available_packs(ROOT))


@unittest.skipUnless(shutil.which('openssl'), 'openssl required')
class SigningTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.out = self.tmp / 'out'
        self.out.mkdir()
        (self.out / 'manifest.json').write_text('{"engine": "4.7.2", "format": 1, "packs": []}\n')
        (self.out / 'build.json').write_text(json.dumps({'signed': False, 'private_files': []}))

    def key(self, *algorithm):
        key = self.tmp / f'key-{len(list(self.tmp.iterdir()))}.pem'
        subprocess.run(['openssl', 'genpkey', *algorithm, '-out', key], check=True, capture_output=True)
        return key

    def test_no_key_is_an_error_not_a_skip(self):
        for value in (None, '', 'relative.pem', str(self.tmp / 'missing.pem')):
            env = {k: v for k, v in os.environ.items() if k != packs.SIGNING_KEY}
            if value is not None:
                env[packs.SIGNING_KEY] = value
            with self.subTest(value=value), patch.dict(os.environ, env, clear=True):
                with self.assertRaisesRegex(ValueError, f'cannot sign: {packs.SIGNING_KEY}'):
                    packs.sign(self.out)
                self.assertFalse((self.out / packs.SIGNATURE).exists())

    def test_key_in_a_repository_is_refused(self):
        with patch.dict(os.environ, {packs.SIGNING_KEY: str(ROOT / 'project.godot')}):
            with self.assertRaisesRegex(ValueError, 'inside a repository'):
                packs.sign(self.out)

    def test_signs_and_verifies(self):
        key = self.key('-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:3072')
        public = subprocess.run(['openssl', 'pkey', '-in', key, '-pubout'], check=True, capture_output=True).stdout
        with patch.dict(os.environ, {packs.SIGNING_KEY: str(key)}):
            fingerprint = packs.sign(self.out)
        self.assertEqual(fingerprint, packs.fingerprint(public))
        self.assertEqual(packs.verify(self.out, public)['packs'], [])
        (self.out / 'manifest.json').write_text('{"engine": "4.7.2", "format": 1, "packs": [] }\n')
        with self.assertRaisesRegex(ValueError, 'does not verify'):
            packs.verify(self.out, public)

    def test_weak_or_unsupported_keys_are_refused(self):
        # Godot's Crypto.verify cannot load Ed25519 keys; RSA below 3072 bits is too weak; Crypto.verify checks
        # PKCS#1 v1.5, so an RSA-PSS key is refused too (V-1559).
        for algorithm in (('-algorithm', 'ed25519'), ('-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:2048'),
                          ('-algorithm', 'RSA-PSS', '-pkeyopt', 'rsa_keygen_bits:3072')):
            with self.subTest(algorithm=algorithm), patch.dict(os.environ, {packs.SIGNING_KEY: str(self.key(*algorithm))}):
                with self.assertRaisesRegex(ValueError, 'RSA of at least 3072 bits'):
                    packs.sign(self.out)

    def test_sign_command_marks_the_receipt_signed(self):
        key = self.key('-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:3072')
        p = subprocess.run(['python3', '-B', ROOT / 'tools/android/resource_packs.py', 'sign', self.out],
                           env={**os.environ, packs.SIGNING_KEY: str(key)}, capture_output=True, text=True)
        self.assertEqual(p.returncode, 0, p.stderr)
        receipt = json.loads((self.out / 'build.json').read_text())
        self.assertIs(receipt['signed'], True)
        self.assertRegex(receipt['signer_sha256'], '^[0-9a-f]{64}$')

    def test_verify_checks_every_pack(self):
        files = art_pack()
        blob = packs.pck_bytes(files)
        digest = hashlib.sha256(blob).hexdigest()
        name = f'skin01-{digest[:12]}.pck'
        (self.out / name).write_bytes(blob)
        manifest = dict(format=1, engine='4.7.2', content_version=1, packs=[dict(
            id='skin01', directory=PACK, file=name, bytes=len(blob), sha256=digest, uids={},
            files=[dict(path=p, bytes=len(d), sha256=hashlib.sha256(d).hexdigest()) for p, d in sorted(files.items())])])
        (self.out / 'manifest.json').write_text(json.dumps(manifest))
        key = self.key('-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:3072')
        public = subprocess.run(['openssl', 'pkey', '-in', key, '-pubout'], check=True, capture_output=True).stdout
        with patch.dict(os.environ, {packs.SIGNING_KEY: str(key)}):
            packs.sign(self.out)
        self.assertEqual(len(packs.verify(self.out, public)['packs']), 1)
        (self.out / name).write_bytes(blob[:-1] + b'\1')
        with self.assertRaisesRegex(ValueError, 'size or hash differs'):
            packs.verify(self.out, public)


class ClientTest(unittest.TestCase):
    """The game's download module (modules/packs, SEN-C-425) checks packs again before mounting them, with the
    same on-demand directories and allowed scripts as this tool."""

    def constant(self, path, name):
        source = (ROOT / path).read_text()
        match = re.search(rf'^const {name} := \[([^\]]*)\]', source, re.M)
        self.assertIsNotNone(match, name)
        return tuple(re.findall(r'"([^"]*)"', match[1]))

    def test_on_demand_directories_match(self):
        self.assertEqual(self.constant('modules/packs/pack_manifest.gd', 'ON_DEMAND_ROOTS'),
                         tuple(p.removesuffix('/*') for p in farm.ON_DEMAND))

    def test_allowed_scripts_and_suffixes_match(self):
        client = 'modules/packs/pack_inspector.gd'
        self.assertEqual(self.constant(client, 'ALLOWED_SCRIPTS'), packs.ALLOWED_SCRIPTS)
        self.assertEqual(self.constant(client, 'SOURCE_SUFFIXES'), packs.SOURCE_SUFFIXES)
        self.assertEqual(self.constant(client, 'RESOURCE_SUFFIXES'), packs.RESOURCE_SUFFIXES)
        self.assertEqual(self.constant(client, 'CODE_TYPES'), packs.CODE_TYPES)
        self.assertEqual(self.constant(client, 'SCRIPT_SUFFIXES'), packs.SCRIPT_SUFFIXES)

    def test_built_in_public_key_fingerprint(self):
        # The operator's key (C-425#7): its DER SHA-256 as fingerprint() computes it.
        source = (ROOT / 'modules/packs/pack_key.gd').read_text()
        pem = re.search(r'const PEM := """(.*?)"""', source, re.S)[1].encode()
        if shutil.which('openssl'):
            self.assertEqual(packs.fingerprint(pem), 'f31976aa90f69439619106f9bd774bf7ec8440aa1acca6b92ed8e6506a59992d')
        self.assertIn('const FINGERPRINT := "f31976aa90f69439619106f9bd774bf7ec8440aa1acca6b92ed8e6506a59992d"',
                      source)


class PrivateFilesTest(unittest.TestCase):
    """SEN-C-460 (Q-684): licensed originals stay out of the repository; the pack build puts them back."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.project, self.private = root / 'project', root / 'private'
        self.path = 'assets/avatar/packs/skin30/source/AvatarPaks/skin30/art/private_1cfa5624.png'
        self.original = b'the licensed original'
        (self.project / self.path).parent.mkdir(parents=True)
        (self.project / self.path).write_bytes(b'placeholder')
        (self.private / self.path).parent.mkdir(parents=True)
        (self.private / self.path).write_bytes(self.original)
        (self.project / packs.PRIVATE_MANIFEST).parent.mkdir(parents=True, exist_ok=True)
        (self.project / packs.PRIVATE_MANIFEST).write_text(json.dumps({'version': 1, 'files': {
            self.path: {'sha256': hashlib.sha256(self.original).hexdigest(), 'bytes': len(self.original)}}}))

    def tearDown(self):
        self.tmp.cleanup()

    def test_originals_replace_the_placeholders(self):
        done = packs.private_overlay(self.project, self.private, ['assets/avatar/packs/skin30'])
        self.assertEqual(done, [self.path])
        self.assertEqual((self.project / self.path).read_bytes(), self.original)
        # Other packs do not need them.
        self.assertEqual(packs.private_overlay(self.project, None, ['assets/avatar/packs/skin29']), [])

    def test_status_counts_the_originals_in_place(self):
        # What cut records in build.json for sign (SEN-C-462): only packs that need originals are listed.
        self.assertEqual(packs.private_status(self.project, ['assets/avatar/packs/skin30', 'assets/avatar/packs/skin29']),
                         [dict(pack='skin30', files=1, originals=0)])
        packs.private_overlay(self.project, self.private, ['assets/avatar/packs/skin30'])
        self.assertEqual(packs.private_status(self.project, ['assets/avatar/packs/skin30']),
                         [dict(pack='skin30', files=1, originals=1)])
        (self.project / self.path).unlink()
        self.assertEqual(packs.private_status(self.project, ['assets/avatar/packs/skin30']),
                         [dict(pack='skin30', files=1, originals=0)])
        self.assertEqual(packs.private_status(self.tmp.name, ['assets/avatar/packs/skin30']), [])  # no listing

    def test_missing_or_wrong_originals_are_refused(self):
        with self.assertRaisesRegex(ValueError, 'pass --private-dir'):
            packs.private_overlay(self.project, None, ['assets/avatar/packs/skin30'])
        self.assertEqual(packs.private_overlay(self.project, None, ['assets/avatar/packs/skin30'],
                                               allow_placeholders=True), [])
        self.assertEqual((self.project / self.path).read_bytes(), b'placeholder')
        (self.private / self.path).write_bytes(b'something else')
        with self.assertRaisesRegex(ValueError, 'not the original'):
            packs.private_overlay(self.project, self.private, ['assets/avatar/packs/skin30'])
        (self.private / self.path).unlink()
        with self.assertRaisesRegex(ValueError, 'not in'):
            packs.private_overlay(self.project, self.private, ['assets/avatar/packs/skin30'])

    def test_the_repository_carries_no_original(self):
        listing = ROOT / packs.PRIVATE_MANIFEST
        if not listing.exists():
            self.skipTest('no private files yet')
        self.assertNotIn('cfxr', listing.read_text().lower())   # the list names no original file (SEN-C-461)
        for path, entry in json.loads(listing.read_text())['files'].items():
            tracked = ROOT / path
            self.assertTrue(tracked.exists(), path)
            self.assertNotEqual(hashlib.sha256(tracked.read_bytes()).hexdigest(), entry['sha256'], path)
            self.assertNotIn('cfxr', Path(path).name.lower())


@unittest.skipUnless(shutil.which('openssl'), 'openssl required')
class PrivateSigningTest(unittest.TestCase):
    """SEN-C-462 (V-1653): a batch cut from a staged copy that kept the placeholders (an --unsigned build without
    --private-dir) is never signed; cut, sign and verify run as commands, as the build script and the signer run them."""

    TOOL = ROOT / 'tools/android/resource_packs.py'

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.project = self.tmp / 'project'
        self.path = f'{PACK}/source/private_0123abcd.png'
        self.original = b'the licensed original'
        (self.project / self.path).parent.mkdir(parents=True)
        (self.project / packs.PRIVATE_MANIFEST).parent.mkdir(parents=True)
        (self.project / packs.PRIVATE_MANIFEST).write_text(json.dumps({'version': 1, 'files': {self.path: {
            'sha256': hashlib.sha256(self.original).hexdigest(), 'bytes': len(self.original), 'pack': 'skin01'}}}))
        (self.tmp / 'base.pck').write_bytes(packs.pck_bytes(BASE))
        (self.tmp / 'patch.pck').write_bytes(packs.pck_bytes({**art_pack(), **art_pack(OTHER)}))
        self.key = self.tmp / 'key.pem'
        subprocess.run(['openssl', 'genpkey', '-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:3072', '-out', self.key],
                       check=True, capture_output=True)
        self.public = self.tmp / 'public.pem'
        subprocess.run(['openssl', 'pkey', '-in', self.key, '-pubout', '-out', self.public], check=True,
                       capture_output=True)

    def run_tool(self, *args):
        return subprocess.run(['python3', '-B', self.TOOL, *map(str, args)], capture_output=True, text=True,
                              env={**os.environ, packs.SIGNING_KEY: str(self.key)})

    def build(self, staged):
        """Cut a batch of skin01 (which needs the original) and skin02 (which does not) from a staged copy that has
        `staged` at the private path; return the output directory and its build.json."""
        (self.project / self.path).write_bytes(staged)
        out = self.tmp / f'out-{len(list(self.tmp.glob("out-*")))}'
        p = self.run_tool('cut', '--base', self.tmp / 'base.pck', '--patch', self.tmp / 'patch.pck', '--project',
                          self.project, '--source-commit', COMMIT, '--content-version', 5, out, PACK, OTHER)
        self.assertEqual(p.returncode, 0, p.stderr)
        return out, json.loads((out / 'build.json').read_text())

    def test_a_batch_with_the_originals_signs_and_verifies(self):
        out, receipt = self.build(self.original)
        self.assertEqual(receipt['private_files'], [dict(pack='skin01', files=1, originals=1)])
        p = self.run_tool('sign', out)
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIs(json.loads((out / 'build.json').read_text())['signed'], True)
        p = self.run_tool('verify', out, '--public-key', self.public)
        self.assertEqual((p.returncode, json.loads(p.stdout)), (0, {'content_version': 5, 'packs': 2}), p.stderr)
        # verify reads only the manifest and the packs: a batch signed before SEN-C-462 (no private_files) still passes.
        receipt = json.loads((out / 'build.json').read_text())
        del receipt['private_files']
        (out / 'build.json').write_text(json.dumps(receipt))
        self.assertEqual(self.run_tool('verify', out, '--public-key', self.public).returncode, 0)

    def test_a_batch_with_placeholders_is_refused(self):
        out, receipt = self.build(b'placeholder')
        self.assertEqual(receipt['private_files'], [dict(pack='skin01', files=1, originals=0)])
        p = self.run_tool('sign', out)
        self.assertEqual(p.returncode, 1)
        self.assertIn('cannot sign: built with placeholders instead of the licensed originals', p.stderr)
        self.assertIn('for skin01 (1 of 1 file(s))', p.stderr)
        self.assertIn('--private-dir', p.stderr)
        self.assertFalse((out / packs.SIGNATURE).exists())
        self.assertEqual(json.loads((out / 'build.json').read_text()), receipt)

    def test_a_receipt_without_the_record_is_refused(self):
        out, receipt = self.build(self.original)
        del receipt['private_files']
        (out / 'build.json').write_text(json.dumps(receipt))
        p = self.run_tool('sign', out)
        self.assertEqual(p.returncode, 1)
        self.assertIn('does not record whether the licensed originals were put back (built before SEN-C-462)', p.stderr)
        self.assertFalse((out / packs.SIGNATURE).exists())
        (out / 'build.json').unlink()
        p = self.run_tool('sign', out)
        self.assertEqual(p.returncode, 1)
        self.assertIn('cannot sign: no build.json', p.stderr)
        self.assertFalse((out / packs.SIGNATURE).exists())


@unittest.skipUnless(shutil.which('openssl') and shutil.which('git'), 'openssl and git required')
class UpdateTest(unittest.TestCase):
    """SEN-C-560: the next content version of a published batch, from the repository, without exporting anything."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        self.repo = self.tmp / 'repo'
        self.repo.mkdir()
        self.git('init', '-q')
        for directory in (PACK, OTHER):
            # The sources the export carries as they are, and an imported texture (the pack has its .import).
            for name in (f'{directory}/parts/cloth.res', f'{directory}/parts_manifest.json'):
                self.write(name, art_pack(directory)[name])
            self.write(f'{directory}/source/T_D.png', b'PNG ' + directory.encode())
        self.old = self.commit('batch 5')
        self.key = self.tmp / 'key.pem'
        subprocess.run(['openssl', 'genpkey', '-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:3072', '-out',
                        self.key], check=True, capture_output=True)
        self.public = subprocess.run(['openssl', 'pkey', '-in', self.key, '-pubout'], check=True,
                                     capture_output=True).stdout
        self.previous = self.tmp / 'batch-5'
        self.previous.mkdir()
        packs.write_packs(self.previous, {'skin01': art_pack(PACK), 'skin02': art_pack(OTHER)},
                          {'skin01': {}, 'skin02': {}}, [PACK, OTHER], self.old, 5)
        (self.previous / 'build.json').write_text(json.dumps({'signed': False, 'private_files': []}))
        self.sign(self.previous)

    def git(self, *args):
        identity = ['-c', 'user.name=t', '-c', 'user.email=t@example.invalid']
        return subprocess.run(['git', '-C', self.repo, *identity, *args], check=True,
                              capture_output=True).stdout.decode().strip()

    def write(self, name, data):
        (self.repo / name).parent.mkdir(parents=True, exist_ok=True)
        (self.repo / name).write_bytes(data)

    def commit(self, message):
        self.git('add', '-A')
        self.git('commit', '-qm', message, '--allow-empty')
        return self.git('rev-parse', 'HEAD')

    def sign(self, out):
        with patch.dict(os.environ, {packs.SIGNING_KEY: str(self.key)}):
            packs.sign(out)

    def update(self, version=6, commit='HEAD'):
        return packs.update(self.previous, self.public, self.repo, commit, version)

    def test_unchanged_packs_are_carried_and_changed_files_replaced(self):
        res, listing = f'{PACK}/parts/cloth.res', f'{PACK}/parts_manifest.json'
        fixed = resource('Resource', [('Script', PART_DEF)], ['ArrayMesh'], 'AvatarPartDef', compress=1, data=b'moved')
        self.assertNotEqual(fixed, art_pack(PACK)[res])
        self.write(res, fixed)
        self.write(listing, b'{"pack": "skin01", "fixed": true}')
        new = self.commit('fix skin01')
        manifest, blobs, receipt = self.update()
        old = json.loads((self.previous / 'manifest.json').read_text())
        self.assertEqual((manifest['content_version'], manifest['source_commit']), (6, new))
        self.assertEqual(manifest['packs'][1], old['packs'][1])   # skin02: same entry, same file
        self.assertEqual(blobs[old['packs'][1]['file']], (self.previous / old['packs'][1]['file']).read_bytes())
        entry = manifest['packs'][0]
        self.assertNotEqual(entry['file'], old['packs'][0]['file'])
        self.assertEqual(entry['uids'], old['packs'][0]['uids'])
        files = packs.pck_files(self.previous / old['packs'][0]['file'])
        expected = {**files, res: fixed, listing: b'{"pack": "skin01", "fixed": true}'}
        self.assertEqual(blobs[entry['file']], packs.pck_bytes(expected))
        self.assertEqual(receipt['carried'], 1)
        (updated,) = receipt['updated']
        self.assertEqual((updated['id'], updated['previous_file'], updated['file']),
                         ('skin01', old['packs'][0]['file'], entry['file']))
        self.assertEqual([(r['path'], r['sha256'], r['previous_sha256']) for r in updated['replaced']],
                         [(res, hashlib.sha256(fixed).hexdigest(), hashlib.sha256(art_pack(PACK)[res]).hexdigest()),
                          (listing, hashlib.sha256(expected[listing]).hexdigest(),
                           hashlib.sha256(art_pack(PACK)[listing]).hexdigest())])
        self.assertEqual(receipt['previous']['source_commit'], self.old)
        self.assertEqual(receipt['previous']['manifest_sha256'],
                         hashlib.sha256((self.previous / 'manifest.json').read_bytes()).hexdigest())
        # Signed as any batch, and a client's checks pass.
        out = self.tmp / 'batch-6'
        packs.write_update(out, manifest, blobs, receipt)
        self.sign(out)
        self.assertEqual(packs.verify(out, self.public), manifest)

    def test_nothing_changed_carries_every_pack(self):
        # As a rollback: the published packs again under a higher content version.
        self.commit('unrelated')
        manifest, blobs, receipt = self.update(7, self.old)
        old = json.loads((self.previous / 'manifest.json').read_text())
        self.assertEqual(manifest, {**old, 'content_version': 7})
        self.assertEqual(sorted(blobs), sorted(p['file'] for p in old['packs']))
        self.assertEqual((receipt['carried'], receipt['updated']), (2, []))

    def test_refusals(self):
        with self.assertRaisesRegex(ValueError, "above the previous batch's 5"):
            self.update(5)
        self.write(f'{PACK}/source/T_D.png', b'PNG changed')
        self.write(f'{PACK}/parts/new.res', art_pack(PACK)[f'{PACK}/parts/cloth.res'])
        self.write('assets/avatar/packs/skin03/parts_manifest.json', b'{}')
        (self.repo / f'{OTHER}/parts_manifest.json').unlink()
        self.commit('not carried as they are')
        with self.assertRaises(ValueError) as caught:
            self.update()
        message = str(caught.exception)
        self.assertIn('assets/avatar/packs/skin03: a pack directory the previous batch does not have', message)
        self.assertIn(f'{PACK}/source/T_D.png: changed, and the published pack does not carry it as it is', message)
        self.assertIn(f'{PACK}/parts/new.res: added', message)
        self.assertIn(f'{OTHER}/parts_manifest.json: removed', message)
        self.assertIn('build the batch with build_resource_packs.sh', message)
        with self.assertRaisesRegex(ValueError, 'git rev-parse'):
            self.update(commit='no-such-commit')

    def test_the_previous_batch_must_verify(self):
        old = json.loads((self.previous / 'manifest.json').read_text())
        blob = (self.previous / old['packs'][1]['file']).read_bytes()
        (self.previous / old['packs'][1]['file']).write_bytes(blob[:-1] + b'\1')
        with self.assertRaisesRegex(ValueError, 'size or hash differs'):
            self.update()
        other = subprocess.run(['openssl', 'genpkey', '-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:3072'],
                               check=True, capture_output=True).stdout
        public = subprocess.run(['openssl', 'pkey', '-pubout'], input=other, check=True, capture_output=True).stdout
        with self.assertRaisesRegex(ValueError, 'does not verify'):
            packs.update(self.previous, public, self.repo, 'HEAD', 6)

    def test_command(self):
        self.write(f'{PACK}/parts_manifest.json', b'{"pack": "skin01", "fixed": true}')
        new = self.commit('fix skin01')
        pem = self.tmp / 'public.pem'
        pem.write_bytes(self.public)
        out = self.tmp / 'batch-6'
        tool = ['python3', '-B', ROOT / 'tools/android/resource_packs.py', 'update', self.previous, '--public-key', pem,
                '--content-version', '6', '--repo', self.repo, out]
        p = subprocess.run(tool, capture_output=True, text=True)
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertEqual(json.loads(p.stdout), dict(carried=1, content_version=6, packs=2, source_commit=new,
                                                    updated=['skin01']))
        listed = [e['file'] for e in json.loads((out / 'manifest.json').read_text())['packs']]
        self.assertEqual(sorted(x.name for x in out.iterdir()), sorted(['build.json', 'manifest.json', *listed]))
        self.assertIs(json.loads((out / 'build.json').read_text())['signed'], False)
        p = subprocess.run(tool, capture_output=True, text=True)
        self.assertEqual(p.returncode, 1)
        self.assertIn('exists; give a new directory', p.stderr)


class ScriptTest(unittest.TestCase):
    def test_build_stops_before_exporting_without_a_key(self):
        env = {k: v for k, v in os.environ.items() if k != packs.SIGNING_KEY}
        with tempfile.TemporaryDirectory() as tmp:
            p = subprocess.run(['bash', ROOT / 'tools/android/build_resource_packs.sh', '--content-version', '1',
                                Path(tmp) / 'out', PACK], env=env, capture_output=True, text=True)
            self.assertEqual(p.returncode, 1)
            self.assertIn(f'cannot sign: {packs.SIGNING_KEY} is not set', p.stderr)
            self.assertFalse((Path(tmp) / 'out').exists())

    def test_usage(self):
        for args in ((), ('--content-version', '0', '/tmp/x', PACK), ('--content-version', '1', '/tmp/x')):
            p = subprocess.run(['bash', ROOT / 'tools/android/build_resource_packs.sh', *args], capture_output=True,
                               text=True)
            self.assertEqual(p.returncode, 1)
            self.assertIn('usage:', p.stderr)


if __name__ == '__main__':
    unittest.main()
