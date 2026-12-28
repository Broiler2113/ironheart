class_name BlastChunkingConfig
extends Resource
## How blasts strip a kaiju's surface bit by bit (spec v2.9 chapter 6;
## data/monster/blast_chunking.tres). Toughness is in points of blast damage.
## See ShellDamage.

const PATH: String = "res://data/monster/blast_chunking.tres"

@export var tier_damage: PackedFloat32Array  ## a blast this strong is T2, T3
@export var tier_cells: PackedInt32Array  ## most cells one blast of T1, T2, T3 takes off
@export var chip_min_energy: float  ## what is no explosion chips the hide from this damage on
@export var chip_cells: int  ## and takes off at most this many cells (fists: T1's)
@export var part_per_second: int  ## most cells a part loses in a second
@export var skin_share: float  ## most of a part's hide that blasts take off
@export var flesh_share: float  ## most of a part's flesh that they take off
@export var skin_toughness: float
@export var horn_toughness: float
@export var wing_toughness: float
@export var flesh_toughness: float
@export var loosened: float  ## share of its toughness a cell loses with each neighbour that is gone
@export var shreds_per_cell: float  ## what is torn off flies as this many shreds a cell
@export var shreds_most: int  ## and no more than this many a blast
@export var shred_size: float  ## m, a middling shred; a few are three times as long
@export var chunk_speed: float  ## m/s they fly at from a T1 blast; T3 half as much again
@export var skinless_armor: float  ## share of a part's armor left where the hide is gone
@export var fleshless_armor: float  ## and where the flesh under it is gone too
@export var bare_damage: float  ## what bare flesh takes of a hit
@export var tell_share: float  ## share of a part's hide (half of it for flesh) gone when the banner says so


static func get_config() -> BlastChunkingConfig:
	return load(PATH) as BlastChunkingConfig
