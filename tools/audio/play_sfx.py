#!/usr/bin/env python3
"""The sounds played by name through modules/audio/sfx.gd (Sfx), synthesised the way tools/audio/gather_sfx.py makes
the gathering set: sines, triangles, filtered noise and simple envelopes, fixed seeds, no recorded or third-party
material. The same script always writes the same bytes.
  - SEN-C-691 (owner SEN-C-675, sound list SEN-C-690 §2.1–2.3): the interface, farm-work and level-up sounds;
  - SEN-C-692 (the list's §2.4–2.6, SEN-C-690 D-1873): the coin heard for a pizza's tip only (SEN-C-690#19); its
    fishing, cooking and pizzeria sounds were replaced by SEN-C-813's ElevenLabs files.

    python3 -I tools/audio/play_sfx.py              # assets/audio/{ui,farm,reward}/*.wav, assets/farm/data/play_sfx.json
    python3 -I tools/audio/play_sfx.py --check      # regenerates into a temporary folder, compares with the repository
    python3 -I tools/audio/play_sfx.py --audition D # also writes to D (not shipped): the level-up's versions

SEN-C-813: the fishing, cooking and pizzeria sounds are ElevenLabs' now (audio/spec §0), made by eleven_sfx.py and
eleven_post.py; this script only writes their rows (ELEVEN), measuring the files (an OGG through ffmpeg).

Mono, 16-bit, 22 050 Hz like the gathering WAVs. The list gives each sound a level relative to `chop_hit` as it plays
now (-6 dB, SEN-C-690 §1.2: short-time loudness, not peak); play_sfx.json carries each sound's volume_db and pitch jitter
(§1.3: ±2 % interface, ±6 % repeated work, none for the melodic ones), and `loop` for the four loops.
  - C-691's sounds peak at -1 dBFS; their volume_db puts them at their level, measured as the loudest 50 ms of K-weighted
    RMS (as LUFS weighs it).
  - C-692's coin is made near its level in the file (the loudest 100 ms RMS over 80 Hz; a peak over -1 dBFS stops the
    script instead of being clipped), and its volume_db trims it to it on the same K-weighted measure. It keeps its own
    building blocks below (rounded sample counts) so the file stays byte for byte as auditioned (SEN-C-692#15, #18).
  - SEN-C-813's files peak at -1 dBFS (eleven_post.py); their volume_db puts them at their level on the same measure.
"""
import json
import math
import os
import random
import struct
import subprocess
import sys
import tempfile
import wave

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I leaves the script's folder off the path
import gather_sfx as g  # noqa: E402  (the shared helpers: tone, noise, filters, envelope, mix, place, write)

RATE = g.RATE
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
REFERENCE = os.path.join(ROOT, "assets", "audio", "gather", "chop_hit.wav")
REFERENCE_DB = -6.0   # chop_hit plays at -6 dB (gather_presentation.json common.sfx_volume_db): the list's 0 dB
# SEN-C-812 replaced chop_hit itself (ElevenLabs, matched to these to 0.1 dB), so the measure is the synthesised
# chop_hit's as it was (integration/dynamicfarm f572f7b2), kept here: its loudest 50 ms K-weighted (loudness_db) and its
# loudest 100 ms over 80 Hz (loudness). Every level below stays where it was whatever the new file measures.
CHOP_HIT_LOUDNESS_DB = -9.64   # measured -9.6397 (the same name and value as SEN-C-813#9)
CHOP_HIT_LOUDNESS_100_DB = -13.48858982273147


def tri(n: int, freq, phase: float = 0.0) -> list:
    """A triangle wave (softer than a square, warmer than a sine); `freq` a number or a function of time."""
    out, p = [], phase
    for i in range(n):
        f = freq(i / RATE) if callable(freq) else freq
        p += f / RATE
        x = p % 1.0
        out.append(4.0 * x - 1.0 if x < 0.5 else 3.0 - 4.0 * x)
    return out


