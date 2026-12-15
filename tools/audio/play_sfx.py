#!/usr/bin/env python3
"""The sounds played by name through modules/audio/sfx.gd (Sfx), synthesised the way tools/audio/gather_sfx.py makes
the gathering set: sines, triangles, filtered noise and simple envelopes, fixed seeds, no recorded or third-party
material. The same script always writes the same bytes.
  - SEN-C-691 (owner SEN-C-675, sound list SEN-C-690 §2.1–2.3): the interface, farm-work and level-up sounds;
  - SEN-C-692 (the list's §2.4–2.6, SEN-C-690 D-1873): the fishing, cooking and pizzeria sounds, and the coin heard
    for a pizza's tip only (SEN-C-690#19).

    python3 -I tools/audio/play_sfx.py              # assets/audio/{ui,farm,reward,fish,cook,pizza}/*.wav, assets/farm/data/play_sfx.json
    python3 -I tools/audio/play_sfx.py --check      # regenerates into a temporary folder, compares with the repository
    python3 -I tools/audio/play_sfx.py --audition D # also writes to D (not shipped): the level-up's versions, K17's
                                                    # three fanfares and c692_reel.wav (C-692's sounds one after another)

Mono, 16-bit, 22 050 Hz like the gathering WAVs. The list gives each sound a level relative to `chop_hit` as it plays
now (-6 dB, SEN-C-690 §1.2: short-time loudness, not peak); play_sfx.json carries each sound's volume_db and pitch jitter
(§1.3: ±2 % interface, ±6 % repeated work, none for the melodic ones), and `loop` for the four loops.
  - C-691's sounds peak at -1 dBFS; their volume_db puts them at their level, measured as the loudest 50 ms of K-weighted
    RMS (as LUFS weighs it).
  - C-692's sounds are made near their level in the file (the loudest 100 ms RMS over 80 Hz; a peak over -1 dBFS stops
    the script instead of being clipped), and their volume_db trims them to it on the same K-weighted measure. Loops are written to wrap without a click (their
    tail cross-faded into their head) and imported with loop_mode Forward. They keep their own building blocks below
    (rounded sample counts, swept filters) so the files stay byte for byte as auditioned (SEN-C-692#15, #18).
"""
import json
import math
import os
import random
import struct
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
# Every sound here is made near its level (finish), volume_db (build) trimming it; the building blocks are C-692's own.
PEAK_DBFS = -1.0


def seconds(n: float) -> int:
    return int(round(n * RATE))


# ---------------------------------------------------------------- building blocks (as gather_sfx.py)
def envelope(n: int, attack: float, decay: float) -> list:
    """Linear attack (s) then exponential decay with time constant `decay` (s)."""
    a = max(1, seconds(attack))
    return [(i / a) if i < a else math.exp(-(i - a) / (decay * RATE)) for i in range(n)]


def swell(n: int, power: float = 1.0) -> list:
    """Up and down over the whole length (a half sine)."""
    return [math.sin(math.pi * i / max(1, n - 1)) ** power for i in range(n)]


def noise(n: int, rng: random.Random) -> list:
    return [rng.uniform(-1.0, 1.0) for _ in range(n)]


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


def bandpass(x: list, low: float, high: float) -> list:
    return lowpass(highpass(x, low), high)


def resonant(x: list, freq, q: float) -> list:
    """A two-pole band-pass (RBJ, 0 dB peak); `freq` a number or a function of time (s), for sweeps."""
    x1 = x2 = y1 = y2 = 0.0
    out = []
    for i, v in enumerate(x):
        f = freq(i / RATE) if callable(freq) else freq
        w = 2.0 * math.pi * min(f, RATE * 0.45) / RATE
        alpha = math.sin(w) / (2.0 * q)
        a0 = 1.0 + alpha
        y = (alpha * v - alpha * x2 + 2.0 * math.cos(w) * y1 - (1.0 - alpha) * y2) / a0
        x2, x1 = x1, v
        y2, y1 = y1, y
        out.append(y)
    return out


def tone(n: int, freq, phase: float = 0.0) -> list:
    """A sine; `freq` is a number or a function of time (s) for sweeps."""
    out, p = [], phase
    for i in range(n):
        f = freq(i / RATE) if callable(freq) else freq
        p += 2.0 * math.pi * f / RATE
        out.append(math.sin(p))
    return out


def triangle(n: int, freq) -> list:
    out, p = [], 0.0
    for i in range(n):
        f = freq(i / RATE) if callable(freq) else freq
        p = (p + f / RATE) % 1.0
        out.append(4.0 * abs(p - 0.5) - 1.0)
    return out


