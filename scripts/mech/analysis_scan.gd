class_name AnalysisScan
extends RefCounted
## Target Analysis Scan (spec v2.1 1.8).
## Holding the reticle on a target for scan_time (Basic 2.0, Advanced 1.4,
## Elite 0.8) populates S3 with full size class, traits, abilities, and
## resistances. Interrupted by smoke/ECM; never slows time or blocks firing.

var target_id: StringName = &""
var progress: float = 0.0
var scanned: Dictionary = {}  ## target_id -> true
var interrupted: bool = false


func reset() -> void:
	target_id = &""
	progress = 0.0
	scanned.clear()
	interrupted = false


func is_scanned(tid: StringName) -> bool:
	return bool(scanned.get(tid, false))


## Updates scan progress while reticle aims at `tid` within `scan_range`.
## Returns true on the exact tick a target finishes scanning.
func update(delta: float, tid: StringName, reticle_on_target: bool, tier: SensorTierDef,
		disrupted: bool) -> bool:
	if tid == &"":
		target_id = &""
		progress = 0.0
		interrupted = false
		return false
	if is_scanned(tid):
		target_id = tid
		progress = 1.0
		interrupted = false
		return false
	if tid != target_id:
		target_id = tid
		progress = 0.0
	if disrupted:
		interrupted = true
		progress = maxf(progress - delta * 0.5, 0.0)
		return false
	interrupted = false
	var scan_time: float = tier.scan_time if tier else 2.0
	if reticle_on_target:
		progress = minf(progress + delta / maxf(scan_time, 0.1), 1.0)
		if progress >= 1.0:
			scanned[tid] = true
			return true
	else:
		progress = maxf(progress - delta * 0.35, 0.0)
	return false