def note(n: int, freq: float, attack: float, decay: float, harmonics=((1, 1.0),), triangle: float = 0.0,
         vibrato: float = 0.0) -> list:
    """A soft melodic note: sine partials (`harmonics`: (multiple, level)), a touch of triangle, an optional vibrato."""
    f = (lambda t: freq * (1.0 + vibrato * math.sin(2 * math.pi * 5.5 * max(0.0, t - 0.12)))) if vibrato else freq
    parts = [g.gain(g.tone(n, (lambda t, k=k: f(t) * k) if callable(f) else f * k), a) for k, a in harmonics]
    if triangle: parts.append(g.gain(tri(n, f), triangle))
    return g.gain(g.mix(*parts), g.envelope(n, attack, decay))


# ---------------------------------------------------------------------------------------------- 2.1 interface

def sfx_ui_tap(rng):
    """U1: a soft short tap, like a fingertip on a wooden table — a 1.2 kHz sine, 5 ms of noise on its start."""
    n = g.seconds(0.05)
    body = g.gain(g.mix(g.tone(n, 1200), g.gain(g.tone(n, 600), 0.35)), g.envelope(n, 0.001, 0.010))
    tick = g.gain(g.bandpass(g.noise(n, rng), 1000, 4000), g.envelope(n, 0.0005, 0.004))
    return g.mix(body, g.gain(tick, 0.5))


def sfx_ui_confirm(rng):
    """U2: two round notes up a fifth, C6 then G6."""
    n = g.seconds(0.16)
    first = note(n, 1046.5, 0.002, 0.045, ((1, 1.0), (2, 0.15)))
    second = g.place(note(n, 1568.0, 0.002, 0.060, ((1, 1.0), (2, 0.12))), 0.06, n)
    return g.mix(g.gain(first, 0.8), second)


def sfx_ui_error(rng):
    """U3: low, soft, two notes down (E4 then C4) on a triangle — not sharp, not an alarm."""
    n = g.seconds(0.22)
    first = g.gain(g.lowpass(tri(n, 329.6), 1800), g.envelope(n, 0.006, 0.050))
    second = g.place(g.gain(g.lowpass(tri(n, 261.6), 1600), g.envelope(n, 0.006, 0.070)), 0.10, n)
    return g.mix(g.gain(first, 0.9), second)


# ---------------------------------------------------------------------------------------------- 2.2 farm work

def sfx_farm_dig(rng):
    """F1: the spade into soil — a dull low clod and a short scatter of grit, softer than chop_hit."""
    n = g.seconds(0.22)
    clod = g.gain(g.tone(n, lambda t: 125 - 55 * min(t, 0.1) * 10), g.envelope(n, 0.003, 0.045))
    soil = g.gain(g.lowpass(g.noise(n, rng), 600), g.envelope(n, 0.002, 0.060))
    grit = g.place(g.gain(g.bandpass(g.noise(n, rng), 2000, 5000), g.envelope(n, 0.004, 0.035)), 0.015, n)
    return g.mix(g.gain(clod, 0.9), g.gain(soil, 1.3), g.gain(grit, 0.25))


def sfx_farm_sow(rng):
    """F2: a light hiss and one small tick, a seed falling into the soil."""
    n = g.seconds(0.16)
    hiss = g.bandpass(g.noise(n, rng), 2000, 6000)
    swell = [math.sin(math.pi * min(1.0, i / g.seconds(0.11))) ** 2 for i in range(n)]
    tick_n = g.seconds(0.05)
    tick = g.mix(g.gain(g.tone(tick_n, lambda t: 760 - 2000 * t), g.envelope(tick_n, 0.001, 0.012)),
                 g.gain(g.bandpass(g.noise(tick_n, rng), 1500, 4000), g.envelope(tick_n, 0.0005, 0.004)))
    return g.mix(g.gain(g.gain(hiss, swell), 0.35), g.place(tick, 0.085, n))


