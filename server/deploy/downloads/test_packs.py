"""Tests for packs.py and the download host's Caddyfile (SEN-C-426).

  python3 -m unittest discover -s server/deploy/downloads -p test_packs.py -v

The Caddy tests run a real Caddy (CADDY=<binary>, or caddy on PATH) on 127.0.0.1 and are skipped without one. Signing
keys are generated in a temporary directory for each run; the repository holds only the production public key.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import tempfile
import time
import unittest
import urllib.error
import urllib.request

import packs

HERE = Path(__file__).resolve().parent
CADDYFILE = (HERE / 'Caddyfile').read_text()
CADDY = os.environ.get('CADDY') or shutil.which('caddy')


def openssl(*args):
    subprocess.run(['openssl', *args], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def keypair(folder, name):
    key, public = folder / (name + '.key'), folder / (name + '.pem')
    openssl('genpkey', '-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:3072', '-out', str(key))
    openssl('pkey', '-in', str(key), '-pubout', '-out', str(public))
    return key, public


def build(folder, version, contents, key, platform='android'):
    """A signed build as resource_packs.py writes one: contents maps pack id -> bytes."""
    folder.mkdir(parents=True)
    entries = []
    for pid, blob in sorted(contents.items()):
        digest = hashlib.sha256(blob).hexdigest()
        name = '%s-%s.pck' % (pid, digest[:12])
        (folder / name).write_bytes(blob)
        entries.append(dict(id=pid, directory='assets/avatar/packs/' + pid, file=name, bytes=len(blob), sha256=digest,
                            uids={}, files=[]))
    manifest = dict(format=1, engine='4.7.2', platform=platform, content_version=version, source_commit='a' * 40,
                    packs=entries)
    (folder / 'manifest.json').write_text(json.dumps(manifest, indent=1, sort_keys=True) + '\n')
    (folder / 'build.json').write_text('{}\n')
    sign(folder, key)
    return folder


def sign(folder, key):
    openssl('dgst', '-sha256', '-sign', str(key), '-out', str(folder / 'manifest.json.sig'), str(folder / 'manifest.json'))


def tree(root):
    """Every file under root with its mode, for checking that a refused publish wrote nothing."""
    return {p.relative_to(root).as_posix(): (p.stat().st_mode & 0o777, p.read_bytes() if p.is_file() else None)
            for p in sorted(Path(root).rglob('*'))}


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.keys = Path(tempfile.mkdtemp(prefix='c426-keys-'))
        cls.key, cls.public = keypair(cls.keys, 'pack')
        cls.other_key, _ = keypair(cls.keys, 'other')

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.keys)

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='c426-'))
        self.root = self.tmp / 'srv'
        self.root.mkdir()
        self.dest = packs.setup(str(self.root))

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def staged(self, version, contents, name=None, key=None):
        return build(self.tmp / (name or 'staging-%d' % version), version, contents, key or self.key)

    def publish(self, staging):
        return packs.publish(staging, str(self.root), self.public)

    def refused(self, staging, message):
        before = tree(self.root)
        with self.assertRaisesRegex(packs.Refused, message):
            self.publish(staging)
        self.assertEqual(tree(self.root), before)


class PublishTest(Base):
    def test_publish_lays_out_packs_manifest_and_latest(self):
        staging = self.staged(1, dict(skin01=b'one' * 100, hairhat=b'two' * 50))
        summary = self.publish(staging)
        self.assertEqual(summary, dict(platform='android', content_version=1, packs=2, new_packs=2, manifest='new',
                                       latest=1, latest_updated=True))
        manifest = json.loads((staging / 'manifest.json').read_text())
        names = sorted(p['file'] for p in manifest['packs'])
        self.assertEqual(sorted(tree(self.dest)), sorted(names + ['latest.json', 'manifests', 'manifests/1',
                                                                  'manifests/1/manifest.json',
                                                                  'manifests/1/manifest.json.sig']))
        for path, (mode, data) in tree(self.dest).items():
            self.assertEqual(mode, 0o755 if data is None else 0o644, path)
        for pack in manifest['packs']:
            self.assertEqual((self.dest / pack['file']).read_bytes(), (staging / pack['file']).read_bytes())
        self.assertEqual((self.dest / 'manifests/1/manifest.json').read_bytes(), (staging / 'manifest.json').read_bytes())
        self.assertEqual(json.loads((self.dest / 'latest.json').read_text()),
                         dict(content_version=1, manifest='manifests/1/manifest.json',
                              signature='manifests/1/manifest.json.sig'))
        self.assertFalse((self.dest / 'build.json').exists())

    def test_publishing_again_changes_nothing(self):
        staging = self.staged(1, dict(skin01=b'one'))
        self.publish(staging)
        before = tree(self.root)
        summary = self.publish(staging)
        self.assertEqual((summary['new_packs'], summary['manifest'], summary['latest_updated']),
                         (0, 'already published', False))
        self.assertEqual(tree(self.root), before)

    def test_a_new_version_reuses_unchanged_packs_and_keeps_the_old_manifest(self):
        self.publish(self.staged(1, dict(skin01=b'one', skin02=b'two')))
        summary = self.publish(self.staged(2, dict(skin01=b'one', skin02=b'two v2')))
        self.assertEqual((summary['new_packs'], summary['latest']), (1, 2))
        self.assertEqual(len(list(self.dest.glob('skin02-*.pck'))), 2)
        self.assertTrue((self.dest / 'manifests/1/manifest.json').is_file())
        self.assertEqual(json.loads((self.dest / 'latest.json').read_text())['content_version'], 2)

    def test_an_older_version_is_refused(self):
        self.publish(self.staged(3, dict(skin01=b'one')))
        self.refused(self.staged(2, dict(skin01=b'older')), 'lower than the published 3')

    def test_an_older_version_already_published_is_allowed_again_without_moving_latest(self):
        old = self.staged(1, dict(skin01=b'one'))
        self.publish(old)
        self.publish(self.staged(2, dict(skin01=b'two')))
        summary = self.publish(old)
        self.assertEqual((summary['latest'], summary['latest_updated']), (2, False))

    def test_a_published_content_version_cannot_change(self):
        self.publish(self.staged(1, dict(skin01=b'one')))
        self.refused(self.staged(1, dict(skin01=b'other'), name='again'), 'content version 1 is already published')

    def test_a_published_pack_cannot_change(self):
        staging = self.staged(1, dict(skin01=b'one'))
        name = next(staging.glob('*.pck')).name
        (self.dest / name).write_bytes(b'tampered')
        self.refused(staging, name + ': already published with different content')

    def test_signatures_are_required(self):
        staging = self.staged(1, dict(skin01=b'one'))
        (staging / 'manifest.json.sig').unlink()
        self.refused(staging, 'no manifest.json.sig')
        sign(staging, self.other_key)
        self.refused(staging, 'signature does not verify')
        sign(staging, self.key)
        (staging / 'manifest.json').write_text((staging / 'manifest.json').read_text().replace('4.7.2', '4.7.3'))
        self.refused(staging, 'signature does not verify')

    def test_the_production_public_key_does_not_accept_a_test_signature(self):
        staging = self.staged(1, dict(skin01=b'one'))
        with self.assertRaisesRegex(packs.Refused, 'signature does not verify'):
            packs.publish(staging, str(self.root), packs.PUBLIC_KEY)

    def test_staged_files_must_match_the_manifest(self):
        staging = self.staged(1, dict(skin01=b'one'))
        pck = next(staging.glob('*.pck'))
        pck.write_bytes(b'two')
        self.refused(staging, 'size or SHA-256 differs')
        pck.unlink()
        self.refused(staging, 'missing from staging')

    def test_files_outside_the_build_are_refused(self):
        staging = self.staged(1, dict(skin01=b'one'))
        (staging / 'signing.key').write_text('x')
        self.refused(staging, 'remove them from staging: signing.key')

    def test_manifest_fields_that_make_paths_are_checked(self):
        cases = [
            (dict(platform='../releases'), 'bad platform'),
            (dict(platform='Android'), 'bad platform'),
            (dict(content_version=0), 'positive integer'),
            (dict(content_version=True), 'positive integer'),
            (dict(content_version='1'), 'positive integer'),
            (dict(content_version=10 ** 10), 'positive integer'),
            (dict(format=2), 'unknown manifest format'),
            (dict(packs=[]), 'lists no packs'),
        ]
        for i, (change, message) in enumerate(cases):
            staging = self.staged(1, dict(skin01=b'one'), name='case-%d' % i)
            manifest = json.loads((staging / 'manifest.json').read_text())
            manifest.update(change)
            (staging / 'manifest.json').write_text(json.dumps(manifest))
            sign(staging, self.key)
            self.refused(staging, message)

    def test_pack_entries_are_checked(self):
        cases = [
            (dict(id='../skin01'), 'bad pack id'),
            (dict(id='Skin01'), 'bad pack id'),
            (dict(file='../../releases/x.pck'), 'file must be'),
            (dict(file='skin01.pck'), 'file must be'),
            (dict(sha256='A' * 64), 'bad sha256'),
            (dict(bytes=-1), 'bad size'),
        ]
        for i, (change, message) in enumerate(cases):
            staging = self.staged(1, dict(skin01=b'one'), name='case-%d' % i)
            manifest = json.loads((staging / 'manifest.json').read_text())
            manifest['packs'][0].update(change)
            (staging / 'manifest.json').write_text(json.dumps(manifest))
            sign(staging, self.key)
            self.refused(staging, message)
        staging = self.staged(1, dict(skin01=b'one'), name='twice')
        manifest = json.loads((staging / 'manifest.json').read_text())
        manifest['packs'].append(manifest['packs'][0])
        (staging / 'manifest.json').write_text(json.dumps(manifest))
        sign(staging, self.key)
        self.refused(staging, 'listed twice')

    def test_publish_needs_setup_and_one_run_at_a_time(self):
        staging = build(self.tmp / 'ios', 1, dict(skin01=b'one'), self.key, platform='ios')
        self.refused(staging, 'is not set up')
        staging = self.staged(1, dict(skin01=b'one'))
        (self.dest / '.publish.lock').mkdir()
        with self.assertRaisesRegex(packs.Refused, 'another publish is running'):
            self.publish(staging)
        (self.dest / '.publish.lock').rmdir()
        self.publish(staging)
        self.assertFalse((self.dest / '.publish.lock').exists())

    def test_an_interrupted_run_can_be_finished(self):
        staging = self.staged(1, dict(skin01=b'one'))
        name = next(staging.glob('*.pck')).name
        (self.dest / (name + '.part')).write_bytes(b'half')
        (self.dest / 'manifests/1').mkdir()
        (self.dest / 'manifests/1/manifest.json').write_bytes((staging / 'manifest.json').read_bytes())
        summary = self.publish(staging)
        self.assertEqual((summary['new_packs'], summary['latest_updated']), (1, True))
        self.assertEqual(sorted(p.name for p in self.dest.glob('*.part')), [])
        self.assertTrue((self.dest / 'manifests/1/manifest.json.sig').is_file())

    @unittest.skipIf(os.geteuid() == 0, 'running as root')
    def test_the_real_root_needs_root(self):
        with self.assertRaisesRegex(packs.Refused, 'run as root'):
            packs.publish(self.staged(1, dict(skin01=b'one')), '/srv/sensen-downloads/', self.public)

    def test_caddy_serves_every_published_name_and_nothing_else(self):
        """The Caddyfile's path_regexp (RE2; this one is also valid Python) accepts what publish writes."""
        patterns = re.findall(r'path_regexp (\S+)', CADDYFILE)
        self.assertEqual(len(patterns), 2)
        served = [re.compile(p) for p in patterns]
        self.publish(self.staged(12, dict(skin01=b'one', hair_hat=b'two')))
        for path in tree(self.dest):
            url = '/farm/packs/android/' + path
            expected = path == 'latest.json' or path.endswith(('.pck', '.json', '.sig'))
            self.assertEqual(any(p.match(url) for p in served), expected, url)
        for url in ('/farm/packs/android/build.json', '/farm/packs/android/latest.json.part',
                    '/farm/packs/android/skin01-0123456789ab.pck.part', '/farm/packs/android/manifests/1/',
                    '/farm/packs/android/manifests/01/manifest.json', '/farm/packs/android/../releases/x.apk',
                    '/farm/packs/android/.publish.lock/', '/farm/packs/android/skin01.pck'):
            self.assertFalse(any(p.match(url) for p in served), url)


