#!/usr/bin/env python3
"""SEN-C-812 (owner SEN-C-809, inventory SEN-C-810 attachment-9287, rules: project memory audio/spec): the first batch of
synthesised sounds — interface, farm work, rewards and gathering, 18 made, 16 kept by the owner (SEN-Q-1441) —
replaced by ElevenLabs generations under their old names, so no code changes.

    python3 -I tools/audio/replace_sfx.py --raw RAW_DIR              # writes the 18 WAVs (and the table's rows)
    python3 -I tools/audio/replace_sfx.py --raw RAW_DIR --check      # rebuilds into a temporary folder, compares bytes
    python3 -I tools/audio/replace_sfx.py --report OUT.md [--json J] # measures the repository's files (audio/spec §五)
    python3 -I tools/audio/replace_sfx.py --raw RAW_DIR --only NAME --out DIR   # one sound into DIR, for audition

The raw generations are card attachments, not in the repository; replace_sfx_sources.json records each one's prompt,
parameters, time and SHA-256 (made by elevenlabs_sfx.py) and how this script cuts it. Processing is deterministic:
FFmpeg decodes the raw file to mono 44 100 Hz with a high-pass (and, where given, a low-pass); the cut starts `start`
seconds in and lasts `seconds`, with a 1 ms fade-in and a raised-cosine fade over its last `fade` seconds; FFmpeg's swr
resamples it to 22 050 Hz; then
  - a sound played through play_sfx.json at its own volume_db ("peak"): sample peak to -1 dBFS, and volume_db chosen so
    it plays as loud as the sound it replaces did (audio/spec §四: within 2 dB; here to 0.1 dB);
  - a sound whose level is fixed outside the file ("match": the gathering set, all at gather_presentation.json's -6 dB,
    and item_pickup, also -6 dB in play_sfx.json): scaled so the file measures what the old one did, with a look-ahead
    peak limiter holding the sample peak at -1 dBFS where that level would go over it.
Loudness is play_sfx.loudness_db: the loudest 50 ms of K-weighted RMS. The old sounds' levels are kept below (OLD,
measured from the synthesised files at integration/dynamicfarm f572f7b2 before they were replaced), since chop_hit itself
is replaced and is no longer the measure: play_sfx.CHOP_HIT_LOUDNESS_DB keeps the old chop_hit's value for the rest.
Written mono, 16-bit, 22 050 Hz like the rest of the set.
"""
import argparse
import hashlib
import json
import math
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import wave

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I leaves the script's folder off the path
import play_sfx as p  # noqa: E402  (loudness_db, read, the table's rows)

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
SOURCES = os.path.join(HERE, "replace_sfx_sources.json")
FFMPEG = shutil.which("ffmpeg") or "ffmpeg"
RAW_RATE = 44100
RATE = p.RATE
PEAK_DBFS = -1.0

# The sounds replaced, as they were (SEN-C-810 attachment-9287 §二, measured at f572f7b2): name -> (folder, length s,
# loudness in the game = file's loudest 50 ms K-weighted + volume_db, pitch jitter, mode).
OLD = {
    "sfx_ui_tap": ("ui", 0.05, -27.60, 0.02, "peak"),
    "sfx_ui_confirm": ("ui", 0.16, -22.65, 0.02, "peak"),
    "sfx_farm_dig": ("farm", 0.22, -19.63, 0.06, "peak"),
    "sfx_farm_sow": ("farm", 0.16, -23.67, 0.06, "peak"),
    "sfx_farm_water": ("farm", 0.30, -21.64, 0.06, "peak"),
    "sfx_farm_well": ("farm", 0.35, -21.67, 0.06, "peak"),
    "sfx_farm_harvest": ("farm", 0.20, -19.66, 0.06, "peak"),
    "sfx_levelup": ("reward", 0.90, -13.65, 0.0, "peak"),
    "sfx_coin": ("reward", 0.09, -21.67, 0.0, "peak"),
    "chop_hit": ("gather", 0.22, -15.64, 0.06, "match"),
    "tree_crack": ("gather", 0.42, -16.16, 0.06, "match"),
    "tree_thud": ("gather", 0.55, -15.43, 0.06, "match"),
    "stone_hit": ("gather", 0.26, -16.26, 0.06, "match"),
    "stone_crumble": ("gather", 0.50, -19.17, 0.06, "match"),
    "rustle": ("gather", 0.36, -12.76, 0.06, "match"),
    "pluck_pop": ("gather", 0.16, -15.58, 0.06, "match"),
}
# sfx_ui_error and item_pickup were made too but the owner kept the old ones (SEN-Q-1441); their generations stay in the
# sources' record, not in its sounds.
FIXED_DB = -6.0   # the "match" sounds' level outside the file (gather_presentation.json common.sfx_volume_db; item_pickup's row)
GATHER_JITTER = 0.06   # gather_presentation.json common.sfx_pitch_jitter, which the gathering stage applies

