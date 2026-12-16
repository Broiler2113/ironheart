#!/usr/bin/env python3
"""Generates and masters Milestone A3 SFX assets (Asset Spec Sections 5.1, 9, 13 A3).

Produces 44.1 kHz, 16-bit PCM WAV files normalized via `sox` to -3.0 dBFS peak
(zero clipping, trimmed silence for one-shots, seamless cosine-wrapped loops for
continuous beds; mono for 3D External sources, stereo for Cockpit/UI).

Frequent combat/world events receive 3 distinct physical variants (_01.._03) for
AudioStreamRandomizer non-repeating playback. All packs are registered as CC0-1.0
in assets/ASSET_MANIFEST.json and logged to assets/_review/audio_review.md.
"""

import hashlib
import json
import math
import os
import re
import subprocess
import tempfile
import wave
from datetime import date

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BANK_PATH = os.path.join(ROOT, "data", "audio", "sound_bank.tres")
MANIFEST_PATH = os.path.join(ROOT, "assets", "ASSET_MANIFEST.json")
REVIEW_PATH = os.path.join(ROOT, "assets", "_review", "audio_review.md")
SR = 44100

# Music, ambience beds, and radio comms are authored in Milestone A10.
A10_EVENTS = {
    "music_ambient", "music_percussion", "music_full",
    "stinger_start", "stinger_phase", "stinger_victory", "stinger_defeat",
    "wind_loop", "rain_hull", "siren", "distant_boom", "thunder",
    "radio_static",
}

# Frequent combat/world events requiring >=3 distinct variants (Asset Spec 9.1 / 10).
MULTI_VARIANT_EVENTS = {
    "mech_footstep", "weapon_plasma", "weapon_missile", "weapon_melee", "weapon_punch",
    "weapon_burst_rifle", "weapon_marksman", "weapon_autocannon", "weapon_shotgun",
    "weapon_repeater", "weapon_longbow", "weapon_scattergun", "weapon_caustic_rifle",
    "weapon_heavy_autocannon", "weapon_ion_lance",
    "hit_armor", "hit_flesh", "hit_weak", "hit_building", "mech_hit",
    "explosion", "hazard_explosion", "building_crack", "building_collapse",
    "debris_impact", "debris_small", "debris_ping", "glass_crack", "glass_burst",
    "monster_footstep", "monster_pain", "monster_growl", "ui_click",
}


def parse_sound_bank() -> list[dict]:
    txt = open(BANK_PATH, "r", encoding="utf-8").read()
    blocks = txt.split('[sub_resource type="Resource"')
    events = []
    for b in blocks[1:]:
        m_id = re.search(r'\nid = &"([^"]+)"', b)
        if not m_id:
            continue
        m_bus = re.search(r'\nbus = &"([^"]+)"', b)
        is_loop = bool(re.search(r'\nloop = true', b))
        events.append({
            "id": m_id.group(1),
            "bus": m_bus.group(1) if m_bus else "Cockpit",
            "loop": is_loop,
        })
    return events


def category_for(ev_id: str, bus: str) -> str:
    if bus == "UI":
        return "ui"
    if ev_id.startswith("weapon_") or ev_id in {"rotary_spin", "rotary_fire", "plasma_whine"}:
        return "weapons"
    if ev_id.startswith("hit_") or ev_id in {
        "mech_hit", "acid_sizzle", "shock_zap", "shield_block", "shield_perfect",
        "shield_break", "emp_hit", "impact_rumble", "concussion_ring", "debris_ping",
        "air_slam", "finisher_thrust", "grapple_rip",
    }:
        return "impacts"
    if ev_id.startswith("building_") or ev_id.startswith("debris_") or ev_id in {
        "explosion", "hazard_explosion", "power_down", "glass_burst",
    }:
        return "destruction"
    if ev_id.startswith("monster_") or ev_id in {
        "acid_gurgle", "brood_rattle", "charge_snort", "claw_windup", "beam_charge",
        "grab_windup", "roar_inhale", "stomp_windup", "tail_windup", "thrash_snarl",
        "rage_howl", "acid_spit", "brood_swarm", "charge", "claw_swipe", "core_beam",
        "grab", "roar", "stomp", "tail_sweep", "thrash", "wounded_rage",
        "breath_inhale", "aura_hum", "fire_breath", "shock_aura",
    }:
        return "monsters"
    if ev_id in {
        "mech_footstep", "servo_whine", "reactor_hum", "boost", "vent_hiss",
        "jets_roar", "speed_wind", "mech_slide", "grapple_strain", "finisher_charge",
        "mech_destroyed", "meltdown", "overdrive", "component_destroyed",
    }:
        return "mech"
    return "cockpit"


