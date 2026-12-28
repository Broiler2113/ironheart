class_name DamageInfo
extends RefCounted
## One hit: amount, type, where it landed and who dealt it. Damage targets
## implement `take_hit(info: DamageInfo, collider: Object) -> int` returning a
## Hit value used for hit feedback.

enum Type { KINETIC, ACID, EXPLOSIVE, SHOCK, PLASMA, FIRE }
enum Hit { NONE, ARMOR, FLESH, WEAK, BUILDING, SHIELD, STRUCTURE }

var amount: float = 0.0
var type: int = Type.KINETIC
var position: Vector3 = Vector3.ZERO
var direction: Vector3 = Vector3.FORWARD
var source: Node = null
var poise: float = 0.0
var sever_mult: float = 1.0
var radius: float = 0.0  ## area of effect for buildings; 0 = point
var splash: bool = false  ## it did not hit the target, it went off near it (Combat.explode)
var building_mult: float = 1.0
var is_melee: bool = false
## Multiplier when the target is staggered or collapsed (pile bunker).
var vs_staggered_mult: float = 1.0
var weapon: StringName = &""
## Share of armor ignored; weak points take weak_mult times; a fire hit may
## set the ground alight (ignite chance).
var pierce: float = 0.0
var weak_mult: float = 1.0
var ignite: float = 0.0
## Projectile radius for the precise test near a target (spec v2.2 2.5).
var shot_radius: float = 0.0
## Set when the hit landed through a hit proxy or a broken part's hitbox
## (spec v2.2 2.2): telemetry counts those apart.
var proxy: bool = false


static func make(p_amount: float, p_type: int, p_position: Vector3, p_direction: Vector3, p_source: Node) -> DamageInfo:
	var d := DamageInfo.new()
	d.amount = p_amount
	d.type = p_type
	d.position = p_position
	d.direction = p_direction
	d.source = p_source
	return d


func copy() -> DamageInfo:
	var d := DamageInfo.make(amount, type, position, direction, source)
	d.poise = poise
	d.sever_mult = sever_mult
	d.radius = radius
	d.splash = splash
	d.building_mult = building_mult
	d.is_melee = is_melee
	d.vs_staggered_mult = vs_staggered_mult
	d.weapon = weapon
	d.pierce = pierce
	d.weak_mult = weak_mult
	d.ignite = ignite
	d.shot_radius = shot_radius
	return d


static func type_name(t: int) -> String:
	return Type.keys()[t] as String


static func hit_kind_name(h: int) -> StringName:
	return [&"none", &"armor", &"flesh", &"weak", &"building", &"shield", &"structure"][h] as StringName