def _drop(rng, pitch: float) -> list:
    """One small water drop: a bubbly sine sliding up (pluck_pop's water family) and a breath of noise."""
    n = g.seconds(0.06)
    bloop = g.gain(g.tone(n, lambda t: pitch * (0.55 + 0.45 * (1 - math.exp(-t * 60)))), g.envelope(n, 0.002, 0.018))
    splash = g.gain(g.bandpass(g.noise(n, rng), 1800, 5000), g.envelope(n, 0.001, 0.006))
    return g.mix(bloop, g.gain(splash, 0.3))


def sfx_farm_water(rng):
    """F3: three little drops, 60 ms each and a beat apart, as the three splashes on the soil (no running water)."""
    n = g.seconds(0.30)
    out = [0.0] * n
    for at, pitch in ((0.0, 1400), (0.12, 1580), (0.24, 1320)):
        out = g.mix(out, g.place(_drop(rng, pitch), at, n))
    return out


def sfx_farm_well(rng):
    """F4: the pail full at the well — a deeper gulp and a little water sloshing in the pail."""
    n = g.seconds(0.35)
    gulp = g.gain(g.tone(n, lambda t: 170 + 320 * (1 - math.exp(-t * 18))), g.envelope(n, 0.004, 0.070))
    body = g.gain(g.tone(n, 95), g.envelope(n, 0.003, 0.050))
    slosh = g.lowpass(g.noise(n, rng), 1400)
    wave_ = [0.0 if i < g.seconds(0.06) else
             math.sin(math.pi * (i - g.seconds(0.06)) / (n - g.seconds(0.06))) * (0.6 + 0.4 * math.sin(2 * math.pi * 9 * i / RATE))
             for i in range(n)]
    return g.mix(g.gain(gulp, 0.9), g.gain(body, 0.5), g.gain(g.gain(slosh, wave_), 0.45))


def sfx_farm_harvest(rng):
    """F5: the crop pulled up — a 'pop' a little lower than pluck_pop, with a leafy rustle."""
    n = g.seconds(0.20)
    pop = g.gain(g.tone(n, lambda t: 700 * math.exp(-t * 22) + 170), g.envelope(n, 0.002, 0.040))
    puff = g.gain(g.lowpass(g.noise(n, rng), 1000), g.envelope(n, 0.001, 0.020))
    leaves = g.bandpass(g.noise(n, rng), 1500, 5000)
    swell = [math.sin(math.pi * i / n) ** 1.5 for i in range(n)]
    return g.mix(pop, g.gain(puff, 0.45), g.gain(g.gain(leaves, swell), 0.18))


# ---------------------------------------------------------------------------------------------- 2.3 level-up

def _arpeggio(notes, step: float, total: float, last_decay: float, harmonics, triangle: float, vibrato: float) -> list:
    n = g.seconds(total)
    out = [0.0] * n
    for i, f in enumerate(notes):
        last = i == len(notes) - 1
        m = n - g.seconds(step * i)
        voice = note(m, f, 0.004, last_decay if last else 0.11, harmonics, triangle, vibrato if last else 0.0)
        out = g.mix(out, g.place(g.gain(voice, 1.0 if last else 0.8), step * i, n))
    return out


def sfx_levelup(rng):
    """R3 (version A, the one in the game): C5-E5-G5-C6 up, 90 ms apart, the last held with a slight vibrato; sines
    with a little triangle — warm rather than a toy's beeps."""
    return _arpeggio((523.25, 659.26, 783.99, 1046.5), 0.09, 0.9, 0.26, ((1, 1.0), (2, 0.18)), 0.22, 0.006)


def levelup_b(rng):
    """R3 audition version B: the same rise on a soft bell (an octave and a slightly sharp twelfth over each note)."""
    return _arpeggio((523.25, 659.26, 783.99, 1046.5), 0.09, 0.9, 0.30, ((1, 1.0), (2.0, 0.30), (3.01, 0.10)), 0.0, 0.004)


def levelup_c(rng):
    """R3 audition version C: lower and rounder, F4-A4-C5-F5 on sine and triangle, the last note longer."""
    return _arpeggio((349.23, 440.0, 523.25, 698.46), 0.09, 0.9, 0.32, ((1, 1.0), (2, 0.10)), 0.35, 0.006)


