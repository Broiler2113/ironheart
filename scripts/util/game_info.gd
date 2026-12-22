class_name GameInfo
extends RefCounted
## Single place for the working title so it is easy to rename.

const TITLE: String = "IRONHEART"
const VERSION: String = "0.10.0"
## The hand-made monster's call sign (HUD boss bar, comms).
const MONSTER_NAME: String = "KORVAN"


## The monster in the fight: a generated one's name, else MONSTER_NAME.
static func monster_name() -> String:
	var mon := GameState.monster as Monster
	return mon.stats.display_name.to_upper() if mon and mon.stats and mon.stats.display_name != "" else MONSTER_NAME
