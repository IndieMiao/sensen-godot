#!/usr/bin/env python3
"""On-demand resource packs: cut, check, manifest and sign (owner's SEN-C-416, plan SEN-C-419 §2.2–2.3, SEN-C-424).

build_resource_packs.sh exports a base game pack (the Android preset, every ON_DEMAND directory left out) and a patch
against it with the chosen pack directories put back. This module cuts that patch into one pack per directory, refuses
a pack that carries anything but art, writes the manifest (every file's SHA-256) and signs it. Measured on Godot 4.7.2
(docs/plans/C-424.md §2): a pack is mounted with ProjectSettings.load_resource_pack(path, false), so it can add files
but never replace one of the base package's; with false the pack's own .godot/uid_cache.bin is not read, so the
manifest carries the pack's UIDs (`uids`) for the client to register with ResourceUID.add_id.
`update` makes the next content version of a published batch when only files the export carries as they are changed
(SEN-C-560): unchanged packs keep their files, so clients download nothing again.

Signing: RSA (3072 bits or more), PKCS#1 v1.5 over SHA-256, the scheme Godot's Crypto.verify checks (it cannot load
Ed25519 keys). The private key is a managed file outside any repository named by SENSEN_PACK_SIGNING_KEY; only openssl
reads it. Without it the sign step fails: a manifest is never left unsigned silently.
"""
import argparse
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zlib

import dynamic_farm_export as farm
from worker_apk import worker_preset

ENGINE = (4, 7, 2)
# Godot 4.7's game pack: format 4, file offsets relative to the file base, 16-byte alignment, the directory last.
PCK_FORMAT = 4
PACK_DIR_ENCRYPTED, PACK_REL_FILEBASE = 1, 2
FILE_ENCRYPTED, FILE_REMOVAL = 1, 2
ALIGNMENT = 16
PACK_ID = re.compile(r'[a-z0-9][a-z0-9_-]{0,63}')
# Author's default (C-416#19): one pack per on-demand directory, at most 20 MiB each, well under the 50 MB at which
# the client asks before downloading on a mobile network (Q-686).
MAX_PACK_BYTES = 20 * 1024 * 1024
SIGNING_KEY = 'SENSEN_PACK_SIGNING_KEY'
MANIFEST, SIGNATURE, RECEIPT = 'manifest.json', 'manifest.json.sig', 'build.json'
MANIFEST_FORMAT = 1
BASE_PRESET, PATCH_PRESET = 'Resource Pack Base', 'Resource Pack Patch'
# What a pack may carry, by where the entry sits. Godot exports a texture or model as its .import plus the imported
# file, a text scene or resource as a .remap plus its binary copy, and a binary .res or a .json as it is. Scripts,
# shaders, project settings and the engine caches are never allowed; neither are text scenes (.tscn/.tres can embed
# scripts) or raw source art.
SOURCE_SUFFIXES = ('.import', '.remap', '.json', '.res', '.scn')
CONVERTED_SUFFIXES = {'.godot/imported/': ('.ctex', '.ctexarray', '.scn', '.res', '.mesh'),
                      '.godot/exported/': ('.res', '.scn')}
RESOURCE_SUFFIXES = ('.res', '.scn', '.mesh')
# Base-package scripts a pack's resources may name as their class: data-only Resource classes (the part definition
# of SEN-C-429's character part packs). The code stays in the base package; a pack never carries any.
ALLOWED_SCRIPTS = ('res://modules/avatar/assembly/part_def.gd',)
# Embedded resources a pack may not carry: code (any script) and shader code (packs use the base package's shaders,
# which the shader warm-up knows, SEN-C-419 §2.2).
CODE_TYPES = ('GDExtension', 'Shader', 'VisualShader', 'ShaderInclude')
SCRIPT_SUFFIXES = ('.gd', '.gdc', '.cs', '.gdextension')
GODOT_PATH = re.compile(r'"(res://[^"]*)"')
# A string in a resource's property data that names a script (Godot still reads the legacy inline external reference,
# type and path, from property data): checked as a length-prefixed string, like every string the format stores.
# Godot recognises extensions case-insensitively (.GD is a script too, V-1558).
SCRIPT_STRING = re.compile(rb'(?:\.(?i:gd|gdc|cs|gdextension)|Script|GDExtension)\x00')
INVALID_UID = 2 ** 64 - 1


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def text(raw, what):
    """A stored name or string: Godot reads up to the first NUL, so a NUL inside (or any control byte) could make it
    read something other than what is checked here; refused."""
    raw = raw.rstrip(b'\0')
    require(not any(b < 0x20 or b == 0x7f for b in raw), f'control or NUL byte in {what}')
    try:
        return raw.decode()
    except UnicodeDecodeError:
        raise ValueError(f'{what} is not UTF-8') from None


def entry_name(name):
    """A game pack entry name: a plain relative path (no empty, `.` or `..` part, no backslash, scheme or control
    byte)."""
    parts = name.split('/')
    require(name and '\\' not in name and ':' not in name and all(part not in ('', '.', '..') for part in parts)
            and not any(ord(c) < 0x20 or ord(c) == 0x7f for c in name),
            f'unexpected game pack entry name {name!r}')
    return name


# --- game packs ------------------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Entry:
    offset: int
    size: int
    flags: int