# name: (folder, maker, level relative to chop_hit in dB (SEN-C-690 §2), pitch jitter (§1.3))
SOUNDS = {
    "sfx_ui_tap": ("ui", sfx_ui_tap, -12.0, 0.02),
    "sfx_ui_confirm": ("ui", sfx_ui_confirm, -7.0, 0.02),
    "sfx_ui_error": ("ui", sfx_ui_error, -8.0, 0.02),
    "sfx_farm_dig": ("farm", sfx_farm_dig, -4.0, 0.06),
    "sfx_farm_sow": ("farm", sfx_farm_sow, -8.0, 0.06),
    "sfx_farm_water": ("farm", sfx_farm_water, -6.0, 0.06),
    "sfx_farm_well": ("farm", sfx_farm_well, -6.0, 0.06),
    "sfx_farm_harvest": ("farm", sfx_farm_harvest, -4.0, 0.06),
    "sfx_levelup": ("reward", sfx_levelup, 2.0, 0.0),
}
## R1 (§2.3): the gathering's item_pickup as it is (-6 dB), now also where any gain lands on the bar; no jitter (melodic).
## SEN-C-812: the owner kept it, and sfx_ui_error, as they were (SEN-Q-1441: their two notes; the ElevenLabs ones had one).
KEPT = {"item_pickup": ("res://assets/audio/gather/item_pickup.wav", REFERENCE_DB, 0.0)}
# SEN-C-812 (owner SEN-C-809: every sound made with ElevenLabs; inventory SEN-C-810): the first batch, 16 of its 18
# (the owner kept sfx_ui_error and item_pickup, SEN-Q-1441), replaced under
# their old names by tools/audio/replace_sfx.py — name: (path, volume_db, pitch jitter). These rows are what that
# script measures (its --check and --report compare); build() no longer writes these files, though the synthesised
# makers above stay until the owner has kept each new one (audio/spec §零). The gathering set (chop_hit … pluck_pop) is
# new to this table (SEN-C-810 §三.1): gather_presentation.json still plays them, at the same -6 dB and ±6 %.
ELEVENLABS = {
    "sfx_ui_tap": ("res://assets/audio/ui/sfx_ui_tap.wav", -9.9, 0.02),
    "sfx_ui_confirm": ("res://assets/audio/ui/sfx_ui_confirm.wav", -13.9, 0.02),
    "sfx_farm_dig": ("res://assets/audio/farm/sfx_farm_dig.wav", -9.8, 0.06),
    "sfx_farm_sow": ("res://assets/audio/farm/sfx_farm_sow.wav", -5.7, 0.06),
    "sfx_farm_water": ("res://assets/audio/farm/sfx_farm_water.wav", -9.1, 0.06),
    "sfx_farm_well": ("res://assets/audio/farm/sfx_farm_well.wav", -11.3, 0.06),
    "sfx_farm_harvest": ("res://assets/audio/farm/sfx_farm_harvest.wav", -8.0, 0.06),
    "sfx_levelup": ("res://assets/audio/reward/sfx_levelup.wav", -3.4, 0.0),
    "sfx_coin": ("res://assets/audio/reward/sfx_coin.wav", -14.6, 0.0),
    "chop_hit": ("res://assets/audio/gather/chop_hit.wav", REFERENCE_DB, 0.06),
    "tree_crack": ("res://assets/audio/gather/tree_crack.wav", REFERENCE_DB, 0.06),
    "tree_thud": ("res://assets/audio/gather/tree_thud.wav", REFERENCE_DB, 0.06),
    "stone_hit": ("res://assets/audio/gather/stone_hit.wav", REFERENCE_DB, 0.06),
    "stone_crumble": ("res://assets/audio/gather/stone_crumble.wav", REFERENCE_DB, 0.06),
    "rustle": ("res://assets/audio/gather/rustle.wav", REFERENCE_DB, 0.06),
    "pluck_pop": ("res://assets/audio/gather/pluck_pop.wav", REFERENCE_DB, 0.06),
}
# SEN-C-729 (owner's choice SEN-Q-1182, version B), brought in by SEN-C-812: the farm's daytime ambience, an ElevenLabs
# loop made by tools/audio/ambient_sfx.py (OGG, imported to loop), 12 dB under chop_hit; that script checks the level.
AMBIENT = {"amb_farm_day_loop": ("res://assets/audio/ambient/amb_farm_day_loop.ogg", -5.3)}
# SEN-C-814: background tracks, made with ElevenLabs (SEN-C-811) and kept as they are (OGG, imported to loop); Music
# (modules/audio/music.gd) plays a set's rows <set>_01, _02… in turn on the Music bus. volume_db is what
# tools/audio/music_check.py works out for the file (it checks the two agree); a new track is a file and a line here.
# SEN-C-821 (owner's choice SEN-Q-1297): G, H and I from SEN-C-811 (attachment-9362/9363/9364) as delivered, 02–04.
MUSIC = {"bgm_farm_01": ("res://assets/audio/music/bgm_farm_01.ogg", -9.3),
         "bgm_farm_02": ("res://assets/audio/music/bgm_farm_02.ogg", -9.3),
         "bgm_farm_03": ("res://assets/audio/music/bgm_farm_03.ogg", -9.3),
         "bgm_farm_04": ("res://assets/audio/music/bgm_farm_04.ogg", -9.3)}