def harmonics(n: int, freq, amps: list) -> list:
    """A tone with partials at whole multiples, amplitudes `amps` (the first is the fundamental)."""
    return mix(*(gain(tone(n, (lambda t, k=k: freq(t) * k) if callable(freq) else freq * k), a)
                 for k, a in enumerate(amps, 1)))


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


def bubble(n: int, f0: float, f1: float, rise: float, decay: float) -> list:
    """A water bubble's 'plip': a sine gliding up from f0 to f1 over `rise` s (the water family, C-690 §1.1)."""
    k = math.log(f1 / f0) / rise
    return gain(tone(n, lambda t: f0 * math.exp(k * min(t, rise))), envelope(n, 0.002, decay))


def knock(n: int, rng, low: float, high: float, decay: float) -> list:
    """A dry knock: band-passed noise, very short (the wood family, as chop_hit)."""
    return gain(bandpass(noise(n, rng), low, high), envelope(n, 0.0008, decay))


def wood(n: int, f: float, decay: float) -> list:
    """A woodblock 'tok': a short sine and its odd overtone."""
    return mix(gain(tone(n, f), envelope(n, 0.001, decay)), gain(tone(n, f * 2.7), envelope(n, 0.001, decay * 0.5)))


def brass(n: int, f, bright: float = 2200.0) -> list:
    """A soft muted horn: whole partials falling off as 1/k, low-passed."""
    return lowpass(harmonics(n, f, [1.0, 0.5, 0.33, 0.22, 0.14, 0.09]), bright)


def scrape(n: int, rng, low: float, high: float, grains_per_s: float, decay: float = 0.004) -> list:
    """Something dragged over a rough surface: many tiny band-passed grains, randomly loud."""
    out = [0.0] * n
    t = 0.0
    while t < n / RATE:
        g = seconds(rng.uniform(0.003, 0.009))
        grain = gain(bandpass(noise(g, rng), low, high), envelope(g, 0.0005, decay))
        out = mix(out, place(gain(grain, rng.uniform(0.2, 1.0)), t, n))
        t += rng.expovariate(grains_per_s)
    return out


def loop_seam(x: list, n: int, fade: float) -> list:
    """`x` (longer than n) made into a loop of n samples: its tail past n cross-faded (equal power) into its head."""
    f = seconds(fade)
    assert len(x) >= n + f, "a loop needs its fade's length past the end"
    out = x[:n]
    for i in range(f):
        k = i / f
        out[i] = x[i] * math.sin(0.5 * math.pi * k) + x[n + i] * math.cos(0.5 * math.pi * k)
    return out


def periodic(period_s: float, cycles: int):
    """A slow modulation that repeats a whole number of times in a loop's period."""
    return lambda t: math.sin(2.0 * math.pi * cycles * t / period_s)


# ---------------------------------------------------------------- 2.4 fishing (P3–P7)
def fish_bite(rng):
    """P3: the float dragged under, two quick low 'plup's — urgent, sharper than a drop."""
    n = seconds(0.22)
    out = [0.0] * n
    for at, f0 in ((0.0, 210.0), (0.085, 180.0)):
        pop = bubble(seconds(0.09), f0, f0 * 2.6, 0.035, 0.028)
        thud = gain(lowpass(noise(seconds(0.05), rng), 700), envelope(seconds(0.05), 0.001, 0.012))
        out = mix(out, place(mix(pop, gain(thud, 0.5)), at, n))
    return out


def fish_lift(rng):
    """P4: the rod bends and the line goes taut ('swish', a band sweeping up) with a little splash ('shh')."""
    n = seconds(0.26)
    swish = gain(resonant(noise(n, rng), lambda t: 500 + 2600 * min(1.0, t / 0.16), 2.5), swell(n, 1.4))
    whine = gain(tone(n, lambda t: 380 + 500 * min(1.0, t / 0.18)), [v * 0.12 for v in swell(n, 2.0)])
    splash = place(gain(bandpass(noise(seconds(0.16), rng), 1400, 6000), envelope(seconds(0.16), 0.004, 0.04)), 0.06, n)
    return mix(gain(swish, 1.6), whine, gain(splash, 0.45))


def fish_reel_loop(rng):
    """P5: the reel's quick 'click-click' (12 a second) over a faint broken trickle; loops every 500 ms."""
    period = 0.5
    n = seconds(period)
    total = n + seconds(0.05)
    clicks = [0.0] * total
    for k in range(7):
        g = seconds(0.012)
        click = mix(knock(g, rng, 2200, 5200, 0.0016), gain(tone(g, 2350 + 90 * (k % 2)), envelope(g, 0.0005, 0.003)))
        clicks = mix(clicks, place(gain(click, 0.8 + 0.2 * rng.random()), k * period / 6.0, total))
    clicks = clicks[:total]
    water = bandpass(noise(total, rng), 500, 2400)
    wobble = [0.5 + 0.5 * periodic(period, 3)(i / RATE) * periodic(period, 5)(i / RATE) for i in range(total)]
    trickle = gain(water, [0.10 * w for w in wobble])
    # The clicks repeat exactly every period (the last one dies out before it); only the water needs the seam.
    return [c + w for c, w in zip(clicks[:n], loop_seam(trickle, n, 0.05))]


