#!/usr/bin/env python3
"""Spec v2.4 R2: cuts, layers and masters the recordings into the game's sounds.

    python3 tools/fetch_audio.py && python3 tools/derive_audio.py [name...]
    godot --headless --path . --import && python3 tools/gen_credits.py

A recipe is a list of layers: (recording, start in seconds, speed, gain, delay
in seconds, ffmpeg filter, length in seconds), the last three optional. A tuple
in place of the recording, start or speed gives each variant its own; a tuple
shorter than the variants goes round, so layers of 3 and 2 takes make 6 sounds.
Only cutting, resampling, filtering, mixing and saturation: nothing here makes a
sound of its own.
"""
import functools
import hashlib
import json
import multiprocessing
import os
import re
import subprocess
import sys
import wave

import numpy as np

import fetch_audio
from fetch_blood import MANIFEST, ROOT

SR = 44100
PEAK = 10 ** (-3 / 20)  # -3 dBFS
OUT = os.path.join(ROOT, "assets", "audio")
SPEEDS = (1.0, 0.94, 1.06, 0.97, 1.03, 0.91)  # per variant, on top of the layers' own
MONO = ("destruction", "monsters")  # played in 3D; the rest are the cockpit's

# What lands or goes off: every layer starts at its hardest moment, so that the sound hits with the picture
HITS = ("stomp", "monster_footstep", "monster_landed", "explosion", "hazard_explosion", "weapon_siege_cannon", "weapon_grenade_launcher", "weapon_napalm_lobber",
    "weapon_gauss", "weapon_rail_driver", "weapon_hand_cannon", "weapon_equalizer", "weapon_thunder_cannon",
    "air_slam", "hit_weak", "shield_block", "emp_hit", "body_hit", "monster_sever",
    "blood_splash", "hide_tear", "flesh_land", "blood_step",
    "glass_splat", "glass_drip", "hull_splat", "flesh_slap", "wood_break", "brick_break", "steel_land")
RASP = "tremolo=f=61:d=0.55"  # a throat that rattles