AUDITION = {"levelup_a": sfx_levelup, "levelup_b": levelup_b, "levelup_c": levelup_c}



# ============================================================================================== SEN-C-692: 2.4–2.6
# The coin is made near its level (finish), volume_db (build) trimming it; the building blocks are C-692's own.
PEAK_DBFS = -1.0


def seconds(n: float) -> int:
    return int(round(n * RATE))


# ---------------------------------------------------------------- building blocks (as gather_sfx.py)
def envelope(n: int, attack: float, decay: float) -> list:
    """Linear attack (s) then exponential decay with time constant `decay` (s)."""
    a = max(1, seconds(attack))
    return [(i / a) if i < a else math.exp(-(i - a) / (decay * RATE)) for i in range(n)]


def lowpass(x: list, cutoff) -> list:
    """One pole; `cutoff` (Hz) a number or a function of time (s)."""
    y, out = 0.0, []
    fixed = None if callable(cutoff) else 1.0 - math.exp(-2.0 * math.pi * cutoff / RATE)
    for i, v in enumerate(x):
        k = fixed if fixed is not None else 1.0 - math.exp(-2.0 * math.pi * cutoff(i / RATE) / RATE)
        y += k * (v - y)
        out.append(y)
    return out


def highpass(x: list, cutoff: float) -> list:
    low = lowpass(x, cutoff)
    return [a - b for a, b in zip(x, low)]


def tone(n: int, freq, phase: float = 0.0) -> list:
    """A sine; `freq` is a number or a function of time (s) for sweeps."""
    out, p = [], phase
    for i in range(n):
        f = freq(i / RATE) if callable(freq) else freq
        p += 2.0 * math.pi * f / RATE
        out.append(math.sin(p))
    return out


def mix(*parts) -> list:
    n = max(len(p) for p in parts)
    out = [0.0] * n
    for p in parts:
        for i, v in enumerate(p):
            out[i] += v
    return out


def gain(x: list, g) -> list:
    return [v * (g[i] if isinstance(g, list) else g) for i, v in enumerate(x)]


def place(x: list, at: float, total: int) -> list:
    out = [0.0] * total
    start = seconds(at)
    for i, v in enumerate(x):
        if 0 <= start + i < total:
            out[start + i] += v
    return out


def db(d: float) -> float:
    return 10 ** (d / 20)


# ---------------------------------------------------------------- small recipes shared by several sounds
def bell(n: int, f: float, decay: float, partials=((1.0, 1.0), (2.0, 0.28), (2.76, 0.14), (5.4, 0.05))) -> list:
    """A struck bell or ding: inharmonic partials, the higher ones dying sooner."""
    return mix(*(gain(tone(n, f * r), [v * a for v in envelope(n, 0.002, decay / (1.0 + 0.6 * (r - 1.0)))])
                 for r, a in partials))