def fish_breach(rng):
    """P6 (hard, C-690 §3): a fish jumping clear — one big 'gloop' and the splash's scattered drops."""
    n = seconds(0.45)
    gloop = bubble(seconds(0.16), 110.0, 330.0, 0.07, 0.05)
    burst = gain(bandpass(noise(n, rng), 700, 5200), envelope(n, 0.004, 0.07))
    body = gain(lowpass(noise(n, rng), 600), envelope(n, 0.003, 0.05))
    drops = [0.0] * n
    t = 0.03
    while t < 0.42:
        f0 = rng.uniform(900, 2200)
        d = bubble(seconds(0.03), f0, f0 * rng.uniform(1.4, 2.0), 0.012, rng.uniform(0.006, 0.012))
        drops = mix(drops, place(gain(d, rng.uniform(0.15, 0.5) * (1.0 - t / 0.5)), t, n))
        t += rng.uniform(0.006, 0.03) * (1.0 + 3.0 * t)
    return mix(gain(gloop, 1.0), gain(burst, 0.55), gain(body, 0.7), drops[:n])


def fish_escape(rng):
    """P7: the line goes slack — a low plucked string 'boing' — and a small plop; a let-down, not an error."""
    n = seconds(0.35)
    # Karplus–Strong: a burst of noise round a short delay line (G2), its pitch sagging a little as it goes slack.
    period = RATE / 98.0
    buf = noise(int(period) + 2, rng)
    out = []
    pos = 0.0
    line = buf[:]
    for i in range(n):
        p = period * (1.0 + 0.06 * i / n)
        j = int(pos) % len(line)
        k = (j + 1) % len(line)
        v = 0.5 * (line[j] + line[k]) * 0.993
        line[j] = v
        out.append(v)
        pos += len(line) / p
    string = gain(lowpass(out, 1400), envelope(n, 0.001, 0.11))
    plop = place(bubble(seconds(0.09), 320.0, 760.0, 0.03, 0.025), 0.13, n)
    return mix(string, gain(plop, 0.55))


# ---------------------------------------------------------------- 2.5 cooking (K1–K17, the names cook_minigame_fx.json has)
def cook_tick(rng):
    """K1: the countdown's woodblock 'tok' (its last beat is played higher by the game)."""
    n = seconds(0.07)
    return mix(wood(n, 760.0, 0.016), gain(knock(n, rng, 900, 3200, 0.002), 0.4))


def cook_plop(rng):
    """K2: an ingredient into the soup, a soft 'plop'."""
    n = seconds(0.2)
    body = gain(tone(n, lambda t: 150 - 50 * t), envelope(n, 0.002, 0.04))
    return mix(bubble(n, 260.0, 640.0, 0.05, 0.045), gain(body, 0.6),
               gain(lowpass(noise(n, rng), 900), envelope(n, 0.001, 0.015)))


def cook_ding_high(rng):
    """K3: Perfect, a clear high ding (about E6), short tail."""
    return bell(seconds(0.22), 1318.5, 0.07)


def cook_ding_mid(rng):
    """K4: Good, the same ding a fourth lower (about B5) and a little softer (the level does that)."""
    return bell(seconds(0.2), 987.8, 0.065)


def cook_puff_low(rng):
    """K5: a decoy in the pot — a big low bubble 'blorp', a bit comic."""
    n = seconds(0.26)
    blorp = gain(tone(n, lambda t: 95 * math.exp(1.2 * min(t, 0.16) / 0.16) * (1.0 + 0.05 * math.sin(t * 2 * math.pi * 18))),
                 envelope(n, 0.01, 0.07))
    puff = gain(lowpass(noise(n, rng), 500), envelope(n, 0.004, 0.05))
    return mix(blorp, gain(puff, 0.6), gain(tone(n, lambda t: 190 * math.exp(1.2 * min(t, 0.16) / 0.16)), [v * 0.3 for v in envelope(n, 0.01, 0.05)]))