def free_port():
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        return s.getsockname()[1]


def replace_once(text, old, new):
    assert text.count(old) == 1, old
    return text.replace(old, new)


@unittest.skipUnless(CADDY, 'no caddy (set CADDY or put caddy on PATH)')
class CaddyTest(Base):
    def server_check(self, text):
        path = self.tmp / 'Caddyfile.check'
        path.write_text(text)
        return packs.server_check(path, CADDY)

    def test_server_check_accepts_the_repository_config(self):
        summary = packs.server_check(HERE / 'Caddyfile', CADDY)
        self.assertEqual(summary['access_logs'], 'off')

    def test_server_check_refuses_access_logs_and_unfiltered_logs(self):
        site = 'https://download-us.sensenjoy.cn:8443 {\n'
        with self.assertRaisesRegex(packs.Refused, 'writes access logs'):
            self.server_check(replace_once(CADDYFILE, site, site + '\tlog\n'))
        with self.assertRaisesRegex(packs.Refused, 'keeps request>remote_ip'):
            self.server_check(replace_once(CADDYFILE, '\t\t\t\trequest>remote_ip delete\n', ''))
        with self.assertRaisesRegex(packs.Refused, 'filter format'):
            self.server_check(re.sub(r'\t\tformat filter \{.*?\n\t\t\}\n', '', CADDYFILE, flags=re.S))
        with self.assertRaisesRegex(packs.Refused, 'INFO or higher'):
            self.server_check(replace_once(CADDYFILE, 'level INFO', 'level DEBUG'))
        with self.assertRaisesRegex(packs.Refused, 'encode'):
            self.server_check(replace_once(CADDYFILE, '\t@packs path', '\tencode gzip\n\t@packs path'))

    def test_served_packs_are_immutable_resumable_and_logged_without_ips(self):
        port, redirect, admin = free_port(), free_port(), free_port()
        # The admin endpoint stays on, as on the download host, and the config is reloaded once (packs.md part one,
        # step 4): the only records that may carry an address are the admin API's own, of that local reload (C-427#7).
        text = replace_once(CADDYFILE, '\tauto_https disable_redirects',
                            '\tadmin 127.0.0.1:%d\n\tauto_https disable_redirects' % admin)
        text = replace_once(text, 'http://download-us.sensenjoy.cn {', 'http://127.0.0.1:%d {' % redirect)
        text = replace_once(text, 'https://download-us.sensenjoy.cn:8443 {', 'http://127.0.0.1:%d {' % port)
        # DEBUG also logs 4xx handler errors, each with its request: the filter must strip them too.
        text = replace_once(text, 'level INFO', 'level DEBUG')
        text = text.replace('/srv/sensen-downloads', str(self.root))
        config = self.tmp / 'Caddyfile'
        config.write_text(text)
        (self.root / 'farm/releases/v1').mkdir(parents=True)
        (self.root / 'farm/releases/v1/game.apk').write_bytes(b'apk' * 1000)
        self.publish(self.staged(1, dict(skin01=os.urandom(200000), hairhat=os.urandom(70000))))

        log = self.tmp / 'caddy.log'
        env = dict(os.environ, HOME=str(self.tmp), XDG_DATA_HOME=str(self.tmp / 'data'),
                   XDG_CONFIG_HOME=str(self.tmp / 'config'))
        with open(str(log), 'wb') as out:
            caddy = subprocess.Popen([CADDY, 'run', '--config', str(config), '--adapter', 'caddyfile'], env=env,
                                     stdout=out, stderr=subprocess.STDOUT)
        try:
            base = 'http://127.0.0.1:%d' % port
            for _ in range(100):
                try:
                    urllib.request.urlopen(base + '/', timeout=1)
                except urllib.error.HTTPError as e:
                    e.close()
                    break
                except OSError:
                    time.sleep(0.1)
            subprocess.run([CADDY, 'reload', '--config', str(config), '--adapter', 'caddyfile', '--address',
                            '127.0.0.1:%d' % admin, '--force'], env=env, check=True, capture_output=True, timeout=30)
            lines = []
            summary = packs.check(base, 'android', self.public, say=lines.append)
            self.assertEqual((summary['content_version'], summary['packs'], summary['bytes']), (1, 2, 270000))
            self.assertIn('directories, .part files and build.json: 404', lines)

            status, headers, _ = packs.fetch(base + '/farm/packs/android/latest.json')
            status, _, _ = packs.fetch(base + '/farm/packs/android/latest.json', {'If-None-Match': headers['ETag']})
            self.assertEqual(status, 304)
            pack = next(self.dest.glob('skin01-*.pck')).name
            status, headers, body = packs.fetch(base + '/farm/packs/android/' + pack, {'Range': 'bytes=199990-'})
            self.assertEqual((status, headers['Content-Range'], body),
                             (206, 'bytes 199990-199999/200000', (self.dest / pack).read_bytes()[199990:]))
            status, headers, _ = packs.fetch(base + '/farm/packs/android/manifests/1/manifest.json')
            self.assertEqual((status, headers['Content-Type']), (200, 'application/json'))
            for path in ('/farm/packs/', '/farm/packs/android', '/farm/packs/ios/latest.json', '/farm/other'):
                self.assertEqual(packs.fetch(base + path)[0], 404, path)
            # Existing releases are served as before.
            status, headers, body = packs.fetch(base + '/farm/releases/v1/game.apk',
                                                {'X-Forwarded-For': '203.0.113.9'})
            self.assertEqual((status, headers['Content-Type'], len(body)),
                             (200, 'application/vnd.android.package-archive', 3000))
            self.assertEqual(packs.fetch(base + '/farm/releases/v1/missing.apk', {'X-Forwarded-For': '203.0.113.9'})[0],
                             404)
        finally:
            caddy.terminate()
            caddy.wait(10)

        records = [json.loads(line) for line in log.read_text().splitlines() if line.startswith('{')]
        errors = [r for r in records if r.get('logger') == 'http.log.error']
        self.assertTrue(errors, 'expected the missing release to be logged as a handler error')
        for record in errors:
            self.assertIn('request', record)
            # host is the site's own address (the Host header); the visitor's address must be gone.
            self.assertFalse({'remote_ip', 'remote_port', 'client_ip', 'headers'} & set(record['request']), record)
            self.assertNotIn('203.0.113.9', json.dumps(record))
        self.assertFalse([r for r in records if str(r.get('logger', '')).startswith('http.log.access')])
        # packs.md part one, step 5: no record but the admin API's has an address field, anywhere in it.
        self.assertTrue([r for r in records if r.get('logger') == 'admin.api'], 'expected the reload in the log')
        for record in records:
            if record.get('logger') != 'admin.api':
                self.assertIsNone(re.search(r'"(remote_ip|client_ip|remote_port)"', json.dumps(record)), record)


if __name__ == '__main__':
    unittest.main()