# folder -> sound -> (variants, seconds, layers)
SFX = {
    "weapons": {
        "weapon_burst_rifle": (6, 0.55, [("hmg", (0.175, 0.349, 0.524, 0.878, 1.053, 1.227), 1.0, 1.0, 0.0, "", 0.16), ("hmg", 1.57, 1.0, 0.8), (("cannon", "cannon_short", "cannon"), (0.13, 0.24, 6.37), 1.5, 0.5)]),
        "weapon_repeater": (6, 0.5, [("handgun", 0.0, 0.75, 1.0), ("hmg", (1.227, 0.524, 0.175, 1.053, 0.349, 0.878), 1.25, 0.7, 0.0, "", 0.14), ("hmg", 1.57, 1.25, 0.5)]),
        "weapon_marksman": (3, 1.3, [("gunshot", 0.0, 0.85, 1.0), ("cannon", (0.13, 6.37, 0.13), 1.0, 0.8)]),
        "weapon_longbow": (3, 1.5, [("railgun2", 0.0, 0.9, 1.0), ("cannon", (6.37, 0.13, 6.37), 0.9, 0.8)]),
        "weapon_autocannon": (6, 0.7, [("tank", (0.0, 3.46, 8.56), 1.15, 1.0), (("hmg", "cannon_short"), (1.57, 0.24), (0.8, 1.3), 0.6)]),
        "weapon_heavy_autocannon": (6, 1.0, [("tank", (3.46, 8.56, 0.0), 0.8, 1.0), (("cannon2", "cannon_deep"), (0.12, 0.02), 0.9, 0.7)]),
        "weapon_shotgun": (3, 1.1, [("shotgun", 0.0, 0.85, 1.0), (("grenade", "cannon_boom", "cannon_short"), (0.0, 0.02, 0.24), 1.0, 0.7)]),
        "weapon_scattergun": (3, 1.2, [("shotgun_clink", 0.18, 0.8, 1.0), (("shotgun", "cannon_short", "cannon_boom"), (0.0, 0.24, 0.02), (0.7, 0.8, 1.0), 0.8)]),
        "weapon_plasma": (3, 1.2, [("plasma", 0.0, 0.9, 1.0), ("plasma_round", 0.4, 0.8, 0.7), (("deep_boom", "cannon_deep", "cannon_boom"), (0.06, 0.02, 0.02), (1.6, 1.1, 1.0), 0.5)]),
        "weapon_caustic_rifle": (6, 0.42, [("laser_x3", (0.31, 2.17, 4.49), 0.8, 1.0), (("squirt", "squish_stabs"), (0.0, 10.56), 0.8, 0.8)]),
        "weapon_ion_lance": (3, 1.5, [("railgun", (0.0, 2.95, 0.0), 0.9, 1.0), ("zap", 0.0, 0.8, 0.5), ("cannon2", 0.12, 1.0, 0.5)]),
        "weapon_siege_cannon": (4, 2.8, [("tank", (3.4, 8.5, 0.0), 0.68, 1.0), (("cannon", "cannon2"), (0.1, 0.2), 0.72, 0.9), ("bomb", 0.0, 0.6, 0.7), ("explosion4", 0.0, 0.8, 0.5), ("clamp", 2.27, 0.8, 0.3, 1.2)]),
        "weapon_grenade_launcher": (4, 0.9, [("cannon_short", 0.24, (1.2, 1.35), 1.0), ("rocket", 0.7, 1.3, 0.5), ("tube_hum", 6.0, 0.8, 0.2), ("ratchet", 0.65, 1.2, 0.2, 0.35)]),
        "weapon_napalm_lobber": (4, 1.2, [("cannon_short", 0.24, (1.0, 1.1), 1.0), ("fire_whoosh", 0.03, 1.3, 0.8, 0.02), ("tube_hits", (38.3, 58.4), 0.6, 0.4), ("flamewind", 4.2, 1.2, 0.3, 0.1)]),
        "weapon_gauss": (3, 2.2, [("railgun", (0.0, 2.95), 0.75, 1.0), ("tank", (3.4, 8.5, 0.0), 0.75, 0.9), ("cannon2", 0.2, 0.7, 0.5), ("mega_charge", 9.1, 0.7, 0.35, 0.02)]),
        "weapon_rail_driver": (3, 1.7, [("railgun", (2.95, 0.0), 1.0, 1.0), ("cannon", (0.1, 6.37), 0.9, 0.9), ("zap", 1.38, 0.9, 0.3, 0.02)]),
        "weapon_hand_cannon": (4, 1.1, [("gunshot", 0.0, (0.72, 0.78), 1.0), ("cannon_short", 0.24, 1.1, 0.7), ("shotgun", 0.0, 0.8, 0.6)]),
        "weapon_equalizer": (4, 1.2, [("handgun", 0.0, 0.6, 0.8), ("cannon", (0.1, 6.37), (1.0, 1.08), 1.0), ("grenade", 0.0, 1.1, 0.5), ("metal_impact", 0.04, 0.9, 0.2, 0.06)]),
        "weapon_thunder_cannon": (4, 1.4, [("cannon2", 0.2, 0.9, 1.0), ("zap", 1.38, 0.8, 0.7), ("electricity", (0.0, 1.6, 2.4), 0.9, 0.45, 0.02), ("tank", (3.4, 8.5), 0.9, 0.7)]),
        "weapon_missile": (6, 1.4, [("rocket", 0.7, 1.0, 1.0), (("grenade", "cannon_short", "cannon_boom"), (0.0, 0.24, 0.02), 1.3, 0.6), ("rocket_loop", (2.0, 1.2, 0.6, 2.4), 1.2, 0.3)]),
        "weapon_melee": (6, 0.9, [(("metal_hit", "sword_hits", "sword_hits"), (0.0, 8.0, 18.92), (0.8, 0.6, 0.65), 1.0), (("big_impact", "cannon_deep"), (0.0, 0.24), 1.0, 0.7), ("swoosh_low", 0.15, 1.0, 0.4)]),
        "weapon_punch": (6, 0.8, [(("pipe_hit", "tube_hits", "tube_hits"), (0.0, 38.36, 58.44), (0.8, 1.0, 0.9), 1.0), (("punch", "blunt_hits"), (0.0, 4.97), 0.7, 0.8), ("big_impact", 0.0, 1.1, 0.8)]),
    },
    "mech": {
        "mech_footstep": (6, 0.95, [(("robot_step1", "robot_step2", "robot_step5", "prime_steps", "prime_steps", "prime_steps"), (0.55, 0.25, 0.95, 3.84, 5.87, 9.98), 0.8, 1.0),
            (("big_impact", "robot_walk"), (0.0, 7.14), (0.8, 1.2), 0.45)]),
        "boost": (3, 1.0, [("rocket_loop", (1.0, 0.4, 2.2), 1.1, 1.0), ("air_release", (0.0, 6.64, 7.02), 0.9, 0.8)]),
        "mech_slide": (1, 1.4, [("girders", 32.0, 0.7, 1.0), ("gravel", 0.0, 0.7, 0.8)]),
        "overdrive": (1, 2.1, [("charging", 2.2, 1.1, 1.0), ("zap", 1.38, 0.8, 0.7, 1.3), ("deep_boom", 0.06, 1.3, 0.8, 1.3)]),
        "meltdown": (1, 2.6, [("power_down", 0.08, 0.9, 1.0), ("deep_boom", 0.06, 0.8, 1.0), ("groan", 0.0, 0.7, 0.6, 0.4)]),
        "component_destroyed": (1, 1.7, [("explosion4", 0.0, 1.0, 1.0), ("metal_impact", 0.04, 0.7, 0.7, 0.04), ("sparks", 0.55, 1.0, 0.3, 0.3)]),
        "mech_destroyed": (1, 3.2, [("explosion1", 0.35, 0.8, 1.0), ("metal_hit", 0.0, 0.6, 0.6, 0.1), ("collapse_loud", 0.13, 0.8, 0.6, 0.5)]),
        "finisher_charge": (1, 1.6, [("charging", 1.7, 1.25, 1.0), ("servos", 21.9, 0.9, 0.4)]),
        "grapple_strain": (1, 1.5, [("groan", 0.0, 0.9, 1.0), ("chair_hydraulic", 0.1, 0.7, 0.6), ("girders", 32.0, 0.6, 0.4)]),
    },
    "cockpit": {
        "alarm_damage": (1, 0.58, [("bad_beep", 0.0, 1.0, 1.0)]),
        "overheat": (1, 1.1, [("air_release", 0.0, 0.8, 1.0), ("bad_beep", 0.0, 0.8, 0.5)]),
        "boot_up": (1, 3.2, [("powerup", 0.0, 1.0, 1.0), ("powerup", 5.13, 1.0, 1.0, 2.1)]),
        "glass_crack": (6, 0.6, [("crack_crunch", (0.98, 0.76, 1.44, 2.1, 2.99), 1.1, 0.8), ("ice_break", (4.06, 5.68, 1.02, 6.25, 10.48, 6.52), 1.0, 1.0)]),
        # what lands on the window and the hull, from inside: a gout, spray, dirt, a run dripping off the edge; and flesh
        "glass_splat": (6, 0.9, [("wet_slaps", (0.0, 4.88, 1.06, 11.69, 1.7, 2.55), 0.8, 1.0, 0.0, "", 0.3), ("window_thuds", (0.28, 3.36, 6.09, 8.5, 10.76, 12.9), 1.3, 0.5), ("bucket_splash", (0.77, 0.95), 0.9, 0.55), ("splatter", (0.0, 2.57, 5.08, 13.75), 0.8, 0.6, 0.04)]),
        "glass_patter": (6, 0.6, [("splatter", (13.95, 2.7, 5.2, 17.2, 0.15, 22.0), 1.0, 1.0), ("bucket_splash", (0.8, 1.27, 1.6, 2.0, 1.0), 1.2, 0.5), ("rain_window", (14.72, 3.62, 8.02), 1.1, 0.5, 0.0, "highpass=f=300")]),
        "glass_grit": (6, 0.8, [("hail_window", (16.14, 18.13, 20.75, 22.0, 25.59, 26.59), 0.8, 1.0), ("gravel", (0.5, 1.5, 2.5), 1.2, 0.3)]),
        "glass_drip": (6, 0.4, [("splatter", (0.0, 2.57, 5.08, 13.75, 17.02, 21.82), 0.8, 1.0, 0.0, "", 0.12), ("sink_drops", (1.7, 2.59, 3.48, 4.37), 0.7, 0.4)]),
        "hull_splat": (6, 0.8, [(("wet_splat2", "wet_splat"), 0.0, (0.6, 0.65, 0.55), 1.0), ("hail_tin", (55.15, 41.26, 4.14), 0.5, 0.35, 0.0, "lowpass=f=2500"), ("wet_slaps", (0.0, 1.06, 1.7, 2.55, 4.88), 0.7, 0.4, 0.0, "", 0.3), ("splatter", (13.75, 17.02), 0.6, 0.5)]),
        "flesh_slap": (6, 0.8, [("wet_slaps", (4.88, 0.0, 11.69, 1.06, 1.7, 2.55), 0.6, 1.0, 0.0, "", 0.4), ("window_thuds", (8.5, 10.76, 12.9, 0.28, 3.36, 6.09), 1.1, 0.7), ("juicy_meat", (1.78, 0.51, 5.18, 9.01, 2.5, 15.39), 0.8, 0.6), ("crawl1", (1.05, 8.5), 0.8, 0.3, 0.15)]),
        "wiper": (1, 1.6, [("wipers", 0.3, 1.0, 1.0)]),
        "wiper_dry": (3, 1.6, [("wipers", 0.3, 1.0, 1.0), ("wipers_dry", (33.0, 34.35, 29.95), 0.95, 0.7, 0.1)]),
        "washer_spray": (3, 1.1, [("washer", (0.15, 0.2, 0.1), (1.0, 1.05, 0.95), 1.0, 0.0, "", 0.9)]),
        "ice_crack": (6, 0.7, [("ice_crackle", (0.25, 4.6, 10.0, 15.75, 17.6, 22.2), 1.1, 1.0, 0.0, "highpass=f=700", 0.5)]),
        "dial_click": (4, 0.25, [("dial", (2.0, 3.5, 4.75, 21.0), 0.8, 1.0, 0.0, "highpass=f=1500", 0.2), ("click", 0.0, 0.6, 0.5)]),
        "wiper_wet": (2, 1.6, [("wipers", 0.3, 1.0, 1.0), ("crawl1", (1.05, 8.5), 0.7, 0.45), ("crawl2", (0.3, 2.0), 0.7, 0.35, 0.7)]),
        "repair_start": (1, 0.9, [("ratchet", 0.65, 0.9, 1.0), ("clamp", 2.27, 1.1, 0.5)]),
        "repair_done": (1, 1.0, [("ui_done", 0.14, 0.9, 1.0), ("clamp", 2.27, 1.0, 0.8)]),
    },
    "impacts": {
        "air_slam": (3, 2.0, [("big_impact", 0.0, 0.7, 1.0), ("falling_rock", (3.44, 1.27, 2.86), 0.6, 0.9), (("bomb", "cannon_boom", "cannon_deep"), 0.0, 0.6, 0.8), ("collapse_loud", 0.4, 0.9, 0.4, 0.05)]),
        "hit_armor": (6, 0.5, [(("metal_impact", "sword_hits", "tube_hits"), (0.04, 1.15, 58.01), (1.1, 0.8, 1.4), 1.0), (("sword_hit", "anvil"), (0.03, 0.0), 0.9, 0.6)]),
        "hit_flesh": (6, 0.5, [(("mud_splat", "blunt_hits", "juicy_meat"), (0.0, 7.22, 1.74), 0.9, 1.0), (("punch", "blunt_hits"), (0.0, 4.97), 0.7, 0.8), ("squirt", 0.0, 0.9, 0.4)]),
        "hit_weak": (6, 0.7, [("gore_splat", (0.0, 0.78, 0.93), 0.9, 1.0), ("bones", (2.76, 3.34, 1.11, 4.29, 5.14), 0.8, 0.6), (("punch", "blunt_hits"), (0.0, 4.33), 0.6, 0.7)]),
        "hit_building": (6, 0.7, [("falling_rock", (1.27, 1.78, 3.08, 2.15, 2.82, 3.65), 1.1, 1.0), (("debris_big", "rocks"), (0.01, 1.23), 1.3, 0.8)]),
        "mech_hit": (6, 0.9, [(("pipe_hit", "tube_hits", "tube_hits"), (0.0, 38.36, 48.35), (0.7, 0.8, 0.6), 1.0), (("big_impact", "cannon_deep"), (0.0, 0.24), 0.9, 1.0), ("metal_impact", 0.04, 0.7, 0.5)]),
        "acid_sizzle": (1, 1.4, [("steam_hiss", 0.0, 1.1, 0.7), ("acid_bubble", 0.1, 1.0, 1.0)]),
        "shock_zap": (3, 0.8, [("zap", (0.0, 1.38, 0.0), (1.0, 1.0, 1.25), 1.0), ("electricity", (0.0, 1.5, 2.24), 1.0, 0.6)]),
        "shield_block": (6, 0.7, [(("force_field", "force_field2"), 0.0, (1.2, 1.0), 1.0), (("sword_hit", "sword_hits", "tube_hits"), (0.03, 4.5, 43.42), (0.8, 0.8, 1.0), 0.6)]),
        "shield_perfect": (1, 0.9, [("bell", 0.0, 1.0, 1.0), ("force_field", 0.0, 1.5, 0.7)]),
        "shield_break": (1, 1.2, [("glass_shatter", 0.0, 0.8, 1.0), ("force_field2", 0.0, 0.7, 0.8), ("power_down", 0.08, 1.8, 0.5)]),
        "emp_hit": (1, 1.8, [("zap", 1.38, 0.8, 1.0), ("emp", 0.8, 1.0, 0.8), ("electricity", 1.6, 0.8, 0.6)]),
        "impact_rumble": (3, 2.0, [(("deep_boom", "cannon_deep", "boom_muffled"), (0.06, 0.02, 0.0), 0.8, 1.0, 0.0, "lowpass=f=140,lowpass=f=140")]),
        "concussion_ring": (1, 2.2, [("tinnitus", 1.0, 1.0, 1.0)]),
        "grapple_rip": (1, 1.1, [("carcass", 6.9, 0.8, 1.0), ("girders", 32.0, 0.8, 0.8), ("bones", 2.76, 0.7, 0.7, 0.15)]),
        "finisher_thrust": (1, 1.4, [("stab", 0.05, 0.7, 1.0), ("clamp", 2.27, 0.7, 0.7), ("big_impact", 0.0, 0.8, 0.9, 0.08)]),
        "debris_ping": (6, 0.45, [("metal_drop", (0.04, 0.3, 0.47), 1.2, 1.0), (("metal_impact", "tube_hits"), (0.04, 14.75), (1.7, 1.0), 0.6)]),
    },
    "destruction": {
        "building_collapse": (3, 3.6, [(("collapse_loud", "collapse_close", "collapse_far"), (0.13, 0.0, 0.75), 0.7, 1.0),
            ("quake_crack", (2.2, 4.5, 6.0), 0.8, 0.7), ("debris_big", 0.01, 0.7, 0.6, 0.9)]),
        "building_crack": (6, 1.0, [("quake_crack", (1.05, 1.39, 0.64, 2.27, 2.81, 4.82), 1.0, 1.0), ("falling_rock", (1.78, 3.08, 1.27, 3.65, 2.15), 0.9, 0.6)]),
        "building_groan": (1, 3.0, [("groan", 0.0, 0.55, 1.0), ("girders", 18.6, 0.5, 0.5, 0.5)]),
        "wood_break": (6, 1.4, [(("dead_tree", "tree_crashes", "dead_tree"), (2.64, 0.05, 3.48, 0.7, 4.25, 1.4), 0.75, 1.0), ("planks", (0.67, 2.9, 5.37, 8.46, 10.76), 0.7, 0.6)]),
        "wood_fall": (3, 4.0, [("wood_house", (0.2, 1.9, 3.3), 0.9, 1.0, 0.0, "highpass=f=90"), (("dead_tree", "tree_crashes", "dead_tree"), (2.64, 0.05, 3.48), 0.8, 0.9, 0.05), ("planks", (0.67, 5.37, 8.46), 0.75, 0.8, 0.7), ("planks", (2.9, 10.76, 0.67), 0.65, 0.7, 1.3), ("dead_tree", 6.9, 0.8, 0.35, 1.5)]),
        "brick_break": (6, 1.3, [("bricks_tumble", (5.33, 10.76, 12.09, 7.36, 8.86, 2.81), 0.65, 1.0), ("falling_rock", (1.78, 3.08, 1.27, 3.65, 2.15), 0.8, 0.7)]),
        "brick_fall": (3, 3.8, [("bricks_fall", 0.05, 0.6, 1.0), (("collapse_close", "collapse_far", "collapse_loud"), (0.0, 0.75, 0.13), 0.8, 0.8), ("bricks_tumble", (5.33, 7.36, 10.76), 0.6, 0.6, 0.8), ("debris_big", 0.01, 0.7, 0.5, 0.9)]),
        "steel_fall": (3, 4.0, [("scrap", (4.76, 10.81, 12.6), 0.55, 1.0), ("sheet_metal", (5.08, 3.08, 0.0), 0.5, 0.7, 0.4), ("girders", 32.0, 0.55, 0.6), ("collapse_loud", 0.13, 0.7, 0.6, 0.2)]),
        "steel_land": (6, 1.8, [("scrap", (4.76, 8.08, 10.81, 11.68, 15.28, 5.24), 0.6, 1.0), ("sheet_metal", (5.08, 0.0, 3.08), 0.6, 0.5, 0.05), (("big_impact", "cannon_deep"), (0.0, 0.24), 0.7, 0.6)]),
        "debris_whistle": (1, 1.4, [("falling_bomb", 0.2, 1.3, 1.0)]),
        "debris_impact": (6, 1.3, [("debris_big", 0.01, 0.9, 1.0), ("falling_rock", (1.27, 1.78, 3.08, 2.15, 2.82, 3.65), 0.7, 0.9), (("big_impact", "cannon_deep"), (0.0, 0.24), 0.7, 0.6)]),
        "water_splash": (3, 2.4, [("water_splash", 0.0, 0.75, 1.0), ("big_splash", 0.12, 0.7, 0.8), ("depth_charges", (0.52, 5.78, 12.17), 1.0, 0.4)]),
        "water_hit": (6, 0.8, [("bullets_in_water", (0.92, 4.17, 8.57, 2.76, 6.87, 11.07), 0.85, 1.0)]),
        "debris_small": (6, 0.8, [("rocks", (1.23, 0.89, 1.93, 0.73, 2.17, 2.79), 1.0, 1.0), ("gravel", (0.62, 1.8, 2.17, 0.48, 1.14), 1.1, 0.7)]),
        "explosion": (6, 3.2, [(("grenade", "bomb"), 0.0, 0.85, 1.0), (("explosion1", "explosion3", "explosion2"), (0.35, 0.0, 0.05), 0.9, 1.0),
            (("cannon_boom", "cannon_deep", "tank"), (0.02, 0.02, 3.4), 0.7, 0.6), ("debris_fall", 0.0, 0.9, 0.35, 0.35), ("gravel", (0.0, 1.1), 0.8, 0.2, 0.7)]),
        "hazard_explosion": (3, 3.4, [(("bomb", "grenade", "explosion4"), 0.0, 0.7, 1.0), (("explosion2", "explosion1", "explosion3"), (0.05, 0.35, 0.0), 0.75, 1.0),
            (("cannon_boom", "cannon_deep"), 0.02, 0.6, 0.6), ("glass_shatter", 0.0, 0.9, 0.3, 0.12), ("debris_fall", 0.0, 0.8, 0.35, 0.4)]),
        "glass_burst": (3, 1.1, [("glass_shatter", 0.0, 1.0, 1.0), ("glass_break", 0.31, 1.0, 0.8), ("glass_jar", 0.0, 0.8, 0.5, 0.1)]),
        "power_down": (1, 2.6, [("power_down", 0.08, 0.8, 1.0), ("zap", 1.38, 0.8, 0.4)]),
        "car_crash": (3, 2.4, [(("car_crash_glass", "car_crash", "car_crash_debris"), (0.0, 0.3, 0.85), 1.0, 1.0)]),
        "car_horn": (3, 1.6, [(("car_horns", "horn_nissan", "horn_volvo"), (2.6, 10.9, 0.0), 1.0, 1.0)]),
        "body_hit": (3, 0.9, [(("limp_fall", "body_fall", "limp_fall"), (0.05, 1.05, 0.05), 1.0, 1.0), ("gore_splat", 0.78, 1.0, 0.35, 0.02)]),
        "scream": (6, 1.7, [(("scream_woman", "scream_man", "scream_woman2", "scream_man2", "scream_woman3", "scream_man3"), (0.18, 0.78, 0.08, 12.18, 0.55, 2.72), 1.0, 1.0)]),
    },
    "monsters": {
        "monster_roar": (2, 5.2, [(("cave_scream", "dragon_scream"), (0.5, 0.0), (0.68, 0.55), 1.0), ("dino_scream", 0.08, 0.42, 1.0), ("pig_squeal", (0.0, 0.5), 0.4, 1.0, 0.2, RASP), ("monster", 0.7, 0.66, 1.0, 1.6),
            (("lion2", "tiger"), (11.3, 5.95), 0.5, 0.6), ("dragon_growls", 6.0, 0.8, 0.35, 0.8), ("dino_scream", 0.08, 0.36, 1.0, 2.3)]),
        "monster_growl": (3, 1.9, [(("growl", "beast_grunts", "monster4"), (0.08, 0.0, 0.36), 0.55, 1.0), ("deep_growl", 0.35, 0.65, 0.8), ("snarl", 0.0, 0.55, 0.5)]),
        "monster_pain": (3, 1.7, [("dino_scream", 0.08, 0.6, 1.0), ("dragon_scream", 0.0, 0.6, 0.7), ("angry_pig", (2.28, 0.0, 4.8), 0.45, 0.5)]),
        "monster_sever": (1, 1.8, [("carcass", 6.9, 0.7, 1.0), ("gore_splat", 0.78, 0.7, 0.9), ("bones", 2.76, 0.6, 0.8, 0.05), ("dragon_scream", 0.0, 0.6, 0.5, 0.1)]),
        "wound_burst": (6, 1.6, [("gore_splat", (0.0, 0.78, 0.93), 0.55, 1.0), (("carcass", "squish_stabs", "juicy_meat"), (6.9, 10.56, 1.74), 0.6, 0.7), (("splatter", "wet_splat", "splatter"), (2.6, 0.0, 13.77), 0.6, 0.8, 0.12), ("squirt", 0.0, 0.6, 0.5, 0.08)]),
        "blood_splash": (6, 1.0, [("splatter", (0.0, 2.57, 5.08, 13.75, 17.02, 21.82), 0.62, 1.0), (("wet_splat", "mud_splat", "gore_splat"), (0.0, 0.0, 0.95), 0.6, 0.8)]),
        "blood_step": (4, 0.9, [("squishes", (63.55, 46.8, 28.1, 69.0), 0.6, 0.8), (("mud_splat", "wet_splat"), 0.0, 0.5, 1.0), ("splatter", (2.57, 13.75, 0.0, 17.02), 0.6, 0.4)]),
        "hide_tear": (6, 1.1, [("carcass", (6.92, 7.62, 2.2, 53.3, 51.5, 12.3), 0.6, 1.0), (("crack_crunch", "bones", "crack_crunch", "bones"), (0.98, 3.34, 2.98, 5.2), 0.6, 0.6), (("gore_splat", "juicy_meat"), (0.0, 1.78), 0.6, 0.7)]),
        "flesh_land": (6, 0.6, [(("mud_splat", "juicy_meat", "wet_splat"), (0.0, 1.78, 0.0), (0.7, 0.8, 0.8), 1.0), ("squish_stabs", (4.96, 17.0, 23.86, 33.98), 0.8, 0.6)]),
        "monster_death": (1, 5.0, [("dying_breath", 1.45, 0.65, 1.0), ("cave_scream", 0.55, 0.55, 0.8), ("huge_steps", 2.55, 0.8, 0.8, 3.0)]),
        "monster_landed": (1, 3.0, [("huge_steps", 5.1, 0.65, 1.0), ("falling_rock", 3.44, 0.42, 1.0), ("bomb", 0.0, 0.42, 0.9), ("collapse_loud", 0.4, 0.65, 0.7, 0.05), ("debris_fall", 0.0, 0.7, 0.45, 0.25)]),
        "monster_footstep": (6, 1.5, [("huge_steps", (5.1, 7.66), 0.9, 1.0), ("falling_rock", (1.27, 2.86, 3.44, 1.7, 2.2, 3.98), 0.6, 0.8), (("bomb", "cannon_boom"), 0.0, 0.6, 0.6), ("gravel", (0.0, 1.1, 2.4, 1.7), 0.8, 0.3, 0.05)]),
        "monster_adapt": (1, 1.8, [("crawl1", 0.7, 0.7, 1.0), ("flesh_loop", 2.0, 0.8, 0.8), ("deep_growl2", 1.2, 0.7, 0.7, 0.3)]),
        "acid_gurgle": (1, 1.1, [("acid_bubble", 0.1, 0.7, 1.0), ("crawl2", 0.3, 0.8, 0.8)]),
        "charge_snort": (1, 1.5, [("bison", 0.3, 0.6, 1.0, 0.0, "highpass=f=120"), ("pig_snorts", 0.67, 0.5, 0.8, 0.5)]),
        "claw_windup": (1, 1.2, [("snarl", 0.3, 0.65, 1.0), ("stick_swish", 3.7, 0.5, 0.5, 0.6)]),
        "beam_charge": (1, 1.9, [("charge_up", 0.0, 0.8, 1.0), ("flesh_loop", 2.0, 0.8, 0.5)]),
        "grab_windup": (1, 1.0, [("deep_growl2", 1.2, 0.8, 1.0), ("crawl1", 0.7, 0.9, 0.5)]),
        "roar_inhale": (1, 1.3, [("breath", 1.08, 0.42, 1.0), ("dragon_growls", 6.9, 0.6, 0.4, 0.3)]),
        "stomp_windup": (1, 1.3, [("deep_growl", 0.35, 0.55, 1.0), ("groan", 0.0, 0.8, 0.3)]),
        "tail_windup": (1, 1.4, [("heavy_whoosh", 1.2, 0.7, 1.0), ("growl", 0.1, 0.6, 0.8)]),
        "thrash_snarl": (1, 0.9, [("angry_beast", 10.4, 0.7, 1.0)]),
        "rage_howl": (1, 1.7, [("lion2", 11.4, 0.6, 1.0), ("pig_squeal", 0.1, 0.45, 0.7)]),
        "acid_spit": (3, 1.1, [("dragon_spit", 1.0, 0.9, 1.0), (("squirt", "splatter", "squish_stabs"), (0.0, 2.6, 10.56), 0.7, 0.8), ("mud_splat", 0.0, 0.7, 0.5, 0.3)]),
        "charge": (1, 2.4, [("lion", 0.58, 0.65, 0.9), ("huge_steps", 0.0, 1.1, 1.0), ("huge_steps", 2.55, 1.1, 1.0, 0.7), ("huge_steps", 5.14, 1.1, 1.0, 1.4)]),
        "claw_swipe": (3, 0.9, [(("semi_whoosh", "heavy_whoosh2", "heavy_whoosh"), (3.98, 12.5, 2.25), (0.9, 1.1, 1.2), 1.0), ("sword_flesh", 0.06, 0.7, 0.7, 0.12)]),
        "core_beam": (1, 3.4, [("energy_beam", 15.4, 0.8, 1.0), ("mega_charge", 4.82, 0.7, 0.8), ("fire_massive", 3.0, 0.8, 0.4)]),
        "grab": (1, 1.0, [("juicy_meat", 5.35, 0.7, 1.0), ("deep_growl2", 1.2, 0.9, 0.7), ("punch", 0.0, 0.5, 0.7)]),
        "roar": (3, 3.6, [(("cave_scream", "dragon_scream", "monster"), (0.5, 0.0, 1.9), (0.8, 0.7, 0.8), 1.0), ("dino_scream", 0.08, (0.6, 0.52, 0.56), 1.0),
            ("pig_squeal", (0.0, 0.5, 0.0), (0.42, 0.38, 0.45), 1.0, 0.0, RASP), ("angry_beast", 8.4, (0.7, 0.8, 0.75), 0.5), ("dragon_growls", 6.0, 0.9, 0.3)]),
        "stomp": (4, 2.4, [("huge_steps", (5.1, 7.66), 0.75, 1.0), ("falling_rock", (1.27, 2.86, 3.44, 1.7), 0.5, 1.0), (("bomb", "cannon_boom"), 0.0, 0.5, 0.9), ("collapse_loud", 0.4, 0.75, 0.5, 0.05), ("debris_fall", 0.0, 0.8, 0.4, 0.25)]),
        "tail_sweep": (1, 1.7, [("heavy_whoosh2", 12.2, 0.8, 1.0), ("heavy_whoosh", 1.9, 0.9, 0.6)]),
        "thrash": (1, 1.2, [("angry_beast", 8.4, 0.75, 1.0), ("squishes", 20.0, 0.8, 0.5)]),
        "wounded_rage": (1, 2.2, [("cave_scream", 0.55, 0.7, 1.0), ("pig_squeal", 0.1, 0.5, 0.7), ("lion", 0.58, 0.6, 0.6)]),
        "breath_inhale": (1, 1.5, [("breath", 2.07, 0.35, 1.0), ("dino_hiss", 3.0, 0.8, 0.4, 0.2)]),
        "aura_hum": (1, 1.4, [("tube_hum", 8.0, 0.8, 1.0), ("electricity", 0.0, 0.7, 0.6)]),
        "fire_breath": (1, 2.4, [("flamewind", 3.1, 0.8, 1.0), ("fire_massive", 3.0, 0.8, 0.9), ("fire_whoosh", 0.03, 0.8, 0.8)]),
        "shock_aura": (1, 1.4, [("electricity", 0.0, 0.8, 1.0), ("zap", 1.38, 0.7, 0.9), ("deep_boom", 0.06, 1.1, 0.6)]),
    },
    "ui": {
        "ui_click": (3, 0.1, [(("click", "ui_click", "ui_click"), (0.0, 0.02, 0.2), 1.0, 1.0)]),
    },
    "voice": {
        "radio_open": (3, 0.55, [(("squelch", "radio_end", "walkie_end"), 0.0, 1.0, 1.0), ("static", (1.0, 1.6, 2.2), 1.0, 0.25, 0.05)]),
        "radio_close": (3, 0.32, [(("walkie_end", "squelch", "radio_end"), 0.0, 1.25, 1.0)]),
    },
}
# Loops, crossfaded end into start: folder -> sound -> (seconds, layers)
LOOPS = {
    "voice": {
        "radio_bed": (5.0, [("static", 1.0, 1.0, 1.0)]),
    },
    "mech": {
        "servo_whine": (0.9, [("servos", 22.1, 0.95, 1.0), ("servos", 8.45, 0.95, 0.8)]),
        "reactor_hum": (5.0, [("generator", 2.0, 0.5, 1.0, 0.0, "lowpass=f=900"), ("mains_hum", 0.5, 0.8, 0.5)]),
        "jets_roar": (3.5, [("rocket_loop", 0.3, 0.85, 1.0)]),
        "speed_wind": (8.0, [("wind", 1.0, 1.2, 1.0)]),
        "vent_hiss": (4.0, [("air_release", 8.5, 1.0, 1.0)]),
        "defrost_fan": (6.0, [("heater_fan", 26.0, 1.0, 1.0, 0.0, "lowpass=f=5000")]),
    },
    "weapons": {
        "rotary_spin": (1.0, [("drill", 6.9, 0.7, 1.0)]),
        "rotary_fire": (3.0, [("minigun", 1.0, 0.9, 1.0)]),
        "weapon_flamethrower": (4.0, [("flamewind", 3.9, 1.0, 1.0), ("rocket_loop", 0.3, 1.1, 0.45), ("fire_massive", 5.0, 1.2, 0.35)]),
        "weapon_chain_flamer": (4.0, [("flamewind", 5.2, 0.8, 1.0), ("rocket_loop", 1.0, 0.8, 0.6), ("fire_massive", 9.5, 0.9, 0.5)]),
        "weapon_acid_sprayer": (3.0, [("steam_hiss", 0.1, 0.7, 0.8), ("acid_bubble", 0.4, 0.9, 1.0), ("rain_car", 3.0, 0.9, 0.5)]),
        "plasma_whine": (4.0, [("tube_hum", 6.0, 1.5, 1.0), ("generator", 2.0, 1.4, 0.6)]),
    },
    "cockpit": {
        "alarm_critical": (1.6, [("alarm_siren", 0.6, 1.0, 1.0)]),  # three whoops of 0.54 s
        "lock_solid": (0.4, [("lock_on", 3.57, 1.0, 1.0)]),
    },
}
# Beeps on a beat, with silence between: sound -> (seconds, length of one, their delays, recording, start, speed)
BEEPS = {
    "alarm_heat": (1.66, 0.6, (0.0, 0.83), "buzzer", 0.0, 1.0),
    "alarm_proximity": (0.5, 0.16, (0.0, 0.22), "bleep", 0.1, 1.2),
    "lock_tone": (1.0, 0.11, (0.0, 0.25, 0.5, 0.75), "lock_on", 0.0, 1.0),
}
# OGG: folder -> sound -> (variants, seconds, loops, layers); the folder sets the loudness.
LUFS = {"ambience": -24.0, "music": -18.0}
OGG = {
    "ambience": {
        "wind_loop": (1, 24.0, True, [("wind", 0.5, 0.8, 1.0)]),
        "rain_hull": (1, 24.0, True, [("rain_car", 3.0, 1.0, 1.0, 0.0, "highpass=f=150")]),
        "siren": (1, 13.0, False, [("air_raid", 13.7, 1.0, 1.0)]),
        "distant_boom": (3, 3.8, False, [(("boom_far", "boom_far2", "boom_muffled"), (0.17, 0.72, 0.0), 0.85, 1.0)]),
        "crowd_panic": (1, 8.0, True, [("crowd_screams", 0.4, 1.0, 1.0), ("crowd_panic", 20.0, 1.0, 0.8)]),
        "thunder": (3, 7.0, False, [(("thunder1", "thunder2", "thunder3"), (1.05, 2.3, 1.15), 1.0, 1.0)]),
    },
    "music": {
        "music_ambient": (1, 138.0, True, [("lightless_dawn", 3.0, 1.0, 1.0, 0.0, "acompressor=threshold=-26dB:ratio=3:attack=15:release=400")]),
        "music_percussion": (1, 114.0, True, [("ritual", 125.0, 1.0, 1.0)]),
        "music_full": (1, 126.0, True, [("volatile_reaction", 28.0, 1.0, 1.0)]),
        "stinger_start": (1, 7.0, False, [("clash_defiant", 0.0, 1.0, 1.0)]),
        "stinger_phase": (1, 5.5, False, [("five_armies", 2.05, 1.0, 1.0)]),
        "stinger_victory": (1, 12.5, False, [("heroic_age", 79.0, 1.0, 1.0)]),
        "stinger_defeat": (1, 10.0, False, [("unseen_horrors", 147.0, 1.0, 1.0)]),
    },
}


