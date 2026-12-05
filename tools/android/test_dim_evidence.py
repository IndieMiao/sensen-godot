#!/usr/bin/env python3
"""C-452: dim_evidence.sh against a fake adb on PATH; no device and no adb server are touched.

    python3 -m unittest tools/android/test_dim_evidence.py
"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / 'dim_evidence.sh'
GAME = '12-05 10:00:00.000 4321 4400 I godot   : DYNAMIC_MAP_PRESENTATION {"stage":"covered"}'
OTHER = '12-05 10:00:01.000  999  999 I chat    : a message from another app'
# Logs every call (one line, arguments joined by tabs) to $FAKE_ADB_LOG. $FAKE_PID is what pidof prints (nothing and
# exit 1 when empty); FAKE_PID_FAILS=1 makes logcat --pid fail like on a phone older than Android 7.
FAKE_ADB = f'''#!/usr/bin/env bash
(IFS=$'\\t'; printf '%s\\n' "$*") >>"$FAKE_ADB_LOG"
[[ $1 == -s ]] && shift 2
case "$1 $2" in
    'get-state '*) echo device ;;
    'get-serialno '*) echo FAKE0001 ;;
    'exec-out screencap') printf 'PNG' ;;
    'shell pidof') [[ -n ${{FAKE_PID:-}} ]] || exit 1; printf '%s\\r\\n' "$FAKE_PID" ;;
    'logcat -d')
        if [[ ${{3:-}} == --pid=* ]]; then
            [[ -z ${{FAKE_PID_FAILS:-}} ]] || {{ echo 'unknown option --pid' >&2; exit 1; }}
            echo '{GAME}'
        else
            echo '{GAME}'; echo '{OTHER}'
        fi ;;
esac
'''
SERIALS = ('ANDROID_SERIAL', 'CARDIGAN_DEVICE_SERIAL', 'CARDIGAN_EMULATOR_SERIAL', 'ANDROID_ADB_SERVER_PORT',
           'JOURNEY_SERIAL', 'DEV')


class DimEvidenceTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='c452-')
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        bin_dir = root / 'bin'
        bin_dir.mkdir()
        adb = bin_dir / 'adb'
        adb.write_text(FAKE_ADB)
        adb.chmod(0o755)
        self.log = root / 'adb.log'
        self.out = root / 'out'
        self.env = {k: v for k, v in os.environ.items() if k not in SERIALS}
        self.env.update(PATH=f'{bin_dir}{os.pathsep}{os.environ["PATH"]}', FAKE_ADB_LOG=str(self.log), FAKE_PID='4321')

    def run_script(self, **env):
        result = subprocess.run(['bash', str(SCRIPT), 'dark', str(self.out)], env={**self.env, **env},
                                capture_output=True, text=True, timeout=60)
        return result, self.calls()

    def reset(self):
        if self.out.exists():
            for name in os.listdir(self.out):
                self.out.joinpath(name).unlink()
            self.out.rmdir()
        self.log.unlink(missing_ok=True)

    def calls(self):
        return [line.split('\t') for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def test_run_without_port_or_on_5037_stops_before_adb(self):
        for env in ({'CARDIGAN_DEVICE_SERIAL': 'R5CT000'},
                    {'CARDIGAN_EMULATOR_SERIAL': 'emulator-5602'},
                    {'CARDIGAN_DEVICE_SERIAL': 'R5CT000', 'ANDROID_ADB_SERVER_PORT': '5037'},
                    {'CARDIGAN_EMULATOR_SERIAL': 'emulator-5602', 'ANDROID_ADB_SERVER_PORT': '5037'},
                    {'CARDIGAN_DEVICE_SERIAL': 'R5CT000', 'ANDROID_ADB_SERVER_PORT': ''}):
            with self.subTest(env=env):
                result, calls = self.run_script(**env)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn('ANDROID_ADB_SERVER_PORT', result.stderr)
                self.assertEqual(calls, [])
                self.assertFalse(self.out.exists())

    def test_run_with_its_own_port_goes_ahead(self):
        result, calls = self.run_script(CARDIGAN_DEVICE_SERIAL='R5CT000', ANDROID_ADB_SERVER_PORT='5137')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(calls and all(call[:2] == ['-s', 'R5CT000'] for call in calls), calls)

    def test_outside_a_run_the_default_server_is_still_allowed(self):
        for env in ({}, {'ANDROID_ADB_SERVER_PORT': '5037'}):
            with self.subTest(env=env):
                self.reset()
                result, calls = self.run_script(**env)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(['get-state'], calls)

    def test_logcat_is_only_the_game_process(self):
        result, calls = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(['logcat', '-d', '--pid=4321'], calls)
        self.assertNotIn(['logcat', '-d'], calls)
        self.assertEqual(self.out.joinpath('logcat.txt').read_text(), GAME + '\n')
        self.assertEqual(self.out.joinpath('presentation.txt').read_text(), GAME + '\n')
        device = self.out.joinpath('device.txt').read_text()
        self.assertIn('pid: 4321\n', device)
        self.assertIn('logcat: pid 4321\n', device)
        self.assertNotIn('whole logcat', result.stdout)

    def test_first_pid_when_pidof_prints_several(self):
        result, calls = self.run_script(FAKE_PID='4321 4555')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(['logcat', '-d', '--pid=4321'], calls)

    def test_without_the_game_process_the_whole_logcat_with_a_warning(self):
        for env in ({'FAKE_PID': ''}, {'FAKE_PID_FAILS': '1'}):
            with self.subTest(env=env):
                self.reset()
                result, calls = self.run_script(**env)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(['logcat', '-d'], calls)
                self.assertEqual(self.out.joinpath('logcat.txt').read_text(), f'{GAME}\n{OTHER}\n')
                self.assertIn('logcat: whole\n', self.out.joinpath('device.txt').read_text())
                self.assertIn('logcat.txt is the whole logcat', result.stdout)
                self.assertIn('look through it before attaching it', result.stdout)


if __name__ == '__main__':
    unittest.main()
