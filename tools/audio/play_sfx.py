#!/usr/bin/env python3
"""SEN-C-692 (the owner's SEN-C-675, the list SEN-C-690 D-1873 §2.4–2.6): the fishing, cooking and pizzeria sounds, and
the coin heard for a pizza's tip (C-690#19), synthesised here the way tools/audio/gather_sfx.py makes the gathering set:
sines, triangles, filtered noise and simple envelopes. No recorded or third-party material; fixed seeds, so the same
script always writes the same bytes.

    python3 -I tools/audio/play_sfx.py [out_root]            # default assets/audio
    python3 -I tools/audio/play_sfx.py --audition out.wav    # every sound one after another, to listen through
    python3 -I tools/audio/play_sfx.py --variants out_dir    # K17's alternatives for the owner to pick (C-690 §3)

Writes <out_root>/<category>/<name>.wav (mono, 16-bit, 22 050 Hz, as the gather set) and <out_root>/play_sfx.json,
what the game reads (modules/audio/sfx.gd): each sound's path, pitch jitter and whether it loops.

Loudness (C-690 §1.2): 0 dB is chop_hit as it plays now (assets/audio/gather/chop_hit.wav at the game's -6 dB). Every
sound here plays at that same -6 dB, so its file is scaled for its short-time loudness (the loudest 100 ms RMS) to sit
`db` above or below chop_hit's; a peak over -1 dBFS stops the script instead of being clipped. Loops are written to
wrap without a click (their tail cross-faded into their head) and imported with loop_mode Forward.
"""
import json
import math
import os
import random
import struct
import sys
import wave

RATE = 22050
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
REFERENCE = os.path.join(ROOT, "assets", "audio", "gather", "chop_hit.wav")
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
SOUNDS = {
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
VARIANTS = {"sfx_cook_fanfare_a_horn": cook_fanfare, "sfx_cook_fanfare_b_bells": fanfare_bells,
            "sfx_cook_fanfare_c_soft": fanfare_soft}


# ---------------------------------------------------------------- loudness and writing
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


def read_wav(path: str) -> list:
    with wave.open(path, "rb") as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2, path
        raw = w.readframes(w.getnframes())
    return [s / 32767.0 for s in struct.unpack("<%dh" % (len(raw) // 2), raw)]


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


def write(path: str, x: list) -> None:
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm(x))


def render(reference: float) -> dict:
    out = {}
    for i, (name, (category, make, level, jitter, loop)) in enumerate(SOUNDS.items()):
        out[name] = finish(name, make(random.Random(692_000 + i)), level, loop, reference)
    return out


def main() -> None:
    args = sys.argv[1:]
    reference = loudness(read_wav(REFERENCE))
    if args and args[0] == "--variants":
        os.makedirs(args[1], exist_ok=True)
        for i, (name, make) in enumerate(VARIANTS.items()):
            write(os.path.join(args[1], name + ".wav"), finish(name, make(random.Random(692_900 + i)), 2, False, reference))
            print(name)
        return
    sounds = render(reference)
    if args and args[0] == "--audition":
        gap = [0.0] * seconds(0.35)
        reel: list = []
        for name, x in sounds.items():
            reel += (x * 4 if SOUNDS[name][4] else x) + gap   # loops four times round, to hear the seam
        write(args[1], reel)
        print("%s: %d sounds, %.1f s" % (args[1], len(sounds), len(reel) / RATE))
        return
    root = args[0] if args else os.path.join(ROOT, "assets", "audio")
    catalog = {}
    for name, x in sounds.items():
        category, _, level, jitter, loop = SOUNDS[name]
        os.makedirs(os.path.join(root, category), exist_ok=True)
        write(os.path.join(root, category, name + ".wav"), x)
        catalog[name] = {"path": "res://assets/audio/%s/%s.wav" % (category, name), "jitter": jitter, "loop": loop, "db": level}
        print(name)
    with open(os.path.join(root, "play_sfx.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump({"_doc": "Generated by tools/audio/play_sfx.py (SEN-C-692); do not edit. db: loudness against chop_hit "
                   "(C-690 §1.2), already in the file; every sound plays at the gather set's -6 dB on the SFX bus.",
                   "sounds": catalog}, f, ensure_ascii=False, indent=2, sort_keys=True)
        f.write("\n")


if __name__ == "__main__":
    main()
