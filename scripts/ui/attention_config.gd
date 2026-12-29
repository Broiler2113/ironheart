class_name AttentionConfig
extends Resource
## How hectic a fight is, and how much of the glass HUD that leaves
## (`data/ui/attention.tres`, spec v2.6 4.2, 4.3).

## What makes it hectic -> its share when it is there in full (AttentionManager.read).
@export var weights: Dictionary[StringName, float] = {}
## Seconds to follow a rise and a fall of the intensity.
@export var attack: float
@export var release: float
## Seconds a hit, a shot, a phase change and a hazard are remembered.
@export var memory: float
## Damage taken that counts as "in full", and degrees a second of a fast turn.
@export var heavy_damage: float
@export var fast_turn: float
## Metres at which an enemy counts in full, and not at all.
@export var near: Vector2
## Density below which only the essentials stay, and above which all is shown;
## past the edge by `slack` before it goes back.
@export var bands: Vector2
@export var slack: float
## Seconds a band lasts before more is shown again, a fade takes, and one layer goes before the next.
@export var dwell: float
@export var fade: float
@export var stagger: float
## Density lost behind a covered window and in bad sight.
@export var glass_cost: float
@export var sight_cost: float
## Settings.hud_adapt_speed (slow, normal, fast) -> how much longer all of it takes.
@export var speeds: Vector3
