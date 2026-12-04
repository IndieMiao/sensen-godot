"""C-421: turn runtime load traces (modules/debug/load_trace.gd) into the list of resources a walk actually used.

    python3 -I tools/android/load_trace_report.py --apk APK|--project DIR [--inventory CSV] --out NEW_DIR TRACE...

TRACE: logcat (`adb logcat -v threadtime -s godot`) or Godot stdout/stderr holding `LOAD_TRACE <n> <ms> <path> [type]`
lines; several files (or several app starts in one file) are joined. The paths the loader sees are mapped back to
source files with the package's `.remap` / `.import` files (`--apk`, the exact APK walked) or the project's
`.import` files (`--project`, a desktop run). `--inventory` is C-419's per-entry CSV (category, source_path,
pck_path, raw_bytes, deflate6_bytes, ...): each entry is marked used or not and every directory gets a verdict.

Writes into the new directory OUT:
  used.csv         source path, first seen (n, ms), the runtime path(s)
  unresolved.txt   runtime paths no remap/import maps back (engine-internal or generated)
  dirs.csv         per directory of the inventory: entries/bytes, used entries/bytes, verdict
  summary.json     counts
A directory is `excludable` only if none of its entries was loaded in any of the walks; the walks only cover what
was done in them, so the verdict is evidence for the slimming card, not a proof. A directory holding only files the
trace cannot see (scripts, which other scripts load through GDScript's own cache, and raw data read with FileAccess)
is `unseen` when none was loaded: the trace says nothing about it either way.
"""
import argparse
import csv
import json
from pathlib import Path, PurePosixPath
import re
import sys
import zipfile

LINE = re.compile(r'LOAD_TRACE (\d+) (\d+) (res://.*?)(?: ([A-Za-z_][A-Za-z0-9_]*))?\s*$')
PATH_KEY = re.compile(r'^path(?:\.\w+)?="(res://[^"]+)"\s*$', re.M)
IMPORT_DEST = re.compile(r'^dest_files=\[(.*)\]\s*$', re.M)
# Files the trace cannot see: scripts loaded by other scripts (GDScript's cache, not the ResourceLoader) and raw data.
UNTRACED = ('.gd', '.json', '.txt', '.md', '.dat', '.cfg', '.binary')


def parse_traces(texts):
    """[(n, ms, path, type)] in reading order; one entry per line, repeats across app starts kept."""
    out = []
    for text in texts:
        for line in text.splitlines():
            m = LINE.search(line)
            if m:
                out.append((int(m[1]), int(m[2]), m[3], m[4] or ''))
    return out


def remap_targets(name, text):
    """Runtime paths a `.remap` / `.import` file named `name` (a res-relative path) points its source at."""
    if name.endswith('.remap'):
        source = name[:-len('.remap')]
    elif name.endswith('.import'):
        source = name[:-len('.import')]
    else:
        return None, []
    targets = PATH_KEY.findall(text)
    for dest in IMPORT_DEST.findall(text):
        targets += re.findall(r'"(res://[^"]+)"', dest)
    return 'res://' + source, list(dict.fromkeys(targets))


def runtime_map_from_apk(apk):
    mapping = {}
    with zipfile.ZipFile(apk) as z:
        for name in z.namelist():
            if name.startswith('assets/') and name.endswith(('.remap', '.import')):
                source, targets = remap_targets(name[len('assets/'):], z.read(name).decode('utf-8', 'replace'))
                for target in targets:
                    mapping.setdefault(target, source)
    return mapping


def runtime_map_from_project(root):
    mapping = {}
    root = Path(root)
    for path in root.rglob('*.import'):
        rel = path.relative_to(root).as_posix()
        if rel.startswith('.godot/'):
            continue
        source, targets = remap_targets(rel, path.read_text(errors='replace'))
        for target in targets:
            mapping.setdefault(target, source)
    return mapping


def resolve(path, mapping):
    """The source path for a runtime path, or None when it is engine-internal and nothing maps it."""
    if path in mapping:
        return mapping[path]
    if path.startswith('res://.godot/'):
        return None
    if path.endswith('.gdc'):  # a compiled script loaded directly
        return path[:-1]
    return path


def used_sources(entries, mapping):
    used, unresolved = {}, {}
    for n, ms, path, _type in entries:
        source = resolve(path, mapping)
        if source is None:
            unresolved.setdefault(path, (n, ms))
            continue
        row = used.setdefault(source, {'n': n, 'ms': ms, 'runtime': []})
        if path not in row['runtime']:
            row['runtime'].append(path)
    return used, unresolved


def directory(source, depth):
    parts = PurePosixPath(source.removeprefix('res://')).parts[:-1]
    return '/'.join(parts[:depth]) or '.'


