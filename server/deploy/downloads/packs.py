#!/usr/bin/env python3
"""Publish and check on-demand resource packs on the US download host (SEN-C-426).

Publishes a signed build, checks the Caddy config and checks what the public address serves. Steps and expected
output: packs.md next to this file.

  packs.py setup [--root DIR]                                 on the host, as root: create the pack directories
  packs.py publish STAGING [--root DIR] [--public-key PEM]    on the host, as root: publish one signed build
  packs.py server-check [--caddyfile FILE] [--caddy BIN]      the config keeps no access log and no request IP
  packs.py check BASE_URL [--platform P] [--public-key PEM]   anywhere: download everything back and check it

STAGING is the output of tools/android/resource_packs.py after signing: manifest.json, manifest.json.sig and the
.pck files it lists (build.json may be there too; it is not published). Under ROOT/farm/packs/<platform>/:

  <id>-<SHA-256 first 12>.pck                     immutable; one file serves every content version with that pack
  manifests/<content_version>/manifest.json(.sig) immutable
  latest.json                                     {"content_version", "manifest", "signature"}; the only file that
                                                  changes, written last so everything it names is already there

Published files are never replaced or removed: a different file under an existing name, a different manifest under an
existing content version and a content version lower than latest.json are refused. To roll content back, publish the
old packs again under a higher content version. Standard library only (the host has python3 and openssl).
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import ssl
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

HERE = Path(__file__).resolve().parent
ROOT = '/srv/sensen-downloads'
PUBLIC_KEY = HERE / 'pack-signing-public.pem'
MANIFEST, SIGNATURE, RECEIPT, LATEST = 'manifest.json', 'manifest.json.sig', 'build.json', 'latest.json'
MANIFEST_FORMAT = 1
PLATFORM = re.compile(r'[a-z0-9]+')
PACK_ID = re.compile(r'[a-z0-9][a-z0-9_-]{0,63}')
SHA256 = re.compile(r'[0-9a-f]{64}')
MAX_VERSION = 10 ** 10 - 1          # manifests/<1-10 digits>/ in the Caddyfile
# The request fields the Caddy default log must drop, so no error record keeps a visitor's IP.
DROPPED_FIELDS = ('request>remote_ip', 'request>remote_port', 'request>client_ip', 'request>headers')


class Refused(Exception):
    pass


def require(ok, message):
    if not ok:
        raise Refused(message)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def verify_signature(manifest, signature, public_key):
    """openssl checks manifest (bytes) against signature (bytes): RSA PKCS#1 v1.5 with SHA-256, as resource_packs.py
    signs it."""
    with tempfile.TemporaryDirectory() as tmp:
        m, s = Path(tmp) / MANIFEST, Path(tmp) / SIGNATURE
        m.write_bytes(manifest)
        s.write_bytes(signature)
        p = subprocess.run(['openssl', 'dgst', '-sha256', '-verify', str(public_key), '-signature', str(s), str(m)],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    require(p.returncode == 0, 'manifest signature does not verify against ' + str(public_key))


def parse_manifest(data):
    """The manifest's platform, content version and packs, after checking every field a path is made from."""
    try:
        manifest = json.loads(data.decode())
    except (UnicodeDecodeError, ValueError):
        raise Refused('manifest.json is not JSON')
    require(isinstance(manifest, dict) and manifest.get('format') == MANIFEST_FORMAT, 'unknown manifest format')
    platform, version, packs = manifest.get('platform'), manifest.get('content_version'), manifest.get('packs')
    require(isinstance(platform, str) and PLATFORM.fullmatch(platform), 'bad platform')
    require(type(version) is int and 0 < version <= MAX_VERSION, 'content_version must be a positive integer')
    require(isinstance(packs, list) and packs, 'the manifest lists no packs')
    ids, files = set(), set()
    for pack in packs:
        require(isinstance(pack, dict), 'bad pack entry')
        pid, name, size, digest = pack.get('id'), pack.get('file'), pack.get('bytes'), pack.get('sha256')
        require(isinstance(pid, str) and PACK_ID.fullmatch(pid), 'bad pack id %r' % (pid,))
        require(isinstance(digest, str) and SHA256.fullmatch(digest), pid + ': bad sha256')
        require(name == '%s-%s.pck' % (pid, digest[:12]), pid + ': file must be <id>-<sha256 first 12>.pck')
        require(type(size) is int and size > 0, pid + ': bad size')
        require(pid not in ids and name not in files, pid + ': listed twice')
        ids.add(pid)
        files.add(name)
    return platform, version, packs