def read_pck(path):
    """A Godot 4 game pack's directory and its file data: ({res-relative path: Entry}, bytes). Encrypted packs and
    entries are refused; a patch's removal entries are kept (flag FILE_REMOVAL) for the caller to refuse."""
    blob = Path(path).read_bytes()
    require(len(blob) >= 40 and blob[:4] == b'GDPC', f'{Path(path).name}: not a Godot game pack')
    version, *_engine, flags, base, table = struct.unpack('<5IQQ', blob[4:40])
    require(version in (3, PCK_FORMAT), f'{Path(path).name}: unsupported game pack format {version}')
    require(not flags & PACK_DIR_ENCRYPTED and not flags & ~(PACK_DIR_ENCRYPTED | PACK_REL_FILEBASE),
            f'{Path(path).name}: encrypted or unknown game pack layout')
    base = base if flags & PACK_REL_FILEBASE else 0
    at = table

    def take(size):
        nonlocal at
        require(at + size <= len(blob), f'{Path(path).name}: truncated game pack')
        at += size
        return blob[at - size:at]

    entries = {}
    for _ in range(struct.unpack('<I', take(4))[0]):
        name = entry_name(text(take(struct.unpack('<I', take(4))[0]), 'game pack entry name').removeprefix('res://'))
        offset, size = struct.unpack('<QQ', take(16))
        take(16)  # md5
        file_flags = struct.unpack('<I', take(4))[0]
        require(not file_flags & FILE_ENCRYPTED, f'{Path(path).name}: encrypted entry {name}')
        require(name not in entries, f'{Path(path).name}: duplicate entry {name}')
        require(base + offset + size <= len(blob), f'{Path(path).name}: entry {name} past the end')
        entries[name] = Entry(base + offset, size, file_flags)
    return entries, blob


def pck_files(path):
    """{res-relative path: bytes} of a game pack without removal entries (refused)."""
    entries, blob = read_pck(path)
    removed = sorted(name for name, e in entries.items() if e.flags & FILE_REMOVAL)
    require(not removed, f'{Path(path).name}: removal entries, e.g. {removed[:1]}')
    return {name: blob[e.offset:e.offset + e.size] for name, e in entries.items()}


def pck_bytes(files):
    """A game pack as Godot 4.7 writes one (format 4, relative file base, 16-byte alignment), deterministic: the
    entries sorted by path, no padding but alignment."""
    names = sorted(files)
    base = 40 + 16 * 4  # header, then Godot's 16 reserved words
    base += -base % ALIGNMENT
    data, offsets = bytearray(), []
    for name in names:
        data += b'\0' * (-len(data) % ALIGNMENT)
        offsets.append(len(data))
        data += files[name]
    table = base + len(data)
    table += -table % ALIGNMENT
    directory = bytearray(struct.pack('<I', len(names)))
    for name, offset in zip(names, offsets):
        encoded = name.encode()
        encoded += b'\0' * (-len(encoded) % 4)
        directory += struct.pack('<I', len(encoded)) + encoded
        directory += struct.pack('<QQ', offset, len(files[name])) + hashlib.md5(files[name]).digest()
        directory += struct.pack('<I', 0)
    header = b'GDPC' + struct.pack('<5IQQ', PCK_FORMAT, *ENGINE, PACK_REL_FILEBASE, base, table)
    blob = bytearray(header.ljust(base, b'\0'))
    blob += data
    blob += b'\0' * (table - len(blob))
    return bytes(blob + directory)


def uid_cache(data):
    """Godot's .godot/uid_cache.bin: {uid text: res:// path}."""
    at = 0

    def take(size):
        nonlocal at
        require(at + size <= len(data), 'truncated uid cache')
        at += size
        return data[at - size:at]

    cache = {}
    for _ in range(struct.unpack('<I', take(4))[0]):
        uid, length = struct.unpack('<QI', take(12))
        cache[uid_text(uid)] = take(length).decode()
    require(at == len(data), 'trailing data in uid cache')
    return cache


def uid_text(uid):
    """ResourceUID.id_to_text: base 34 over a-y and 0-8, least significant digit last."""
    chars = 'abcdefghijklmnopqrstuvwxy012345678'
    uid &= 0x7FFFFFFFFFFFFFFF
    text = ''
    while True:
        text = chars[uid % len(chars)] + text
        uid //= len(chars)
        if not uid:
            return 'uid://' + text


# --- binary resources ------------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class ResourceInfo:
    type: str
    script_class: str
    external: tuple   # ((type, res:// path), ...)
    internal: tuple   # types of the embedded resources, the main one last
    external_uids: tuple = ()   # the uid text of each external resource, '' when it has none
    inline: tuple = ()   # script-like strings in the property data


def decompressed(data):
    """The stream inside a compressed binary resource (RSCC, Godot's FileAccessCompressed)."""
    require(len(data) >= 16, 'truncated compressed resource')
    mode, block, total = struct.unpack('<3I', data[4:16])
    require(block > 0, 'malformed compressed resource')
    count = total // block + 1
    at = 16 + 4 * count
    require(at <= len(data), 'truncated compressed resource')
    sizes = struct.unpack(f'<{count}I', data[16:at])
    if mode == 2:
        try:
            from compression import zstd   # Python 3.14
        except ImportError:
            raise ValueError('reading a zstd-compressed resource needs Python 3.14 (compression.zstd)') from None
        inflate = zstd.decompress
    elif mode in (1, 3):
        inflate = (lambda chunk: zlib.decompress(chunk, 15 + 16 * (mode == 3)))
    else:
        raise ValueError(f'unsupported resource compression mode {mode}')
    out = bytearray()
    for size in sizes:
        require(at + size <= len(data), 'truncated compressed resource')
        try:
            out += inflate(data[at:at + size])
        except Exception as exc:
            raise ValueError('corrupt compressed resource') from exc
        at += size
    require(len(out) == total, 'corrupt compressed resource')
    return bytes(out)