# The rows these sounds have in play_sfx.json (play_sfx.py writes them from its ELEVENLABS list); --check and --report
# fail when the files measure differently. The gathering set's rows are new (SEN-C-810 §三.1: until now only
# gather_presentation.json named them); the gathering stage still plays them its own way, at the same -6 dB.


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


def db(v: float) -> float:
    return 20 * math.log10(v) if v > 0 else -120.0


def limit(x: list, ceiling: float, look_ms: float = 2.0, release_ms: float = 40.0) -> list:
    """A look-ahead peak limiter: the gain each sample needs to stay under `ceiling`, taken as the minimum over the next
    `look_ms`, reached by then and recovering with `release_ms`; deterministic, in Python."""
    n, look = len(x), max(1, int(RATE * look_ms / 1000))
    need = [min(1.0, ceiling / abs(v)) if abs(v) > ceiling else 1.0 for v in x]
    ahead = [min(need[i:i + look + 1]) for i in range(n)]
    rel = math.exp(-1.0 / (RATE * release_ms / 1000))
    g, out = 1.0, []
    for i in range(n):
        target = ahead[i]
        g = target if target < g else target + (g - target) * rel
        out.append(x[i] * g)
    return [max(-ceiling, min(ceiling, v)) for v in out]


def make(name: str, spec: dict, raw_dir: str, generations: dict) -> list:
    """The finished samples (22 050 Hz mono, -1 dBFS peak or matched level) for one sound."""
    folder, _old_len, old_game, _jitter, mode = OLD[name]
    raw = os.path.join(raw_dir, spec["raw"])
    want = generations[spec["raw"]]["sha256"]
    if sha256(raw) != want:
        raise SystemExit("raw file %s is not the recorded generation (SHA-256 %s)" % (raw, want))
    filt = "highpass=f=%d:poles=2" % spec.get("highpass", 60)
    if spec.get("lowpass"): filt += ",lowpass=f=%d:poles=2" % spec["lowpass"]
    x = floats(run([FFMPEG, "-v", "error", "-i", raw, "-af", filt, "-ac", "1", "-ar", str(RAW_RATE), "-f", "f32le", "-"]))
    a = int(round(spec["start"] * RAW_RATE))
    n = int(round(spec["seconds"] * RAW_RATE))
    x = x[a:a + n] + [0.0] * max(0, a + n - len(x))
    fin, fout = int(0.001 * RAW_RATE), int(round(spec["fade"] * RAW_RATE))
    for i in range(min(fin, n)): x[i] *= (i + 0.5) / fin
    for i in range(min(fout, n)):
        x[n - 1 - i] *= 0.5 - 0.5 * math.cos(math.pi * i / fout)
    y = floats(run([FFMPEG, "-v", "error", "-f", "f32le", "-ar", str(RAW_RATE), "-ac", "1", "-i", "-",
                    "-af", "aresample=%d:resampler=swr" % RATE, "-f", "f32le", "-"], f32(x)))
    y = y[:int(round(spec["seconds"] * RATE))]
    y[-1] = 0.0
    ceiling = 10 ** (PEAK_DBFS / 20)
    peak = max(abs(v) for v in y)
    y = [v * ceiling / peak for v in y]
    if mode == "match":
        target = old_game - FIXED_DB
        for _ in range(40):   # the limiter lowers the loudest 50 ms a little; settle on the level
            k = p.loudness_db(y)
            if abs(k - target) < 0.05: break
            g = 10 ** ((target - k) / 20)
            y = [v * g for v in y]
            if max(abs(v) for v in y) > ceiling: y = limit(y, ceiling)
    return [round(v * 32767) / 32767 for v in y]


def write(path: str, x: list) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(p.pcm(x))


def rel_path(name: str) -> str:
    return os.path.join("assets", "audio", OLD[name][0], name + ".wav")


def build(out_root: str, raw_dir: str, sources: dict, only=None) -> None:
    for name, spec in sources["sounds"].items():
        if only and name != only: continue
        write(os.path.join(out_root, rel_path(name)), make(name, spec, raw_dir, sources["generations"]))


