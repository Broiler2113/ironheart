extends Scenario
## Spec v2.1 X6 balance smoke: BotPilot (starter loadout, no god mode) beats
## a Rookie flamer mech in a real fight. tests/balance/mech_duels runs the
## full tier table by hand.

const LIMIT: float = 180.0


func _init() -> void:
	scene_path = ""


func run() -> void:
	timeout_sec = LIMIT + 120.0
	var r: Dictionary = await MechDuels.duel(self, PilotProfile.Tier.ROOKIE, &"flamer", 5003, LIMIT)
	check(r["won"], "the bot beat a Rookie flamer (%.0f s, bot structure %.0f%%, foe %.0f%%)" % [r["time"], 100.0 * float(r["bot_left"]), 100.0 * float(r["foe_left"])])