def resource_info(data):
    """Read a Godot binary resource (ResourceFormatSaverBinary format 5 or 6, as .res/.scn/.mesh) up to its resource
    table: main type, script class, external resources and the types of the embedded ones. Nothing is loaded or run."""
    if data[:4] == b'RSCC':
        stream, at = decompressed(data), 0
    else:
        require(data[:4] == b'RSRC', 'not a binary resource')
        stream, at = data, 4

    def take(size):
        nonlocal at
        require(0 <= at and at + size <= len(stream), 'truncated binary resource')
        at += size
        return stream[at - size:at]

    def u32():
        return struct.unpack('<I', take(4))[0]

    def string():
        return text(take(u32()), 'resource string')

    big_endian, _real64, major, _minor, version = (u32() for _ in range(5))
    require(not big_endian and major == 4 and version in (5, 6), 'unsupported binary resource format')
    main_type = string()
    take(8)  # import md5
    flags = u32()
    take(8)  # uid (unused when exported)
    script_class = string() if flags & 8 else ''
    take(4 * 11)  # reserved
    for _ in range(u32()):
        string()  # property names
    external, uids = [], []
    for _ in range(u32()):
        external.append((string(), string()))
        uid = struct.unpack('<Q', take(8))[0] if flags & 2 else INVALID_UID
        uids.append('' if uid == INVALID_UID else uid_text(uid))
    offsets = []
    for _ in range(u32()):
        string()
        offsets.append(struct.unpack('<Q', take(8))[0])
    internal = []
    for offset in offsets:
        at = offset
        internal.append(string())
    require(not internal or internal[-1] == main_type, 'binary resource main type mismatch')
    return ResourceInfo(main_type, script_class, tuple(external), tuple(internal), tuple(uids),
                        inline_scripts(stream, min(offsets, default=len(stream))))


def inline_scripts(stream, start):
    """Length-prefixed strings from `start` on that end like a script path or script type."""
    found = []
    for match in SCRIPT_STRING.finditer(stream, start):
        end = match.end()
        for length in range(end - match.start(), min(4096, end - start - 4) + 1):
            if struct.unpack_from('<I', stream, end - length - 4)[0] == length:
                found.append(stream[end - length:end - 1].decode('utf-8', 'replace'))
                break
    return tuple(found)


def is_script_type(kind):
    return kind.endswith('Script') or kind == 'GDExtension'


def resource_problems(name, info):
    """What makes a pack's binary resource more than art: an embedded script or shader, or a script reference other
    than ALLOWED_SCRIPTS."""
    problems = [f'{name}: embedded {kind}' for kind in info.internal if is_script_type(kind) or kind in CODE_TYPES]
    for kind, path in info.external:
        if (is_script_type(kind) or path.lower().endswith(SCRIPT_SUFFIXES)) and path not in ALLOWED_SCRIPTS:
            problems.append(f'{name}: references script {path}')
    if info.script_class and not any(path in ALLOWED_SCRIPTS for _kind, path in info.external):
        problems.append(f'{name}: script class {info.script_class} without an allowed script')
    problems += [f'{name}: script reference in property data ({found})' for found in info.inline
                 if found not in info.internal]
    return problems


# --- cutting a patch into packs --------------------------------------------------------------------------------------

def pack_directory(text):
    """A pack directory given on the command line: a direct subdirectory of an ON_DEMAND directory (so no package
    carries it), as a project-relative path; its id is its name."""
    path = text.strip('/')
    roots = [pattern.removesuffix('*').rstrip('/') for pattern in farm.ON_DEMAND]
    parent, _, name = path.rpartition('/')
    require(parent in roots and PACK_ID.fullmatch(name),
            f'pack directory must be a subdirectory of {" or ".join(roots)} with a lowercase name: {text}')
    return path


def on_demand_root(path):
    """The ON_DEMAND pack directory (root/name) a project path lies in, or None."""
    for pattern in farm.ON_DEMAND:
        root = pattern.removesuffix('*')
        if path.startswith(root) and '/' in path[len(root):]:
            return root + path[len(root):].split('/', 1)[0]
    return None


def targets(text):
    """The res:// paths a .import or .remap file points at (its [remap] section)."""
    section = text.split('\n[deps]', 1)[0]
    return [path.removeprefix('res://') for path in GODOT_PATH.findall(section)]


def pack_members(directory, patch):
    """The patch entries that belong to one pack: everything exported from its directory, and the imported and
    converted files its .import and .remap entries point at."""
    members = {name for name in patch if name.startswith(directory + '/')}
    require(members, f'{directory}: nothing exported (no such directory, or nothing in it to export)')
    for name in sorted(members):
        if name.endswith(('.import', '.remap')):
            for target in targets(patch[name].decode('utf-8', 'replace')):
                require(target in patch, f'{name}: points at {target}, which the export did not produce')
                members.add(target)
    return members


def source_path(name):
    """The project path an exported pack entry stands for (x.png.import and x.tscn.remap stand for x.png, x.tscn)."""
    return name.removesuffix('.import').removesuffix('.remap')


