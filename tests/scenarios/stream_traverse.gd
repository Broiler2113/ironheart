extends Scenario
## Spec v2 M12 acceptance on the streamed 5 x 5 km city: the mech sprints
## the east-west avenue from the west edge to the east in under 2 minutes;
## loading never takes over 4 ms of a frame on the main thread and never
## falls behind (real buildings around the mech wherever it is); each
## origin shift leaves the mech's map position, velocity and offset to the
## buildings around it unchanged.

var shifts: int = 0
var jumps: Array[String] = []
var _before: Dictionary = {}


func _init() -> void:
	scene_path = "res://scenes/world/stream_world.tscn"


func run() -> void:
	timeout_sec = 600.0
	var w: StreamWorld = scene as StreamWorld
	var mech: Mech = w.mech
	AudioManager.wait_ready()
	# Let the start area load before the clock runs.
	while not w.streamer.idle():
		await get_tree().process_frame
	var settled: int = w.streamer.commit_usec_peak
	w.streamer.commit_usec_peak = 0
	var pilot := ScriptedPilot.new()
	mech.set_controller(pilot)
	mech.input.move = 1.0
	mech.input.sprint = true
	Events.origin_shifted.connect(_on_shift.bind(w))
	var t0: float = Time.get_ticks_msec() / 1000.0
	var game_t: float = 0.0
	var behind: int = 0
	var most: int = w.city.buildings.size()
	var start_x: float = WorldOrigin.to_map(mech.global_position).x
	var goal: float = w.world.map_half - w.world.edge_margin - 20.0
	while WorldOrigin.to_map(mech.global_position).x < goal and game_t < 180.0:
		_before = {"map": WorldOrigin.to_map(mech.global_position), "vel": mech.velocity, "near": _near_offset(w)}
		await get_tree().physics_frame
		game_t += 1.0 / 60.0
		var here: Vector3 = WorldOrigin.to_map(mech.global_position)
		var key: Vector2i = w.gen.chunk_of(Vector2(here.x, here.z))
		if w.streamer.shown(key) != ChunkStreamer.Ring.NEAR and (w.streamer.chunks[key] as ChunkStreamer.Chunk).buildings.size() > 0:
			behind += 1
		most = maxi(most, w.city.buildings.size())
		if is_equal_approx(fmod(game_t, 15.0), 0.0) or fmod(game_t, 15.0) < 1.0 / 60.0:
			print("t=%.0f x=%.0f speed %.0f chunks %d buildings %d commit peak %.2f ms" % [game_t, here.x, mech.ground_speed(),
				w.streamer.chunks.size(), w.city.buildings.size(), w.streamer.commit_usec_peak / 1000.0])
	var end_x: float = WorldOrigin.to_map(mech.global_position).x
	print("slowest step %.2f ms: %s" % [w.streamer.step_usec_peak / 1000.0, w.streamer.step_peak_what])
	print("crossed %.0f m in %.1f s of game time (%.1f s real), %d shifts, start-up load peak %.2f ms" % [
		end_x - start_x, game_t, Time.get_ticks_msec() / 1000.0 - t0, shifts, settled / 1000.0])
	check(end_x >= goal, "reached the east edge (x %.0f)" % end_x)
	check(game_t < 120.0 * (end_x - start_x) / 5000.0 + 0.5, "5 km pace under 2 minutes at sprint (%.1f s for %.0f m)" % [game_t, end_x - start_x])
	check(w.streamer.commit_usec_peak <= 4000, "loading takes at most 4 ms of a frame (peak %.2f ms)" % (w.streamer.commit_usec_peak / 1000.0))
	check(most >= 50, "real buildings were made (at most %d at once)" % most)
	check(behind < 30, "real buildings are around the mech all the way (%d frames behind)" % behind)
	check(shifts >= 2, "the origin shifted on the way (%d)" % shifts)
	check(jumps.is_empty(), "origin shifts are invisible %s" % [jumps])


## The nearest building's position relative to the mech.
func _near_offset(w: StreamWorld) -> Vector3:
	var best: Vector3 = Vector3.INF
	for b: Building in w.city.buildings:
		var o: Vector3 = b.global_position - w.mech.global_position
		if o.length() < best.length():
			best = o
	return best


func _on_shift(_by: Vector3, w: StreamWorld) -> void:
	shifts += 1
	var mech: Mech = w.mech
	var map_pos: Vector3 = WorldOrigin.to_map(mech.global_position)
	if map_pos.distance_to(_before["map"] as Vector3) > 2.0:
		jumps.append("map position moved %.2f m" % map_pos.distance_to(_before["map"] as Vector3))
	if not (_before["vel"] as Vector3).is_equal_approx(mech.velocity):
		jumps.append("velocity changed")
	var near: Vector3 = _near_offset(w)
	if (_before["near"] as Vector3).is_finite() and near.distance_to(_before["near"] as Vector3) > 2.0:
		jumps.append("buildings moved %.2f m relative to the mech" % near.distance_to(_before["near"] as Vector3))
