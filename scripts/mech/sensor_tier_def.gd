class_name SensorTierDef
extends Resource
## Vision assist tier capability definition (spec v2.1 1.6, 1.8).
## Equipped head/sensor modules resolve to Basic (0), Advanced (1), or Elite (2).

enum Tier { BASIC = 0, ADVANCED = 1, ELITE = 2 }

@export var tier: int = Tier.BASIC
@export var id: StringName = &"basic"
@export var display_name: String = "Basic Optics"
## Analysis scan time (seconds) required to fill S3 intel (spec v2.1 1.8).
@export var scan_time: float = 2.0
## Maximum vision assist tracking & scan range (m).
@export var scan_range: float = 450.0
## Advanced+ features.
@export var part_frames: bool = false
@export var predicted_path: bool = false
@export var projectile_arcs: bool = false
@export var danger_zones: bool = false
@export var lock_warnings: bool = false
@export var pattern_readout: bool = false
## Elite features.
@export var structural_analysis: bool = false
@export var wireframe_vision: bool = false
@export var multi_priority: bool = false
## How far its polarised glass darkens in a flash (0..1).
@export var dimming: float = 0.0
## Resistance (0..1) against ECM jamming and smoke degradation.
@export var ecm_resistance: float = 0.0
