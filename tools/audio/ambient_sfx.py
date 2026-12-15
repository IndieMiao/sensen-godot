#!/usr/bin/env python3
"""SEN-C-812 (brings in SEN-C-729's farm daytime ambience, version B, the owner's choice SEN-Q-1182; rules: project
memory audio/spec): amb_farm_day_loop, an ElevenLabs loop, written the way audio/spec asks, with its automatic check.
The ambience part of C-729's tools/audio/sample_sfx.py (commit 4552bf0b, never merged), unchanged in what it writes:
the OGG is byte for byte the file the owner heard (C-729 attachment-8811). C-729's three interface samples are not
brought in (the owner kept the current ones for now, SEN-C-729#64).

    python3 -I tools/audio/ambient_sfx.py --raw RAW_DIR            # writes assets/audio/ambient/amb_farm_day_loop.ogg
    python3 -I tools/audio/ambient_sfx.py --raw RAW_DIR --check    # rebuilds into a temporary folder, compares bytes
    python3 -I tools/audio/ambient_sfx.py --report OUT.md [--json OUT.json]   # measures the repository's file

The raw ElevenLabs generation named in ambient_sfx_sources.json (its prompt, parameters, time and SHA-256; the file itself
is C-729 attachment-8819, not in the repository) is processed deterministically: 70 Hz high-pass (infrasonic wind
rumble that only adds peak), 14 kHz low-pass, a 2 s equal-power crossfade of its end into its start so the period joins
itself, the file started where that join is steadiest (20 ms levels either side closest), gain to -23 LUFS integrated,
a look-ahead limiter run over three copies of the period (so it is circular) with its ceiling under -1 dBTP,
then OGG Vorbis q5, 44 100 Hz stereo, bit-exact flags (no random stream serial). Godot's import has loop on.

Level in the game (audio/spec §四): 12 dB under chop_hit at -6 dB, its K-weighted level taken over the whole loop
(integrated LUFS + 0.691, the same scale as play_sfx.loudness_db), chop_hit being play_sfx.CHOP_HIT_LOUDNESS_DB (the
measure kept from the synthesised chop_hit, which SEN-C-812 replaced). play_sfx.py's AMBIENT carries the row.
"""
import argparse
import json
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import hashlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I leaves the script's folder off the path
import play_sfx as p  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
SOURCES = os.path.join(HERE, "ambient_sfx_sources.json")
FFMPEG = shutil.which("ffmpeg") or "ffmpeg"
AMB = "amb_farm_day_loop"
AMB_RAW = "amb_farm_day_b.raw.wav"   # the generation the owner chose (SEN-Q-1182, version B; SOURCES lists both)
AMB_RATE, AMB_LUFS, AMB_UNDER_CHOP = 44100, -23.0, -12.0
AMB_XFADE, AMB_HP, AMB_LP, AMB_CEILING_DB = 2.0, 70, 14000, -2.0