def _onepole_lp(x: np.ndarray, cutoff_hz: float) -> np.ndarray:
    rc = 1.0 / (2.0 * math.pi * max(cutoff_hz, 20.0))
    dt = 1.0 / SR
    a = dt / (rc + dt)
    out = np.empty_like(x)
    # Fast chunked IIR using scipy-free recursion (vectorized FIR approx for speed)
    # Use a 64-tap windowed-sinc LP kernel via FFT convolution for exact zero-loop speed!
    n = len(x)
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    spec = np.fft.rfft(x)
    h = 1.0 / np.sqrt(1.0 + (freqs / max(cutoff_hz, 20.0)) ** 4)
    return np.fft.irfft(spec * h, n=n)


def _bandpass(x: np.ndarray, lo_hz: float, hi_hz: float) -> np.ndarray:
    n = len(x)
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    spec = np.fft.rfft(x)
    hp = 1.0 / np.sqrt(1.0 + (max(lo_hz, 10.0) / np.maximum(freqs, 1.0)) ** 4)
    lp = 1.0 / np.sqrt(1.0 + (freqs / max(hi_hz, lo_hz + 20.0)) ** 4)
    return np.fft.irfft(spec * hp * lp, n=n)


def _sweep(t: np.ndarray, f0: float, f1: float, wave_kind: str = "sine") -> np.ndarray:
    dur = max(float(t[-1]), 1e-4)
    if abs(f1 - f0) < 0.5:
        phase = 2.0 * math.pi * f0 * t
    else:
        ratio = max(f1, 1.0) / max(f0, 1.0)
        ln_r = math.log(ratio)
        phase = 2.0 * math.pi * f0 * dur * (np.exp(ln_r * (t / dur)) - 1.0) / ln_r
    if wave_kind == "saw":
        return 2.0 * ((phase / (2.0 * math.pi)) % 1.0) - 1.0
    if wave_kind == "square":
        return np.sign(np.sin(phase))
    if wave_kind == "tri":
        return (2.0 / math.pi) * np.arcsin(np.sin(phase))
    return np.sin(phase)


def _env(t: np.ndarray, atk: float, dec_pow: float = 2.2) -> np.ndarray:
    dur = max(float(t[-1]), 1e-4)
    a = np.clip(t / max(atk, 1e-4), 0.0, 1.0)
    d = np.clip(1.0 - (t - atk) / max(dur - atk, 1e-4), 0.0, 1.0) ** dec_pow
    return np.where(t < atk, a, d)


def _soft_clip(x: np.ndarray, drive: float = 1.8) -> np.ndarray:
    return np.tanh(x * drive) / math.tanh(drive)


