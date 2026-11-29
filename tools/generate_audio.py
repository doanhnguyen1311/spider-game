#!/usr/bin/env python3
"""Deterministic procedural 16-bit 44100 Hz PCM WAV synthesizer for Crimson Weaver.

Generates original audio assets in assets/audio/ using only the Python 3
standard library (wave, math, random, struct, os).
"""

import math
import os
import random
import struct
import wave

SAMPLE_RATE = 44100
TAU = 2.0 * math.pi


def project_audio_dir() -> str:
    root_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root_dir, "assets", "audio")
    os.makedirs(out_dir, exist_ok=True)
    return out_dir


def write_wav(filepath: str, samples: list[float], peak_target: float = 0.88) -> None:
    if not samples:
        raise ValueError(f"Empty sample buffer for {filepath}")

    max_abs = max(abs(s) for s in samples)
    scale = (peak_target / max_abs) if max_abs > 1e-9 else 1.0

    pcm_bytes = bytearray()
    for s in samples:
        val = math.tanh(s * scale * 1.15) / math.tanh(1.15)
        int_sample = max(-32767, min(32767, int(round(val * 32767.0))))
        pcm_bytes.extend(struct.pack("<h", int_sample))

    with wave.open(filepath, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(bytes(pcm_bytes))


def apply_fade(samples: list[float], fade_in_sec: float = 0.003, fade_out_sec: float = 0.01) -> list[float]:
    n = len(samples)
    fi = min(n, int(fade_in_sec * SAMPLE_RATE))
    fo = min(n, int(fade_out_sec * SAMPLE_RATE))
    for i in range(fi):
        samples[i] *= i / max(1, fi)
    for i in range(fo):
        idx = n - 1 - i
        samples[idx] *= i / max(1, fo)
    return samples


def one_pole_lowpass(samples: list[float], cutoff_hz: float) -> list[float]:
    rc = 1.0 / (TAU * max(1.0, cutoff_hz))
    dt = 1.0 / SAMPLE_RATE
    alpha = dt / (rc + dt)
    out = [0.0] * len(samples)
    prev = samples[0] if samples else 0.0
    for i, x in enumerate(samples):
        prev = prev + alpha * (x - prev)
        out[i] = prev
    return out


def one_pole_highpass(samples: list[float], cutoff_hz: float) -> list[float]:
    rc = 1.0 / (TAU * max(1.0, cutoff_hz))
    dt = 1.0 / SAMPLE_RATE
    alpha = rc / (rc + dt)
    out = [0.0] * len(samples)
    prev_y = 0.0
    prev_x = samples[0] if samples else 0.0
    for i, x in enumerate(samples):
        prev_y = alpha * (prev_y + x - prev_x)
        prev_x = x
        out[i] = prev_y
    return out


def periodic_band_noise(
    duration: float,
    rng: random.Random,
    bands: list[tuple[float, float, float, int]],
) -> list[float]:
    """Synthesizes a mathematically seamless periodic buffer over `duration`.

    Each band is (min_hz, max_hz, weight, partial_count). Because every partial
    frequency is an exact integer multiple of (1.0 / duration), sample[0] and
    sample[-1] wrap continuously with zero click.
    """
    n = int(round(duration * SAMPLE_RATE))
    buf = [0.0] * n
    base_freq = 1.0 / duration

    partials: list[tuple[int, float, float]] = []
    for f_min, f_max, weight, count in bands:
        k_min = max(1, int(math.ceil(f_min / base_freq)))
        k_max = max(k_min + 1, int(math.floor(f_max / base_freq)))
        step = max(1, (k_max - k_min) // max(1, count))
        chosen_ks = list(range(k_min, k_max + 1, step))[:count]
        if not chosen_ks:
            chosen_ks = [k_min]
        amp = weight / math.sqrt(len(chosen_ks))
        for k in chosen_ks:
            phase = rng.uniform(0.0, TAU)
            partials.append((k, amp, phase))

    inv_n = TAU / n
    for i in range(n):
        acc = 0.0
        t_rad = i * inv_n
        for k, amp, phase in partials:
            acc += amp * math.sin(k * t_rad + phase)
        buf[i] = acc
    return buf


def gen_wind_loop() -> list[float]:
    rng = random.Random(101)
    duration = 3.0
    n = int(round(duration * SAMPLE_RATE))
    # Filtered airy noise bands + soft airy whistle harmonics (exact integer cycles)
    noise = periodic_band_noise(
        duration,
        rng,
        [
            (110.0, 280.0, 0.55, 42),
            (280.0, 720.0, 0.45, 56),
            (720.0, 1500.0, 0.20, 44),
        ],
    )
    inv_n = TAU / n
    for i in range(n):
        t_rad = i * inv_n
        swell = 0.82 + 0.18 * math.sin(t_rad + 0.4) + 0.08 * math.sin(2.0 * t_rad + 1.9)
        whistle = (
            0.14 * math.sin(1320 * t_rad + 0.2) * (0.65 + 0.35 * math.sin(t_rad + 0.9))
            + 0.09 * math.sin(1980 * t_rad + 1.3) * (0.6 + 0.4 * math.sin(2.0 * t_rad))
        )
        noise[i] = noise[i] * swell + whistle
    return noise


def gen_city_ambience_loop() -> list[float]:
    rng = random.Random(202)
    duration = 4.0
    n = int(round(duration * SAMPLE_RATE))
    base = periodic_band_noise(
        duration,
        rng,
        [
            (42.0, 115.0, 0.65, 36),   # low urban rumble
            (120.0, 320.0, 0.42, 48),  # distant traffic hum
            (350.0, 950.0, 0.20, 44),  # airy city wash
        ],
    )
    inv_n = TAU / n
    for i in range(n):
        t_rad = i * inv_n
        drift = 0.86 + 0.14 * math.sin(t_rad + 0.7)
        # Subtle warm distant chordal air (55 Hz & 110 Hz)
        hum = 0.16 * math.sin(220 * t_rad) + 0.08 * math.sin(330 * t_rad + 0.5)
        pass_by = math.exp(-((i / SAMPLE_RATE - 2.35) / 0.64) ** 2)
        horn = 0.13 * math.exp(-((i / SAMPLE_RATE - 1.25) / 0.17) ** 2)
        base[i] = base[i] * (drift + 0.55 * pass_by) + hum + horn * (math.sin(1348*t_rad) + math.sin(1676*t_rad))
    return base


def gen_web_shoot() -> list[float]:
    rng = random.Random(303)
    duration = 0.24
    n = int(duration * SAMPLE_RATE)
    raw_noise = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    hp_noise = one_pole_highpass(raw_noise, 1400.0)

    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Crisp transient click + pressurized high-tech thwip sweep
        freq = 520.0 + 2400.0 * math.exp(-t * 38.0)
        phase += TAU * freq / SAMPLE_RATE
        snap_env = math.exp(-t * 32.0)
        tail_env = math.exp(-t * 16.0)
        click = math.sin(phase) * snap_env * 0.75
        hiss = hp_noise[i] * tail_env * 0.95
        sub_pop = math.sin(TAU * 190.0 * t) * math.exp(-t * 48.0) * 0.5
        out[i] = click + hiss + sub_pop
    return apply_fade(out, 0.001, 0.015)


def gen_web_attach() -> list[float]:
    rng = random.Random(404)
    duration = 0.19
    n = int(duration * SAMPLE_RATE)
    raw_noise = one_pole_highpass([rng.uniform(-1.0, 1.0) for _ in range(n)], 1800.0)
    out = [0.0] * n
    phase1 = 0.0
    phase2 = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        # Tightening tether resonance (pitch rises slightly as line pulls taut)
        f1 = 360.0 + 180.0 * (1.0 - math.exp(-t * 25.0))
        f2 = f1 * 2.12
        phase1 += TAU * f1 / SAMPLE_RATE
        phase2 += TAU * f2 / SAMPLE_RATE
        click = raw_noise[i] * math.exp(-t * 65.0) * 0.7
        twang = (0.65 * math.sin(phase1) + 0.35 * math.sin(phase2)) * math.exp(-t * 18.0)
        out[i] = click + twang
    return apply_fade(out, 0.001, 0.012)


def gen_web_zip() -> list[float]:
    rng = random.Random(505)
    duration = 0.38
    n = int(duration * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    bp = one_pole_lowpass(one_pole_highpass(raw, 450.0), 3200.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        u = t / duration
        env = math.sin(math.pi * min(1.0, u)) ** 0.75 * math.exp(-u * 1.1)
        freq = 340.0 + 1450.0 * (u ** 1.35)
        phase += TAU * freq / SAMPLE_RATE
        whine = 0.45 * math.sin(phase) + 0.18 * math.sin(2.0 * phase)
        air = bp[i] * 0.9
        out[i] = (whine + air) * env
    return apply_fade(out, 0.005, 0.025)


def gen_swing_whoosh() -> list[float]:
    rng = random.Random(606)
    duration = 0.55
    n = int(duration * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    low_band = one_pole_lowpass(one_pole_highpass(raw, 130.0), 850.0)
    air_band = one_pole_lowpass(one_pole_highpass(raw, 600.0), 2200.0)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        u = t / duration
        bell = math.sin(math.pi * u) ** 1.35
        mid_boost = math.sin(math.pi * max(0.0, min(1.0, (u - 0.1) / 0.8))) ** 2
        out[i] = (low_band[i] * 0.85 + air_band[i] * 0.55 * mid_boost) * bell
    return apply_fade(out, 0.008, 0.03)


def gen_footstep(seed: int, base_pitch: float, grit_cutoff: float) -> list[float]:
    rng = random.Random(seed)
    duration = 0.115
    n = int(duration * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    grit = one_pole_lowpass(one_pole_highpass(raw, grit_cutoff), 4200.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = base_pitch * (0.45 + 0.55 * math.exp(-t * 48.0))
        phase += TAU * freq / SAMPLE_RATE
        thump = math.sin(phase) * math.exp(-t * 36.0) * 0.78
        scuff = grit[i] * math.exp(-t * 42.0) * 0.65
        out[i] = thump + scuff
    return apply_fade(out, 0.001, 0.01)


def gen_land_impact() -> list[float]:
    rng = random.Random(707)
    duration = 0.34
    n = int(duration * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    gravel = one_pole_lowpass(one_pole_highpass(raw, 280.0), 2800.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 36.0 + 95.0 * math.exp(-t * 28.0)
        phase += TAU * freq / SAMPLE_RATE
        sub = math.sin(phase) * math.exp(-t * 11.5) * 0.95
        scuff = gravel[i] * math.exp(-t * 16.0) * 0.75
        out[i] = sub + scuff
    return apply_fade(out, 0.001, 0.025)


def gen_punch_hit() -> list[float]:
    rng = random.Random(808)
    duration = 0.18
    n = int(duration * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    snap = one_pole_lowpass(one_pole_highpass(raw, 700.0), 4600.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 58.0 + 165.0 * math.exp(-t * 36.0)
        phase += TAU * freq / SAMPLE_RATE
        body = math.sin(phase) * math.exp(-t * 20.0) * 0.9
        slap = snap[i] * math.exp(-t * 34.0) * 0.8
        out[i] = body + slap
    return apply_fade(out, 0.001, 0.015)


def gen_heavy_hit() -> list[float]:
    rng = random.Random(909)
    duration = 0.38
    n = int(duration * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    crunch = one_pole_lowpass(one_pole_highpass(raw, 420.0), 3600.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 34.0 + 145.0 * math.exp(-t * 24.0)
        phase += TAU * freq / SAMPLE_RATE
        sub = math.tanh(math.sin(phase) * 1.8) * math.exp(-t * 9.5) * 0.95
        crack = crunch[i] * math.exp(-t * 18.0) * 0.85
        out[i] = sub + crack
    return apply_fade(out, 0.001, 0.03)


def gen_finisher_hit() -> list[float]:
    rng = random.Random(1010)
    duration = 0.64
    n = int(duration * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    sparks = one_pole_highpass(raw, 2400.0)
    out = [0.0] * n
    phase_sub = 0.0
    phase_elec = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        f_sub = 28.0 + 160.0 * math.exp(-t * 14.0)
        phase_sub += TAU * f_sub / SAMPLE_RATE
        sub_drop = math.tanh(math.sin(phase_sub) * 2.0) * math.exp(-t * 5.2) * 0.95

        # Electric crackle modulated bursts
        f_elec = 180.0 + 60.0 * math.sin(TAU * 47.0 * t)
        phase_elec += TAU * f_elec / SAMPLE_RATE
        crackle_gate = 1.0 if math.sin(TAU * 31.0 * t) > -0.2 else 0.25
        elec = (sparks[i] * 0.7 + 0.35 * math.sin(phase_elec)) * crackle_gate * math.exp(-t * 6.5)

        out[i] = sub_drop + elec * 0.85
    return apply_fade(out, 0.001, 0.04)


def gen_dodge_whoosh() -> list[float]:
    rng = random.Random(1111)
    duration = 0.22
    n = int(duration * SAMPLE_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(n)]
    air = one_pole_lowpass(one_pole_highpass(raw, 550.0), 3200.0)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        u = t / duration
        env = (math.sin(math.pi * u) ** 0.85) * math.exp(-u * 1.4)
        freq = 320.0 + 480.0 * math.sin(math.pi * u)
        phase += TAU * freq / SAMPLE_RATE
        out[i] = (air[i] * 0.95 + 0.25 * math.sin(phase)) * env
    return apply_fade(out, 0.002, 0.015)


def gen_spider_sense() -> list[float]:
    duration = 0.45
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    partials = [(1760.0, 0.50), (2637.0, 0.35), (3520.0, 0.28), (4186.0, 0.20)]
    for i in range(n):
        t = i / SAMPLE_RATE
        env = (1.0 - math.exp(-t * 140.0)) * math.exp(-t * 7.2)
        shimmer = 0.72 + 0.28 * math.sin(TAU * 28.0 * t)
        val = 0.0
        for freq, amp in partials:
            mod = 1.0 + 0.015 * math.sin(TAU * 42.0 * t)
            val += amp * math.sin(TAU * freq * mod * t)
        out[i] = val * env * shimmer
    return apply_fade(out, 0.001, 0.03)


def gen_mission_start() -> list[float]:
    duration = 0.65
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    # Heroic 2-note synth horn/chime: G4 (392 Hz) -> D5 (587.33 Hz)
    notes = [(0.0, 0.24, 392.00), (0.18, 0.47, 587.33)]
    for i in range(n):
        t = i / SAMPLE_RATE
        acc = 0.0
        for start_t, dur_t, freq in notes:
            if t >= start_t:
                lt = t - start_t
                attack = 1.0 - math.exp(-lt * 65.0)
                decay = math.exp(-lt * (4.2 if lt < dur_t else 8.0))
                tone = (
                    0.60 * math.sin(TAU * freq * lt)
                    + 0.28 * math.sin(TAU * freq * 2.0 * lt)
                    + 0.14 * math.sin(TAU * freq * 0.5 * lt)
                    + 0.10 * math.sin(TAU * freq * 3.0 * lt)
                )
                acc += tone * attack * decay
        out[i] = acc
    return apply_fade(out, 0.003, 0.04)


def gen_mission_complete() -> list[float]:
    duration = 1.05
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    # Uplifting 4-note major chord arpeggio: C5 - E5 - G5 - C6
    notes = [
        (0.00, 523.25),
        (0.11, 659.25),
        (0.22, 783.99),
        (0.34, 1046.50),
    ]
    for i in range(n):
        t = i / SAMPLE_RATE
        acc = 0.0
        for start_t, freq in notes:
            if t >= start_t:
                lt = t - start_t
                attack = 1.0 - math.exp(-lt * 80.0)
                decay = math.exp(-lt * 3.2)
                tone = (
                    0.65 * math.sin(TAU * freq * lt)
                    + 0.25 * math.sin(TAU * freq * 2.0 * lt)
                    + 0.12 * math.sin(TAU * freq * 3.0 * lt)
                )
                acc += tone * attack * decay
        out[i] = acc
    return apply_fade(out, 0.003, 0.05)


def gen_ui_click() -> list[float]:
    duration = 0.06
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 880.0 + 620.0 * math.exp(-t * 95.0)
        phase += TAU * freq / SAMPLE_RATE
        env = math.exp(-t * 78.0)
        out[i] = (0.75 * math.sin(phase) + 0.25 * math.sin(2.0 * phase)) * env
    return apply_fade(out, 0.001, 0.008)


def gen_horn() -> list[float]:
    n = int(0.48 * SAMPLE_RATE)
    out = []
    for i in range(n):
        t = i / SAMPLE_RATE
        env = (1 - math.exp(-45 * t)) * math.exp(-20 * max(0, t - 0.29))
        attack = 0.003 * (math.exp(-22 * t) - 1)
        horns = sum(math.tanh(1.6 * math.sin(TAU * hz * (t + attack))) for hz in (337, 419))
        out.append(env * horns)
    return apply_fade(one_pole_lowpass(out, 2350), 0.01, 0.035)


def gen_contact(metal: bool, heavy: bool) -> list[float]:
    duration = 0.59 if heavy else 0.27
    rng = random.Random(684 + int(metal) + 7 * int(heavy))
    raw = [rng.uniform(-1, 1) for _ in range(int(duration * SAMPLE_RATE))]
    grains = one_pole_lowpass(one_pole_highpass(raw, 720), 3700)
    thud = gen_land_impact() if heavy else gen_footstep(756, 140, 900)
    drops = [(rng.uniform(0, 0.13), rng.uniform(380, 2300)) for _ in range(12)]
    out = []
    for i, grain in enumerate(grains):
        t = i / SAMPLE_RATE
        if metal:
            tail = sum(math.sin(TAU * hz * t) * math.exp(-decay * t) * weight
                       for hz, decay, weight in [(192, 16, .41), (474, 22, .29), (854, 31, .19), (1439, 43, .12)])
            tail += grain * math.exp(-34 * t)
        else:
            tail = grain * (7.0 * t) * math.exp(-18 * t)
            for onset, hz in drops:
                d = t - onset
                if d > 0:
                    tail += .18 * math.sin(TAU * hz * d * (1 + 3*d)) * math.exp(-78*d)
        out.append((thud[i] * .56 if i < len(thud) else 0) + tail)
    return apply_fade(out, .001, .018)


def gen_fabric_loop() -> list[float]:
    rng = random.Random(1924)
    n = SAMPLE_RATE * 3
    air = one_pole_lowpass(one_pole_highpass([rng.uniform(-1, 1) for _ in range(n)], 620), 3100)
    for i in range(n):
        u = TAU * i / n
        gust = (.5 + .5 * math.sin(2*u + math.sin(u))) ** 2
        folds = (.5 + .5 * math.sin(31*u + 2*math.sin(4*u))) ** 5
        air[i] *= .06 + gust * folds
    return apply_fade(air, .012, .012)


def gen_line_creak() -> list[float]:
    rng = random.Random(408)
    n = int(.58 * SAMPLE_RATE)
    noise = one_pole_lowpass(one_pole_highpass([rng.uniform(-1, 1) for _ in range(n)], 450), 2900)
    out = []
    for i, grain in enumerate(noise):
        t = i / SAMPLE_RATE
        twist = math.sin(TAU * (89*t + 66*t*t)) ** 8
        resonance = math.sin(TAU * (211*t + 83*t*t)) + .42 * math.sin(TAU * 431*t)
        out.append(math.sin(math.pi*i/n)**1.5 * twist * (.18*resonance + .65*grain))
    return apply_fade(out)


def gen_adaptive_music_loop() -> list[float]:
    """Warm, seamless 8-second bed for traversal/combat intensity crossfades."""
    rng = random.Random(1212)
    duration = 8.0
    n = int(duration * SAMPLE_RATE)
    base = periodic_band_noise(duration, rng, [(70.0, 180.0, 0.035, 16), (220.0, 520.0, 0.018, 18)])
    notes = [110.0, 130.81, 146.83, 164.81]
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        beat = math.sin(TAU * 0.5 * t)
        pulse = max(0.0, math.sin(TAU * 1.0 * t)) ** 2
        pad = 0.0
        for idx, freq in enumerate(notes):
            pad += (0.09 / (idx + 1)) * math.sin(TAU * freq * t + idx * 0.4)
        shimmer = 0.025 * math.sin(TAU * 660.0 * t) * (0.5 + 0.5 * beat)
        out[i] = base[i] + pad * (0.42 + 0.18 * pulse) + shimmer
    return apply_fade(out, 0.08, 0.08)


def main() -> None:
    out_dir = project_audio_dir()
    assets = {
        "wind_loop.wav": gen_wind_loop(),
        "city_ambience_loop.wav": gen_city_ambience_loop(),
        "web_shoot.wav": gen_web_shoot(),
        "web_attach.wav": gen_web_attach(),
        "web_zip.wav": gen_web_zip(),
        "swing_whoosh.wav": gen_swing_whoosh(),
        "footstep_01.wav": gen_footstep(seed=611, base_pitch=142.0, grit_cutoff=950.0),
        "footstep_02.wav": gen_footstep(seed=612, base_pitch=128.0, grit_cutoff=1150.0),
        "land_impact.wav": gen_land_impact(),
        "punch_hit.wav": gen_punch_hit(),
        "heavy_hit.wav": gen_heavy_hit(),
        "finisher_hit.wav": gen_finisher_hit(),
        "dodge_whoosh.wav": gen_dodge_whoosh(),
        "spider_sense.wav": gen_spider_sense(),
        "mission_start.wav": gen_mission_start(),
        "mission_complete.wav": gen_mission_complete(),
        "ui_click.wav": gen_ui_click(),
        "adaptive_music_loop.wav": gen_adaptive_music_loop(),
        "city_horn.wav": gen_horn(),
        "suit_flutter_loop.wav": gen_fabric_loop(),
        "web_creak.wav": gen_line_creak(),
        "footstep_metal.wav": gen_contact(True, False),
        "footstep_wet.wav": gen_contact(False, False),
        "land_metal.wav": gen_contact(True, True),
        "land_wet.wav": gen_contact(False, True),
    }

    for filename, samples in assets.items():
        path = os.path.join(out_dir, filename)
        if filename in {"web_attach.wav", "punch_hit.wav", "heavy_hit.wav", "finisher_hit.wav"}:
            reflected = one_pole_lowpass(samples, 1800)
            for delay, gain in [(0.019, 0.25), (0.047, 0.13)]:
                offset = int(delay * SAMPLE_RATE)
                for i in range(offset, len(samples)):
                    samples[i] += reflected[i - offset] * gain
        write_wav(path, samples)
        size = os.path.getsize(path)
        print(f"Generated {filename} ({len(samples)} samples, {size} bytes)")

    print(f"Successfully generated {len(assets)} audio files in {out_dir}")


if __name__ == "__main__":
    main()