@functools.lru_cache(maxsize=16)
def decode(key: str, speed: float, af: str, channels: int) -> np.ndarray:
    """A whole recording at `speed` (its pitch follows), filtered: frames x channels."""
    chain = "aresample=%d,asetrate=%d,aresample=%d,highpass=f=35" % (SR, round(SR * speed), SR) + ("," + af if af else "")
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", fetch_audio.source_path(key), "-af", chain, "-ac", str(channels),
        "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, channels).astype(np.float64)


def loudest(x: np.ndarray) -> float:
    """The RMS of the loudest 50 ms in dBFS, bass weighed down as in the ear."""
    hz = np.fft.rfftfreq(len(x), 1.0 / SR)[:, None]
    heard = np.fft.irfft(np.fft.rfft(x, axis=0) * hz / np.hypot(hz, 120.0), len(x), axis=0)
    power = np.concatenate([[0.0], np.cumsum((heard ** 2).mean(axis=1))])
    n = min(int(0.05 * SR), len(x))
    return 10.0 * np.log10((power[n:] - power[:-n]).max() / n + 1e-12)


def pick(value, variant: int):
    return value[variant % len(value)] if isinstance(value, tuple) else value


def mix(layers: list, variant: int, frames: int, channels: int, speed: float, attack: bool = True, hit: bool = False) -> np.ndarray:
    """The layers' sum; with `attack` each one starts right at its first sound, with `hit` at its hardest moment."""
    out = np.zeros((frames, channels))
    for key, start, own_speed, gain, *rest in layers:
        rate = round(pick(own_speed, variant) * speed, 3)
        x = decode(pick(key, variant), rate, rest[1] if len(rest) > 1 else "", channels)
        x = x[int(pick(start, variant) / rate * SR):]
        if hit:
            edge = np.abs(np.diff(x[:int(0.6 * SR)], axis=0)).max(axis=1)
            x = x[max(int(np.argmax(edge)) - int(0.008 * SR), 0):].copy()
            x[:132] *= np.linspace(0.0, 1.0, 132)[:, None]
        elif attack:
            level = np.abs(x[:int(0.15 * SR)]).max(axis=1)
            x = x[max(int(np.argmax(level > level.max() * 0.1)) - int(0.003 * SR), 0):]
        if len(rest) > 2:
            x = faded(x[:int(rest[2] * SR)].copy())
        delay = int((rest[0] if rest else 0.0) * SR)
        x = x[:frames - delay]
        out[delay:delay + len(x)] += x * gain / np.abs(x).max()
    return out