def coin(rng):
    """R2, only for a pizza's tip (C-690#19): a small metal 'ting', an octave over item_pickup and shorter."""
    n = seconds(0.09)
    return mix(bell(n, 1760.0, 0.03, ((1.0, 1.0), (2.76, 0.3), (4.1, 0.12))),
               place(gain(bell(seconds(0.06), 2637.0, 0.02, ((1.0, 1.0), (2.4, 0.2))), 0.6), 0.025, n))


# name: (category, maker, loudness dB against chop_hit, pitch jitter, loop) — C-690 D-1873 §2 (attachment C-690-sfx-manifest).
# SEN-C-813 replaced the fishing, cooking and pizzeria sounds with ElevenLabs' (ELEVEN below); the coin is SEN-C-812's.
BAKED = {
    "sfx_coin": ("reward", coin, -6, 0.0, False),
}

# ============================================================================================== SEN-C-813
# The fishing, cooking and pizzeria sounds (SEN-C-810 attachment-9287 #19–#56), made with ElevenLabs (audio/spec §0):
# tools/audio/eleven_sfx.py asks for the takes in eleven_batch2.json and records them, tools/audio/eleven_post.py cuts
# the chosen ones into assets/audio/<folder>/ (short sounds WAV, loops OGG). Here each file gets its row: volume_db puts
# it at its level from the recipe (SEN-C-690's, as the synthesised sound played) against chop_hit's loudness as it was
# before SEN-C-812 replaced it (CHOP_HIT_LOUDNESS_DB, measured on the old file), so the batch keeps its levels whatever
# chop_hit becomes.
ELEVEN_RECIPE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "eleven_batch2.json")


def eleven() -> dict:
    """name -> (res:// path, level against chop_hit, pitch jitter, loop), from the recipe."""
    with open(ELEVEN_RECIPE, encoding="utf-8") as f:
        sounds = json.load(f)["sounds"]
    return {n: ("res://assets/audio/%s/%s.%s" % (s["folder"], n, "ogg" if s["loop"] else "wav"), s["level"], s["jitter"],
                s["loop"]) for n, s in sounds.items()}


