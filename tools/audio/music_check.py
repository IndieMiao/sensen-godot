#!/usr/bin/env python3
"""SEN-C-814: the automatic check (audio/spec §5) of the background tracks in assets/farm/data/play_sfx.json (rows marked
`music`), and their level in the game.

    python3 -I tools/audio/music_check.py              # a Markdown report on stdout, one line per track
    python3 -I tools/audio/music_check.py --report F   # also written to F

Needs ffmpeg on the PATH (it decodes the OGG and measures integrated loudness and true peak, EBU R128). Exits 1 when a
track fails a check or its volume_db is not the one worked out here.

The level (audio/spec §4; the first music card sets it): the track's integrated loudness in the game sits MUSIC_BELOW_DB
under chop_hit's as it plays (-6 dB), both measured on the stereo output with LUFS' K-weighting — chop_hit as its loudest
50 ms (play_sfx.py's measure; a mono sound plays on both channels, +3 dB), the track over its whole length. The Music
slider's default 80 % is 0 dB, as Sound's is.
  volume_db = chop_hit's loudest 50 ms - 0.691 + 3.01 + (-6) - MUSIC_BELOW_DB - the track's integrated LUFS

Checks per track: the file (OGG Vorbis, 44 100 Hz, 1–2 channels); length 60–120 s; sample peak and true peak at most
-1 dBFS / dBTP, no clipped sample; the loop's seam — the first and last 20 ms within 1 dB of each other, and the jump
from the last sample to the first no larger than the track's 99.9th percentile step between neighbouring samples; the
row in the table (path, a file there, `loop`, imported with loop on); volume_db as worked out above (±0.05).
"""
import array
import json
import math
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I leaves the script's folder off the path
import play_sfx  # noqa: E402  (chop_hit's measure, the table's path)

ROOT = play_sfx.ROOT
TABLE = os.path.join(ROOT, "assets", "farm", "data", "play_sfx.json")
MUSIC_BELOW_DB = 14.0
RATE = 44100
SEAM_MS = 20
LENGTH_S = (60.0, 120.0)
PEAK_DBFS = -1.0


def res_path(res: str) -> str:
    return os.path.join(ROOT, res.replace("res://", "", 1))


def probe(path: str) -> dict:
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
                          "stream=codec_name,sample_rate,channels:format=format_name,duration", "-of", "json", path],
                         check=True, capture_output=True, text=True).stdout
    data = json.loads(out)
    stream = data["streams"][0]
    return {"format": data["format"]["format_name"], "codec": stream["codec_name"], "rate": int(stream["sample_rate"]),
            "channels": int(stream["channels"]), "duration": float(data["format"]["duration"])}


def r128(path: str) -> tuple:
    """Integrated loudness (LUFS) and true peak (dBTP), from ffmpeg's ebur128."""
    err = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", "ebur128=peak=true:framelog=quiet",
                          "-f", "null", "-"], check=True, capture_output=True, text=True).stderr
    summary = err[err.rfind("Summary:"):]
    lufs = float(re.search(r"I:\s+(-?[\d.]+) LUFS", summary).group(1))
    peak = float(re.search(r"Peak:\s+(-?[\d.]+|-inf) dBFS", summary).group(1))
    return lufs, peak


def samples(path: str, channels: int) -> list:
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-acodec", "pcm_f32le", "-"],
                         check=True, capture_output=True).stdout
    a = array.array("f")
    a.frombytes(raw)
    return [a[c::channels] for c in range(channels)]


def db(power: float) -> float:
    return 10 * math.log10(power) if power > 0 else -120.0


def seam(chans: list) -> dict:
    n = int(RATE * SEAM_MS / 1000)
    head = db(sum(sum(v * v for v in c[:n]) for c in chans) / (n * len(chans)))
    tail = db(sum(sum(v * v for v in c[-n:]) for c in chans) / (n * len(chans)))
    worst_jump, worst_ratio, p999 = 0.0, 0.0, 0.0
    for c in chans:
        steps = sorted(abs(c[i + 1] - c[i]) for i in range(len(c) - 1))
        p = steps[int(len(steps) * 0.999)]
        jump = abs(c[0] - c[-1])
        if p > 0 and jump / p >= worst_ratio:
            worst_jump, worst_ratio, p999 = jump, jump / p, p
    return {"head": head, "tail": tail, "jump": worst_jump, "p999": p999}