def check_pack(directory, files, base_names=None, uid_paths=None):
    """Refuse a pack that carries anything but art; return the list of reasons (empty when it is fine).
    base_names, when given, are the base package's entries: a pack's dependency outside on-demand content must be
    there, and a pack entry must not be (load_resource_pack(..., false) would silently keep the base's).
    uid_paths ({uid text: res:// path}): Godot loads an external resource by its UID when the UID is known, so a
    known UID must name the same path the check looked at."""
    problems = []
    uid_paths = uid_paths or {}
    sources = {source_path(name) for name in files if name.startswith(directory + '/')}
    for name in sorted(files):
        data = files[name]
        try:
            entry_name(name)
        except ValueError as exc:
            problems.append(str(exc))
            continue
        prefix = next((p for p in CONVERTED_SUFFIXES if name.startswith(p)), None)
        if prefix:
            allowed = CONVERTED_SUFFIXES[prefix]
        elif name.startswith(directory + '/'):
            allowed = SOURCE_SUFFIXES
        else:
            problems.append(f'{name}: outside {directory}')
            continue
        if not name.endswith(allowed):
            problems.append(f'{name}: not art (allowed here: {", ".join(allowed)})')
            continue
        if base_names is not None and name in base_names:
            problems.append(f'{name}: already in the base package')
        if name.endswith(('.import', '.remap')):
            # Godot's export ends these with one NUL (SEN-C-427); the client reads the text up to any other one.
            stored = data.removesuffix(b'\0')
            try:
                content = stored.decode()
            except UnicodeDecodeError:
                content = None
            if content is None or '\0' in content:
                problems.append(f'{name}: not text')
                continue
            section = content.split('\n[deps]', 1)[0]
            redirects = [value for key, value in re.findall(r'(?m)^([\w./-]+)=(.*)$', section)
                         if key == 'path' or key.startswith('path.')]
            problems += [f'{name}: redirects to {v}, not a res:// path' for v in redirects
                         if not re.fullmatch(r'"res://[^"]*"', v)]
            schemes = sorted(set(re.findall(r'([A-Za-z][\w+.-]*)://', content)) - {'res', 'uid'})
            problems += [f'{name}: names a {scheme}:// path' for scheme in schemes]
            problems += [f'{name}: points outside the pack at {t}' for t in targets(content) if t not in files]
        elif name.endswith('.json'):
            try:
                json.loads(data.decode())
            except ValueError:
                problems.append(f'{name}: not JSON')
        elif name.endswith('.ctex') or name.endswith('.ctexarray'):
            if data[:4] not in (b'GST2', b'GSTL'):
                problems.append(f'{name}: not a compressed texture')
        elif name.endswith(RESOURCE_SUFFIXES):
            try:
                info = resource_info(data)
            except ValueError as exc:
                problems.append(f'{name}: {exc}')
                continue
            problems += resource_problems(name, info)
            for (_kind, path), uid in zip(info.external, info.external_uids):
                if uid in uid_paths and uid_paths[uid] != path:
                    problems.append(f'{name}: {uid} names {uid_paths[uid]}, not {path}')
                if not path.startswith('res://'):
                    problems.append(f'{name}: depends on {path}, not a res:// path')
                    continue
                path = path.removeprefix('res://')
                owner = on_demand_root(path)
                if owner is not None and owner != directory:
                    problems.append(f'{name}: depends on another pack ({path})')
                elif owner == directory and path not in sources:
                    near = [s for s in sources if s.casefold() == path.casefold()]
                    problems.append(f'{name}: depends on {path}, which is not in the pack' +
                                    (f' (the pack has {near[0]}; Android paths are case-sensitive)' if near else ''))
                elif owner is None and base_names is not None and not any(
                        p in base_names for p in (path, path + '.import', path + '.remap')):
                    problems.append(f'{name}: depends on {path}, which is not in the base package')
    return problems


def cut(patch_path, base_path, directories, max_bytes=MAX_PACK_BYTES):
    """Cut an exported patch into packs. Returns ({pack id: {path: bytes}}, {pack id: {uid: res:// path}}, receipt)."""
    patch = pck_files(patch_path)
    base = pck_files(base_path)
    base_uids = uid_cache(base.get('.godot/uid_cache.bin', b'\0\0\0\0'))
    patch_uids = uid_cache(patch.get('.godot/uid_cache.bin', b'\0\0\0\0'))
    packs, uids, problems, claimed = {}, {}, [], set()
    for directory in directories:
        pack_id = directory.rsplit('/', 1)[1]
        require(pack_id not in packs, f'two pack directories named {pack_id}')
        members = pack_members(directory, patch)
        require(not members & claimed, f'{directory}: shares exported files with another pack')
        claimed |= members
        files = {name: patch[name] for name in members}
        problems += check_pack(directory, files, set(base), {**base_uids, **patch_uids})
        size = len(pck_bytes(files))
        if size > max_bytes:
            problems.append(f'{directory}: {size} bytes, over the {max_bytes}-byte pack limit; split the directory')
        sources = {source_path(name) for name in members}
        own = {uid: path for uid, path in patch_uids.items() if path.startswith(f'res://{directory}/')}
        for uid, path in sorted(own.items()):
            if path.removeprefix('res://') not in sources:
                problems.append(f'{directory}: uid {uid} names {path}, which is not in the pack')
            elif base_uids.get(uid, path) != path:
                problems.append(f'{directory}: uid {uid} of {path} is already the base package\'s {base_uids[uid]}')
        packs[pack_id], uids[pack_id] = files, own
    if problems:
        raise ValueError('refusing to build resource packs:\n  ' + '\n  '.join(problems))
    left = sorted(set(patch) - claimed)
    # Unsigned until `sign` runs: an --unsigned build says so in its receipt (V-1559).
    receipt = dict(patch_entries=len(patch), base_entries=len(base), dropped_entries=len(left), dropped=left[:20],
                   signed=False)
    return packs, uids, receipt


