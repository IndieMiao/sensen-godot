#!/usr/bin/env python3
"""A local stand-in for the download host's /farm/packs/ (SEN-C-427), for device tests of on-demand packs.

Serves a directory laid out as the download host's (server/deploy/downloads/packs.py setup + publish --root <dir>:
<dir>/farm/packs/android/latest.json, manifests/N/…, <pack>-<sha12>.pck) with HTTP Range, as Caddy does, and can play
a weak or a lost network without touching the host's or the device's network (the device reaches it through
`adb reverse`, which a phone's or emulator's own network settings do not slow down or cut):

    python3 tools/dev/packs_qa_server.py <dir> [--port 8765] [--control-port 8766] [--rate <bytes per second>]
    curl -s 127.0.0.1:8766/offline        # every request and transfer under way is cut (the client sees NETWORK)
    curl -s 127.0.0.1:8766/online
    curl -s '127.0.0.1:8766/rate?bps=20000'   # weak network: about 20 kB/s per transfer; 0 = full speed

Both ports listen on 127.0.0.1 only. Each request prints one line: PACKS_QA <method> <path> <range> -> <status> <bytes>
(and PACKS_QA_CUT when the network goes away mid-transfer). No addresses or headers are printed or kept. Never point a
release package at it: the app only trusts manifests signed with the production key (SEN-C-425), so a test batch is
signed by the operator as packs.md part two says.
"""
import argparse
import http.server
import re
import sys
import threading
import time
from pathlib import Path
from urllib.parse import parse_qs, urlparse

CHUNK = 4096
TYPES = {'.json': 'application/json', '.sig': 'application/octet-stream', '.pck': 'application/octet-stream'}


class State:
    def __init__(self, root, rate):
        self.root = root.resolve()
        self.rate = rate
        self.offline = False


def say(line):
    print(line, flush=True)


def handler(state):
    class Files(http.server.BaseHTTPRequestHandler):
        protocol_version = 'HTTP/1.1'

        def log_message(self, *args):   # the default line carries the client's address
            pass

        def do_GET(self):
            self.serve(True)

        def do_HEAD(self):
            self.serve(False)

        def serve(self, body):
            path = urlparse(self.path).path
            asked = self.headers.get('Range', '')
            if state.offline:
                say(f'PACKS_QA {self.command} {path} {asked or "-"} -> cut 0')
                self.close_connection = True
                self.connection.close()
                return
            file = self.file(path)
            if file is None:
                return self.reply(404, path, asked)
            size = file.stat().st_size
            start, end = 0, size - 1
            status = 200
            if asked:
                m = re.fullmatch(r'bytes=(\d+)-(\d*)', asked)
                if not m or int(m[1]) >= size or (m[2] and int(m[2]) < int(m[1])):
                    return self.reply(416, path, asked, {'Content-Range': f'bytes */{size}'})
                start, end, status = int(m[1]), min(int(m[2]) if m[2] else size - 1, size - 1), 206
            headers = {'Content-Type': TYPES.get(file.suffix, 'application/octet-stream'), 'Accept-Ranges': 'bytes',
                       'Content-Length': str(end - start + 1)}
            if status == 206:
                headers['Content-Range'] = f'bytes {start}-{end}/{size}'
            self.send_response(status)
            for key, value in headers.items():
                self.send_header(key, value)
            self.end_headers()
            sent = 0
            if body:
                with open(file, 'rb') as f:
                    f.seek(start)
                    left = end - start + 1
                    began = time.monotonic()
                    while left > 0:
                        if state.offline:
                            say(f'PACKS_QA_CUT {path} after {sent} bytes')
                            self.close_connection = True
                            self.connection.close()
                            return
                        chunk = f.read(min(CHUNK, left))
                        try:
                            self.wfile.write(chunk)
                        except OSError:
                            say(f'PACKS_QA_CUT {path} after {sent} bytes (client left)')
                            return
                        sent += len(chunk)
                        left -= len(chunk)
                        if state.rate > 0:
                            ahead = sent / state.rate - (time.monotonic() - began)
                            if ahead > 0:
                                time.sleep(ahead)
            say(f'PACKS_QA {self.command} {path} {asked or "-"} -> {status} {sent}')

        def file(self, path):
            parts = [p for p in path.split('/') if p]
            if not parts or any(p in ('.', '..') or '\\' in p for p in parts):
                return None
            file = state.root.joinpath(*parts)
            try:
                file = file.resolve()
            except OSError:
                return None
            if state.root not in file.parents or not file.is_file():
                return None
            return file

        def reply(self, status, path, asked, headers=None):
            self.send_response(status)
            for key, value in (headers or {}).items():
                self.send_header(key, value)
            self.send_header('Content-Length', '0')
            self.end_headers()
            say(f'PACKS_QA {self.command} {path} {asked or "-"} -> {status} 0')

    return Files


def control(state):
    class Control(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            url = urlparse(self.path)
            if url.path == '/offline':
                state.offline = True
            elif url.path == '/online':
                state.offline = False
            elif url.path == '/rate':
                try:
                    state.rate = max(0, int(parse_qs(url.query).get('bps', ['0'])[0]))
                except ValueError:
                    self.send_error(400)
                    return
            elif url.path != '/state':
                self.send_error(404)
                return
            text = f'offline={str(state.offline).lower()} rate={state.rate}\n'
            say(f'PACKS_QA_STATE {text.strip()}')
            data = text.encode()
            self.send_response(200)
            self.send_header('Content-Type', 'text/plain')
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    return Control


def main(argv=None):
    a = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    a.add_argument('root', type=Path, help='the directory packs.py setup / publish --root wrote')
    a.add_argument('--port', type=int, default=8765)
    a.add_argument('--control-port', type=int, default=8766)
    a.add_argument('--rate', type=int, default=0, help='bytes per second per transfer (0: full speed)')
    args = a.parse_args(argv)
    if not (args.root / 'farm/packs').is_dir():
        a.error(f'{args.root}/farm/packs is missing: run packs.py setup and publish with --root {args.root} first')
    files, _ = start(State(args.root, args.rate), args.port, args.control_port)
    say(f'PACKS_QA_READY http://127.0.0.1:{files.server_port}/farm/packs/android control=127.0.0.1:{args.control_port}')
    try:
        files.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


def start(state, port, control_port):
    """The file server (not yet serving) and the control server (serving on a thread); port 0 picks a free one."""
    files = http.server.ThreadingHTTPServer(('127.0.0.1', port), handler(state))
    ctl = http.server.ThreadingHTTPServer(('127.0.0.1', control_port), control(state))
    threading.Thread(target=ctl.serve_forever, daemon=True).start()
    return files, ctl


if __name__ == '__main__':
    sys.exit(main())
