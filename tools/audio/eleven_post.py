#!/usr/bin/env python3
"""SEN-C-813 (audio/spec §0, §2, §4): turns the chosen ElevenLabs takes into the files the game ships — post-processing
only: cut, place, fade, a resample's change of pitch where the recipe asks for one, normalise and convert. Nothing is
synthesised here.

    python3 -I tools/audio/eleven_post.py RECIPE WORK            # writes assets/audio/<folder>/<name>.wav / .ogg
    python3 -I tools/audio/eleven_post.py RECIPE WORK --out D    # the same files under D instead (a check, an audition)
    python3 -I tools/audio/eleven_post.py RECIPE WORK --only N   # one sound

WORK holds raw/<name>__<take>.wav as eleven_sfx.py saved them; each take's SHA-256 in the recipe is checked before it is
used, so the same recipe and takes always give the same files. A sound's `use` in the recipe:
  - {"take": "a", "start": s, "length": s}: that stretch of the take;
  - {"segments": [{"take": "a", "start", "length", "at", "gain_db", "rate", "fade_in", "fade_out"}, ...], "length": s}:
    stretches placed at `at` (s) and mixed — a take of another sound written "sfx_x:a"; `rate` < 1 plays a stretch slower
    and lower (a resample, as a pitch_scale would in the game); each stretch is levelled to its own peak before gain_db;
  - {"take": "a", "start": s, "length": s, "seam": s} for a loop: `seam` s past the end cross-faded into the head.
Short sounds: mono, 16-bit, 22 050 Hz WAV, at most 2 ms before the onset, a fade at the end, peak -1 dBFS. Loops: mono
OGG Vorbis 44 100 Hz (ffmpeg's libvorbis, q5), peak LOOP_PEAK_DBFS before encoding so the decoded file stays under -1.
"""
import hashlib
import json
import math
import os
import struct
import subprocess
import sys
import tempfile
import wave

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
RAW_RATE = 44100
RATE = 22050
PEAK_DBFS = -1.0
LOOP_PEAK_DBFS = -1.5
ONSET_DB = -50.0      # below the peak: what counts as silence before the onset
PRE_ROLL = 0.002      # kept before the onset (audio/spec §4: at most 10 ms of silence at the head)
FIR_TAPS = 95         # the half-band low-pass before dropping every other sample (22 050 Hz)


def db(d: float) -> float:
    return 10 ** (d / 20)


def read_take(work: str, ref: str, sha: str) -> list:
    """A raw take as mono floats at 44 100 Hz (the channels averaged), after checking its SHA-256."""
    path = os.path.join(work, "raw", ref.replace(":", "__") + ".wav")
    with open(path, "rb") as f:
        data = f.read()
    if hashlib.sha256(data).hexdigest() != sha:
        sys.exit("%s: SHA-256 is not the recipe's %s" % (path, sha))
    with wave.open(path, "rb") as w:
        assert w.getframerate() == RAW_RATE and w.getsampwidth() == 2, path
        ch, raw = w.getnchannels(), w.readframes(w.getnframes())
    v = struct.unpack("<%dh" % (len(raw) // 2), raw)
    return [sum(v[i:i + ch]) / (ch * 32768.0) for i in range(0, len(v), ch)]


def cut(x: list, start: float, length: float, rate: float = 1.0) -> list:
    """`length` s of output from `start` s; rate < 1 reads the source slower (lower), linearly interpolated."""
    n = int(round(length * RAW_RATE))
    s0 = start * RAW_RATE
    out = []
    for i in range(n):
        p = s0 + i * rate
        j = int(p)
        if j + 1 >= len(x): break
        f = p - j
        out.append(x[j] * (1 - f) + x[j + 1] * f)
    return out


def fade(x: list, fade_in: float, fade_out: float) -> list:
    """Raised-cosine fades at the head and tail (s)."""
    a, b, n = int(fade_in * RAW_RATE), int(fade_out * RAW_RATE), len(x)
    out = x[:]
    for i in range(min(a, n)):
        out[i] *= 0.5 - 0.5 * math.cos(math.pi * i / a)
    for i in range(min(b, n)):
        out[n - 1 - i] *= 0.5 - 0.5 * math.cos(math.pi * i / b)
    return out


def peak(x: list) -> float:
    return max((abs(v) for v in x), default=0.0)


def scale(x: list, g: float) -> list:
    return [v * g for v in x]


def from_onset(x: list) -> list:
    """Drops what comes before the first sample within ONSET_DB of the peak, keeping PRE_ROLL."""
    p = peak(x)
    if p == 0: return x
    first = next(i for i, v in enumerate(x) if abs(v) >= p * db(ONSET_DB))
    return x[max(0, first - int(PRE_ROLL * RAW_RATE)):]


def halfband() -> list:
    """A windowed-sinc (Blackman) low-pass at 10.5 kHz, unity gain, for 44 100 → 22 050 Hz."""
    m, fc = FIR_TAPS - 1, 10500.0 / RAW_RATE
    h = []
    for i in range(FIR_TAPS):
        k = i - m / 2
        sinc = 2 * fc if k == 0 else math.sin(2 * math.pi * fc * k) / (math.pi * k)
        h.append(sinc * (0.42 - 0.5 * math.cos(2 * math.pi * i / m) + 0.08 * math.cos(4 * math.pi * i / m)))
    total = sum(h)
    return [v / total for v in h]


def decimate(x: list) -> list:
    h, half = halfband(), FIR_TAPS // 2
    n = len(x)
    out = []
    for c in range(0, n, 2):
        acc = 0.0
        for k, hk in enumerate(h):
            j = c + half - k
            if 0 <= j < n: acc += hk * x[j]
        out.append(acc)
    return out


def pcm16(x: list) -> bytes:
    return b"".join(struct.pack("<h", max(-32767, min(32767, int(round(v * 32767))))) for v in x)


def write_wav(path: str, x: list, rate: int) -> None:
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(pcm16(x))


def write_ogg(path: str, x: list) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, "loop.wav")
        write_wav(src, x, RAW_RATE)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", src, "-map_metadata", "-1", "-fflags", "+bitexact",
                        "-c:a", "libvorbis", "-q:a", "5", "-ar", str(RAW_RATE), "-ac", "1", path], check=True)