def cook_flame_loop(rng):
    """K6: the gas flame's low 'whoooo', rising and falling a little; loops every 1000 ms."""
    period = 1.0
    n = seconds(period)
    total = n + seconds(0.2)
    roar = lowpass(bandpass(noise(total, rng), 90, 1400), 700)
    breath = [0.75 + 0.15 * periodic(period, 1)(i / RATE) + 0.1 * periodic(period, 3)(i / RATE) for i in range(total)]
    return loop_seam(gain(roar, breath), n, 0.2)


def cook_sizzle_loop(rng):
    """K7 (hard, C-690 §3): oil frying, a steady fine sizzle — a soft hiss full of tiny pops; loops every 800 ms."""
    period = 0.8
    n = seconds(period)
    total = n + seconds(0.15)
    hiss = gain(bandpass(noise(total, rng), 2600, 7500), 0.22)
    pops = [0.0] * total
    t = 0.0
    while t < total / RATE:
        g = seconds(rng.uniform(0.0015, 0.004))
        grain = gain(highpass(noise(g, rng), 2000), envelope(g, 0.0002, 0.0008))
        pops = mix(pops, place(gain(grain, rng.uniform(0.15, 1.0) ** 2), t, total))
        t += rng.expovariate(380.0)
    return loop_seam(mix(hiss, pops[:total]), n, 0.15)


def cook_crackle(rng):
    """K8: a flare coming — a few fine 'crack-pop's."""
    n = seconds(0.5)
    out = [0.0] * n
    t = 0.0
    while t < 0.44:
        g = seconds(rng.uniform(0.008, 0.02))
        pop = mix(knock(g, rng, 1500, 5200, rng.uniform(0.002, 0.005)),
                  gain(tone(g, rng.uniform(1800, 3200)), envelope(g, 0.0005, 0.003)))
        out = mix(out, place(gain(pop, rng.uniform(0.4, 1.0)), t, n))
        t += rng.uniform(0.03, 0.09)
    return out


def cook_whoosh(rng):
    """K9: the flare — a short 'whoomp' of flame shooting up."""
    n = seconds(0.4)
    roar = lowpass(noise(n, rng), lambda t: 300 + 2600 * math.exp(-((t - 0.06) / 0.07) ** 2))
    rumble = gain(lowpass(noise(n, rng), 160), 1.6)
    return gain(mix(roar, rumble), envelope(n, 0.018, 0.11))


def cook_pour(rng):
    """K10 (hard, C-690 §3): a ladle of broth poured in — 'splosh' of many bubbles, then a short sizzle."""
    n = seconds(0.45)
    pour = gain(bandpass(noise(n, rng), 350, 2200), [math.sin(math.pi * min(1.0, i / seconds(0.26))) ** 0.7 if i < seconds(0.26) else 0.0 for i in range(n)])
    bubbles = [0.0] * n
    t = 0.0
    while t < 0.26:
        f0 = rng.uniform(380, 1100)
        b = bubble(seconds(0.03), f0, f0 * rng.uniform(1.5, 2.2), 0.015, 0.009)
        bubbles = mix(bubbles, place(gain(b, rng.uniform(0.2, 0.6)), t, n))
        t += rng.uniform(0.004, 0.016)
    sizzle_n = seconds(0.22)
    sizzle = place(gain(bandpass(noise(sizzle_n, rng), 2600, 7000), [v * 0.35 for v in swell(sizzle_n, 0.8)]), 0.22, n)
    return mix(gain(pour, 0.7), bubbles[:n], sizzle)


def cook_knob(rng):
    """K11: the heat knob's 'click', plastic and a little metal."""
    n = seconds(0.06)
    first = mix(knock(seconds(0.03), rng, 1800, 5000, 0.003), gain(tone(seconds(0.03), 3150), envelope(seconds(0.03), 0.0005, 0.007)))
    second = place(knock(seconds(0.03), rng, 1200, 3600, 0.004), 0.018, n)
    return mix(place(first, 0.0, n), gain(second, 0.6))


def cook_metronome(rng):
    """K12: the metronome's light wood 'tik', higher and drier than K1."""
    n = seconds(0.05)
    return mix(wood(n, 1250.0, 0.008), gain(knock(n, rng, 1500, 4500, 0.0012), 0.5))


def cook_chop(rng):
    """K13: a knife through a vegetable onto the board — crisp, the wood family."""
    n = seconds(0.09)
    crisp = gain(bandpass(noise(n, rng), 2200, 6500), envelope(n, 0.0008, 0.018))
    board = gain(tone(n, lambda t: 240 - 80 * t), envelope(n, 0.001, 0.03))
    return mix(gain(crisp, 1.2), gain(board, 0.8), gain(knock(n, rng, 600, 2400, 0.006), 0.6))