def master(x: np.ndarray, loud: float) -> np.ndarray:
    """Saturates until the loudest 50 ms reach `loud` dBFS at a -3 dBFS peak."""
    x = x - x.mean(axis=0)
    x /= np.abs(x).max()
    for drive in (0.01, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0):
        y = np.tanh(x * drive)
        y *= PEAK / np.abs(y).max()
        if loudest(y) >= loud:
            break
    return y


def faded(x: np.ndarray, out: float = 0.35) -> np.ndarray:
    head, tail = int(0.003 * SR), int(len(x) * out)
    x[:head] *= np.linspace(0.0, 1.0, head)[:, None]
    x[len(x) - tail:] *= np.cos(np.linspace(0.0, np.pi / 2.0, tail))[:, None] ** 2
    return x


def looped(x: np.ndarray, over: int, slack: int) -> np.ndarray:
    """`x` as a seamless loop: its last `over` frames crossfaded into its first
    ones, starting up to `slack` frames earlier, where the two match best."""
    head, tail = x[:over].mean(axis=1), x[len(x) - over - slack:].mean(axis=1)
    size = 2 ** int(np.ceil(np.log2(len(tail) + over)))
    match = np.fft.irfft(np.fft.rfft(tail, size) * np.conj(np.fft.rfft(head, size)), size)[:slack + 1]
    end = len(x) - over - slack + int(np.argmax(match))
    ramp = np.linspace(0.0, np.pi / 2.0, over)[:, None]
    out = x[:end].copy()
    out[:over] = out[:over] * np.sin(ramp) + x[end:end + over] * np.cos(ramp)
    return out


