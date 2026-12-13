# Tuning reference

Every gameplay number lives in a `Resource` saved under `data/`. Script
defaults are neutral (zero), so a value missing from a `.tres` file shows up
immediately in tests rather than silently falling back to a hidden default.

## Difficulty — `data/difficulty/difficulty_*.tres` (`DifficultyPreset`)

| Field | Purpose | Safe range |
|---|---|---|
| monster_damage_mult | Scales all monster damage to the mech | 0.5 – 2.0 |
| monster_hp_mult | Scales every monster part's max HP | 0.5 – 2.0 |
| telegraph_mult | Scales attack windup (telegraph) durations | 0.6 – 1.6 |
| heat_dissipation_mult | Scales mech passive and vent heat loss | 0.6 – 1.6 |
| repair_charges | Repair charges per fight | 0 – 6 |

## Quality tiers — `data/settings/quality_*.tres` (`QualityPreset`)

| Field | Purpose |
|---|---|
| sdfgi, ssao, ssr, volumetric_fog, glow, fog | Environment toggles |
| shadow_distance, shadow_atlas_size | Directional shadow reach and resolution |
| msaa | 0 = off, 1 = 2x, 2 = 4x |
| particle_mult | Scales particle amounts of every pooled effect |
| max_gpu_particles | Budget of simultaneously emitting particles |
| debris_cap | Hard cap of pooled debris rigid bodies |
| decal_cap | Size of the blood/crack decal pool |