def cook_thud(rng):
    """K14: a slip — the knife hits the bare board, a dull 'thunk' with no crunch."""
    n = seconds(0.14)
    body = gain(tone(n, lambda t: 125 - 45 * t / 0.14), envelope(n, 0.001, 0.045))
    return mix(body, gain(lowpass(noise(n, rng), 650), envelope(n, 0.001, 0.016)))


def plate_tap(rng, n: int) -> list:
    """A china plate set down on the table: a light, clipped 'tink-tok'."""
    ring = mix(*(gain(tone(n, f), [v * a for v in envelope(n, 0.001, d)])
                 for f, a, d in ((2140, 0.45, 0.035), (3390, 0.25, 0.022), (5050, 0.12, 0.014))))
    body = gain(tone(n, 310), envelope(n, 0.001, 0.02))
    return mix(ring, gain(body, 0.5), gain(knock(n, rng, 1200, 4000, 0.002), 0.5))


def cook_plate(rng):
    """K15: the reveal, Normal — the plate settles."""
    return plate_tap(rng, seconds(0.2))


def cook_chime(rng):
    """K16: the reveal, Good — the plate and two little bells rising."""
    n = seconds(0.45)
    a = place(bell(seconds(0.3), 784.0, 0.09), 0.09, n)
    b = place(bell(seconds(0.3), 1046.5, 0.11), 0.2, n)
    return mix(place(plate_tap(rng, seconds(0.2)), 0.0, n), gain(a, 0.8), gain(b, 0.9))


def fanfare_notes(n: int, notes, voice) -> list:
    """Notes (start s, frequency, length s) in `voice(length samples, frequency)`, the last one held."""
    out = [0.0] * n
    for at, f, length in notes:
        out = mix(out, place(voice(seconds(length), f), at, n))
    return out[:n]


def horn_note(m: int, f: float) -> list:
    vib = lambda t: f * (1.0 + 0.006 * math.sin(2 * math.pi * 5.5 * t) * min(1.0, t / 0.25))
    env = [min(1.0, i / seconds(0.018)) * (math.exp(-(i - seconds(0.06)) / (0.35 * RATE)) if i > seconds(0.06) else 1.0) for i in range(m)]
    tail = seconds(0.06)
    env = [e * min(1.0, (m - i) / tail) for i, e in enumerate(env)]
    return gain(brass(m, vib, 2600), env)


def cook_fanfare(rng):
    """K17 (the owner hears it, C-690 §3): the reveal, Perfect — the plate and a short horn-like G5-C6-E6, the last held."""
    n = seconds(1.0)
    horn = fanfare_notes(n, ((0.1, 784.0, 0.16), (0.24, 1046.5, 0.16), (0.38, 1318.5, 0.6)), horn_note)
    return mix(place(plate_tap(rng, seconds(0.2)), 0.0, n), gain(horn, 0.9))


def fanfare_bells(rng):
    """K17 alternative B: the same three notes on soft bells (marimba-like), no horn."""
    n = seconds(1.0)
    notes = fanfare_notes(n, ((0.1, 784.0, 0.3), (0.24, 1046.5, 0.3), (0.38, 1318.5, 0.6)),
                          lambda m, f: bell(m, f, 0.18 if m > seconds(0.4) else 0.1, ((1.0, 1.0), (3.0, 0.12), (4.0, 0.05))))
    return mix(place(plate_tap(rng, seconds(0.2)), 0.0, n), notes)


def fanfare_soft(rng):
    """K17 alternative C: a sine-and-triangle chord swelling up, no attack at all."""
    n = seconds(1.0)
    def voice(m, f):
        return gain(mix(tone(m, f), gain(triangle(m, f * 2.0), 0.15)), [min(1.0, i / seconds(0.03)) * math.exp(-max(0, i - seconds(0.05)) / (0.3 * RATE)) for i in range(m)])
    notes = fanfare_notes(n, ((0.1, 784.0, 0.2), (0.24, 1046.5, 0.2), (0.38, 1318.5, 0.6)), voice)
    return mix(place(plate_tap(rng, seconds(0.2)), 0.0, n), notes)


# ---------------------------------------------------------------- 2.6 the pizzeria (Z1–Z20 but Z3, Z4; Z17 is K15–K17)
def shop_bell(n: int) -> list:
    """One strike of the shop door's brass bell."""
    return bell(n, 1480.0, 0.16, ((1.0, 1.0), (2.32, 0.4), (3.9, 0.2), (5.6, 0.08)))


def pizza_bell(rng):
    """Z1: a customer comes in — the door bell, 'ding-a-ling' twice."""
    n = seconds(0.5)
    return mix(place(shop_bell(seconds(0.4)), 0.0, n), gain(place(shop_bell(seconds(0.38)), 0.11, n), 0.75))