def chop_in_game() -> float:
    """chop_hit's loudest 50 ms in the game, on the stereo output (LUFS' scale)."""
    return play_sfx.CHOP_HIT_LOUDNESS_DB - 0.691 + 3.01 + play_sfx.REFERENCE_DB   # the synthesised chop_hit's (SEN-C-812)


def import_loops(path: str) -> bool:
    try:
        with open(path + ".import", encoding="utf-8") as f:
            return re.search(r"^loop=true$", f.read(), re.M) is not None
    except FileNotFoundError:
        return False


def check(name: str, row: dict, chop: float) -> tuple:
    path = res_path(str(row.get("path", "")))
    fails = []
    if not os.path.isfile(path):
        return "| %s | %s | missing | | | | | | | FAIL: no file |" % (name, row.get("path")), False
    info = probe(path)
    chans = samples(path, info["channels"])
    lufs, true_peak = r128(path)
    peak = max(max(abs(v) for v in c) for c in chans)
    peak_db = 20 * math.log10(peak) if peak > 0 else -120.0
    clipped = sum(1 for c in chans for v in c if abs(v) >= 1.0)
    s = seam(chans)
    want_db = round(chop - MUSIC_BELOW_DB - lufs, 1)
    if info["format"] != "ogg" or info["codec"] != "vorbis" or info["rate"] != RATE or info["channels"] not in (1, 2):
        fails.append("format")
    if not LENGTH_S[0] <= info["duration"] <= LENGTH_S[1]: fails.append("length")
    if peak_db > PEAK_DBFS + 1e-6 or true_peak > PEAK_DBFS or clipped: fails.append("peak")
    if abs(s["head"] - s["tail"]) > 1.0 or s["jump"] > s["p999"]: fails.append("seam")
    if row.get("loop") is not True or row.get("music") is not True or not import_loops(path): fails.append("table/import loop")
    if abs(float(row.get("volume_db", 0.0)) - want_db) > 0.05: fails.append("volume_db %s, worked out %s" % (row.get("volume_db"), want_db))
    line = "| %s | %s %s %d Hz %d ch | %.2f s | %.2f dBFS / %.1f dBTP, %d clipped | %.1f LUFS | %.2f / %.2f dB (%.2f) | %.4f / %.4f | %s / %.1f dB | %s |" % (
        name, info["format"], info["codec"], info["rate"], info["channels"], info["duration"], peak_db, true_peak, clipped,
        lufs, s["head"], s["tail"], abs(s["head"] - s["tail"]), s["jump"], s["p999"], row.get("volume_db"), want_db,
        "pass" if not fails else "FAIL: " + ", ".join(fails))
    return line, not fails


def main() -> int:
    args = sys.argv[1:]
    with open(TABLE, encoding="utf-8") as f:
        rows = json.load(f)["sounds"]
    chop = chop_in_game()
    lines = ["# Background tracks: automatic check (audio/spec §5, SEN-C-814)", "",
             "chop_hit in the game (loudest 50 ms, stereo, K-weighted): %.2f; music sits %.0f dB under it." % (chop, MUSIC_BELOW_DB), "",
             "| track | file | length | peak | integrated | seam head / tail 20 ms (diff) | wrap jump / 99.9 % step | volume_db table / worked out | result |",
             "|---|---|---|---|---|---|---|---|---|"]
    ok = True
    music = {n: r for n, r in rows.items() if isinstance(r, dict) and r.get("music") is True}
    for name, row in sorted(music.items()):
        line, good = check(name, row, chop)
        lines.append(line)
        ok = ok and good
    folder = os.path.join(ROOT, "assets", "audio", "music")
    listed = {os.path.normpath(res_path(r["path"])) for r in music.values()}
    for f in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
        if f.endswith(".ogg") and os.path.normpath(os.path.join(folder, f)) not in listed:
            lines.append("| %s | not in the table | | | | | | | FAIL |" % f)
            ok = False
    if not music:
        lines.append("(no music rows)")
        ok = False
    lines += ["", "music_check: %d tracks, %s" % (len(music), "all pass" if ok else "FAILED")]
    text = "\n".join(lines) + "\n"
    sys.stdout.write(text)
    if args[:1] == ["--report"] and len(args) > 1:
        with open(args[1], "w", encoding="utf-8") as f:
            f.write(text)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
