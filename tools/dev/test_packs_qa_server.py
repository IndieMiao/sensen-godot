"""tools/dev/packs_qa_server.py (SEN-C-427): Range as Caddy serves it, nothing outside the root, a cut network and a
slow one.   python3 -m unittest discover -s tools/dev -p test_packs_qa_server.py"""
import http.client
import os
import tempfile
import threading
import time
import unittest
import urllib.request
from pathlib import Path

import packs_qa_server as qa


class PacksQaServerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name) / 'root'
        self.dest = self.root / 'farm/packs/android'
        self.dest.mkdir(parents=True)
        self.pack = os.urandom(50000)
        (self.dest / 'skin01-0123456789ab.pck').write_bytes(self.pack)
        (self.dest / 'latest.json').write_text('{"content_version": 1}')
        (Path(self.tmp.name) / 'secret.txt').write_text('outside')
        self.state = qa.State(self.root, 0)
        self.files, self.ctl = qa.start(self.state, 0, 0)
        threading.Thread(target=self.files.serve_forever, daemon=True).start()
        self.base = f'http://127.0.0.1:{self.files.server_port}/farm/packs/android/'
        qa.say = lambda line: None

    def tearDown(self):
        for server in (self.files, self.ctl):
            server.shutdown()
            server.server_close()
        self.tmp.cleanup()

    def get(self, path, headers=None):
        conn = http.client.HTTPConnection('127.0.0.1', self.files.server_port, timeout=10)
        conn.request('GET', path, headers=headers or {})
        r = conn.getresponse()
        body = r.read()
        conn.close()
        return r.status, dict(r.getheaders()), body

    def control(self, path):
        return urllib.request.urlopen(f'http://127.0.0.1:{self.ctl.server_port}{path}', timeout=5).read().decode()

    def test_whole_files_and_ranges(self):
        status, headers, body = self.get('/farm/packs/android/skin01-0123456789ab.pck')
        self.assertEqual((status, body, headers['Accept-Ranges']), (200, self.pack, 'bytes'))
        status, headers, body = self.get('/farm/packs/android/skin01-0123456789ab.pck', {'Range': 'bytes=49990-'})
        self.assertEqual((status, headers['Content-Range'], body), (206, 'bytes 49990-49999/50000', self.pack[49990:]))
        status, headers, _ = self.get('/farm/packs/android/latest.json')
        self.assertEqual((status, headers['Content-Type']), (200, 'application/json'))
        self.assertEqual(self.get('/farm/packs/android/skin01-0123456789ab.pck', {'Range': 'bytes=50000-'})[0], 416)
        self.assertEqual(self.get('/farm/packs/android/skin01-0123456789ab.pck', {'Range': 'bytes=500-100'})[0], 416)

    def test_nothing_outside_the_root_and_no_directories(self):
        for path in ('/farm/packs/android/', '/farm/packs/android/../../../secret.txt', '/../secret.txt',
                     '/farm/packs/android/missing.pck', '/'):
            self.assertEqual(self.get(path)[0], 404, path)

    def test_offline_cuts_requests_until_online(self):
        self.assertIn('offline=true', self.control('/offline'))
        with self.assertRaises((http.client.HTTPException, ConnectionError, OSError)):
            self.get('/farm/packs/android/latest.json')
        self.assertIn('offline=false', self.control('/online'))
        self.assertEqual(self.get('/farm/packs/android/latest.json')[0], 200)

    def test_a_transfer_under_way_is_cut_when_the_network_goes(self):
        self.control('/rate?bps=20000')   # 50 kB takes about 2.5 s
        threading.Timer(0.5, lambda: self.control('/offline')).start()
        with self.assertRaises((http.client.HTTPException, ConnectionError, OSError)):
            self.get('/farm/packs/android/skin01-0123456789ab.pck')

    def test_rate_slows_a_transfer(self):
        self.control('/rate?bps=100000')
        began = time.monotonic()
        self.assertEqual(self.get('/farm/packs/android/skin01-0123456789ab.pck')[2], self.pack)
        self.assertGreater(time.monotonic() - began, 0.4)
        self.assertIn('rate=0', self.control('/rate?bps=0'))


if __name__ == '__main__':
    unittest.main()