def write_wav(path: str, x: np.ndarray) -> None:
    with wave.open(path, "wb") as w:
        w.setnchannels(x.shape[1])
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(np.round(x * 32767.0).astype("<i2").tobytes())


def write_ogg(path: str, x: np.ndarray, lufs: float) -> None:
    """Vorbis at `lufs` integrated, peaks limited to -1.5 dBFS."""
    raw = ["-f", "f32le", "-ar", str(SR), "-ac", str(x.shape[1]), "-i", "-"]
    pcm = (x / np.abs(x).max()).astype("<f4").tobytes()
    log = subprocess.run(["ffmpeg", "-hide_banner", *raw, "-af", "ebur128", "-f", "null", "-"], input=pcm, capture_output=True, check=True).stderr
    now = float(re.findall(rb"I:\s+(-?[\d.]+) LUFS", log)[-1])
    subprocess.run(["ffmpeg", "-v", "error", "-y", *raw, "-af", "volume=%.2fdB,alimiter=limit=0.84:level=0" % (lufs - now),
        "-ar", str(SR), "-c:a", "libvorbis", "-q:a", "5", path], input=pcm, check=True)


def jobs() -> dict:
    """Every output: its path under assets/audio -> (table, folder, sound, variant)."""
    out = {}
    for table, ext in (("SFX", "wav"), ("LOOPS", "wav"), ("OGG", "ogg")):
        for folder, sounds in globals()[table].items():
            for name, recipe in sounds.items():
                n = 1 if table == "LOOPS" else recipe[0]
                for v in range(n):
                    path = "%s%s/%s%s.%s" % ("" if table == "OGG" or folder == "voice" else "sfx/", folder, name, "_%02d" % (v + 1) if n > 1 else "", ext)
                    out[path] = (table, folder, name, v)
    out.update({"sfx/cockpit/%s.wav" % name: ("BEEPS", "cockpit", name, 0) for name in BEEPS})
    return out


