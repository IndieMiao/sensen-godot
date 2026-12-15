#!/usr/bin/env python3
"""SEN-C-813: the automatic check (audio/spec §5) of the ElevenLabs sounds a recipe ships, one line per file.

    python3 -I tools/audio/eleven_check.py [--recipe R] [--base REV] [--report F]

R defaults to tools/audio/eleven_batch2.json. With --base, each sound is also compared with the file and row it replaces
at that revision (git show): the old one's level in the game against the new one's (audio/spec §4: within 2 dB).
Needs ffmpeg (OGG). Exits 1 when a file fails a check. Per file:
  1. format: a short sound mono 16-bit 22 050 Hz WAV, a loop OGG Vorbis 44 100 Hz;
  2. length: within ±20 % of the list's (SEN-C-810), a loop a whole number of the list's lengths; at most 2 s / 4 s;
  3. peak at most -1 dBFS, no clipped sample; at most 10 ms before the onset; a short sound fading out at its end;
  4. loudness (the loudest 50 ms, K-weighted, play_sfx.loudness_db), the volume_db it works out and the table's, and the
     level in the game against chop_hit (CHOP_HIT_LOUDNESS_DB at -6 dB) beside the recipe's (and the old file's);
  5. a loop's seam: the first and last 20 ms within 1 dB, the wrap's jump no larger than the 99.9th percentile step;
  6. the row in play_sfx.json (path, a file there, `loop`, an OGG imported to loop) and no file in the folders without one;
  7. the take it came from recorded in the recipe (prompt, model, time, SHA-256).
"""
import json
import math
import os
import re
import struct
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I leaves the script's folder off the path
import play_sfx as p  # noqa: E402  (the measure, the table, the reference)

TABLE = os.path.join(p.ROOT, "assets", "farm", "data", "play_sfx.json")
SEAM_MS = 20
ONSET_DB = -50.0


def probe(path: str) -> dict:
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
                          "stream=codec_name,sample_rate,channels,bits_per_sample:format=format_name,duration", "-of",
                          "json", path], check=True, capture_output=True, text=True).stdout
    d = json.loads(out)
    s = d["streams"][0]
    return {"format": d["format"]["format_name"], "codec": s["codec_name"], "rate": int(s["sample_rate"]),
            "channels": int(s["channels"]), "bits": int(s.get("bits_per_sample") or 0),
            "duration": float(d["format"]["duration"])}


