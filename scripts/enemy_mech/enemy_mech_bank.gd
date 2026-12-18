class_name EnemyMechBank
extends Resource
## Registry of all 5 PilotProfile tiers, all 7 EnemyMechDef archetypes, and
## all 9 chassis silhouette scale profiles (data/enemy_mech/enemy_mech_bank.tres).

const PATH: String = "res://data/enemy_mech/enemy_mech_bank.tres"

static var _cache: EnemyMechBank = null

@export var profiles: Array[PilotProfile] = []
@export var archetypes: Array[EnemyMechDef] = []
## 9 chassis silhouette ids (3 Light, 3 Medium, 3 Heavy) -> Vector3(width, height, depth) scale.
@export var silhouettes: Dictionary = {}


static func get_bank() -> EnemyMechBank:
	if _cache == null:
		_cache = load(PATH) as EnemyMechBank
	return _cache


func get_profile(tier: int) -> PilotProfile:
	var t: int = clampi(tier, 0, PilotProfile.Tier.RIVAL)
	for p: PilotProfile in profiles:
		if p and p.tier == t:
			return p
	return profiles[0] if not profiles.is_empty() else PilotProfile.new()


func get_archetype(arch_id: StringName) -> EnemyMechDef:
	for a: EnemyMechDef in archetypes:
		if a and (a.id == arch_id or a.archetype == arch_id):
			return a
	return archetypes[0] if not archetypes.is_empty() else null


func silhouette_scale(chassis_id: StringName) -> Vector3:
	return silhouettes.get(chassis_id, Vector3.ONE) as Vector3
