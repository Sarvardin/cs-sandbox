"""Procedural WAV sound effects generator for CS2Sandbox."""

from __future__ import annotations

import math
import os
import random
import wave
import struct

SAMPLE_RATE = 44100


def write_wav(path: str, samples: list[float]) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.92 / peak if peak > 0.92 else 1.0
    pcm = bytearray()
    for s in samples:
        clamped = max(-1.0, min(1.0, s * scale))
        pcm.extend(struct.pack("<h", int(clamped * 32767.0)))
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(bytes(pcm))


def lowpass(signal: list[float], cutoff_hz: float) -> list[float]:
    rc = 1.0 / (2.0 * math.pi * max(cutoff_hz, 1.0))
    dt = 1.0 / SAMPLE_RATE
    alpha = dt / (rc + dt)
    out = [0.0] * len(signal)
    prev = 0.0
    for i, x in enumerate(signal):
        prev = prev + alpha * (x - prev)
        out[i] = prev
    return out


def highpass(signal: list[float], cutoff_hz: float) -> list[float]:
    rc = 1.0 / (2.0 * math.pi * max(cutoff_hz, 1.0))
    dt = 1.0 / SAMPLE_RATE
    alpha = rc / (rc + dt)
    out = [0.0] * len(signal)
    prev_y = 0.0
    prev_x = 0.0
    for i, x in enumerate(signal):
        y = alpha * (prev_y + x - prev_x)
        out[i] = y
        prev_y = y
        prev_x = x
    return out


def bandpass(signal: list[float], low_hz: float, high_hz: float) -> list[float]:
    return highpass(lowpass(signal, high_hz), low_hz)


def make_noise(length: int, seed: int) -> list[float]:
    rng = random.Random(seed)
    return [rng.uniform(-1.0, 1.0) for _ in range(length)]


def pitch_drop_sine(duration: float, f_start: float, f_end: float, pitch_decay: float, amp_decay: float) -> list[float]:
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = f_end + (f_start - f_end) * math.exp(-pitch_decay * t)
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        env = min(1.0, t / 0.0015) * math.exp(-amp_decay * t)
        out[i] = math.sin(phase) * env
    return out


def damped_partials(duration: float, partials: list[tuple[float, float, float]], start_time: float = 0.0) -> list[float]:
    n = int(duration * SAMPLE_RATE)
    out = [0.0] * n
    start_idx = int(start_time * SAMPLE_RATE)
    for i in range(start_idx, n):
        t = (i - start_idx) / SAMPLE_RATE
        attack = min(1.0, t / 0.0012)
        val = 0.0
        for freq, amp, decay in partials:
            val += amp * math.sin(2.0 * math.pi * freq * t) * math.exp(-decay * t)
        out[i] = val * attack
    return out


def mix_layers(length: int, layers: list[tuple[list[float], float]]) -> list[float]:
    out = [0.0] * length
    for buf, gain in layers:
        limit = min(length, len(buf))
        for i in range(limit):
            out[i] += buf[i] * gain
    return out


