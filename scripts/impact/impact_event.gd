class_name ImpactEvent
extends RefCounted
## One physical/combat impact event emitted to ImpactDirector (spec v2.1 4.1).

enum Tier { LIGHT, MEDIUM, HEAVY, MASSIVE }

var kind: StringName = &""
var energy: float = 0.0
var tier: int = Tier.LIGHT
var position: Vector3 = Vector3.ZERO
var direction: Vector3 = Vector3.FORWARD
var source_id: StringName = &""
var target_kind: StringName = &""
var instigator: Node = null


static func make(p_kind: StringName, p_source_id: StringName, p_position: Vector3, p_direction: Vector3 = Vector3.FORWARD,
		p_energy: float = 0.0, p_tier: int = Tier.LIGHT, p_target_kind: StringName = &"", p_instigator: Node = null) -> ImpactEvent:
	var ev := ImpactEvent.new()
	ev.kind = p_kind
	ev.source_id = p_source_id
	ev.position = p_position
	ev.direction = p_direction.normalized() if p_direction.length_squared() > 0.0001 else Vector3.FORWARD
	ev.energy = p_energy
	ev.tier = clampi(p_tier, Tier.LIGHT, Tier.MASSIVE)
	ev.target_kind = p_target_kind
	ev.instigator = p_instigator
	return ev