def read_latest(path):
    if not path.exists():
        return 0
    try:
        latest = json.loads(path.read_text())
        version = latest['content_version']
    except (ValueError, KeyError, TypeError):
        raise Refused('%s is not a latest.json this tool wrote' % path)
    require(type(version) is int and version > 0, '%s: bad content_version' % path)
    return version


def latest_bytes(version):
    return (json.dumps(dict(content_version=version, manifest='manifests/%d/%s' % (version, MANIFEST),
                            signature='manifests/%d/%s' % (version, SIGNATURE)), sort_keys=True) + '\n').encode()


def write_file(path, data):
    """Write path through path.part (never served) and rename it into place: readers see the whole file or none."""
    part = path.with_name(path.name + '.part')
    if part.exists():
        part.unlink()   # left by an interrupted run; publish holds the lock
    fd = os.open(str(part), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644)
    with os.fdopen(fd, 'wb') as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(str(part), 0o644)
    os.replace(str(part), str(path))


def fsync_dir(path):
    fd = os.open(str(path), os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def make_dir(path):
    path.mkdir(mode=0o755, exist_ok=True)
    os.chmod(str(path), 0o755)


def check_root(root):
    if os.path.abspath(str(root)) == ROOT:
        require(os.geteuid() == 0, 'run as root (sudo): published files belong to root')


def setup(root, platform='android'):
    check_root(root)
    base = Path(root)
    require(base.is_dir(), '%s does not exist' % base)
    for path in (base / 'farm', base / 'farm' / 'packs', base / 'farm' / 'packs' / platform,
                 base / 'farm' / 'packs' / platform / 'manifests'):
        make_dir(path)
    return base / 'farm' / 'packs' / platform


def publish(staging, root, public_key):
    """Check a signed build in staging, then copy what is new under root. Returns a summary."""
    check_root(root)
    staging = Path(staging)
    require(staging.is_dir(), '%s is not a directory' % staging)
    for name in (MANIFEST, SIGNATURE):
        require((staging / name).is_file(), 'no %s in %s (sign the build first)' % (name, staging))
    manifest, signature = (staging / MANIFEST).read_bytes(), (staging / SIGNATURE).read_bytes()
    verify_signature(manifest, signature, public_key)
    platform, version, packs = parse_manifest(manifest)

    listed = {pack['file'] for pack in packs}
    extra = sorted(p.name for p in staging.iterdir() if p.name not in listed | {MANIFEST, SIGNATURE, RECEIPT})
    require(not extra, 'not part of the build, remove them from staging: ' + ', '.join(extra))
    blobs = {}
    for pack in packs:
        path = staging / pack['file']
        require(path.is_file() and not path.is_symlink(), pack['file'] + ': missing from staging')
        blob = path.read_bytes()
        require(len(blob) == pack['bytes'] and sha256(blob) == pack['sha256'],
                pack['file'] + ': size or SHA-256 differs from the manifest')
        blobs[pack['file']] = blob

    dest = Path(root) / 'farm' / 'packs' / platform
    require((dest / 'manifests').is_dir(), '%s is not set up (packs.py setup)' % dest)
    lock = dest / '.publish.lock'
    try:
        lock.mkdir()
    except FileExistsError:
        raise Refused('another publish is running (%s); if none is, remove that directory' % lock)
    try:
        return publish_locked(dest, platform, version, packs, blobs, manifest, signature)
    finally:
        lock.rmdir()


def publish_locked(dest, platform, version, packs, blobs, manifest, signature):
    problems, new = [], []
    for pack in packs:
        target = dest / pack['file']
        if not target.exists():
            new.append(pack['file'])
        elif not target.is_file() or target.is_symlink() or sha256(target.read_bytes()) != pack['sha256']:
            problems.append(pack['file'] + ': already published with different content')
    folder = dest / 'manifests' / str(version)
    pending = []
    for name, data in ((MANIFEST, manifest), (SIGNATURE, signature)):
        target = folder / name
        if not target.exists():
            pending.append((target, data))
        elif target.read_bytes() != data:
            problems.append('content version %d is already published with a different %s; build with a higher '
                            '--content-version' % (version, name))
    current = read_latest(dest / LATEST)
    if version < current and (new or pending):
        problems.append('content version %d is lower than the published %d; to roll back, publish the old packs '
                        'again under a higher content version' % (version, current))
    require(not problems, 'refusing to publish:\n  ' + '\n  '.join(problems))

    # Packs first, then the manifest, then latest.json: a client never sees a version whose files are missing.
    for name in new:
        write_file(dest / name, blobs[name])
    fsync_dir(dest)
    make_dir(folder)
    for target, data in pending:
        write_file(target, data)
    fsync_dir(folder)
    if version > current:
        write_file(dest / LATEST, latest_bytes(version))
        fsync_dir(dest)
    return dict(platform=platform, content_version=version, packs=len(packs), new_packs=len(new),
                manifest='new' if pending else 'already published', latest=max(version, current),
                latest_updated=version > current)


# --- the Caddy config --------------------------------------------------------------------------------------------

def server_check(caddyfile, caddy):
    """Adapt the Caddyfile and check that no site writes an access log and the default log drops request IPs."""
    p = subprocess.run([caddy, 'adapt', '--config', str(caddyfile), '--adapter', 'caddyfile'],
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    require(p.returncode == 0, 'caddy adapt failed:\n' + p.stderr.decode(errors='replace'))
    config = json.loads(p.stdout.decode())
    servers = config.get('apps', {}).get('http', {}).get('servers', {})
    require(servers, 'no HTTP servers in the config')
    for name, server in sorted(servers.items()):
        require('logs' not in server, 'server %s writes access logs (remove its log directive)' % name)
    logs = config.get('logging', {}).get('logs', {})
    require(set(logs) == {'default'}, 'only the default log may be configured, found: ' + ', '.join(sorted(logs)))
    default = logs['default']
    encoder = default.get('encoder', {})
    require(encoder.get('format') == 'filter', 'the default log must use the filter format')
    fields = encoder.get('fields', {})
    missing = [f for f in DROPPED_FIELDS if fields.get(f, {}).get('filter') != 'delete']
    require(not missing, 'the default log keeps ' + ', '.join(missing))
    require(default.get('level', 'INFO').upper() in ('INFO', 'WARN', 'ERROR'), 'the default log level must be INFO '
            'or higher (DEBUG logs TLS handshake errors with the client address)')
    routes = json.dumps(servers)
    require('/farm/packs/*' in routes, 'no /farm/packs/ route')
    require('"encode"' not in routes, 'encode would change the bytes Range requests return')
    return dict(servers=len(servers), access_logs='off', default_log='drops ' + ', '.join(DROPPED_FIELDS))


# --- the public address ------------------------------------------------------------------------------------------

def fetch(url, headers=None):
    """(status, headers, body); HTTP errors are returned, not raised."""
    request = urllib.request.Request(url, headers=dict(headers or {}, **{'User-Agent': 'sensen-packs-check'}))
    try:
        with urllib.request.urlopen(request, timeout=60, context=ssl.create_default_context()) as r:
            return r.status, r.headers, r.read()
    except urllib.error.HTTPError as e:
        try:
            return e.code, e.headers, e.read()
        finally:
            e.close()


def check(base_url, platform, public_key, say=print):
    """Read everything latest.json names back from base_url and check it as a client would, plus the headers that make
    packs cacheable and resumable and the 404s for everything else. Returns a summary; raises Refused on the first
    problem."""
    base = base_url.rstrip('/') + '/farm/packs/%s/' % platform
    status, headers, body = fetch(base + LATEST)
    require(status == 200, '%s%s: HTTP %d' % (base, LATEST, status))
    require('no-cache' in headers.get('Cache-Control', ''), LATEST + ': Cache-Control must be no-cache')
    require(headers.get('ETag'), LATEST + ': no ETag')
    latest = json.loads(body.decode())
    version = latest['content_version']
    require(latest_bytes(version) == body, LATEST + ': unexpected content')
    say('latest.json: content version %d' % version)

    files = {}
    for key in ('manifest', 'signature'):
        status, headers, files[key] = fetch(base + latest[key])
        require(status == 200, '%s: HTTP %d' % (latest[key], status))
        require('immutable' in headers.get('Cache-Control', ''), latest[key] + ': Cache-Control must be immutable')
    verify_signature(files['manifest'], files['signature'], public_key)
    got_platform, got_version, packs = parse_manifest(files['manifest'])
    require((got_platform, got_version) == (platform, version), 'the manifest is not %s version %d' % (platform, version))
    say('manifest: signature OK, %d packs' % len(packs))

    total = 0
    for pack in packs:
        url = base + pack['file']
        status, headers, blob = fetch(url)
        require(status == 200, '%s: HTTP %d' % (pack['file'], status))
        require(len(blob) == pack['bytes'] and sha256(blob) == pack['sha256'], pack['file'] + ': size or SHA-256 differs')
        require(headers.get('Cache-Control') == 'public, max-age=31536000, immutable',
                pack['file'] + ': Cache-Control is %r' % headers.get('Cache-Control'))
        require(headers.get('Content-Type') == 'application/octet-stream', pack['file'] + ': Content-Type')
        require(headers.get('Accept-Ranges') == 'bytes', pack['file'] + ': no Accept-Ranges: bytes')
        start = len(blob) // 2
        end = min(start + 65535, len(blob) - 1)
        status, headers, part = fetch(url, {'Range': 'bytes=%d-%d' % (start, end)})
        require(status == 206 and part == blob[start:end + 1], pack['file'] + ': Range did not return 206 and the bytes')
        require(headers.get('Content-Range') == 'bytes %d-%d/%d' % (start, end, len(blob)), pack['file'] + ': Content-Range')
        total += len(blob)
        say('%s: %d bytes, SHA-256 OK, Range 206 OK' % (pack['file'], len(blob)))

    for path in ('', 'manifests/', LATEST + '.part', packs[0]['file'] + '.part', '.publish.lock/', RECEIPT):
        status, _headers, _body = fetch(base + path)
        require(status == 404, '%s%s: expected 404, got %d' % (base, path, status))
    say('directories, .part files and build.json: 404')
    return dict(content_version=version, packs=len(packs), bytes=total)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    cmd = parser.add_subparsers(dest='cmd')
    cmd.required = True
    a = cmd.add_parser('setup', help='create ROOT/farm/packs/<platform>/manifests')
    a.add_argument('--root', default=ROOT)
    a.add_argument('--platform', default='android')
    a = cmd.add_parser('publish', help='publish a signed pack build')
    a.add_argument('staging', type=Path)
    a.add_argument('--root', default=ROOT)
    a.add_argument('--public-key', type=Path, default=PUBLIC_KEY)
    a = cmd.add_parser('server-check', help='check the Caddy config keeps no access log and no request IP')
    a.add_argument('--caddyfile', type=Path, default=Path('/etc/caddy/Caddyfile'))
    a.add_argument('--caddy', default='caddy')
    a = cmd.add_parser('check', help='download the published packs back and check them')
    a.add_argument('base_url')
    a.add_argument('--platform', default='android')
    a.add_argument('--public-key', type=Path, default=PUBLIC_KEY)
    a = parser.parse_args()
    os.umask(0o022)
    try:
        if a.cmd == 'setup':
            require(PLATFORM.fullmatch(a.platform), 'bad platform')
            print('ready: %s' % setup(a.root, a.platform))
        elif a.cmd == 'publish':
            print(json.dumps(publish(a.staging, a.root, a.public_key), sort_keys=True))
        elif a.cmd == 'server-check':
            print(json.dumps(server_check(a.caddyfile, a.caddy), sort_keys=True))
        else:
            summary = check(a.base_url, a.platform, a.public_key)
            print('OK content_version=%(content_version)d packs=%(packs)d bytes=%(bytes)d' % summary)
    except Refused as e:
        print('✗ %s' % e, file=sys.stderr)
        sys.exit(1)


if __name__ == '__main__':
    main()