def gen_ak47_shoot() -> list[float]:
    dur = 0.38
    n = int(dur * SAMPLE_RATE)
    thump = pitch_drop_sine(dur, 210.0, 44.0, 48.0, 24.0)
    mid_punch = pitch_drop_sine(dur, 460.0, 95.0, 65.0, 38.0)

    raw_crack = make_noise(n, 101)
    crack = bandpass(raw_crack, 900.0, 6500.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        crack[i] *= math.exp(-85.0 * t)

    raw_body = make_noise(n, 102)
    body = lowpass(raw_body, 1550.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        body[i] *= min(1.0, t / 0.002) * math.exp(-13.5 * t)

    bolt = damped_partials(dur, [(1850.0, 0.4, 90.0), (2950.0, 0.3, 110.0)], start_time=0.016)
    mixed = mix_layers(n, [(thump, 0.95), (mid_punch, 0.45), (crack, 1.3), (body, 0.9), (bolt, 0.32)])
    return [math.tanh(s * 1.9) for s in mixed]


def gen_usp_shoot() -> list[float]:
    dur = 0.22
    n = int(dur * SAMPLE_RATE)
    pop = pitch_drop_sine(dur, 270.0, 78.0, 65.0, 42.0)

    raw_air = make_noise(n, 201)
    air = bandpass(raw_air, 750.0, 2800.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        air[i] *= min(1.0, t / 0.001) * math.exp(-26.0 * t)

    snap = bandpass(make_noise(n, 202), 2000.0, 5800.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        snap[i] *= math.exp(-140.0 * t)

    slide = damped_partials(dur, [(1950.0, 0.45, 110.0), (3150.0, 0.3, 130.0)], start_time=0.003)
    mixed = mix_layers(n, [(pop, 0.9), (air, 0.95), (snap, 0.65), (slide, 0.4)])
    return [math.tanh(s * 1.65) for s in mixed]


def gen_reload_mag_out() -> list[float]:
    dur = 0.22
    n = int(dur * SAMPLE_RATE)
    latch = damped_partials(dur, [(2200.0, 0.6, 120.0), (3500.0, 0.45, 150.0)], start_time=0.0)
    scrape = bandpass(make_noise(n, 301), 900.0, 2600.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        env = math.sin(min(1.0, max(0.0, (t - 0.02) / 0.14)) * math.pi) if 0.02 <= t <= 0.16 else 0.0
        scrape[i] *= env
    mixed = mix_layers(n, [(latch, 0.8), (scrape, 0.65)])
    return [math.tanh(s * 1.4) for s in mixed]


def gen_reload_mag_in() -> list[float]:
    dur = 0.24
    n = int(dur * SAMPLE_RATE)
    slide = bandpass(make_noise(n, 401), 800.0, 2300.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        slide[i] *= math.sin((t / 0.07) * math.pi) if t <= 0.07 else 0.0

    thump = [0.0] * n
    start_idx = int(0.065 * SAMPLE_RATE)
    bump = pitch_drop_sine(dur - 0.065, 165.0, 62.0, 50.0, 40.0)
    for i, b in enumerate(bump):
        if start_idx + i < n:
            thump[start_idx + i] = b

    latch = damped_partials(dur, [(1850.0, 0.7, 95.0), (3050.0, 0.5, 125.0)], start_time=0.068)
    mixed = mix_layers(n, [(slide, 0.55), (thump, 0.85), (latch, 0.75)])
    return [math.tanh(s * 1.5) for s in mixed]


def gen_reload_bolt() -> list[float]:
    dur = 0.28
    n = int(dur * SAMPLE_RATE)
    pull = damped_partials(dur, [(1500.0, 0.45, 75.0), (2650.0, 0.35, 95.0)], start_time=0.0)
    scrape = bandpass(make_noise(n, 501), 1100.0, 3400.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        scrape[i] *= math.exp(-32.0 * t) if t < 0.09 else 0.0

    slam_thump = [0.0] * n
    start_idx = int(0.125 * SAMPLE_RATE)
    bump = pitch_drop_sine(dur - 0.125, 220.0, 75.0, 55.0, 38.0)
    for i, b in enumerate(bump):
        if start_idx + i < n:
            slam_thump[start_idx + i] = b

    slam_metal = damped_partials(dur, [(2350.0, 0.8, 70.0), (3850.0, 0.55, 95.0), (5200.0, 0.3, 120.0)], start_time=0.125)
    mixed = mix_layers(n, [(pull, 0.65), (scrape, 0.55), (slam_thump, 0.8), (slam_metal, 0.85)])
    return [math.tanh(s * 1.6) for s in mixed]


def gen_equip() -> list[float]:
    dur = 0.20
    n = int(dur * SAMPLE_RATE)
    cloth = bandpass(make_noise(n, 601), 350.0, 1500.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        cloth[i] *= math.sin(min(1.0, t / 0.11) * math.pi) if t <= 0.11 else 0.0
    click = damped_partials(dur, [(1750.0, 0.55, 110.0), (2950.0, 0.4, 140.0)], start_time=0.06)
    mixed = mix_layers(n, [(cloth, 0.55), (click, 0.7)])
    return [math.tanh(s * 1.35) for s in mixed]


def gen_empty_click() -> list[float]:
    dur = 0.09
    n = int(dur * SAMPLE_RATE)
    pin = damped_partials(dur, [(2750.0, 0.75, 150.0), (4250.0, 0.5, 180.0)], start_time=0.0)
    snap = bandpass(make_noise(n, 701), 1800.0, 5500.0)
    for i in range(n):
        snap[i] *= math.exp(-190.0 * (i / SAMPLE_RATE))
    mixed = mix_layers(n, [(pin, 0.8), (snap, 0.6)])
    return [math.tanh(s * 1.4) for s in mixed]


def gen_hit_body() -> list[float]:
    dur = 0.15
    n = int(dur * SAMPLE_RATE)
    thud = pitch_drop_sine(dur, 170.0, 52.0, 55.0, 35.0)
    impact = lowpass(make_noise(n, 801), 1050.0)
    for i in range(n):
        impact[i] *= math.exp(-46.0 * (i / SAMPLE_RATE))
    mixed = mix_layers(n, [(thud, 0.95), (impact, 0.75)])
    return [math.tanh(s * 1.65) for s in mixed]


def gen_hit_headshot() -> list[float]:
    dur = 0.32
    n = int(dur * SAMPLE_RATE)
    thump = pitch_drop_sine(dur, 240.0, 70.0, 70.0, 48.0)
    crunch = bandpass(make_noise(n, 901), 1400.0, 5400.0)
    for i in range(n):
        crunch[i] *= math.exp(-85.0 * (i / SAMPLE_RATE))

    helmet_dink = damped_partials(
        dur,
        [
            (1480.0, 0.75, 16.0),
            (2290.0, 0.95, 19.0),
            (3560.0, 0.65, 24.0),
            (4820.0, 0.38, 32.0),
        ],
        start_time=0.0,
    )
    mixed = mix_layers(n, [(thump, 0.55), (crunch, 0.8), (helmet_dink, 0.95)])
    return [math.tanh(s * 1.55) for s in mixed]


def gen_footstep() -> list[float]:
    dur = 0.14
    n = int(dur * SAMPLE_RATE)
    heel = pitch_drop_sine(dur, 130.0, 46.0, 55.0, 38.0)
    grit = bandpass(make_noise(n, 1001), 450.0, 2200.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        grit[i] *= min(1.0, t / 0.004) * math.exp(-44.0 * t)
    mixed = mix_layers(n, [(heel, 0.85), (grit, 0.7)])
    return [math.tanh(s * 1.45) for s in mixed]


def gen_knife_slash() -> list[float]:
    dur = 0.22
    n = int(dur * SAMPLE_RATE)
    whoosh = bandpass(make_noise(n, 1101), 500.0, 3800.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        env = math.sin(min(1.0, t / 0.14) * math.pi) if t <= 0.14 else 0.0
        whoosh[i] *= env * math.exp(-7.0 * t)
    air_cut = highpass(make_noise(n, 1102), 2400.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        air_cut[i] *= min(1.0, t / 0.025) * math.exp(-22.0 * t)
    blade = damped_partials(dur, [(1650.0, 0.22, 34.0), (2850.0, 0.16, 44.0)], start_time=0.01)
    mixed = mix_layers(n, [(whoosh, 1.05), (air_cut, 0.65), (blade, 0.35)])
    return [math.tanh(s * 1.55) for s in mixed]


def gen_knife_draw() -> list[float]:
    dur = 0.28
    n = int(dur * SAMPLE_RATE)
    sheath = bandpass(make_noise(n, 2001), 1600.0, 5200.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        sheath[i] *= min(1.0, t / 0.015) * math.exp(-18.0 * t)
    ring = damped_partials(dur, [(2650.0, 0.65, 22.0), (4120.0, 0.45, 28.0), (5900.0, 0.25, 36.0)], start_time=0.015)
    lock = damped_partials(dur, [(1450.0, 0.45, 75.0)], start_time=0.14)
    return [math.tanh(s * 1.45) for s in mix_layers(n, [(sheath, 0.7), (ring, 0.75), (lock, 0.4)])]


def gen_knife_stab() -> list[float]:
    dur = 0.28
    n = int(dur * SAMPLE_RATE)
    whoosh = bandpass(make_noise(n, 2101), 380.0, 2600.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        env = math.sin(min(1.0, t / 0.18) * math.pi) if t <= 0.18 else 0.0
        whoosh[i] *= env * math.exp(-4.5 * t)
    low = pitch_drop_sine(dur, 180.0, 55.0, 32.0, 18.0)
    edge = highpass(make_noise(n, 2102), 2000.0)
    for i in range(n):
        edge[i] *= math.exp(-20.0 * (i / SAMPLE_RATE))
    return [math.tanh(s * 1.7) for s in mix_layers(n, [(whoosh, 1.15), (low, 0.55), (edge, 0.6)])]


def gen_knife_hit_body() -> list[float]:
    dur = 0.18
    n = int(dur * SAMPLE_RATE)
    thud = pitch_drop_sine(dur, 195.0, 48.0, 45.0, 28.0)
    rip = bandpass(make_noise(n, 2201), 700.0, 3200.0)
    for i in range(n):
        rip[i] *= math.exp(-36.0 * (i / SAMPLE_RATE))
    return [math.tanh(s * 1.85) for s in mix_layers(n, [(thud, 1.1), (rip, 0.9)])]


def gen_knife_hit_wall() -> list[float]:
    dur = 0.20
    n = int(dur * SAMPLE_RATE)
    spark = damped_partials(dur, [(2950.0, 0.85, 34.0), (4480.0, 0.6, 46.0), (6300.0, 0.35, 58.0)])
    grit = highpass(make_noise(n, 2301), 1800.0)
    for i in range(n):
        grit[i] *= math.exp(-55.0 * (i / SAMPLE_RATE))
    return [math.tanh(s * 1.6) for s in mix_layers(n, [(spark, 0.85), (grit, 0.7)])]


def gen_awp_shoot() -> list[float]:
    dur = 0.65
    n = int(dur * SAMPLE_RATE)
    sub = pitch_drop_sine(dur, 180.0, 32.0, 38.0, 14.0)
    crack = bandpass(make_noise(n, 1201), 1200.0, 7500.0)
    for i in range(n):
        crack[i] *= math.exp(-60.0 * (i / SAMPLE_RATE))
    tail = lowpass(make_noise(n, 1202), 1100.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        tail[i] *= min(1.0, t / 0.003) * math.exp(-6.5 * t)
    mixed = mix_layers(n, [(sub, 1.2), (crack, 1.4), (tail, 1.05)])
    return [math.tanh(s * 2.1) for s in mixed]


def gen_awp_bolt() -> list[float]:
    dur = 0.55
    n = int(dur * SAMPLE_RATE)
    lift = damped_partials(dur, [(1900.0, 0.6, 95.0), (3100.0, 0.4, 120.0)], start_time=0.03)
    pull = damped_partials(dur, [(1550.0, 0.65, 75.0), (2600.0, 0.45, 95.0)], start_time=0.17)
    push = damped_partials(dur, [(2150.0, 0.75, 80.0), (3450.0, 0.5, 110.0)], start_time=0.36)
    scrape = bandpass(make_noise(n, 1301), 1200.0, 3600.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        scrape[i] *= 0.35 if (0.15 <= t <= 0.42) else 0.0
    mixed = mix_layers(n, [(lift, 0.7), (pull, 0.8), (push, 0.9), (scrape, 0.45)])
    return [math.tanh(s * 1.55) for s in mixed]


def gen_deagle_shoot() -> list[float]:
    dur = 0.36
    n = int(dur * SAMPLE_RATE)
    boom = pitch_drop_sine(dur, 250.0, 52.0, 48.0, 22.0)
    snap = bandpass(make_noise(n, 1401), 1100.0, 6200.0)
    for i in range(n):
        snap[i] *= math.exp(-70.0 * (i / SAMPLE_RATE))
    ring = damped_partials(dur, [(1420.0, 0.35, 36.0), (2750.0, 0.25, 48.0)], start_time=0.005)
    body = lowpass(make_noise(n, 1402), 1800.0)
    for i in range(n):
        body[i] *= math.exp(-16.0 * (i / SAMPLE_RATE))
    mixed = mix_layers(n, [(boom, 1.05), (snap, 1.25), (ring, 0.45), (body, 0.85)])
    return [math.tanh(s * 1.95) for s in mixed]


def gen_m4a1s_shoot() -> list[float]:
    dur = 0.24
    n = int(dur * SAMPLE_RATE)
    punch = pitch_drop_sine(dur, 240.0, 68.0, 62.0, 34.0)
    air = bandpass(make_noise(n, 1501), 700.0, 3000.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        air[i] *= min(1.0, t / 0.001) * math.exp(-22.0 * t)
    mech = damped_partials(dur, [(1750.0, 0.5, 95.0), (2950.0, 0.35, 115.0)], start_time=0.006)
    mixed = mix_layers(n, [(punch, 0.9), (air, 0.95), (mech, 0.45)])
    return [math.tanh(s * 1.7) for s in mixed]


def gen_scope_zoom() -> list[float]:
    dur = 0.07
    return [math.tanh(s * 1.4) for s in damped_partials(dur, [(2200.0, 0.65, 130.0), (3600.0, 0.45, 160.0)])]


def gen_flashbang_explode() -> list[float]:
    dur = 0.55
    n = int(dur * SAMPLE_RATE)
    bang = pitch_drop_sine(dur, 260.0, 48.0, 50.0, 26.0)
    crack = highpass(make_noise(n, 1601), 1600.0)
    for i in range(n):
        crack[i] *= math.exp(-42.0 * (i / SAMPLE_RATE))
    ring = damped_partials(dur, [(3450.0, 0.55, 5.5), (5100.0, 0.28, 7.5)])
    mixed = mix_layers(n, [(bang, 0.9), (crack, 1.3), (ring, 0.55)])
    return [math.tanh(s * 1.8) for s in mixed]


def gen_flash_ring() -> list[float]:
    dur = 2.6
    n = int(dur * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        env = min(1.0, t / 0.04) * math.exp(-1.35 * t)
        out[i] = (0.65 * math.sin(2.0 * math.pi * 3450.0 * t) + 0.25 * math.sin(2.0 * math.pi * 3464.0 * t)) * env * 0.45
    return out


def gen_smoke_hiss() -> list[float]:
    dur = 1.6
    n = int(dur * SAMPLE_RATE)
    pop = pitch_drop_sine(dur, 220.0, 70.0, 50.0, 40.0)
    hiss = bandpass(make_noise(n, 1701), 900.0, 4600.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        hiss[i] *= min(1.0, t / 0.05) * math.exp(-1.8 * t)
    mixed = mix_layers(n, [(pop, 0.65), (hiss, 0.85)])
    return [math.tanh(s * 1.35) for s in mixed]


def gen_he_explode() -> list[float]:
    dur = 0.95
    n = int(dur * SAMPLE_RATE)
    boom = pitch_drop_sine(dur, 145.0, 26.0, 22.0, 7.5)
    rumble = lowpass(make_noise(n, 1801), 650.0)
    for i in range(n):
        t = i / SAMPLE_RATE
        rumble[i] *= min(1.0, t / 0.004) * math.exp(-4.5 * t)
    debris = bandpass(make_noise(n, 1802), 800.0, 4200.0)
    for i in range(n):
        debris[i] *= math.exp(-14.0 * (i / SAMPLE_RATE))
    mixed = mix_layers(n, [(boom, 1.3), (rumble, 1.15), (debris, 0.95)])
    return [math.tanh(s * 2.0) for s in mixed]


def gen_grenade_bounce() -> list[float]:
    dur = 0.10
    n = int(dur * SAMPLE_RATE)
    ping = damped_partials(dur, [(980.0, 0.65, 65.0), (1780.0, 0.45, 95.0)])
    thud = pitch_drop_sine(dur, 180.0, 75.0, 60.0, 55.0)
    mixed = mix_layers(n, [(ping, 0.65), (thud, 0.6)])
    return [math.tanh(s * 1.4) for s in mixed]


def gen_c4_beep() -> list[float]:
    dur = 0.12
    n = int(dur * SAMPLE_RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        env = min(1.0, t / 0.003) * (1.0 - max(0.0, (t - 0.085) / 0.035))
        out[i] = (0.7 * math.sin(2.0 * math.pi * 2680.0 * t) + 0.3 * math.sin(2.0 * math.pi * 5360.0 * t)) * max(0.0, env) * 0.65
    return out


def gen_c4_explode() -> list[float]:
    dur = 1.4
    n = int(dur * SAMPLE_RATE)
    sub = pitch_drop_sine(dur, 120.0, 22.0, 14.0, 4.5)
    blast = lowpass(make_noise(n, 1901), 900.0)
    for i in range(n):
        blast[i] *= min(1.0, (i / SAMPLE_RATE) / 0.005) * math.exp(-3.2 * (i / SAMPLE_RATE))
    shrapnel = highpass(make_noise(n, 1902), 1400.0)
    for i in range(n):
        shrapnel[i] *= math.exp(-10.0 * (i / SAMPLE_RATE))
    mixed = mix_layers(n, [(sub, 1.4), (blast, 1.25), (shrapnel, 0.9)])
    return [math.tanh(s * 2.2) for s in mixed]


def gen_ui_buy() -> list[float]:
    dur = 0.12
    n = int(dur * SAMPLE_RATE)
    p1 = damped_partials(dur, [(1320.0, 0.5, 45.0)], start_time=0.0)
    p2 = damped_partials(dur, [(1980.0, 0.6, 38.0)], start_time=0.04)
    return [math.tanh(s * 1.2) for s in mix_layers(n, [(p1, 0.6), (p2, 0.7)])]


def main() -> None:
    audio_dir = os.path.join(os.path.dirname(os.path.dirname(__file__)), "assets", "audio")
    generators = {
        "ak47_shoot.wav": gen_ak47_shoot,
        "usp_shoot.wav": gen_usp_shoot,
        "reload_mag_out.wav": gen_reload_mag_out,
        "reload_mag_in.wav": gen_reload_mag_in,
        "reload_bolt.wav": gen_reload_bolt,
        "equip.wav": gen_equip,
        "empty_click.wav": gen_empty_click,
        "hit_body.wav": gen_hit_body,
        "hit_headshot.wav": gen_hit_headshot,
        "footstep.wav": gen_footstep,
        "knife_slash.wav": gen_knife_slash,
        "knife_swing.wav": gen_knife_slash,
        "knife_draw.wav": gen_knife_draw,
        "knife_stab.wav": gen_knife_stab,
        "knife_hit_body.wav": gen_knife_hit_body,
        "knife_hit_wall.wav": gen_knife_hit_wall,
        "awp_shoot.wav": gen_awp_shoot,
        "awp_bolt.wav": gen_awp_bolt,
        "deagle_shoot.wav": gen_deagle_shoot,
        "m4a1s_shoot.wav": gen_m4a1s_shoot,
        "scope_zoom.wav": gen_scope_zoom,
        "flashbang_explode.wav": gen_flashbang_explode,
        "flash_ring.wav": gen_flash_ring,
        "smoke_hiss.wav": gen_smoke_hiss,
        "he_explode.wav": gen_he_explode,
        "grenade_bounce.wav": gen_grenade_bounce,
        "c4_beep.wav": gen_c4_beep,
        "c4_explode.wav": gen_c4_explode,
        "ui_buy.wav": gen_ui_buy,
    }
    for filename, fn in generators.items():
        out_path = os.path.join(audio_dir, filename)
        samples = fn()
        write_wav(out_path, samples)
        print(f"Generated {out_path} ({len(samples)} samples)")


if __name__ == "__main__":
    main()