def read_any(path: str) -> list:
    """A WAV as it is; an OGG decoded by ffmpeg to mono 22 050 Hz, so both are measured on the same K-weighting."""
    if not path.endswith(".ogg"): return read(path)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "s16le", "-acodec", "pcm_s16le", "-ac", "1",
                          "-ar", str(RATE), "-"], check=True, capture_output=True).stdout
    return [v / 32767.0 for v in struct.unpack("<%dh" % (len(raw) // 2), raw)]


def eleven_volume(path: str, level: float) -> float:
    return round(REFERENCE_DB + level - (loudness_db(read_any(path)) - CHOP_HIT_LOUDNESS_DB), 1)


def loudness(x: list) -> float:
    """Short-time loudness: the loudest 100 ms RMS (10 ms hops) after an 80 Hz high-pass, in dB of full scale."""
    y = highpass(x, 80.0)
    w = seconds(0.1)
    hop = seconds(0.01)
    sq = [v * v for v in y]
    best = 0.0
    if len(sq) <= w:
        best = sum(sq) / w   # shorter than the window: its energy over 100 ms, as the ear sums a click
    else:
        acc = sum(sq[:w])
        best = acc
        for start in range(hop, len(sq) - w + 1, hop):
            acc = sum(sq[start:start + w])
            best = max(best, acc)
        best /= w
    return 10.0 * math.log10(max(best, 1e-12))


def finish(name: str, x: list, level: float, loop: bool, reference: float) -> list:
    """Scaled so its loudness is `level` dB from chop_hit's; non-loops get gather_sfx's 10 ms fade at the end."""
    if not loop:
        fade = seconds(0.01)
        x = [v * min(1.0, (len(x) - 1 - i) / fade) for i, v in enumerate(x)]
    scale = db(reference + level - loudness(x))
    x = [v * scale for v in x]
    peak = max(abs(v) for v in x)
    if peak > db(PEAK_DBFS) + 1e-9:
        sys.exit("%s: at %+.0f dB its peak would be %.2f dBFS, over %.0f" % (name, level, 20 * math.log10(peak), PEAK_DBFS))
    return x


def pcm(x: list) -> bytes:
    return b"".join(struct.pack("<h", max(-32767, min(32767, int(round(v * 32767))))) for v in x)


def write_baked(path: str, x: list) -> None:
    """A finished sound as it is (no fade or peak scaling: gather_sfx.write's would break a loop's seam)."""
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm(x))


def read(path: str) -> list:
    with wave.open(path, "rb") as w:
        raw = w.readframes(w.getnframes())
    return [v / 32767.0 for v in struct.unpack("<%dh" % (len(raw) // 2), raw)]


def biquad(x: list, b: tuple, a: tuple) -> list:
    b0, b1, b2 = (v / a[0] for v in b)
    a1, a2 = a[1] / a[0], a[2] / a[0]
    out, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    for v in x:
        y = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, y
        out.append(y)
    return out


def k_weight(x: list) -> list:
    """LUFS' K-weighting (ITU-R BS.1770: a +4 dB shelf above ~1.5 kHz, a high-pass at 38 Hz), designed at this rate."""
    w = 2 * math.pi * 1500 / RATE
    big, alpha = 10 ** (4.0 / 40), math.sin(w) / (2 * (1 / math.sqrt(2)))
    root, c = 2 * math.sqrt(big) * alpha, math.cos(w)
    x = biquad(x, (big * ((big + 1) + (big - 1) * c + root), -2 * big * ((big - 1) + (big + 1) * c),
                   big * ((big + 1) + (big - 1) * c - root)),
               ((big + 1) - (big - 1) * c + root, 2 * ((big - 1) - (big + 1) * c), (big + 1) - (big - 1) * c - root))
    w = 2 * math.pi * 38 / RATE
    alpha, c = math.sin(w) / (2 * 0.5), math.cos(w)
    return biquad(x, ((1 + c) / 2, -(1 + c), (1 + c) / 2), (1 + alpha, -2 * c, 1 - alpha))


def loudness_db(x: list) -> float:
    """The loudest 50 ms window's K-weighted RMS, in dB (a short sound's short-time loudness, LUFS' weighting)."""
    x = k_weight(x)
    win, hop = g.seconds(0.05), g.seconds(0.005)
    best = 0.0
    for start in range(0, max(1, len(x) - win + 1), hop):
        part = x[start:start + win]
        best = max(best, sum(v * v for v in part) / max(1, len(part)))
    return 10 * math.log10(best) if best > 0 else -120.0


def build(out_root: str) -> dict:
    """Writes every WAV under out_root/assets/audio/... and returns play_sfx.json's content."""
    ref = CHOP_HIT_LOUDNESS_DB
    table = {}
    for i, (name, (folder, make, level, jitter)) in enumerate(SOUNDS.items()):
        if name in ELEVENLABS:
            table[name] = elevenlabs_row(name)
            continue
        folder_path = os.path.join(out_root, "assets", "audio", folder)
        os.makedirs(folder_path, exist_ok=True)
        path = os.path.join(folder_path, name + ".wav")
        g.write(path, make(random.Random(691_000 + i)))
        volume = REFERENCE_DB + level - (loudness_db(read(path)) - ref)
        table[name] = {"path": "res://assets/audio/%s/%s.wav" % (folder, name), "volume_db": round(volume, 1),
                       "pitch_jitter": jitter}
    for name, (path, volume, jitter) in KEPT.items():
        table[name] = {"path": path, "volume_db": volume, "pitch_jitter": jitter}
    for name, (path, volume) in MUSIC.items():
        table[name] = {"path": path, "volume_db": volume, "pitch_jitter": 0.0, "loop": True, "music": True}
    for name, (path, level, jitter, loop) in eleven().items():   # SEN-C-813: the files as eleven_post.py left them
        row = {"path": path, "volume_db": eleven_volume(os.path.join(ROOT, path.replace("res://", "", 1)), level),
               "pitch_jitter": jitter}
        if loop: row["loop"] = True
        table[name] = row
    for name, (folder, x) in render_baked().items():
        if name in ELEVENLABS:
            table[name] = elevenlabs_row(name)
            continue
        level, jitter, loop = BAKED[name][2:]
        folder_path = os.path.join(out_root, "assets", "audio", folder)
        os.makedirs(folder_path, exist_ok=True)
        path = os.path.join(folder_path, name + ".wav")
        write_baked(path, x)
        volume = REFERENCE_DB + level - (loudness_db(read(path)) - ref)   # trimmed on the same measure as C-691's
        row = {"path": "res://assets/audio/%s/%s.wav" % (folder, name), "volume_db": round(volume, 1), "pitch_jitter": jitter}
        if loop: row["loop"] = True
        table[name] = row
    for name in ELEVENLABS:
        if name not in table: table[name] = elevenlabs_row(name)
    for name, (path, volume) in AMBIENT.items():
        table[name] = {"path": path, "volume_db": volume, "pitch_jitter": 0.0, "loop": True}
    return {"source": "tools/audio/play_sfx.py (SEN-C-691, SEN-C-692, SEN-C-814, SEN-C-812, SEN-C-813); levels relative to chop_hit at -6 dB, SEN-C-690 §2",
            "sounds": table}


def elevenlabs_row(name: str) -> dict:
    path, volume, jitter = ELEVENLABS[name]
    return {"path": path, "volume_db": volume, "pitch_jitter": jitter}


def render_baked() -> dict:
    """C-692's coin, finished at its level: name -> (folder, samples)."""
    reference = CHOP_HIT_LOUDNESS_100_DB
    return {name: (folder, finish(name, make(random.Random(692_000 + i)), level, loop, reference))
            for i, (name, (folder, make, level, jitter, loop)) in enumerate(BAKED.items())}


def write_table(out_root: str, table: dict) -> str:
    path = os.path.join(out_root, "assets", "farm", "data", "play_sfx.json")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(table, f, indent=1, ensure_ascii=False)
        f.write("\n")
    return path


def check() -> int:
    """Regenerates into a temporary folder and compares every byte with the repository's files."""
    with tempfile.TemporaryDirectory() as tmp:
        write_table(tmp, build(tmp))
        bad = []
        files = [os.path.join("assets", "audio", f, n + ".wav") for n, (f, *_rest) in list(SOUNDS.items()) + list(BAKED.items())
                 if n not in ELEVENLABS]   # those are replace_sfx.py's (its --check)
        files.append(os.path.join("assets", "farm", "data", "play_sfx.json"))
        for rel in files:
            with open(os.path.join(tmp, rel), "rb") as a:
                made = a.read()
            try:
                with open(os.path.join(ROOT, rel), "rb") as b:
                    kept = b.read()
            except FileNotFoundError:
                kept = None
            print(("same     " if made == kept else "DIFFERS  ") + rel)
            if made != kept: bad.append(rel)
    print("play_sfx check: %d files, %d differ" % (len(files), len(bad)))
    return 1 if bad else 0


def main() -> int:
    args = sys.argv[1:]
    if args[:1] == ["--check"]: return check()
    table = build(ROOT)
    print(write_table(ROOT, table))
    for name, row in table["sounds"].items(): print("%-20s %6.1f dB  ±%d%%" % (name, row["volume_db"], round(row["pitch_jitter"] * 100)))
    if args[:1] == ["--audition"] and len(args) > 1:
        os.makedirs(args[1], exist_ok=True)
        for i, (name, make) in enumerate(AUDITION.items()):
            g.write(os.path.join(args[1], name + ".wav"), make(random.Random(691_100 + i)))
            print(os.path.join(args[1], name + ".wav"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
