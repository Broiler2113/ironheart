class_name EventChoice
extends Resource
## One choice of an Event: costs `cost` up front, then succeeds with
## `chance` (money, a repair share of every part, maybe a relic) or fails
## (a share of every part's HP lost, money lost). See docs/TUNING.md.

@export var label: String
@export var cost: int
@export var chance: float
@export var money: int
@export var heal: float
@export var relic: bool
@export var win_text: String
@export var lose_money: int
@export var lose_damage: float
@export var lose_text: String