def run(cmd, data=None) -> bytes:
    r = subprocess.run(cmd, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode != 0:
        raise SystemExit("failed: %s\n%s" % (" ".join(cmd[:3]), r.stderr.decode("utf-8", "replace")[-800:]))
    return r.stdout


def floats(raw: bytes) -> list:
    return list(struct.unpack("<%df" % (len(raw) // 4), raw))


def f32(x: list) -> bytes:
    return struct.pack("<%df" % len(x), *x)


def sha256(path: str) -> str:
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()




def ebur128(samples: bytes, channels: int = 2) -> tuple:
    """Integrated loudness (LUFS) and true peak (dBTP) by FFmpeg's ebur128 (BS.1770-4, 4x oversampled peak)."""
    r = subprocess.run([FFMPEG, "-hide_banner", "-nostats", "-f", "f32le", "-ar", str(AMB_RATE), "-ac", str(channels),
                        "-i", "-", "-af", "ebur128=peak=true:framelog=quiet", "-f", "null", "-"],
                       input=samples, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    text = r.stderr.decode("utf-8", "replace")
    i = float(re.findall(r"I:\s+(-?[\d.]+|-inf) LUFS", text)[-1])
    tp = float(re.findall(r"Peak:\s+(-?[\d.]+|-inf) dBFS", text)[-1])
    return i, tp


def rotate_to_steady_join(y: list, period: int) -> list:
    """The crossfaded period already joins itself everywhere; this only chooses where the file starts, so that the join
    (end -> start) falls where the 20 ms before and after it are closest in level in both channels (no bird call
    starting or ending right there). Candidates every 10 ms; the first best one wins, so the choice is deterministic."""
    k, hop = int(0.02 * AMB_RATE), int(0.01 * AMB_RATE)
    windows = []   # 20 ms energy of each channel in each 10 ms-hop window, circularly
    for start in range(0, period, hop):
        e = [0.0, 0.0]
        for i in range(start, start + k):
            j = (i % period) * 2
            e[0] += y[j] * y[j]
            e[1] += y[j + 1] * y[j + 1]
        windows.append([10 * math.log10(v / k + 1e-20) for v in e])
    count = len(windows)
    best, at = None, 0
    for w in range(count):   # join at w*hop: compare the window ending there (w-2) with the one starting there (w)
        before, after = windows[(w - 2) % count], windows[w]
        diff = max(abs(before[c] - after[c]) for c in range(2))
        if best is None or diff < best:
            best, at = diff, w * hop
    return y[at * 2:] + y[:at * 2]


def make_ambience(out_root: str, raw_dir: str, sources: dict, raw_name: str = AMB_RAW) -> None:
    raw = os.path.join(raw_dir, raw_name)
    want = sources["generations"][raw_name]["sha256"]
    if sha256(raw) != want:
        raise SystemExit("raw file %s is not the recorded generation (SHA-256 %s)" % (raw, want))
    filt = "highpass=f=%d:poles=2,lowpass=f=%d:poles=2" % (AMB_HP, AMB_LP)
    x = floats(run([FFMPEG, "-v", "error", "-i", raw, "-af", filt, "-ac", "2", "-ar", str(AMB_RATE), "-f", "f32le", "-"]))
    frames = len(x) // 2
    fade = int(AMB_XFADE * AMB_RATE)
    period = frames - fade
    y = x[:period * 2]
    for i in range(fade):   # the last `fade` frames, fading out, laid over the first ones, fading in (equal power)
        a = math.sin(0.5 * math.pi * (i + 0.5) / fade)
        b = math.cos(0.5 * math.pi * (i + 0.5) / fade)
        for c in range(2):
            y[2 * i + c] = x[2 * i + c] * a + x[2 * (period + i) + c] * b
    y = rotate_to_steady_join(y, period)
    lufs, _tp = ebur128(f32(y))
    gain = 10 ** ((AMB_LUFS - lufs) / 20)
    y = [v * gain for v in y]
    limit = 10 ** (AMB_CEILING_DB / 20)
    triple = run([FFMPEG, "-v", "error", "-f", "f32le", "-ar", str(AMB_RATE), "-ac", "2", "-i", "-", "-af",
                  "alimiter=limit=%.6f:attack=5:release=80:level=0:latency=1" % limit, "-f", "f32le", "-"],
                 f32(y * 3))
    n = period * 2 * 4
    middle = triple[n:2 * n]
    folder = os.path.join(out_root, "assets", "audio", "ambient")
    os.makedirs(folder, exist_ok=True)
    run([FFMPEG, "-v", "error", "-y", "-f", "f32le", "-ar", str(AMB_RATE), "-ac", "2", "-i", "-",
         "-c:a", "libvorbis", "-q:a", "5", "-fflags", "+bitexact", "-flags:a", "+bitexact", "-map_metadata", "-1",
         os.path.join(folder, AMB + ".ogg")], middle)


# ------------------------------------------------------------------------------------------------ measuring

def decode(path: str, channels: int, rate: int) -> list:
    return floats(run([FFMPEG, "-v", "error", "-i", path, "-ac", str(channels), "-ar", str(rate), "-f", "f32le", "-"]))


def probe(path: str) -> dict:
    out = json.loads(run(["ffprobe", "-v", "error", "-show_entries",
                          "format=format_name,duration:stream=codec_name,sample_rate,channels,bits_per_sample",
                          "-of", "json", path]))
    s, f = out["streams"][0], out["format"]
    return {"container": f["format_name"], "codec": s["codec_name"], "rate": int(s["sample_rate"]),
            "channels": int(s["channels"]), "bits": int(s.get("bits_per_sample") or 0), "seconds": float(f["duration"])}


def db(v: float) -> float:
    return 20 * math.log10(v) if v > 0 else -120.0


def seam(x: list, channels: int, rate: int) -> dict:
    """How the loop's end meets its start: the level of the first and last 20 ms, and the jump across the join
    against the file's own adjacent-sample steps (its 99.9th percentile)."""
    k = int(0.02 * rate)
    out = {"head_db": [], "tail_db": [], "jump": [], "p999_step": []}
    for c in range(channels):
        ch = x[c::channels]
        out["head_db"].append(round(db(math.sqrt(sum(v * v for v in ch[:k]) / k)), 2))
        out["tail_db"].append(round(db(math.sqrt(sum(v * v for v in ch[-k:]) / k)), 2))
        steps = sorted(abs(ch[i + 1] - ch[i]) for i in range(len(ch) - 1))
        out["jump"].append(round(abs(ch[0] - ch[-1]), 5))
        out["p999_step"].append(round(steps[int(0.999 * (len(steps) - 1))], 5))
    out["level_diff_db"] = round(max(abs(a - b) for a, b in zip(out["head_db"], out["tail_db"])), 2)
    out["ok"] = out["level_diff_db"] <= 1.0 and all(j <= s for j, s in zip(out["jump"], out["p999_step"]))
    return out


def measure(root: str) -> dict:
    """The ambience measured the way audio/spec §五 asks, and the table row it should have."""
    path = os.path.join(root, "assets", "audio", "ambient", AMB + ".ogg")
    info = probe(path)
    x = decode(path, 2, AMB_RATE)
    lufs, tp = ebur128(f32(x))
    peak = max(abs(v) for v in x)
    k_level = lufs + 0.691
    volume = round(p.REFERENCE_DB + AMB_UNDER_CHOP - (k_level - p.CHOP_HIT_LOUDNESS_DB), 1)
    row = {"path": "res://assets/audio/ambient/%s.ogg" % AMB, "volume_db": volume, "pitch_jitter": 0.0, "loop": True}
    s = seam(x, 2, AMB_RATE)
    imp = path + ".import"
    loop_on = os.path.exists(imp) and re.search(r"^loop=true$", open(imp, encoding="utf-8").read(), re.M) is not None
    report = {"file": "assets/audio/ambient/%s.ogg" % AMB, **info, "peak_dbfs": round(db(peak), 2), "true_peak_dbtp": tp,
              "clipped": sum(1 for v in x if abs(v) >= 1.0), "lufs": lufs,
              "loudness": "%.1f LUFS integrated (target %.0f ±1)" % (lufs, AMB_LUFS), "volume_db": volume,
              "under_chop_hit_db": round(k_level + volume - (p.CHOP_HIT_LOUDNESS_DB + p.REFERENCE_DB), 2),
              "seam": s, "godot_import_loop": loop_on,
              "checks": {"format": info["codec"] == "vorbis" and info["rate"] == AMB_RATE and info["channels"] == 2,
                         "duration": 1.0 <= info["seconds"] <= 60.0, "peak": tp <= -1.0,
                         "loudness": abs(lufs - AMB_LUFS) <= 1.0, "seam": s["ok"], "import_loop": loop_on}}
    return {"row": row, "file": report}


def table_problems(root: str, row: dict) -> list:
    with open(os.path.join(root, "assets", "farm", "data", "play_sfx.json"), encoding="utf-8") as f:
        table = json.load(f)["sounds"]
    problems = []
    if table.get(AMB) != row: problems.append("table row %s is %s, measured %s" % (AMB, table.get(AMB), row))
    path, volume = p.AMBIENT[AMB]
    if row["path"] != path or row["volume_db"] != volume: problems.append("play_sfx.AMBIENT differs: %s" % json.dumps(row))
    return problems


def write_report(m: dict, problems: list, out_md: str) -> None:
    r, s = m["file"], m["file"]["seam"]
    ok = all(r["checks"].values())
    lines = ["# SEN-C-812 ambience automatic check report (audio/spec §五)", "",
             "| file | seconds | rate | ch | codec | peak dBFS | true peak dBTP | loudness | volume_db | under chop_hit | loop seam | import loop | pass |",
             "|---|---|---|---|---|---|---|---|---|---|---|---|---|",
             "| %s | %.3f | %d | %d | %s | %.2f | %.1f | %s | %.1f | %.1f dB | level diff %.2f dB, jump %s vs p99.9 step %s, %s | %s | %s |" % (
                 r["file"], r["seconds"], r["rate"], r["channels"], r["codec"], r["peak_dbfs"], r["true_peak_dbtp"],
                 r["loudness"], r["volume_db"], r["under_chop_hit_db"], s["level_diff_db"], s["jump"], s["p999_step"],
                 "ok" if s["ok"] else "FAIL", r["godot_import_loop"],
                 "PASS" if ok else "FAIL " + ",".join(k for k, v in r["checks"].items() if not v)),
             "", "Table: " + ("row matches" if not problems else "; ".join(problems)), "",
             "Checks: OGG Vorbis 44 100 Hz stereo; true peak ≤ -1 dBTP; -23 ±1 LUFS; loop seam: first/last 20 ms levels",
             "within 1 dB and the join's step no larger than the file's own 99.9th-percentile adjacent step; import loop=true.", ""]
    with open(out_md, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", help="folder holding the raw ElevenLabs generation named in ambient_sfx_sources.json")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--report")
    ap.add_argument("--json")
    a = ap.parse_args()
    with open(SOURCES, encoding="utf-8") as f:
        sources = json.load(f)
    if a.report:
        m = measure(ROOT)
        problems = table_problems(ROOT, m["row"])
        write_report(m, problems, a.report)
        if a.json:
            with open(a.json, "w", encoding="utf-8") as f: json.dump(m, f, indent=1, ensure_ascii=False)
        ok = all(m["file"]["checks"].values())
        print("ambience report: %s, table problems %d -> %s" % ("PASS" if ok else "FAIL", len(problems), a.report))
        return 0 if ok and not problems else 1
    if not a.raw: ap.error("--raw is needed to build or check (the raw ElevenLabs file is not in the repository)")
    rel = os.path.join("assets", "audio", "ambient", AMB + ".ogg")
    if a.check:
        with tempfile.TemporaryDirectory() as tmp:
            make_ambience(tmp, a.raw, sources)
            with open(os.path.join(tmp, rel), "rb") as f1:
                made = f1.read()
        try:
            with open(os.path.join(ROOT, rel), "rb") as f2:
                kept = f2.read()
        except FileNotFoundError:
            kept = None
        print(("same     " if made == kept else "DIFFERS  ") + rel)
        problems = table_problems(ROOT, measure(ROOT)["row"])
        for pr in problems: print("TABLE    " + pr)
        return 0 if made == kept and not problems else 1
    make_ambience(ROOT, a.raw, sources)
    m = measure(ROOT)
    print("%s volume_db %.1f (play_sfx.AMBIENT has %.1f)" % (AMB, m["row"]["volume_db"], p.AMBIENT[AMB][1]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
