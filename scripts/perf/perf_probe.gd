class_name PerfProbe
## CPU time per system per frame (spec v2.3 2.2 splits). Every per-frame
## entry point (`_process`, `_physics_process`, `_draw`) is wrapped as
## `var probe_t0 := PerfProbe.start()` ... `PerfProbe.stop(&"file.func", probe_t0)`;
## it costs nothing while `enabled` is false. Perf scenes and the F3
## overlay read `frame` and clear it once a frame.

static var enabled: bool = false
static var frame: Dictionary = {}  ## key -> microseconds spent this frame


static func start() -> int:
	return Time.get_ticks_usec() if enabled else 0


static func stop(key: StringName, t0: int) -> void:
	if enabled:
		frame[key] = int(frame.get(key, 0)) + Time.get_ticks_usec() - t0