def native(path: str, rate: int) -> list:
    """The file's samples at its own rate, mono (as the game would mix a mono file), floats."""
    if path.endswith(".wav"): return p.read(path)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "s16le", "-acodec", "pcm_s16le", "-ac", "1",
                          "-ar", str(rate), "-"], check=True, capture_output=True).stdout
    return [v / 32767.0 for v in struct.unpack("<%dh" % (len(raw) // 2), raw)]


def rms_db(x: list) -> float:
    e = sum(v * v for v in x) / max(1, len(x))
    return 10 * math.log10(e) if e > 0 else -120.0


def seam(x: list, rate: int) -> tuple:
    n = int(rate * SEAM_MS / 1000)
    steps = sorted(abs(x[i + 1] - x[i]) for i in range(len(x) - 1))
    return rms_db(x[:n]), rms_db(x[-n:]), abs(x[0] - x[-1]), steps[int(len(steps) * 0.999)]


def git_show(rev: str, rel: str) -> bytes:
    r = subprocess.run(["git", "-C", p.ROOT, "show", "%s:%s" % (rev, rel)], capture_output=True)
    return r.stdout if r.returncode == 0 else b""


def old_level(rev: str, name: str, tmp: str) -> str:
    """The replaced sound's level in the game against chop_hit at `rev`, as text ('' when it had none)."""
    table = git_show(rev, "assets/farm/data/play_sfx.json")
    row = json.loads(table)["sounds"].get(name) if table else None
    if not row: return ""
    rel = row["path"].replace("res://", "", 1)
    data = git_show(rev, rel)
    if not data: return ""
    path = os.path.join(tmp, os.path.basename(rel))
    with open(path, "wb") as f:
        f.write(data)
    level = p.loudness_db(p.read_any(path)) + float(row["volume_db"]) - p.CHOP_HIT_LOUDNESS_DB - p.REFERENCE_DB
    return "%+.1f" % level


def check(name: str, s: dict, rows: dict, base: str, tmp: str) -> tuple:
    ext = "ogg" if s["loop"] else "wav"
    rel = "assets/audio/%s/%s.%s" % (s["folder"], name, ext)
    path = os.path.join(p.ROOT, rel)
    fails = []
    if not os.path.isfile(path):
        return "| %s | missing | | | | | | | | | FAIL: no file |" % rel, False
    info = probe(path)
    x = native(path, info["rate"])
    peak = max(abs(v) for v in x)
    peak_db = 20 * math.log10(peak) if peak > 0 else -120.0
    clipped = sum(1 for v in x if abs(v) >= 1.0 - 1e-9)
    onset = next(i for i, v in enumerate(x) if abs(v) >= peak * 10 ** (ONSET_DB / 20)) / info["rate"] * 1000
    # 1. format
    if s["loop"]:
        if info["format"] != "ogg" or info["codec"] != "vorbis" or info["rate"] != 44100: fails.append("format")
    elif info["codec"] != "pcm_s16le" or info["rate"] != 22050 or info["channels"] != 1 or info["bits"] != 16:
        fails.append("format")
    # 2. length
    want = s["length"]
    if s["loop"]:
        k = info["duration"] / want
        length_ok = abs(k - round(k)) < 0.02 and round(k) >= 1 and info["duration"] <= 4.0
        length_txt = "%.2f s (%d × %.2f)" % (info["duration"], round(k), want)
    else:
        length_ok = abs(info["duration"] - want) <= 0.2 * want + 1e-6 and info["duration"] <= 2.0
        length_txt = "%.3f s (list %.2f, %+.0f %%)" % (info["duration"], want, 100 * (info["duration"] / want - 1))
    if not length_ok: fails.append("length")
    # 3. peak, head, tail
    if peak_db > p.PEAK_DBFS + 0.005 or clipped: fails.append("peak")
    if onset > 10.0: fails.append("head %.0f ms" % onset)
    tail_txt = ""
    if not s["loop"]:
        tail = rms_db(x[-int(0.005 * info["rate"]):]) - peak_db
        tail_txt = "%.0f dB" % tail
        if tail > -30.0: fails.append("no fade")
    # 4. loudness and level
    loud = p.loudness_db(p.read_any(path))
    worked = p.eleven_volume(path, s["level"])
    row = rows.get(name, {})
    vol = row.get("volume_db")
    level = loud + (vol if vol is not None else worked) - p.CHOP_HIT_LOUDNESS_DB - p.REFERENCE_DB
    if vol is None or abs(float(vol) - worked) > 0.05: fails.append("volume_db %s, worked out %s" % (vol, worked))
    old = old_level(base, name, tmp) if base else ""
    if abs(level - s["level"]) > 2.0 or (old and abs(level - float(old)) > 2.0): fails.append("level")
    # 5. seam
    seam_txt = "—"
    if s["loop"]:
        head, tail_, jump, p999 = seam(x, info["rate"])
        seam_txt = "%.2f / %.2f dB (%.2f); %.4f ≤ %.4f" % (head, tail_, abs(head - tail_), jump, p999)
        if abs(head - tail_) > 1.0 or jump > p999: fails.append("seam")
    # 6. the table and the import
    if row.get("path") != "res://" + rel or bool(row.get("loop", False)) != s["loop"]: fails.append("table row")
    if s["loop"]:
        try:
            with open(path + ".import", encoding="utf-8") as f:
                if not re.search(r"^loop=true$", f.read(), re.M): fails.append("import loop")
        except FileNotFoundError:
            fails.append("no .import")
    elif not os.path.isfile(path + ".import"):
        fails.append("no .import")
    # 7. the take
    use = s.get("use", {})
    refs = [seg["take"] for seg in use.get("segments", [])] or [use.get("take", "")]
    takes = []
    for ref in refs:
        owner, t = ref.split(":") if ":" in ref else (name, ref)
        take = RECIPE["sounds"].get(owner, {}).get("takes", {}).get(t)
        if not take or not all(k in take for k in ("text", "model_id", "generated_at", "sha256")): fails.append("source " + ref)
        else: takes.append("%s%s %s" % ("" if owner == name else owner + ":", t, take["sha256"][:12]))
    fmt = "%s %s %d Hz %d ch%s" % (info["format"], info["codec"], info["rate"], info["channels"],
                                    " %d bit" % info["bits"] if info["bits"] else "")
    line = "| %s | %s | %s | %.2f dBFS, %d clipped | %.0f ms / %s | %.2f | %s / %s | %+.1f / %+d%s | %s | %s | %s |" % (
        rel, fmt, length_txt, peak_db, clipped, onset, tail_txt or "—", loud, vol, worked, level, s["level"],
        (" / old " + old) if old else "", seam_txt, ", ".join(sorted(set(takes))),
        "pass" if not fails else "FAIL: " + ", ".join(fails))
    return line, not fails


RECIPE = {}


def main() -> int:
    global RECIPE
    args = sys.argv[1:]
    recipe_path = args[args.index("--recipe") + 1] if "--recipe" in args else p.ELEVEN_RECIPE
    base = args[args.index("--base") + 1] if "--base" in args else ""
    with open(recipe_path, encoding="utf-8") as f:
        RECIPE = json.load(f)
    with open(TABLE, encoding="utf-8") as f:
        rows = json.load(f)["sounds"]
    lines = ["# %s: ElevenLabs sounds, automatic check (audio/spec §5)" % RECIPE.get("card", ""), "",
             "Level in the game against chop_hit: the loudest 50 ms K-weighted + volume_db - (%.2f) - (%.0f); the recipe's "
             "level is SEN-C-690's, which the replaced sound played at%s." % (
                 p.CHOP_HIT_LOUDNESS_DB, p.REFERENCE_DB, (", the old file's measured at " + base) if base else ""), "",
             "| file | format | length | peak | onset / tail | loudness | volume_db table / worked out | level new / recipe%s | "
             "loop seam head / tail 20 ms (diff); wrap jump ≤ 99.9 %% step | takes | result |" % (" / old" if base else ""),
             "|---|---|---|---|---|---|---|---|---|---|---|"]
    ok = True
    with tempfile.TemporaryDirectory() as tmp:
        for name, s in RECIPE["sounds"].items():
            line, good = check(name, s, rows, base, tmp)
            lines.append(line)
            ok = ok and good
    folders = sorted({s["folder"] for s in RECIPE["sounds"].values()})
    listed = {r["path"] for r in rows.values() if isinstance(r, dict)}
    for folder in folders:
        for f in sorted(os.listdir(os.path.join(p.ROOT, "assets", "audio", folder))):
            if f.endswith((".wav", ".ogg")) and "res://assets/audio/%s/%s" % (folder, f) not in listed:
                lines.append("| assets/audio/%s/%s | not in play_sfx.json | | | | | | | | | FAIL |" % (folder, f))
                ok = False
    lines += ["", "eleven_check: %d sounds, %s" % (len(RECIPE["sounds"]), "all pass" if ok else "FAILED")]
    text = "\n".join(lines) + "\n"
    sys.stdout.write(text)
    if "--report" in args:
        with open(args[args.index("--report") + 1], "w", encoding="utf-8") as f:
            f.write(text)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
