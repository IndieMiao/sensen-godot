"""Reuse the Godot import output and the Gradle caches across build_worker_apk.sh runs on one machine (C-517).

Every worker build stages a fresh project from `git archive` and uses a disposable Gradle home, so each export
used to import every asset cold and download / transform every Gradle dependency again. This helper keeps two
kinds of entries in a managed directory outside any repository:

* `godot-import/<key>/`: the `.godot/imported` directory of a build whose import and export succeeded. The key is
  the content of every import input (as in the merge check's key, .github/workflows/cardigan-check.yml), the
  staged project settings and presets (version fields left out: they only reach the manifest at export), the
  Godot binary, the staged build tools and the build driver itself. A different key never restores, so a changed
  asset, import script or setting always imports cold; Godot still compares every source and output MD5 and
  reimports any mismatch.
* `gradle/<key>/`: the `caches/` directory of the build's Gradle home (dependencies, transforms, compiled build
  scripts), keyed by the Gradle distribution, the JDK and the template's wrapper settings. Gradle's caches are
  content addressed: a dependency the snapshot lacks is downloaded, a changed input is transformed again. Lock
  files are not stored. After a hit the snapshot is replaced only when the build downloaded new dependencies.

Every entry carries a manifest with each file's size and SHA-256. Restoring copies and hashes each file, and any
missing, extra, changed or unreadable file discards the copy and the entry: the build then runs cold. Writing goes
to a private temporary directory that is renamed into place, so readers only ever see complete entries. Nothing
here fails a build; every problem is reported on stderr and the build continues without the cache.

Set CARDIGAN_APK_BUILD_CACHE to an absolute directory to move the cache, or to `off` to build cold without
reading or writing it. Default: $HOME/.local/share/sensen-godot/apk-build-cache.

Trust: every Run of the build account can write the directory and the manifests are the writer's own, so an entry
proves integrity, not origin. build_worker_apk.sh never uses it for the release package (C-517 V-1860).
"""
import argparse
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import uuid

CACHE_ENV = 'CARDIGAN_APK_BUILD_CACHE'
DEFAULT_ROOT = '.local/share/sensen-godot/apk-build-cache'  # under $HOME
FORMAT = 1
MANIFEST = 'manifest.json'
PREFIX = 'worker APK: build cache'
NO_KEY = 'none'
# Kept entries per kind; the oldest (by last use) are removed after a write.
KEEP = {'godot-import': 4, 'gradle': 2}
# Import inputs, as in the merge check's godot-import-key block.
IMPORT_PATTERNS = ('*.import', '*.tres', '*.res', '*.gdshader', '*.gdshaderinc', '*.gltf', '*.bin')
IMPORT_DIRS = ('addons/', 'tools/android/')  # editor plugins; the build tools that run before the cache is written
EDITOR_SCRIPT = re.compile(
    rb'(?m)^extends (EditorScenePostImport|EditorScenePostImportPlugin|EditorImportPlugin|EditorPlugin)([^A-Za-z0-9_]|$)')
# Preset fields read only by the export (manifest / Info.plist), never by an import (C-517).
VERSION_FIELD = re.compile(r'^(version/(code|name)|application/(short_version|version))=')
# After a hit, an entry is replaced only when the build added files here: new dependencies. Each build also
# compiles its build scripts and transforms its own project under a new path; those alone never grow the entry.
NEW_FILES_UNDER = {'godot-import': '', 'gradle': 'modules-2/'}
# Gradle cache files that are per-process state, not content.
GRADLE_SKIP = ('*.lock', 'gc.properties', 'journal-1/*', '*/fileHashes/*', '*/file-changes/*')


def note(message):
    print(f'{PREFIX}: {message}', file=sys.stderr)


def cache_root(env=os.environ):
    value = env.get(CACHE_ENV, '')
    if value == 'off':
        return None
    if value:
        return Path(value) if value.startswith('/') else None
    return Path(env.get('HOME') or Path.home()) / DEFAULT_ROOT


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 20), b''):
            digest.update(block)
    return digest.hexdigest()