def write_packs(out, packs, uids, directories, source_commit, content_version):
    """Write <id>-<sha256 12>.pck for each pack and the unsigned manifest; return the manifest."""
    require(re.fullmatch(r'[0-9a-f]{40}', source_commit), 'expected the full source commit SHA')
    require(isinstance(content_version, int) and content_version > 0, 'content version must be a positive integer')
    entries = []
    for directory in directories:
        pack_id = directory.rsplit('/', 1)[1]
        blob = pck_bytes(packs[pack_id])
        digest = sha256(blob)
        filename = f'{pack_id}-{digest[:12]}.pck'
        (out / filename).write_bytes(blob)
        entries.append(dict(id=pack_id, directory=directory, file=filename, bytes=len(blob), sha256=digest,
                            uids=uids[pack_id],
                            files=[dict(path=name, bytes=len(data), sha256=sha256(data))
                                   for name, data in sorted(packs[pack_id].items())]))
    manifest = dict(format=MANIFEST_FORMAT, engine='.'.join(map(str, ENGINE)), platform='android',
                    content_version=content_version, source_commit=source_commit, packs=entries)
    (out / MANIFEST).write_text(json.dumps(manifest, indent=1, sort_keys=True) + '\n')
    return manifest


# --- presets ---------------------------------------------------------------------------------------------------------

def pack_presets(text, directories, available):
    """export_presets.cfg for the pack build: the worker's Android preset (ON_DEMAND left out, no signing) as the base,
    and the same preset with the chosen pack directories (and their JSON) put back as the patch. available: every pack
    directory in the project (the other ones stay excluded)."""
    preset, _identity = worker_preset(text, 'android')
    header, options = preset.split('[preset.0.options]')
    header = farm.replace_one(header, r'^name="Android"$', f'name="{BASE_PRESET}"')

    def patch_excludes(match):
        items = [item for item in match[1].split(',') if item and item not in farm.ON_DEMAND]
        items += [d + '/*' for d in available if d not in directories]
        return 'exclude_filter="' + ','.join(dict.fromkeys(items)) + '"'

    def patch_includes(match):
        items = [item for item in match[1].split(',') if item]
        return 'include_filter="' + ','.join(dict.fromkeys([*items, *(d + '/*.json' for d in directories)])) + '"'

    patch = farm.replace_one(header, r'^\[preset\.0\]$', '[preset.1]')
    patch = farm.replace_one(patch, f'^name="{BASE_PRESET}"$', f'name="{PATCH_PRESET}"')
    patch = farm.replace_one(patch, r'^exclude_filter="([^"\n]*)"$', patch_excludes)
    patch = farm.replace_one(patch, r'^include_filter="([^"\n]*)"$', patch_includes)
    return header + '[preset.0.options]' + options + patch + '[preset.1.options]' + options


def available_packs(root):
    """Every pack directory under the ON_DEMAND directories of a project tree."""
    found = []
    for pattern in farm.ON_DEMAND:
        parent = Path(root) / pattern.removesuffix('*')
        if parent.is_dir():
            found += [p.relative_to(root).as_posix() for p in sorted(parent.iterdir()) if p.is_dir()]
    loose = [p for pattern in farm.ON_DEMAND for p in (Path(root) / pattern.removesuffix('*')).glob('*') if p.is_file()]
    require(not loose, 'files directly in an on-demand directory belong to no pack: ' + ', '.join(map(str, loose[:3])))
    return found


# --- signing ---------------------------------------------------------------------------------------------------------