def sources(table: str, folder: str, name: str, variant: int) -> list:
    """The recordings a file is made from."""
    if table == "BEEPS":
        return [BEEPS[name][3]]
    return [pick(layer[0], variant) for layer in globals()[table][folder][name][-1]]


def make(item: tuple) -> str:
    path, (table, folder, name, v) = item
    full = os.path.join(OUT, path)
    channels = 1 if folder in MONO else 2
    if table == "SFX":
        _n, seconds, layers = SFX[folder][name]
        write_wav(full, faded(master(mix(layers, v, int(seconds * SR), channels, SPEEDS[v], hit=name in HITS), -9.5)))
    elif table == "LOOPS":
        seconds, layers = LOOPS[folder][name]
        over = int(min(seconds * 0.3, 0.5) * SR)
        write_wav(full, master(looped(mix(layers, 0, int((seconds + 0.25) * SR) + over, channels, 1.0, False), over, int(0.25 * SR)), -13.0))
    elif table == "BEEPS":
        seconds, length, delays, key, start, speed = BEEPS[name]
        x = np.zeros((int(seconds * SR), channels))
        for at in delays:
            beep = faded(mix([(key, start, speed, 1.0)], 0, int(length * SR), channels, 1.0), 0.1)
            x[int(at * SR):int(at * SR) + len(beep)] += beep
        write_wav(full, master(x, -13.0))
    else:
        _n, seconds, loops, layers = OGG[folder][name]
        if loops:
            slack = SR if folder == "music" else SR // 10
            x = looped(mix(layers, 0, int((seconds + 5.0) * SR) + slack, channels, 1.0, False), 5 * SR, slack)
        else:
            x = faded(mix(layers, v, int(seconds * SR), channels, 1.0), 0.2)
        write_ogg(full, x, LUFS[folder])
    return path