def loop_seam(x: list, n: int, seam: int) -> list:
    """`x` (n + seam long) as a loop of n samples: the seam past n cross-faded (equal power) into the head."""
    assert len(x) >= n + seam, "a loop needs its seam's length past the end"
    out = x[:n]
    for i in range(seam):
        k = i / seam
        out[i] = x[i] * math.sin(0.5 * math.pi * k) + x[n + i] * math.cos(0.5 * math.pi * k)
    return out


def render(name: str, sound: dict, recipe: dict, work: str) -> tuple:
    """(samples, rate, extension) of one sound, normalised."""
    use = sound["use"]
    takes = {}

    def take(ref: str) -> list:
        full = ref if ":" in ref else name + ":" + ref
        if full not in takes:
            owner, t = full.split(":")
            takes[full] = read_take(work, full, recipe["sounds"][owner]["takes"][t]["sha256"])
        return takes[full]

    if sound.get("loop"):
        n, seam = int(round(use["length"] * RAW_RATE)), int(round(use["seam"] * RAW_RATE))
        x = loop_seam(cut(take(use["take"]), use["start"], use["length"] + use["seam"]), n, seam)
        return scale(x, db(LOOP_PEAK_DBFS) / peak(x)), RAW_RATE, "ogg"
    if "segments" in use:
        total = [0.0] * int(round(use["length"] * RAW_RATE))
        for seg in use["segments"]:
            part = cut(take(seg["take"]), seg["start"], seg["length"], seg.get("rate", 1.0))
            part = fade(part, seg.get("fade_in", 0.001), seg.get("fade_out", 0.005))
            part = scale(part, db(seg.get("gain_db", 0.0)) / max(peak(part), 1e-9))
            at = int(round(seg.get("at", 0.0) * RAW_RATE))
            for i, v in enumerate(part):
                if at + i < len(total): total[at + i] += v
        x = from_onset(total)
    else:
        x = from_onset(cut(take(use["take"]), use["start"], use["length"] + 0.05))
        x = x[:int(round(use["length"] * RAW_RATE))]
    length = len(x) / RAW_RATE
    x = fade(x, use.get("fade_in", 0.001), use.get("fade_out", min(0.08, max(0.01, 0.25 * length))))
    x = decimate(x)
    return scale(x, db(PEAK_DBFS) / peak(x)), RATE, "wav"


def main() -> int:
    args = sys.argv[1:]
    if len(args) < 2:
        print(__doc__)
        return 2
    with open(args[0], encoding="utf-8") as f:
        recipe = json.load(f)
    work = args[1]
    out_root = args[args.index("--out") + 1] if "--out" in args else ROOT
    only = args[args.index("--only") + 1] if "--only" in args else None
    for name, sound in recipe["sounds"].items():
        if only and name != only: continue
        x, rate, ext = render(name, sound, recipe, work)
        folder = os.path.join(out_root, "assets", "audio", sound["folder"])
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, "%s.%s" % (name, ext))
        if ext == "ogg": write_ogg(path, x)
        else: write_wav(path, x, rate)
        print("%-22s %.3f s  %s" % (name, len(x) / rate, os.path.relpath(path, out_root)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