def inventory_rows(text):
    return list(csv.DictReader(text.splitlines()))


def directory_verdicts(rows, used, traced, mapping, depth):
    """Per directory: entries and bytes, the used ones, the verdict. An entry is used when its source file was
    loaded or its packed path was seen (an exported scene the inventory could not map back)."""
    used_paths = {p.removeprefix('res://') for p in used}
    dirs = {}
    for row in rows:
        pck = 'res://' + row['pck_path']
        source = row['source_path']
        if source.startswith('.godot/') and pck in mapping:
            source = mapping[pck].removeprefix('res://')
        elif source.endswith('.gdc'):
            source = source[:-1]
        key = directory('res://' + source, depth)
        d = dirs.setdefault(key, {'directory': key, 'categories': {}, 'entries': 0, 'raw_bytes': 0,
                                  'deflate6_bytes': 0, 'used_entries': 0, 'used_raw_bytes': 0,
                                  'used_deflate6_bytes': 0, 'used_examples': [], 'traceable': 0})
        d['traceable'] += not source.endswith(UNTRACED)
        raw, packed = int(row['raw_bytes']), int(row['deflate6_bytes'])
        d['categories'][row['category']] = d['categories'].get(row['category'], 0) + raw
        d['entries'] += 1
        d['raw_bytes'] += raw
        d['deflate6_bytes'] += packed
        if source in used_paths or pck in traced:
            d['used_entries'] += 1
            d['used_raw_bytes'] += raw
            d['used_deflate6_bytes'] += packed
            if len(d['used_examples']) < 3:
                d['used_examples'].append(source)
    for d in dirs.values():
        d['category'] = max(d['categories'], key=d['categories'].get)
        d['verdict'] = 'keep' if d['used_entries'] else 'excludable' if d['traceable'] else 'unseen'
    return sorted(dirs.values(), key=lambda d: (d['category'], -d['raw_bytes']))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument('--apk', type=Path)
    src.add_argument('--project', type=Path)
    ap.add_argument('--inventory', type=Path)
    ap.add_argument('--depth', type=int, default=3)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('traces', type=Path, nargs='+')
    args = ap.parse_args(argv)
    entries = parse_traces(p.read_text(errors='replace') for p in args.traces)
    if not entries:
        sys.exit('no LOAD_TRACE lines in the traces')
    mapping = runtime_map_from_apk(args.apk) if args.apk else runtime_map_from_project(args.project)
    used, unresolved = used_sources(entries, mapping)
    args.out.mkdir()  # never reuse an earlier report
    with (args.out / 'used.csv').open('w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['source_path', 'first_n', 'first_ms', 'runtime_paths'])
        for source, row in sorted(used.items(), key=lambda item: item[0]):
            w.writerow([source, row['n'], row['ms'], ' '.join(row['runtime'])])
    (args.out / 'unresolved.txt').write_text(''.join(p + '\n' for p in sorted(unresolved)))
    summary = {'trace_lines': len(entries), 'starts': sum(1 for e in entries if e[0] == 0),
               'used_sources': len(used), 'unresolved': len(unresolved)}
    if args.inventory:
        rows = inventory_rows(args.inventory.read_text())
        dirs = directory_verdicts(rows, used, {e[2] for e in entries}, mapping, args.depth)
        with (args.out / 'dirs.csv').open('w', newline='') as f:
            w = csv.writer(f)
            w.writerow(['category', 'directory', 'verdict', 'entries', 'raw_bytes', 'deflate6_bytes',
                        'used_entries', 'used_raw_bytes', 'used_deflate6_bytes', 'used_examples'])
            for d in dirs:
                w.writerow([d['category'], d['directory'], d['verdict'], d['entries'], d['raw_bytes'],
                            d['deflate6_bytes'], d['used_entries'], d['used_raw_bytes'], d['used_deflate6_bytes'],
                            ' '.join(d['used_examples'])])
        summary.update(inventory_entries=len(rows), directories=len(dirs),
                       unseen_directories=sum(d['verdict'] == 'unseen' for d in dirs),
                       excludable_directories=sum(d['verdict'] == 'excludable' for d in dirs),
                       excludable_raw_bytes=sum(d['raw_bytes'] for d in dirs if d['verdict'] == 'excludable'),
                       excludable_deflate6_bytes=sum(d['deflate6_bytes'] for d in dirs
                                                     if d['verdict'] == 'excludable'))
    (args.out / 'summary.json').write_text(json.dumps(summary, indent=1, ensure_ascii=False) + '\n')
    print(json.dumps(summary, ensure_ascii=False))


if __name__ == '__main__':
    main()