def without_versions(text):
    return ''.join(line for line in text.splitlines(keepends=True) if not VERSION_FIELD.match(line))


def git(repo, *args):
    return subprocess.run(['git', '-C', str(repo), *args], check=True, stdout=subprocess.PIPE).stdout


def import_inputs(repo, rev, paths):
    """(mode, blob, path) lines of the import inputs among the staged paths of rev, sorted."""
    listing = {}
    for entry in git(repo, 'ls-tree', '-rz', '--full-tree', rev, '--', *paths).split(b'\0'):
        if entry:
            meta, path = entry.split(b'\t', 1)
            listing[path.decode()] = meta.decode()
    chosen = set()
    for path in listing:
        name = path.rsplit('/', 1)[-1]
        if path.startswith(IMPORT_DIRS) or any(fnmatch.fnmatchcase(name, p) for p in IMPORT_PATTERNS):
            chosen.add(path)
        if path.endswith('.import') and path[:-len('.import')] in listing:
            chosen.add(path[:-len('.import')])
    scripts = [p for p in listing if p.endswith('.gd') and p not in chosen]
    if scripts:
        # One batch read of the scripts' contents, to find the ones that run during import.
        blobs = '\n'.join(listing[p].split()[2] for p in scripts) + '\n'
        out = subprocess.run(['git', '-C', str(repo), 'cat-file', '--batch'], input=blobs.encode(), check=True,
                             stdout=subprocess.PIPE).stdout
        offset = 0
        for path in scripts:
            header_end = out.index(b'\n', offset)
            size = int(out[offset:header_end].split()[2])
            body = out[header_end + 1:header_end + 1 + size]
            offset = header_end + 1 + size + 1
            if EDITOR_SCRIPT.search(body):
                chosen.add(path)
    return [f'{listing[p]} {p}' for p in sorted(chosen)]


def import_key(repo, rev, paths, project, godot, drivers):
    project = Path(project)
    lines = [f'format {FORMAT}', f'godot {sha256_file(godot)}',
             'project.godot ' + sha256_file(project / 'project.godot'),
             'export_presets.cfg-without-versions ' +
             hashlib.sha256(without_versions((project / 'export_presets.cfg').read_text()).encode()).hexdigest()]
    lines += [f'driver {Path(d).name} {sha256_file(d)}' for d in drivers]
    lines += [line for line in import_inputs(repo, rev, paths)
              if not line.endswith((' project.godot', ' export_presets.cfg'))]
    return 'godot-import-v1-' + hashlib.sha256('\n'.join(lines).encode()).hexdigest()


def gradle_key(properties, java):
    wrapper = Path(properties).read_text()
    version = subprocess.run([str(Path(java) / 'bin/java'), '-version'], stdout=subprocess.DEVNULL,
                             stderr=subprocess.PIPE, check=True).stderr
    text = f'format {FORMAT}\nwrapper {hashlib.sha256(wrapper.encode()).hexdigest()}\n' \
           f'java {hashlib.sha256(version).hexdigest()}\n'
    return 'gradle-v1-' + hashlib.sha256(text.encode()).hexdigest()


def kind_of(key):
    return 'godot-import' if key.startswith('godot-import-') else 'gradle'


def skipped(relative, kind):
    return kind == 'gradle' and any(fnmatch.fnmatchcase(relative, p) or fnmatch.fnmatchcase(
        relative.rsplit('/', 1)[-1], p) for p in GRADLE_SKIP)


def walk(source, kind):
    """(files, directories): relative paths under source, sorted; symlinks and special files refuse the tree."""
    files, dirs = [], []
    for directory, subdirs, names in os.walk(source):
        for name in subdirs + names:
            path = Path(directory) / name
            if path.is_symlink() or not (path.is_dir() or path.is_file()):
                raise ValueError(f'unexpected non-regular file {path.relative_to(source)}')
        for name in subdirs:
            relative = (Path(directory) / name).relative_to(source).as_posix()
            if not skipped(relative + '/', kind):
                dirs.append(relative)
        for name in names:
            relative = (Path(directory) / name).relative_to(source).as_posix()
            if not skipped(relative, kind):
                files.append(relative)
    return sorted(files), sorted(dirs)