def write_manifest() -> None:
    """The packs' entries: what each one's files are derived from."""
    doc = json.load(open(MANIFEST, encoding="utf-8"))
    entries = {e["id"]: e for e in doc["entries"]}
    packs = {}
    for path, job in sorted(jobs().items()):
        pack = {"voice": "radio_comms", "music": "music_stems", "ambience": "ambience_beds"}.get(job[1], "sfx_" + job[1])
        packs.setdefault(pack, []).append((path, sources(*job)))
    for pack, files in packs.items():
        e = entries["authored_" + pack]
        keys = sorted({k for _p, keys in files for k in keys})
        ids = ["incompetech_" + k if k in fetch_audio.MUSIC else "fs_%d" % fetch_audio.SOUNDS[k] for k in keys]
        by = any(entries[i]["license"].startswith("CC-BY") for i in ids)
        paths = ["assets/audio/" + p for p, _k in files]
        e.pop("generator", None)
        e.update({
            "name": "IRONHEART %s (%d files)" % (pack.replace("_", " "), len(paths)),
            "source_name": "IRONHEART Project (edit of real recordings)",
            "source_url": "https://github.com/Broiler2113/ironheart/blob/main/tools/derive_audio.py",
            "license": "CC-BY-4.0" if by else "CC0-1.0",
            "license_url": "https://creativecommons.org/" + ("licenses/by/4.0/" if by else "publicdomain/zero/1.0/"),
            "sha256": hashlib.sha256(b"".join(open(os.path.join(ROOT, p), "rb").read() for p in paths)).hexdigest(),
            "local_paths": paths, "provenance": "derived", "derived_from": ids,
            "modifications": "Cut, resampled, layered and mastered from the recordings in derived_from by tools/derive_audio.py.",
        })
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=2)
        f.write("\n")


def main() -> None:
    todo = [i for i in jobs().items() if len(sys.argv) < 2 or i[1][2] in sys.argv[1:]]
    todo.sort(key=lambda i: i[1][0] != "OGG")  # the long ones first
    with multiprocessing.Pool(3) as pool:
        for path in pool.imap_unordered(make, todo):
            print(path)
    write_manifest()


if __name__ == "__main__":
    main()
