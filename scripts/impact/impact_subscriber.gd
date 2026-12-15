class_name ImpactSubscriber
extends RefCounted
## Base interface for ImpactDirector subscribers (Camera, Cockpit, Audio, VFX,
## Physics, Destruction, Haptics).

var id: StringName = &""
var handled_count: int = 0


func handle(_event: ImpactEvent, _profile: ImpactProfile, _falloff: float, _facing: float, _context: Dictionary) -> void:
	handled_count += 1