def copy_hashed(source, target):
    """Copy one file with its mode bits and mtime; returns [size, sha256, mode, mtime_ns] of what was read."""
    digest = hashlib.sha256()
    size = 0
    target.parent.mkdir(parents=True, exist_ok=True)
    with open(source, 'rb') as src, open(target, 'xb') as dst:
        info = os.fstat(src.fileno())
        for block in iter(lambda: src.read(1 << 20), b''):
            digest.update(block)
            dst.write(block)
            size += len(block)
    mode = info.st_mode & 0o755
    os.chmod(target, mode | 0o600)
    os.utime(target, ns=(info.st_mtime_ns, info.st_mtime_ns))
    return [size, digest.hexdigest(), mode, info.st_mtime_ns]


def entry_dir(root, key):
    if not re.fullmatch(r'(godot-import|gradle)-v1-[0-9a-f]{64}', key):
        raise ValueError('malformed cache key')
    return root / kind_of(key) / key


def discard(path):
    """Remove an entry or a partial copy: rename it away first so no reader starts on it, then delete."""
    if not (path.exists() or path.is_symlink()):
        return
    trash = path.with_name(f'.trash-{uuid.uuid4().hex}')
    try:
        os.rename(path, trash)
    except OSError:
        trash = path
    shutil.rmtree(trash, ignore_errors=True)


def restore(root, key, destination):
    """Copy a verified entry into the new destination. Returns True on a hit; otherwise destination is absent."""
    destination = Path(destination)
    if root is None:
        note('off (CARDIGAN_APK_BUILD_CACHE=off or not an absolute path); building cold')
        return False
    entry = entry_dir(root, key)
    if not entry.is_dir():
        note(f'miss for {key[:28]}: building cold')
        return False
    if destination.exists() or destination.is_symlink():
        note(f'not used ({destination.name} already exists in the build)')
        return False
    started = time.monotonic()
    identity = None
    try:
        if not (entry / MANIFEST).is_file():
            raise ValueError('entry has no manifest')
        identity = (entry / MANIFEST).stat().st_ino
        manifest = json.loads((entry / MANIFEST).read_text())
        if manifest.get('format') != FORMAT or manifest.get('key') != key:
            raise ValueError('manifest does not match the key')
        files, dirs = manifest['files'], manifest['dirs']
        for relative in [*files, *dirs]:
            if not relative or Path(relative).is_absolute() or '..' in Path(relative).parts:
                raise ValueError('unsafe path in manifest')
        data = entry / 'data'
        if walk(data, kind_of(key)) != (sorted(files), sorted(dirs)):
            raise ValueError('entry files differ from its manifest')
        destination.mkdir(parents=True)
        for relative in dirs:
            (destination / relative).mkdir(parents=True, exist_ok=True)
        for relative, recorded in files.items():
            if copy_hashed(data / relative, destination / relative)[:2] != recorded[:2]:
                raise ValueError(f'{relative} does not match its manifest')
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        discard(destination)
        damaged = isinstance(error, (ValueError, KeyError, TypeError, AttributeError))
        note(f'not used ({error}); building cold' + (' and removing the damaged entry' if damaged else ''))
        try:
            # Only the entry that was checked: a writer may have replaced it meanwhile.
            if damaged and (identity is None or (entry / MANIFEST).stat().st_ino == identity):
                discard(entry)
        except OSError:
            pass
        return False
    try:
        os.utime(entry)  # last use, for pruning
    except OSError:
        pass
    note(f'hit for {key[:28]}: restored {len(files)} files in {time.monotonic() - started:.1f}s')
    return True


