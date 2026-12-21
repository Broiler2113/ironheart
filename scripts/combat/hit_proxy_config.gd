class_name HitProxyConfig
extends Resource
## Forgiving hit volumes (spec v2.2 2.2, sizes per v2.3 3.3). A player shot
## that misses every hitbox but passes through a target's proxy capsule hits
## the nearest live, non-weak part at `proxy_damage_mult`. The capsule's
## radius grows to `min_angular_deg` seen from the shooter, with no growth
## below `fade_near` m and full growth from `fade_far` m.

@export var min_angular_deg_standard: float
@export var min_angular_deg_large: float
@export var min_angular_deg_mech: float
@export var fade_near: float
@export var fade_far: float
@export var proxy_damage_mult: float