def pizza_dough(rng):
    """Z2: the ball of dough onto the board, a soft 'pfump' with a dusting of flour."""
    n = seconds(0.18)
    body = gain(tone(n, lambda t: 115 - 40 * t), envelope(n, 0.003, 0.035))
    puff = gain(lowpass(noise(n, rng), 450), envelope(n, 0.002, 0.03))
    flour = gain(bandpass(noise(n, rng), 3000, 7000), envelope(n, 0.01, 0.04))
    return mix(body, gain(puff, 0.9), gain(flour, 0.12))


def pizza_cheese(rng):
    """Z5: cheese sprinkled — a fine 'shhk' like a handful of crumbs."""
    n = seconds(0.3)
    grains = scrape(n, rng, 2800, 7500, 260.0, 0.002)
    return gain(grains, swell(n, 0.6))


def pizza_topping(rng):
    """Z6: one topping down on the pizza, a small 'pat'."""
    n = seconds(0.08)
    return mix(knock(n, rng, 900, 3200, 0.004), gain(tone(n, 260), envelope(n, 0.001, 0.014)))


def pizza_trash(rng):
    """Z7: into the bin — a hollow 'thunk' and a little paper rustle."""
    n = seconds(0.3)
    thunk = gain(tone(n, lambda t: 140 - 60 * t), envelope(n, 0.002, 0.05))
    hollow = gain(resonant(noise(n, rng), 320, 6.0), envelope(n, 0.002, 0.06))
    paper = gain(bandpass(noise(n, rng), 2200, 6000), [v * 0.12 for v in swell(n, 1.0)])
    return mix(thunk, gain(hollow, 1.5), paper)


def pizza_oven_in(rng):
    """Z8: the peel slides in over the stone ('shhhrk') and the fire answers ('whuh')."""
    n = seconds(0.35)
    drag = gain(scrape(seconds(0.26), rng, 1200, 4200, 700.0, 0.003), swell(seconds(0.26), 0.7))
    whuh_n = seconds(0.14)
    whuh = gain(lowpass(noise(whuh_n, rng), 500), swell(whuh_n, 1.0))
    return mix(place(drag, 0.0, n), gain(place(whuh, 0.21, n), 0.9))


def pizza_oven_loop(rng):
    """Z9: the wood oven's low crackle and roar while the pizza bakes; loops every 1200 ms."""
    period = 1.2
    n = seconds(period)
    total = n + seconds(0.2)
    roar = lowpass(bandpass(noise(total, rng), 60, 900), 420)
    breath = [0.7 + 0.2 * periodic(period, 2)(i / RATE) + 0.1 * periodic(period, 5)(i / RATE) for i in range(total)]
    pops = [0.0] * total
    t = 0.05
    while t < period - 0.05:
        g = seconds(rng.uniform(0.006, 0.016))
        pops = mix(pops, place(gain(knock(g, rng, 1200, 4200, 0.002), rng.uniform(0.2, 0.55)), t, total))
        t += rng.uniform(0.07, 0.26)
    return [a + b for a, b in zip(loop_seam(gain(roar, breath), n, 0.2), pops[:n])]


def pizza_flare(rng):
    """Z10 (C-483's missing flare): a 'whoomp' as the fire flares, 1.6 s of licking flame ('whuh-whuh') and 300 ms dying
    back — 2 s, as the flare lasts (pizza.oven). The head is 4 dB over the rest (C-690: -2 / -6)."""
    n = seconds(2.0)
    head = cook_whoosh(rng)
    body_n = seconds(1.9)
    licks = lowpass(bandpass(noise(body_n, rng), 70, 1600), lambda t: 650 + 250 * math.sin(2 * math.pi * 3.2 * t))
    shape = [min(1.0, i / seconds(0.15)) * (0.75 + 0.25 * math.sin(2 * math.pi * 3.6 * i / RATE)) *
             (1.0 if i < seconds(1.55) else max(0.0, 1.0 - (i - seconds(1.55)) / seconds(0.3))) for i in range(body_n)]
    return mix(place(head, 0.0, n), gain(place(gain(licks, shape), 0.1, n), 0.55))


def pizza_shift(rng):
    """Z11: the fire moving to the other side — a short 'whoosh' sweeping down (the move, in mono, as a falling pitch)."""
    n = seconds(0.4)
    return gain(resonant(noise(n, rng), lambda t: 1800 * math.exp(-t / 0.18) + 420, 2.2), [v * 1.6 for v in swell(n, 1.2)])


def pizza_oven_out(rng):
    """Z12: the peel drawn back out, a shorter scrape."""
    n = seconds(0.22)
    return gain(scrape(n, rng, 1200, 4200, 700.0, 0.003), [v * min(1.0, i / seconds(0.01)) for i, v in enumerate(envelope(n, 0.005, 0.08))])