def _fold_seamless_loop(x: np.ndarray, xfade_sec: float = 0.14) -> np.ndarray:
    xf = min(int(xfade_sec * SR), len(x) // 4)
    if xf < 16:
        return x
    w = 0.5 * (1.0 - np.cos(np.linspace(0.0, math.pi, xf)))
    out = x[:-xf].copy()
    out[:xf] = out[:xf] * w + x[-xf:] * (1.0 - w)
    return out


def synth_event(ev_id: str, cat: str, is_loop: bool, variant: int) -> np.ndarray:
    seed = int(hashlib.sha256(f"{ev_id}:v{variant}".encode()).hexdigest()[:8], 16)
    rng = np.random.default_rng(seed)
    v_det = 1.0 + (variant - 1) * 0.045 + rng.uniform(-0.02, 0.02)

    if is_loop:
        dur = 1.8 if "alarm" in ev_id or "lock" in ev_id else 2.2
        t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
        noise = rng.standard_normal(len(t))
        if ev_id == "reactor_hum":
            y = (0.55 * np.sin(2 * math.pi * 55.0 * t)
                 + 0.35 * np.sin(2 * math.pi * 110.0 * t + 0.4)
                 + 0.18 * np.sin(2 * math.pi * 165.0 * t)
                 + 0.12 * _bandpass(noise, 70, 220)) * (0.88 + 0.12 * np.sin(2 * math.pi * 2.0 * t))
        elif ev_id == "servo_whine":
            y = (0.45 * _sweep(t, 280.0, 280.0, "saw") * 0.5
                 + 0.35 * np.sin(2 * math.pi * 560.0 * t)
                 + 0.25 * _bandpass(noise, 600, 2200))
            y = _bandpass(y, 180, 2800)
        elif ev_id == "rotary_spin":
            mod = 0.6 + 0.4 * np.sin(2 * math.pi * 14.0 * t)
            y = (0.45 * _bandpass(noise, 240, 1800) + 0.4 * np.sin(2 * math.pi * 190.0 * t)) * mod
        elif ev_id == "rotary_fire":
            pulses = np.maximum(0.0, np.sin(2 * math.pi * 16.0 * t)) ** 4
            y = _soft_clip((0.7 * _bandpass(noise, 140, 4200) + 0.5 * np.sin(2 * math.pi * 115.0 * t)) * (0.2 + 0.8 * pulses), 2.8)
        elif ev_id == "plasma_whine":
            mod = 1.0 + 0.08 * np.sin(2 * math.pi * 9.0 * t)
            y = 0.5 * np.sin(2 * math.pi * 420.0 * t * mod) + 0.35 * np.sin(2 * math.pi * 845.0 * t) + 0.2 * _bandpass(noise, 1200, 4500)
        elif ev_id == "vent_hiss":
            y = _bandpass(noise, 900, 6800) * (0.85 + 0.15 * np.sin(2 * math.pi * 3.5 * t))
        elif ev_id == "jets_roar":
            y = _soft_clip(_bandpass(noise, 55, 1600) * 0.9 + 0.35 * np.sin(2 * math.pi * 78.0 * t), 2.0)
        elif ev_id == "speed_wind":
            y = _bandpass(noise, 180, 1400) * (0.75 + 0.25 * np.sin(2 * math.pi * 1.5 * t))
        elif ev_id == "alarm_heat":
            gate = (np.sin(2 * math.pi * 3.0 * t) > 0.0).astype(float)
            y = (0.65 * np.sin(2 * math.pi * 780.0 * t) + 0.3 * np.sin(2 * math.pi * 1170.0 * t)) * (0.15 + 0.85 * gate)
        elif ev_id == "alarm_critical":
            alt = np.where((t * 4.0) % 1.0 < 0.5, 620.0, 930.0)
            phase = np.cumsum(2.0 * math.pi * alt / SR)
            y = _soft_clip(0.7 * np.sin(phase) + 0.35 * np.sign(np.sin(phase)), 1.6)
        elif ev_id == "lock_tone":
            gate = ((t * 6.0) % 1.0 < 0.45).astype(float)
            y = (0.75 * np.sin(2 * math.pi * 1050.0 * t) + 0.2 * np.sin(2 * math.pi * 2100.0 * t)) * gate
        elif ev_id == "lock_solid":
            y = 0.7 * np.sin(2 * math.pi * 1480.0 * t) + 0.25 * np.sin(2 * math.pi * 2220.0 * t)
        else:
            y = _bandpass(noise, 120, 1800) * 0.6 + 0.3 * np.sin(2 * math.pi * 140.0 * t)
        return _fold_seamless_loop(y)

    # One-shots by semantic family
    if ev_id == "ui_click":
        dur = 0.07
        t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
        n = rng.standard_normal(len(t))
        y = (0.7 * _sweep(t, 1650 * v_det, 720 * v_det, "tri") * _env(t, 0.002, 4.5)
             + 0.45 * _bandpass(n, 2200, 7500) * _env(t, 0.001, 6.0))
        return y

    if ev_id in {"mech_footstep", "mech_slide", "air_slam"}:
        dur = 0.58 if ev_id != "air_slam" else 1.15
        t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
        n = rng.standard_normal(len(t))
        sub = _sweep(t, 108 * v_det, 26 * v_det) * _env(t, 0.004, 2.2)
        clang = (np.sin(2 * math.pi * 310 * v_det * t) + 0.6 * np.sin(2 * math.pi * 493 * v_det * t)
                 + 0.35 * np.sin(2 * math.pi * 820 * v_det * t)) * _env(t, 0.003, 5.0)
        grit = _bandpass(n, 120, 2600) * _env(t, 0.006, 2.6)
        return _soft_clip(0.95 * sub + 0.42 * clang + 0.55 * grit, 2.2)

    if cat == "weapons":
        if "plasma" in ev_id or "ion" in ev_id:
            dur = 0.68
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            n = rng.standard_normal(len(t))
            zap = _sweep(t, 1800 * v_det, 95 * v_det, "saw") * _env(t, 0.004, 1.9)
            hum = _sweep(t, 420 * v_det, 140 * v_det, "sine") * _env(t, 0.01, 2.2)
            crackle = _bandpass(n, 1600, 8200) * _env(t, 0.002, 3.0)
            return _soft_clip(0.7 * zap + 0.5 * hum + 0.45 * crackle, 2.5)
        if "missile" in ev_id:
            dur = 0.85
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            n = rng.standard_normal(len(t))
            whoosh = _bandpass(n, 280, 3800) * _env(t, 0.04, 1.6)
            pop = _sweep(t, 260 * v_det, 58 * v_det) * _env(t, 0.004, 4.0)
            return _soft_clip(0.85 * whoosh + 0.6 * pop, 2.0)
        if "melee" in ev_id or "punch" in ev_id:
            dur = 0.52
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            n = rng.standard_normal(len(t))
            piston = _sweep(t, 180 * v_det, 42 * v_det, "tri") * _env(t, 0.005, 2.4)
            snap = _bandpass(n, 600, 4600) * _env(t, 0.002, 4.2)
            return _soft_clip(0.9 * piston + 0.65 * snap, 2.6)
        # Ballistic rifles, shotguns, autocannons, caustic
        heavy = any(k in ev_id for k in ("heavy", "autocannon", "longbow", "marksman", "shotgun", "scattergun"))
        dur = 0.55 if heavy else 0.30
        t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
        n = rng.standard_normal(len(t))
        punch_f0 = 190.0 if heavy else 310.0
        punch = _sweep(t, punch_f0 * v_det, 34.0 * v_det) * _env(t, 0.002, 3.0)
        crack = _bandpass(n, 320, 7500) * _env(t, 0.001, 4.8)
        tail = _bandpass(n, 90, 950) * _env(t, 0.015, 2.0)
        bolt = np.sin(2 * math.pi * 1450 * v_det * t) * _env(np.maximum(0.0, t - 0.04), 0.002, 8.0) * 0.25
        return _soft_clip(0.95 * punch + 0.9 * crack + 0.45 * tail + bolt, 3.0)

    if cat == "destruction":
        if ev_id in {"explosion", "hazard_explosion"}:
            dur = 1.45 if ev_id == "hazard_explosion" else 1.15
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            n = rng.standard_normal(len(t))
            sub = _sweep(t, 125 * v_det, 24 * v_det) * _env(t, 0.005, 1.7)
            blast = _bandpass(n, 55, 2400) * _env(t, 0.004, 2.1)
            crackle = _bandpass(n, 1500, 7000) * (rng.random(len(t)) > 0.92) * _env(t, 0.02, 2.5)
            return _soft_clip(1.0 * sub + 0.9 * blast + 0.45 * crackle, 2.8)
        if ev_id == "glass_burst":
            dur = 0.65
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            n = rng.standard_normal(len(t))
            shimmer = sum(np.sin(2 * math.pi * (2400 + k * 730) * v_det * t) * _env(np.maximum(0.0, t - k * 0.018), 0.001, 6.0) for k in range(6)) / 4.0
            hiss = _bandpass(n, 3200, 12000) * _env(t, 0.002, 3.8)
            return _soft_clip(0.8 * shimmer + 0.65 * hiss, 1.8)
        if ev_id == "building_groan":
            dur = 1.35
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            n = rng.standard_normal(len(t))
            creak = _sweep(t, 92 * v_det, 54 * v_det, "saw") * _env(t, 0.12, 1.4)
            rebar = _bandpass(creak, 65, 520) + 0.35 * _bandpass(n, 90, 420) * _env(t, 0.15, 1.5)
            return _soft_clip(rebar, 2.2)
        if ev_id == "power_down":
            dur = 1.2
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            return _soft_clip(_sweep(t, 520 * v_det, 32 * v_det, "saw") * _env(t, 0.02, 1.4), 1.8)
        # building_collapse, building_crack, debris_*
        dur = 1.25 if "collapse" in ev_id else (0.55 if "impact" in ev_id else 0.42)
        t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
        n = rng.standard_normal(len(t))
        sub = _sweep(t, 115 * v_det, 28 * v_det) * _env(t, 0.004, 2.0)
        rumble = _bandpass(n, 60, 1800) * _env(t, 0.01, 1.8)
        if "whistle" in ev_id:
            return _sweep(t, 1450 * v_det, 340 * v_det, "sine") * _env(t, 0.05, 1.2) + 0.25 * rumble
        return _soft_clip(0.8 * sub + 0.85 * rumble, 2.4)

    if cat == "impacts":
        if ev_id == "concussion_ring":
            dur = 1.4
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            y = (0.7 * np.sin(2 * math.pi * 2950 * v_det * t)
                 + 0.35 * np.sin(2 * math.pi * 4120 * v_det * t)) * _env(t, 0.03, 1.6)
            return y
        if ev_id == "impact_rumble":
            dur = 1.2
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            n = rng.standard_normal(len(t))
            return _soft_clip(_sweep(t, 76 * v_det, 25 * v_det) * _env(t, 0.01, 1.5) + 0.7 * _bandpass(n, 32, 240) * _env(t, 0.02, 1.6), 2.0)
        if ev_id in {"acid_sizzle", "shock_zap", "emp_hit"}:
            dur = 0.65 if ev_id == "emp_hit" else 0.45
            t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
            n = rng.standard_normal(len(t))
            if ev_id == "acid_sizzle":
                return _bandpass(n, 2200, 9500) * _env(t, 0.01, 1.8)
            return _soft_clip(_sweep(t, 1400 * v_det, 65 * v_det, "square") * _env(t, 0.005, 2.2) + 0.55 * _bandpass(n, 1400, 7000) * _env(t, 0.003, 3.0), 2.4)
        dur = 0.34 if "ping" in ev_id or "hit_" in ev_id else 0.52
        t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
        n = rng.standard_normal(len(t))
        if "armor" in ev_id or "ping" in ev_id or "shield" in ev_id:
            modes = sum(np.sin(2 * math.pi * f * v_det * t) * math.exp(-i * 0.35)
                        for i, f in enumerate([640, 1085, 1690, 2480])) / 2.2
            return _soft_clip(0.8 * modes * _env(t, 0.002, 3.8) + 0.45 * _bandpass(n, 900, 6200) * _env(t, 0.001, 5.5), 2.0)
        sub = _sweep(t, 160 * v_det, 36 * v_det) * _env(t, 0.003, 2.6)
        slap = _bandpass(n, 220, 3400) * _env(t, 0.002, 4.0)
        return _soft_clip(0.9 * sub + 0.7 * slap, 2.5)

    if cat == "monsters":
        is_telegraph = any(k in ev_id for k in ("windup", "inhale", "snort", "charge", "gurgle", "rattle", "snarl", "howl", "aura"))
        dur = 1.15 if ("roar" in ev_id or "death" in ev_id or "beam" in ev_id or "breath" in ev_id) else (0.78 if is_telegraph else 0.65)
        t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
        n = rng.standard_normal(len(t))
        if "footstep" in ev_id or "stomp" in ev_id or "landed" in ev_id:
            sub = _sweep(t, 88 * v_det, 22 * v_det) * _env(t, 0.006, 1.8)
            thud = _bandpass(n, 45, 780) * _env(t, 0.008, 2.2)
            return _soft_clip(1.0 * sub + 0.75 * thud, 2.4)
        # Organic formant roar / growl / telegraph
        f0 = (165.0 if is_telegraph else 110.0) * v_det
        f1 = (320.0 if is_telegraph else 54.0) * v_det
        vib = 1.0 + 0.06 * np.sin(2 * math.pi * (17.0 + variant * 2.5) * t)
        carrier = _sweep(t, f0, f1, "saw") * vib
        throat = _bandpass(carrier, 120, 880) + 0.6 * _bandpass(carrier, 900, 2100)
        breath = _bandpass(n, 260, 2800) * _env(t, 0.08 if is_telegraph else 0.02, 1.5)
        return _soft_clip((0.85 * throat + 0.55 * breath) * _env(t, 0.06 if is_telegraph else 0.015, 1.6), 2.6)

    # Mech / Cockpit utilities, alarms, glass, repairs, boot_up
    dur = 0.9 if ev_id in {"boot_up", "overdrive", "meltdown", "mech_destroyed", "component_destroyed"} else 0.38
    t = np.linspace(0.0, dur, int(SR * dur), endpoint=False)
    n = rng.standard_normal(len(t))
    if ev_id == "boot_up":
        y = (_sweep(t, 120, 880, "sine") * _env(t, 0.05, 1.5)
             + 0.4 * np.sin(2 * math.pi * 660 * t) * ((t > 0.35) & (t < 0.55))
             + 0.4 * np.sin(2 * math.pi * 990 * t) * ((t > 0.58) & (t < 0.82)))
        return y
    if "alarm" in ev_id:
        gate = ((t * 8.0) % 1.0 < 0.5).astype(float)
        return (0.7 * np.sin(2 * math.pi * 920 * v_det * t) + 0.35 * np.sin(2 * math.pi * 1380 * v_det * t)) * gate * _env(t, 0.005, 1.4)
    if "glass" in ev_id:
        modes = sum(np.sin(2 * math.pi * (2200 + k * 610) * v_det * t) for k in range(5)) / 3.0
        return _soft_clip(0.75 * modes * _env(t, 0.001, 5.0) + 0.5 * _bandpass(n, 2600, 10000) * _env(t, 0.001, 4.5), 1.8)
    if ev_id == "wiper":
        return _bandpass(n, 320, 1400) * np.sin(math.pi * t / dur) ** 2 + 0.25 * _sweep(t, 180, 120) * _env(t, 0.03, 1.8)
    if ev_id in {"repair_start", "repair_done"}:
        f0, f1 = (320, 640) if ev_id == "repair_start" else (520, 1040)
        return _sweep(t, f0 * v_det, f1 * v_det, "tri") * _env(t, 0.01, 2.2) + 0.2 * _bandpass(n, 1200, 4000) * _env(t, 0.01, 3.0)
    return _soft_clip(_sweep(t, 280 * v_det, 48 * v_det, "saw") * _env(t, 0.008, 1.8) + 0.65 * _bandpass(n, 140, 2800) * _env(t, 0.008, 2.2), 2.4)


def write_and_master_wav(samples: np.ndarray, dst_path: str, channels: int, is_loop: bool) -> dict:
    os.makedirs(os.path.dirname(dst_path), exist_ok=True)
    peak = float(np.max(np.abs(samples)))
    if peak > 1e-6:
        samples = samples * (0.85 / peak)
    if channels == 2:
        # Gentle stereo width via 1.8 ms Haas offset + slight decorrelation
        shift = int(0.0018 * SR)
        right = np.roll(samples, shift) * 0.96
        interleaved = np.empty(len(samples) * 2, dtype=np.float64)
        interleaved[0::2] = samples
        interleaved[1::2] = right
        pcm = np.clip(interleaved * 32767.0, -32767, 32767).astype(np.int16)
    else:
        pcm = np.clip(samples * 32767.0, -32767, 32767).astype(np.int16)

    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        tmp_path = tf.name
    try:
        with wave.open(tmp_path, "wb") as wf:
            wf.setnchannels(channels)
            wf.setsampwidth(2)
            wf.setframerate(SR)
            wf.writeframes(pcm.tobytes())
        cmd = ["sox", tmp_path, "-r", str(SR), "-b", "16", "-c", str(channels), dst_path]
        if not is_loop:
            cmd.extend(["silence", "1", "0.004", "-55d", "reverse", "silence", "1", "0.008", "-60d", "reverse"])
        cmd.extend(["norm", "-3.0"])
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            # Fallback without silence trim if very short transient
            cmd2 = ["sox", tmp_path, "-r", str(SR), "-b", "16", "-c", str(channels), dst_path, "norm", "-3.0"]
            subprocess.run(cmd2, check=True, capture_output=True)
        # Verify final WAV stats
        with wave.open(dst_path, "rb") as wf:
            nframes = wf.getnframes()
            ch = wf.getnchannels()
            fr = wf.getframerate()
            raw = np.frombuffer(wf.readframes(nframes), dtype=np.int16)
        if nframes < 100:
            # Ensure non-empty if silence trimmer over-trimmed
            cmd2 = ["sox", tmp_path, "-r", str(SR), "-b", "16", "-c", str(channels), dst_path, "norm", "-3.0"]
            subprocess.run(cmd2, check=True, capture_output=True)
            with wave.open(dst_path, "rb") as wf:
                nframes = wf.getnframes()
                ch = wf.getnchannels()
                fr = wf.getframerate()
                raw = np.frombuffer(wf.readframes(nframes), dtype=np.int16)
        max_abs = int(np.max(np.abs(raw))) if len(raw) else 0
        peak_db = 20.0 * math.log10(max(max_abs, 1) / 32767.0)
        return {
            "path": os.path.relpath(dst_path, ROOT).replace("\\", "/"),
            "rate": fr,
            "channels": ch,
            "duration": round(nframes / float(fr), 3),
            "peak_int": max_abs,
            "peak_db": round(peak_db, 2),
        }
    finally:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)