def openssl(*args, stdin=None):
    p = subprocess.run(['openssl', *args], input=stdin or b'', stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    require(p.returncode == 0, f'openssl {args[0]} failed')
    return p.stdout


def signing_key():
    """The managed signing key file. Its contents are never read here; openssl reads it."""
    name = os.environ.get(SIGNING_KEY, '')
    require(name, f'cannot sign: {SIGNING_KEY} is not set. The resource pack signing key is a managed file a person '
                  'provides (SEN-C-424); without it the manifest stays unsigned and must not be published')
    key = Path(name)
    require(key.is_absolute() and key.is_file() and not key.is_symlink() and os.access(key, os.R_OK),
            f'cannot sign: {SIGNING_KEY} must name a readable regular file by absolute path')
    inside = subprocess.run(['git', '-C', str(key.parent.resolve()), 'rev-parse', '--git-dir'],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    require(not inside, 'cannot sign: the signing key must not be inside a repository')
    return key


# The DER of the rsaEncryption algorithm identifier (1.2.840.113549.1.1.1): PKCS#1 v1.5 keys, which Godot's
# Crypto.verify checks. An RSA-PSS key (…1.1.10) is refused (V-1559).
RSA_ENCRYPTION = bytes.fromhex('06092a864886f70d010101')


def public_key(key):
    """The public half of a signing key (PEM), checked to be rsaEncryption RSA of 3072 bits or more."""
    # An empty pass phrase: a protected key fails here instead of waiting for one on the terminal.
    public = openssl('pkey', '-in', str(key), '-passin', 'pass:', '-pubout')
    der = openssl('pkey', '-pubin', '-outform', 'DER', stdin=public)
    require(RSA_ENCRYPTION in der[:32], 'signing key must be RSA of at least 3072 bits (rsaEncryption, not RSA-PSS)')
    described = openssl('pkey', '-pubin', '-noout', '-text', stdin=public).decode()
    bits = re.match(r'(?:RSA )?Public-Key: \((\d+) bit\)\nModulus:', described)
    require(bits and int(bits[1]) >= 3072, 'signing key must be RSA of at least 3072 bits')
    return public


def fingerprint(public_pem):
    return sha256(openssl('pkey', '-pubin', '-outform', 'DER', stdin=public_pem))


def sign(out):
    """Sign out/manifest.json into out/manifest.json.sig and mark out/build.json signed with the signer's public key
    fingerprint (SHA-256 of DER), which is returned. A batch whose build.json does not show every licensed original
    put back is refused before the key is touched (require_originals)."""
    receipt_file = Path(out) / RECEIPT
    require(receipt_file.is_file(), f'cannot sign: no {RECEIPT} (cut writes it)')
    receipt = json.loads(receipt_file.read_text())
    require_originals(receipt)
    key = signing_key()
    manifest = Path(out) / MANIFEST
    require(manifest.is_file(), 'no manifest to sign')
    public = public_key(key)
    signature = Path(out) / SIGNATURE
    openssl('dgst', '-sha256', '-sign', str(key), '-passin', 'pass:', '-out', str(signature), str(manifest))
    verify_signature(manifest, signature, public)
    receipt['signer_sha256'] = fingerprint(public)
    receipt['signed'] = True
    receipt_file.write_text(json.dumps(receipt, indent=1, sort_keys=True) + '\n')
    return receipt['signer_sha256']


def verify_signature(manifest, signature, public_pem):
    with tempfile.TemporaryDirectory() as tmp:
        pem = Path(tmp) / 'public.pem'
        pem.write_bytes(public_pem)
        p = subprocess.run(['openssl', 'dgst', '-sha256', '-verify', str(pem), '-signature', str(signature),
                            str(manifest)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    require(p.returncode == 0, 'manifest signature does not verify')


def verify(out, public_pem):
    """Check a built pack directory as a client would: the signature, then every pack's bytes, SHA-256, files and
    content. Returns the manifest."""
    out = Path(out)
    verify_signature(out / MANIFEST, out / SIGNATURE, public_pem)
    manifest = json.loads((out / MANIFEST).read_text())
    require(manifest.get('format') == MANIFEST_FORMAT, 'unknown manifest format')
    require(manifest.get('engine') == '.'.join(map(str, ENGINE)), 'packs built for another engine version')
    for pack in manifest['packs']:
        directory = pack_directory(pack['directory'])
        require(all(path.startswith(f'res://{directory}/') for path in pack['uids'].values()),
                f'{pack["id"]}: a uid names a file outside the pack')
        require(PACK_ID.fullmatch(pack['id']) and pack['file'] == f'{pack["id"]}-{pack["sha256"][:12]}.pck',
                'unexpected pack file name')
        blob = (out / pack['file']).read_bytes()
        require(len(blob) == pack['bytes'] and sha256(blob) == pack['sha256'], f'{pack["file"]}: size or hash differs')
        files = pck_files(out / pack['file'])
        listed = {f['path']: (f['bytes'], f['sha256']) for f in pack['files']}
        require(listed == {name: (len(data), sha256(data)) for name, data in files.items()},
                f'{pack["file"]}: files differ from the manifest')
        problems = check_pack(directory, files, uid_paths=pack['uids'])
        require(not problems, f'{pack["file"]}: ' + '; '.join(problems))
    return manifest


# --- a new content version from a published batch (SEN-C-560) --------------------------------------------------------

def git(repo, *args):
    p = subprocess.run(['git', '-C', str(repo), *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    require(p.returncode == 0, f'git {args[0]} {" ".join(args[1:3])}: ' + p.stderr.decode(errors='replace').strip())
    return p.stdout


def source_changes(repo, old, new):
    """{path: git status letter} of every file under the on-demand directories that differs between two commits."""
    roots = [pattern.removesuffix('*').rstrip('/') for pattern in farm.ON_DEMAND]
    items = git(repo, 'diff', '--no-renames', '--name-status', '-z', old, new, '--', *roots).decode().split('\0')[:-1]
    return {items[i + 1]: items[i] for i in range(0, len(items), 2)}


def pack_directories(repo, commit):
    """The pack directories a commit carries under the on-demand directories."""
    found = []
    for pattern in farm.ON_DEMAND:
        root = pattern.removesuffix('*').rstrip('/')
        found += git(repo, 'ls-tree', '-dz', '--name-only', commit, root + '/').decode().split('\0')[:-1]
    return set(found)


def update(previous, public_pem, repo, source_commit, content_version, max_bytes=MAX_PACK_BYTES):
    """The next content version of a published batch, without exporting anything: every pack whose directory is the
    same at source_commit as at the batch's source commit is carried as it is (same file, so clients keep what they
    downloaded and the download host stores nothing new), and a pack whose changed files the export carries as they
    are (a binary .res, a .json) gets them replaced, everything else in it byte for byte the published one. Anything
    else (an imported or remapped file, a file added or removed, a pack added or removed) is refused: build the batch
    with build_resource_packs.sh instead. The previous batch is verified first (verify: signature, every pack).
    Returns (manifest, {file: bytes}, receipt)."""
    previous = Path(previous)
    old_manifest = verify(previous, public_pem)
    require(isinstance(content_version, int) and content_version > old_manifest['content_version'],
            f'content version must be above the previous batch\'s {old_manifest["content_version"]}')
    old = old_manifest['source_commit']
    new = git(repo, 'rev-parse', '--verify', '--end-of-options', source_commit + '^{commit}').decode().strip()
    git(repo, 'cat-file', '-e', old + '^{commit}')
    listed = {pack['directory'] for pack in old_manifest['packs']}
    now = pack_directories(repo, new)
    problems = [f'{d}: a pack directory the previous batch does not have' for d in sorted(now - listed)]
    problems += [f'{d}: in the previous batch, gone at {new[:12]}' for d in sorted(listed - now)]
    by_pack = {}
    for path, status in sorted(source_changes(repo, old, new).items()):
        owner = on_demand_root(path)
        if owner in listed:
            by_pack.setdefault(owner, {})[path] = status
        else:
            problems.append(f'{path}: changed outside every pack of the previous batch')
    entries, blobs, updated = [], {}, []
    for pack in old_manifest['packs']:
        changes = by_pack.get(pack['directory'])
        if not changes:
            entries.append(pack)
            blobs[pack['file']] = (previous / pack['file']).read_bytes()
            continue
        files = pck_files(previous / pack['file'])
        replaced = []
        for path, status in changes.items():
            before = git(repo, 'show', f'{old}:{path}') if status == 'M' else None
            if before is None or files.get(path) != before:
                what = {'A': 'added', 'D': 'removed'}.get(status, 'changed')
                problems.append(f'{path}: {what}, and the published pack does not carry it as it is (an imported or '
                                'remapped file, or a file added or removed); build the batch with '
                                'build_resource_packs.sh')
                continue
            after = git(repo, 'show', f'{new}:{path}')
            files[path] = after
            replaced.append(dict(path=path, bytes=len(after), sha256=sha256(after), previous_bytes=len(before),
                                 previous_sha256=sha256(before)))
        problems += check_pack(pack['directory'], files, uid_paths=pack['uids'])
        blob = pck_bytes(files)
        if len(blob) > max_bytes:
            problems.append(f'{pack["directory"]}: {len(blob)} bytes, over the {max_bytes}-byte pack limit')
        digest = sha256(blob)
        entry = dict(pack, file=f'{pack["id"]}-{digest[:12]}.pck', bytes=len(blob), sha256=digest,
                     files=[dict(path=name, bytes=len(data), sha256=sha256(data))
                            for name, data in sorted(files.items())])
        entries.append(entry)
        blobs[entry['file']] = blob
        updated.append(dict(id=pack['id'], previous_file=pack['file'], file=entry['file'], bytes=entry['bytes'],
                            sha256=digest, replaced=replaced))
    if problems:
        raise ValueError('refusing to update the batch:\n  ' + '\n  '.join(problems))
    manifest = dict(old_manifest, content_version=content_version, source_commit=new, packs=entries)
    # No licensed original is staged here: a pack keeps its published bytes but for the replaced files, which are
    # never imported ones, so private_files (SEN-C-462) has nothing to count.
    receipt = dict(signed=False, content_version=content_version, source_commit=new, max_pack_bytes=max_bytes,
                   previous=dict(content_version=old_manifest['content_version'], source_commit=old,
                                 manifest_sha256=sha256((previous / MANIFEST).read_bytes()),
                                 signature_sha256=sha256((previous / SIGNATURE).read_bytes())),
                   carried=len(entries) - len(updated), updated=updated,
                   packs=[dict(id=p['id'], file=p['file'], bytes=p['bytes'], sha256=p['sha256'], files=len(p['files']),
                               uids=len(p['uids'])) for p in entries],
                   private_files=[])
    return manifest, blobs, receipt


def write_update(out, manifest, blobs, receipt):
    """Write an update's packs, unsigned manifest and build.json into a new directory, for `sign`."""
    Path(out).mkdir()
    for name, blob in blobs.items():
        (Path(out) / name).write_bytes(blob)
    (Path(out) / MANIFEST).write_text(json.dumps(manifest, indent=1, sort_keys=True) + '\n')
    (Path(out) / RECEIPT).write_text(json.dumps(receipt, indent=1, sort_keys=True) + '\n')


# --- files that stay out of the public repository (SEN-C-460) --------------------------------------------------------

PRIVATE_MANIFEST = 'tools/android/private_files.json'  # outside the on-demand directories, where every file belongs to a pack


def private_overlay(project, private_dir, directories, allow_placeholders=False):
    """Put the licensed originals back into a staged project before it is imported (Q-684: skin30's paid effect
    textures). The repository carries a self-made placeholder at each path PRIVATE_MANIFEST lists, with the original's
    SHA-256 and size (tools/unity_export/convert.py --private-dir wrote both); the original sits at the same
    repository-relative path under private_dir, a managed directory outside any repository. Only entries in the chosen
    pack directories count. Without private_dir a build that needs one fails, unless allow_placeholders (an unsigned
    local build, never published) keeps the placeholders. Returns the paths replaced."""
    listing = Path(project) / PRIVATE_MANIFEST
    if not listing.exists():
        return []
    files = json.loads(listing.read_text())['files']
    wanted = [path for path in sorted(files) if any(path.startswith(d.rstrip('/') + '/') for d in directories)]
    if not wanted:
        return []
    if private_dir is None:
        require(allow_placeholders, f'{len(wanted)} licensed file(s) the public repository leaves out are needed '
                                    f'({wanted[0]}…): pass --private-dir')
        return []
    for path in wanted:
        entry = files[path]
        original = Path(private_dir) / path
        require(original.is_file(), f'{path}: not in {private_dir}')
        data = original.read_bytes()
        require(len(data) == entry['bytes'] and sha256(data) == entry['sha256'],
                f'{path}: {original} is not the original the manifest names (size or SHA-256 differ)')
        (Path(project) / path).write_bytes(data)
    return wanted


def private_status(project, directories):
    """Which licensed originals the chosen packs need and how many of them a staged project carries (by SHA-256 and
    size against PRIVATE_MANIFEST), checked after the export: [{pack, files, originals}] for each pack that needs any.
    cut records it in build.json as `private_files`; sign refuses a batch where originals < files (SEN-C-462)."""
    listing = Path(project) / PRIVATE_MANIFEST
    files = json.loads(listing.read_text())['files'] if listing.exists() else {}
    status = []
    for directory in directories:
        wanted = [path for path in sorted(files) if path.startswith(directory.rstrip('/') + '/')]
        originals = 0
        for path in wanted:
            staged = Path(project) / path
            data = staged.read_bytes() if staged.is_file() else b''
            originals += len(data) == files[path]['bytes'] and sha256(data) == files[path]['sha256']
        if wanted:
            status.append(dict(pack=directory.rsplit('/', 1)[1], files=len(wanted), originals=originals))
    return status


def require_originals(receipt):
    """Refuse to sign a batch built without the licensed originals: an --unsigned build may keep the placeholders, and
    a signature must not make such a batch publishable (V-1653). A build.json from before SEN-C-462 does not say, so
    it is refused too."""
    status = receipt.get('private_files')
    require(isinstance(status, list), f'cannot sign: {RECEIPT} does not record whether the licensed originals were '
                                      'put back (built before SEN-C-462); rebuild the batch with build_resource_packs.sh '
                                      '--private-dir')
    missing = [f'{p["pack"]} ({p["files"] - p["originals"]} of {p["files"]} file(s))' for p in status
               if p['originals'] != p['files']]
    require(not missing, 'cannot sign: built with placeholders instead of the licensed originals the public repository '
                         'leaves out, for ' + ', '.join(missing) + '; rebuild the batch with build_resource_packs.sh '
                         '--private-dir')


# --- command line ----------------------------------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    cmd = parser.add_subparsers(dest='cmd', required=True)
    presets = cmd.add_parser('presets', help='write the base and patch presets into a staged export_presets.cfg')
    presets.add_argument('project', type=Path)
    presets.add_argument('directories', nargs='+')
    build = cmd.add_parser('cut', help='cut an exported patch into packs and write the unsigned manifest')
    build.add_argument('--base', type=Path, required=True)
    build.add_argument('--patch', type=Path, required=True)
    build.add_argument('--source-commit', required=True)
    build.add_argument('--content-version', type=int, required=True)
    build.add_argument('--max-bytes', type=int, default=MAX_PACK_BYTES)
    build.add_argument('--project', type=Path, required=True, help='the staged project the patch was exported from')
    build.add_argument('out', type=Path)
    build.add_argument('directories', nargs='+')
    cmd.add_parser('sign-check', help='fail unless a usable signing key is configured')
    cmd.add_parser('sign', help='sign the manifest in a built pack directory').add_argument('out', type=Path)
    private = cmd.add_parser('private', help='put the licensed originals back into a staged project (SEN-C-460)')
    private.add_argument('project', type=Path)
    private.add_argument('--private-dir', type=Path)
    private.add_argument('--allow-placeholders', action='store_true')
    private.add_argument('directories', nargs='+')
    check = cmd.add_parser('verify', help='verify a signed pack directory against a public key')
    check.add_argument('out', type=Path)
    check.add_argument('--public-key', type=Path, required=True)
    upd = cmd.add_parser('update', help='the next content version of a published batch: unchanged packs carried as '
                                        'they are, changed files the export carries as they are replaced (SEN-C-560)')
    upd.add_argument('previous', type=Path, help='the signed batch of the published content version')
    upd.add_argument('--public-key', type=Path, required=True)
    upd.add_argument('--content-version', type=int, required=True)
    upd.add_argument('--source-commit', default='HEAD')
    upd.add_argument('--repo', type=Path, default=Path(__file__).resolve().parents[2])
    upd.add_argument('out', type=Path, help='a new directory')
    a = parser.parse_args()
    if a.cmd == 'presets':
        directories = [pack_directory(d) for d in a.directories]
        available = available_packs(a.project)
        missing = [d for d in directories if d not in available]
        require(not missing, 'no such pack directory: ' + ', '.join(missing))
        presets_file = a.project / 'export_presets.cfg'
        presets_file.write_text(pack_presets(presets_file.read_text(), directories, available))
    elif a.cmd == 'cut':
        directories = [pack_directory(d) for d in a.directories]
        require(len(set(directories)) == len(directories), 'a pack directory is named twice')
        packs, uids, receipt = cut(a.patch, a.base, directories, a.max_bytes)
        a.out.mkdir()
        manifest = write_packs(a.out, packs, uids, directories, a.source_commit, a.content_version)
        receipt.update(source_commit=a.source_commit, content_version=a.content_version,
                       base_sha256=sha256(a.base.read_bytes()), max_pack_bytes=a.max_bytes,
                       packs=[dict(id=p['id'], file=p['file'], bytes=p['bytes'], sha256=p['sha256'],
                                   files=len(p['files']), uids=len(p['uids'])) for p in manifest['packs']],
                       private_files=private_status(a.project, directories))
        (a.out / RECEIPT).write_text(json.dumps(receipt, indent=1, sort_keys=True) + '\n')
    elif a.cmd == 'private':
        directories = [pack_directory(d) for d in a.directories]
        done = private_overlay(a.project, a.private_dir, directories, a.allow_placeholders)
        print(json.dumps(dict(private_files=len(done)), sort_keys=True))
    elif a.cmd == 'sign-check':
        public_key(signing_key())
    elif a.cmd == 'sign':
        sign(a.out)
    elif a.cmd == 'update':
        require(not a.out.exists(), f'{a.out} exists; give a new directory')
        manifest, blobs, receipt = update(a.previous, a.public_key.read_bytes(), a.repo, a.source_commit,
                                          a.content_version)
        write_update(a.out, manifest, blobs, receipt)
        print(json.dumps(dict(content_version=manifest['content_version'], source_commit=manifest['source_commit'],
                              packs=len(manifest['packs']), carried=receipt['carried'],
                              updated=[u['id'] for u in receipt['updated']]), sort_keys=True))
    else:
        manifest = verify(a.out, a.public_key.read_bytes())
        print(json.dumps(dict(packs=len(manifest['packs']), content_version=manifest['content_version']), sort_keys=True))


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as exc:
        raise SystemExit(f'resource packs: {exc}')