def pizza_burnt(rng):
    """Z13: Burnt! — a low smoky 'hsss' and a dull 'pff'; something went wrong, but not an error buzz."""
    n = seconds(0.5)
    hiss = gain(bandpass(noise(n, rng), 700, 2600), [v * (1.0 - i / n) for i, v in enumerate(swell(n, 0.4))])
    pff = gain(mix(tone(n, lambda t: 95 - 30 * t), gain(lowpass(noise(n, rng), 300), 0.8)), envelope(n, 0.003, 0.045))
    return mix(gain(hiss, 0.7), pff)


def pizza_slice(rng):
    """Z14: the wheel rolling through the crust, 'krrsh', a little crisp."""
    n = seconds(0.2)
    roll = gain(scrape(n, rng, 1800, 6000, 900.0, 0.002), [math.exp(-i / seconds(0.09)) * min(1.0, i / seconds(0.006)) for i in range(n)])
    return mix(roll, gain(knock(n, rng, 2500, 6500, 0.003), 0.7))


def pizza_box(rng):
    """Z15: the cardboard lid shut, 'pap'."""
    n = seconds(0.2)
    slap = gain(bandpass(noise(n, rng), 300, 1800), envelope(n, 0.001, 0.025))
    body = gain(tone(n, lambda t: 175 - 50 * t), envelope(n, 0.001, 0.04))
    return mix(gain(slap, 1.3), gain(body, 0.7))


def pizza_serve(rng):
    """Z16: the box handed over — a light tap and two notes rising, 'here you are'."""
    n = seconds(0.25)
    tap = knock(seconds(0.05), rng, 400, 2000, 0.006)
    a = place(gain(mix(tone(seconds(0.12), 1046.5), gain(tone(seconds(0.12), 2093.0), 0.15)), envelope(seconds(0.12), 0.004, 0.04)), 0.04, n)
    b = place(gain(mix(tone(seconds(0.16), 1568.0), gain(tone(seconds(0.16), 3136.0), 0.12)), envelope(seconds(0.16), 0.004, 0.05)), 0.11, n)
    return mix(place(tap, 0.0, n), gain(a, 0.6), gain(b, 0.7))


def pizza_leave(rng):
    """Z19: a customer gave up and left — two soft falling muted-horn notes, gentler and longer than the error."""
    n = seconds(0.4)
    def note(m, f):
        env = [min(1.0, i / seconds(0.02)) * min(1.0, (m - i) / seconds(0.05)) for i in range(m)]
        return gain(brass(m, f, 1300), env)
    return mix(place(note(seconds(0.17), 440.0), 0.0, n), place(note(seconds(0.22), 349.2), 0.17, n))


def pizza_close(rng):
    """Z20: the shift's summary — the door bell once and two short notes falling, 'that's the day'."""
    n = seconds(0.6)
    a = place(gain(mix(tone(seconds(0.16), 784.0), gain(tone(seconds(0.16), 1568.0), 0.2)), envelope(seconds(0.16), 0.004, 0.06)), 0.2, n)
    b = place(gain(mix(tone(seconds(0.28), 523.3), gain(tone(seconds(0.28), 1046.5), 0.2)), envelope(seconds(0.28), 0.004, 0.1)), 0.34, n)
    return mix(place(shop_bell(seconds(0.45)), 0.0, n), gain(a, 0.9), b)


def coin(rng):
    """R2, only for a pizza's tip (C-690#19): a small metal 'ting', an octave over item_pickup and shorter."""
    n = seconds(0.09)
    return mix(bell(n, 1760.0, 0.03, ((1.0, 1.0), (2.76, 0.3), (4.1, 0.12))),
               place(gain(bell(seconds(0.06), 2637.0, 0.02, ((1.0, 1.0), (2.4, 0.2))), 0.6), 0.025, n))