# ------------------------------------------------------------------------------------------------ measuring

def probe(path: str) -> dict:
    out = json.loads(run(["ffprobe", "-v", "error", "-show_entries",
                          "format=format_name,duration:stream=codec_name,sample_rate,channels,bits_per_sample",
                          "-of", "json", path]))
    s, f = out["streams"][0], out["format"]
    return {"container": f["format_name"], "codec": s["codec_name"], "rate": int(s["sample_rate"]),
            "channels": int(s["channels"]), "bits": int(s.get("bits_per_sample") or 0), "seconds": float(f["duration"])}


def row_for(name: str, loud: float) -> dict:
    folder, _len, old_game, jitter, mode = OLD[name]
    volume = FIXED_DB if mode == "match" else round(old_game - loud, 1)
    return {"path": "res://assets/audio/%s/%s.wav" % (folder, name), "volume_db": volume,
            "pitch_jitter": GATHER_JITTER if mode == "match" and name != "item_pickup" else jitter}


def measure(root: str, names=None) -> dict:
    rows, report = {}, []
    for name in names or OLD:
        folder, old_len, old_game, _jitter, mode = OLD[name]
        path = os.path.join(root, rel_path(name))
        info = probe(path)
        x = p.read(path)
        peak = max(abs(v) for v in x)
        clipped = sum(1 for v in x if abs(v) >= 1.0)
        lead = next((i for i, v in enumerate(x) if abs(v) > 10 ** (-60 / 20)), len(x)) / RATE
        tail = max(abs(v) for v in x[-int(0.002 * RATE):])
        loud = p.loudness_db(x)
        row = rows[name] = row_for(name, loud)
        game = loud + row["volume_db"]
        checks = {"format": info["container"] == "wav" and info["codec"] == "pcm_s16le" and info["rate"] == RATE
                  and info["channels"] == 1 and info["bits"] == 16,
                  "duration": abs(info["seconds"] - old_len) <= 0.2 * old_len + 1e-6 and info["seconds"] <= 2.0,
                  "peak": db(peak) <= PEAK_DBFS + 0.01 and clipped == 0,
                  "lead": lead <= 0.010, "fade": tail <= 10 ** (-40 / 20),
                  "level": abs(game - old_game) <= 2.0}
        report.append({"file": rel_path(name).replace(os.sep, "/"), **info, "expected_seconds": old_len,
                       "peak_dbfs": round(db(peak), 2), "clipped": clipped, "lead_silence_ms": round(lead * 1000, 1),
                       "loudness_k50_db": round(loud, 2), "volume_db": row["volume_db"],
                       "game_db": round(game, 2), "old_game_db": old_game, "diff_db": round(game - old_game, 2),
                       "seam": "n/a (one-shot)", "checks": checks})
    return {"rows": rows, "files": report}


def table_problems(root: str, rows: dict) -> list:
    """Every measured row is the table's, every row's file exists and every file under assets/audio is in the table
    (audio/spec §五.6)."""
    with open(os.path.join(root, "assets", "farm", "data", "play_sfx.json"), encoding="utf-8") as f:
        table = json.load(f)["sounds"]
    problems = []
    for name, row in rows.items():
        if table.get(name) != row: problems.append("table row %s is %s, measured %s" % (name, table.get(name), row))
    paths = set()
    for name, row in table.items():
        rel = row["path"].replace("res://", "")
        paths.add(rel)
        if not os.path.exists(os.path.join(root, rel)): problems.append("%s: %s missing" % (name, rel))
    audio = os.path.join(root, "assets", "audio")
    for d, _subs, files in os.walk(audio):
        for fn in files:
            if fn.endswith((".wav", ".ogg")):
                rel = os.path.relpath(os.path.join(d, fn), root).replace(os.sep, "/")
                if rel not in paths: problems.append("%s is in no table row" % rel)
    want = {n: {"path": r[0], "volume_db": r[1], "pitch_jitter": r[2]} for n, r in p.ELEVENLABS.items()}
    if want != rows: problems.append("play_sfx.ELEVENLABS differs from what the files measure: %s" % json.dumps(rows))
    return problems