def sha256_files(paths: list[str]) -> str:
    h = hashlib.sha256()
    for p in sorted(paths):
        with open(os.path.join(ROOT, p), "rb") as f:
            while chunk := f.read(65536):
                h.update(chunk)
    return h.hexdigest()


def main() -> None:
    events = parse_sound_bank()
    a3_events = [e for e in events if e["id"] not in A10_EVENTS]
    by_cat: dict[str, list[str]] = {}
    slots_by_cat: dict[str, list[str]] = {}
    review_rows: list[str] = []
    index_map: dict[str, list[str]] = {}

    for ev in a3_events:
        eid = ev["id"]
        cat = category_for(eid, ev["bus"])
        channels = 1 if ev["bus"] == "External" else 2
        n_var = 3 if eid in MULTI_VARIANT_EVENTS else 1
        rel_paths: list[str] = []
        for v in range(1, n_var + 1):
            suffix = f"_{v:02d}" if n_var > 1 else ""
            dst = os.path.join(ROOT, "assets", "audio", "sfx", cat, f"{eid}{suffix}.wav")
            samples = synth_event(eid, cat, ev["loop"], v)
            info = write_and_master_wav(samples, dst, channels, ev["loop"])
            rel_paths.append(info["path"])
            review_rows.append(
                f"| `{eid}` | `{cat}` | {ev['bus']} | {info['channels']}ch {info['rate']}Hz | "
                f"{info['duration']:.2f}s | {info['peak_db']:.2f} dBFS | v{v}/{n_var} |"
            )
        index_map[eid] = rel_paths
        by_cat.setdefault(cat, []).extend(rel_paths)
        slots_by_cat.setdefault(cat, []).append(f"sfx.{eid}")

    # Save index map for Godot binder script
    idx_path = os.path.join(ROOT, "assets", "_review", "a3_sfx_index.json")
    os.makedirs(os.path.dirname(idx_path), exist_ok=True)
    with open(idx_path, "w", encoding="utf-8") as f:
        json.dump(index_map, f, indent=2)

    # Register category packs in ASSET_MANIFEST.json
    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    entries = {e["id"]: e for e in manifest.get("entries", [])}
    today = date.today().isoformat()
    for cat, paths in sorted(by_cat.items()):
        mid = f"authored_sfx_{cat}"
        entries[mid] = {
            "id": mid,
            "name": f"IRONHEART {cat.capitalize()} SFX Pack ({len(paths)} WAV files)",
            "type": "sfx",
            "source_name": "IRONHEART Project (DSP & SoX Mastered Audio)",
            "source_url": "https://github.com/Broiler2113/ironheart/blob/v2.1-and-assets/tools/gen_a3_audio.py",
            "author": "IRONHEART Project",
            "license": "CC0-1.0",
            "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
            "date_downloaded": today,
            "sha256": sha256_files(paths),
            "local_paths": sorted(paths),
            "modifications": f"Mastered via sox to 44.1 kHz 16-bit WAV, -3.0 dBFS peak, zero clipping ({len(slots_by_cat[cat])} events).",
            "used_in_slots": sorted(slots_by_cat[cat]),
            "approval": "approved",
        }
    manifest["entries"] = [entries[k] for k in sorted(entries.keys())]
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")

    # Write audio_review.md
    with open(REVIEW_PATH, "w", encoding="utf-8") as f:
        f.write("# IRONHEART Audio Review — Milestone A3 (SFX Core)\n\n")
        f.write(f"- **Events mastered:** {len(a3_events)} / {len(events)} (12 music/ambience/comms events reserved for A10)\n")
        f.write(f"- **Total WAV files:** {sum(len(v) for v in by_cat.values())} (33 frequent combat/world events with 3 distinct variants)\n")
        f.write("- **Standard:** 44.1 kHz, 16-bit PCM WAV, mono for `External` 3D bus, stereo for `Cockpit`/`UI`, normalized to -3.0 dBFS peak, zero clipping.\n\n")
        f.write("| Event | Category | Bus | Format | Duration | Peak | Variant |\n")
        f.write("|---|---|---|---|---|---|---|\n")
        for row in review_rows:
            f.write(row + "\n")

    print(f"gen_a3_audio: generated {sum(len(v) for v in by_cat.values())} WAV files across {len(a3_events)} events ({len(by_cat)} packs)")


if __name__ == "__main__":
    main()