# name: (category, maker, loudness dB against chop_hit, pitch jitter, loop) — C-690 D-1873 §2 (attachment C-690-sfx-manifest)
BAKED = {
    "sfx_fish_bite": ("fish", fish_bite, -2, 0.0, False),
    "sfx_fish_lift": ("fish", fish_lift, -4, 0.0, False),
    "sfx_fish_reel_loop": ("fish", fish_reel_loop, -10, 0.0, True),
    "sfx_fish_breach": ("fish", fish_breach, 0, 0.0, False),
    "sfx_fish_escape": ("fish", fish_escape, -5, 0.0, False),
    "sfx_cook_tick": ("cook", cook_tick, -8, 0.0, False),
    "sfx_cook_plop": ("cook", cook_plop, -6, 0.06, False),
    "sfx_cook_ding_high": ("cook", cook_ding_high, -4, 0.0, False),
    "sfx_cook_ding_mid": ("cook", cook_ding_mid, -6, 0.0, False),
    "sfx_cook_puff_low": ("cook", cook_puff_low, -6, 0.06, False),
    "sfx_cook_flame_loop": ("cook", cook_flame_loop, -10, 0.0, True),
    "sfx_cook_sizzle_loop": ("cook", cook_sizzle_loop, -12, 0.0, True),
    "sfx_cook_crackle": ("cook", cook_crackle, -8, 0.0, False),
    "sfx_cook_whoosh": ("cook", cook_whoosh, -2, 0.0, False),
    "sfx_cook_pour": ("cook", cook_pour, -6, 0.0, False),
    "sfx_cook_knob": ("cook", cook_knob, -8, 0.06, False),
    "sfx_cook_metronome": ("cook", cook_metronome, -10, 0.0, False),
    "sfx_cook_chop": ("cook", cook_chop, -4, 0.06, False),
    "sfx_cook_thud": ("cook", cook_thud, -6, 0.06, False),
    "sfx_cook_plate": ("cook", cook_plate, -6, 0.0, False),
    "sfx_cook_chime": ("cook", cook_chime, -3, 0.0, False),
    "sfx_cook_fanfare": ("cook", cook_fanfare, 2, 0.0, False),
    "sfx_pizza_bell": ("pizza", pizza_bell, -6, 0.0, False),
    "sfx_pizza_dough": ("pizza", pizza_dough, -8, 0.06, False),
    "sfx_pizza_cheese": ("pizza", pizza_cheese, -10, 0.0, False),
    "sfx_pizza_topping": ("pizza", pizza_topping, -9, 0.06, False),
    "sfx_pizza_trash": ("pizza", pizza_trash, -6, 0.0, False),
    "sfx_pizza_oven_in": ("pizza", pizza_oven_in, -5, 0.0, False),
    "sfx_pizza_oven_loop": ("pizza", pizza_oven_loop, -14, 0.0, True),
    "sfx_pizza_flare": ("pizza", pizza_flare, -2, 0.0, False),
    "sfx_pizza_shift": ("pizza", pizza_shift, -6, 0.0, False),
    "sfx_pizza_oven_out": ("pizza", pizza_oven_out, -6, 0.0, False),
    "sfx_pizza_burnt": ("pizza", pizza_burnt, -5, 0.0, False),
    "sfx_pizza_slice": ("pizza", pizza_slice, -7, 0.06, False),
    "sfx_pizza_box": ("pizza", pizza_box, -6, 0.0, False),
    "sfx_pizza_serve": ("pizza", pizza_serve, -6, 0.0, False),
    "sfx_pizza_leave": ("pizza", pizza_leave, -8, 0.0, False),
    "sfx_pizza_close": ("pizza", pizza_close, -6, 0.0, False),
    "sfx_coin": ("reward", coin, -6, 0.0, False),
}
FANFARES = {"sfx_cook_fanfare_a_horn": cook_fanfare, "sfx_cook_fanfare_b_bells": fanfare_bells,
              "sfx_cook_fanfare_c_soft": fanfare_soft}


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
    return {"source": "tools/audio/play_sfx.py (SEN-C-691, SEN-C-692, SEN-C-814, SEN-C-812); levels relative to chop_hit at -6 dB, SEN-C-690 §2",
            "sounds": table}


def elevenlabs_row(name: str) -> dict:
    path, volume, jitter = ELEVENLABS[name]
    return {"path": path, "volume_db": volume, "pitch_jitter": jitter}


def render_baked() -> dict:
    """C-692's sounds, each finished at its level: name -> (folder, samples)."""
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
        reference = CHOP_HIT_LOUDNESS_100_DB
        for i, (name, make) in enumerate(FANFARES.items()):   # K17's versions at its +2 dB (SEN-C-690 §3)
            write_baked(os.path.join(args[1], name + ".wav"), finish(name, make(random.Random(692_900 + i)), 2, False, reference))
            print(os.path.join(args[1], name + ".wav"))
        gap, reel = [0.0] * seconds(0.35), []
        for name, (_folder, x) in render_baked().items():
            reel += (x * 4 if BAKED[name][4] else x) + gap   # a loop four times round, to hear its seam
        write_baked(os.path.join(args[1], "c692_reel.wav"), reel)
        print("%s: %d sounds, %.1f s" % (os.path.join(args[1], "c692_reel.wav"), len(BAKED), len(reel) / RATE))
    return 0


if __name__ == "__main__":
    sys.exit(main())