def save(root, key, source, only_if_new=False):
    """Store source as the entry for key. Returns True when an entry was written."""
    source = Path(source)
    if root is None or not source.is_dir():
        return False
    try:
        entry = entry_dir(root, key)
        kind = kind_of(key)
        files, dirs = walk(source, kind)
        if entry.is_dir() and not only_if_new:
            note(f'{key[:28]} already stored')
            return False
        if entry.is_dir():
            try:
                stored = set(json.loads((entry / MANIFEST).read_text())['files'])
            except (OSError, ValueError, KeyError, TypeError):
                stored = set()
            prefix = NEW_FILES_UNDER[kind]
            if {f for f in files if f.startswith(prefix)} <= stored:
                note(f'{key[:28]} up to date')
                return False
        entry.parent.mkdir(parents=True, exist_ok=True)
        temporary = entry.parent / f'.new-{uuid.uuid4().hex}'
        started = time.monotonic()
        try:
            manifest = {'format': FORMAT, 'key': key, 'files': {}, 'dirs': dirs}
            (temporary / 'data').mkdir(parents=True)
            for relative in dirs:
                (temporary / 'data' / relative).mkdir(parents=True, exist_ok=True)
            for relative in files:
                manifest['files'][relative] = copy_hashed(source / relative, temporary / 'data' / relative)
            (temporary / MANIFEST).write_text(json.dumps(manifest, sort_keys=True) + '\n')
            if entry.is_dir():
                discard(entry)
            os.rename(temporary, entry)
        except OSError:
            discard(temporary)
            raise
    except (OSError, ValueError) as error:
        note(f'not stored ({error})')
        return False
    note(f'stored {len(files)} files for {key[:28]} in {time.monotonic() - started:.1f}s')
    prune(root, kind)
    return True


def prune(root, kind, keep=None):
    keep = KEEP[kind] if keep is None else keep
    base = root / kind
    entries = []
    for path in base.iterdir():
        try:
            if path.name.startswith(('.new-', '.trash-')):
                # Left by an interrupted build: remove once clearly stale.
                if time.time() - path.stat().st_mtime > 6 * 3600:
                    shutil.rmtree(path, ignore_errors=True)
                continue
            entries.append((path.stat().st_mtime, path))
        except OSError:
            continue
    for _, path in sorted(entries, reverse=True)[keep:]:
        discard(path)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest='command', required=True)
    k = sub.add_parser('import-key')
    k.add_argument('--repo', required=True, type=Path)
    k.add_argument('--rev', required=True)
    k.add_argument('--project', required=True, type=Path, help='the staged project directory')
    k.add_argument('--godot', required=True, type=Path)
    k.add_argument('--driver', action='append', default=[], type=Path)
    k.add_argument('paths', nargs='+', help='the staged paths of rev')
    g = sub.add_parser('gradle-key')
    g.add_argument('properties', type=Path)
    g.add_argument('java', type=Path, help='JAVA_HOME')
    r = sub.add_parser('restore')
    r.add_argument('key')
    r.add_argument('destination', type=Path)
    s = sub.add_parser('save')
    s.add_argument('--only-if-new', action='store_true')
    s.add_argument('key')
    s.add_argument('source', type=Path)
    sub.add_parser('root')
    args = parser.parse_args(argv)
    root = cache_root()
    # Advisory only: whatever goes wrong here, the build continues cold. A failed key prints NO_KEY, which
    # never restores or stores anything.
    try:
        if args.command == 'root':
            print(root or 'off')
        elif args.command == 'import-key':
            print(import_key(args.repo, args.rev, args.paths, args.project, args.godot, args.driver))
        elif args.command == 'gradle-key':
            print(gradle_key(args.properties, args.java))
        elif args.key == NO_KEY:
            note('not used for this build (no key)')
            if args.command == 'restore':
                print('miss')
        elif args.command == 'restore':
            print('hit' if restore(root, args.key, args.destination) else 'miss')
        else:
            save(root, args.key, args.source, args.only_if_new)
    except Exception as error:  # noqa: BLE001 - never fail the build
        note(f'{args.command} failed ({type(error).__name__}: {error}); building without the cache')
        if args.command == 'root':
            print('off')
        elif args.command in ('import-key', 'gradle-key'):
            print(NO_KEY)
        elif args.command == 'restore':
            discard(args.destination)
            print('miss')


if __name__ == '__main__':
    main()