def write_report(m: dict, problems: list, sources: dict, out_md: str) -> None:
    lines = ["# SEN-C-812 automatic check report (audio/spec §五)", "",
             "| file | seconds (old) | rate | ch | bits | peak dBFS | clipped | lead ms | loudness K50 dB | volume_db | in game dB (old) | diff dB | loop seam | pass |",
             "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for r in m["files"]:
        ok = all(r["checks"].values())
        lines.append("| %s | %.3f (%.2f) | %d | %d | %d | %.2f | %d | %.1f | %.2f | %.1f | %.2f (%.2f) | %+.2f | %s | %s |" % (
            r["file"], r["seconds"], r["expected_seconds"], r["rate"], r["channels"], r["bits"], r["peak_dbfs"],
            r["clipped"], r["lead_silence_ms"], r["loudness_k50_db"], r["volume_db"], r["game_db"], r["old_game_db"],
            r["diff_db"], r["seam"], "PASS" if ok else "FAIL " + ",".join(k for k, v in r["checks"].items() if not v)))
    used = len(sources["generations"])
    lines += ["", "Table (assets/farm/data/play_sfx.json): " + ("every row matches, every row's file exists, every file "
                                                              "under assets/audio has a row" if not problems else "; ".join(problems)), "",
              "Checks: WAV PCM 16-bit mono 22 050 Hz; length within ±20 % of the old sound's and ≤ 2 s; sample peak",
              "≤ -1 dBFS, no clipped sample; lead silence ≤ 10 ms; last 2 ms under -40 dBFS (faded); loudness in the game",
              "(loudest 50 ms K-weighted + volume_db) within 2 dB of the old sound's. Gathering sounds play at -6 dB",
              "(gather_presentation.json), so their level is in the file. No loops in this batch.", "",
              "ElevenLabs generations: %d of %d (card cap)." % (used, sources["generation_cap"]), ""]
    with open(out_md, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", help="folder holding the raw ElevenLabs generations named in replace_sfx_sources.json")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--report")
    ap.add_argument("--json")
    ap.add_argument("--only")
    ap.add_argument("--out")
    a = ap.parse_args()
    with open(SOURCES, encoding="utf-8") as f:
        sources = json.load(f)
    if a.report:
        m = measure(ROOT)
        problems = table_problems(ROOT, m["rows"])
        write_report(m, problems, sources, a.report)
        if a.json:
            with open(a.json, "w", encoding="utf-8") as f: json.dump(m, f, indent=1, ensure_ascii=False)
        bad = [r["file"] for r in m["files"] if not all(r["checks"].values())]
        print("report: %d files, %d failing, table problems %d -> %s" % (len(m["files"]), len(bad), len(problems), a.report))
        for pr in problems: print("TABLE    " + pr)
        return 1 if bad or problems else 0
    if not a.raw: ap.error("--raw is needed to build or check (the raw ElevenLabs files are not in the repository)")
    if a.out:
        build(a.out, a.raw, sources, a.only)
        m = measure(a.out, [a.only] if a.only else [n for n in OLD if n in sources["sounds"]])
        for r in m["files"]:
            print("%-40s %.3fs peak %.2f K50 %.2f vol %.1f game %.2f (old %.2f) %s" % (
                r["file"], r["seconds"], r["peak_dbfs"], r["loudness_k50_db"], r["volume_db"], r["game_db"],
                r["old_game_db"], "" if all(r["checks"].values()) else
                "FAIL " + ",".join(k for k, v in r["checks"].items() if not v)))
        return 0
    if a.check:
        with tempfile.TemporaryDirectory() as tmp:
            build(tmp, a.raw, sources)
            bad = []
            for name in sources["sounds"]:
                rel = rel_path(name)
                with open(os.path.join(tmp, rel), "rb") as f1:
                    made = f1.read()
                try:
                    with open(os.path.join(ROOT, rel), "rb") as f2:
                        kept = f2.read()
                except FileNotFoundError:
                    kept = None
                print(("same     " if made == kept else "DIFFERS  ") + rel)
                if made != kept: bad.append(rel)
        problems = table_problems(ROOT, measure(ROOT)["rows"])
        for pr in problems: print("TABLE    " + pr)
        print("replace_sfx check: %d files, %d differ, %d table problems" % (len(sources["sounds"]), len(bad), len(problems)))
        return 1 if bad or problems else 0
    build(ROOT, a.raw, sources)
    m = measure(ROOT)
    for name, row in m["rows"].items(): print("%-18s %6.1f dB" % (name, row["volume_db"]))
    want = {n: (r["path"], r["volume_db"], r["pitch_jitter"]) for n, r in m["rows"].items()}
    print("play_sfx.ELEVENLABS should be:\n" + json.dumps(want, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
