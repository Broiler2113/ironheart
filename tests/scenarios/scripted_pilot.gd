class_name ScriptedPilot
extends Node
## Mech controller for scenarios: held inputs are set directly on the
## MechInput and persist; one-frame impulses go through press(); aim_node,
## when set, is tracked by the torso every frame.

var target: MechInput = null
var stats: MechStats = null
var aim_node: Node3D = null
var _impulses: Dictionary = {}


func press(field: StringName, value: Variant = true) -> void:
	_impulses[field] = value


func poll(_delta: float) -> void:
	target.clear_impulses()
	for f: StringName in _impulses:
		target.set(f, _impulses[f])
	_impulses.clear()
	if aim_node and is_instance_valid(aim_node):
		target.aim_target = aim_node.global_position
