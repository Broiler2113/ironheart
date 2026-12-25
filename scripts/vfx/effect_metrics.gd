class_name EffectMetrics
extends RefCounted
## Spec v2.3 7.1 effect density metrics, estimated from the live emitters so
## they read the same headless: emitters, particles, effect pixel coverage
## and overdraw. Each emitting GPUParticles3D is a screen disc (the spread
## of its particles plus their size) holding its live particles' quads; on
## a GRID of screen cells, coverage is the screen share they cover (a cell
## counts up to one layer) and overdraw the layers averaged over a cell.

const GRID := Vector2i(64, 36)


static func sample(cam: Camera3D, view: Vector2, emitters: Array) -> Dictionary:
	var layers := PackedFloat32Array()
	layers.resize(GRID.x * GRID.y)
	var particles: float = 0.0
	var focal: float = view.y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5))
	var cell := Vector2(view.x / GRID.x, view.y / GRID.y)
	for e: GPUParticles3D in emitters:
		var m := e.process_material as ParticleProcessMaterial
		if m == null:
			continue
		var n: float = e.amount * e.amount_ratio
		particles += n
		var at: Vector3 = e.global_position
		if cam.is_position_behind(at):
			continue
		var dist: float = maxf(cam.global_position.distance_to(at), 1.0)
		var size: float = (m.scale_min + m.scale_max) * 0.5
		var box: Vector3 = m.emission_box_extents if m.emission_shape == ParticleProcessMaterial.EMISSION_SHAPE_BOX else Vector3.ZERO
		var speed: float = (m.initial_velocity_min + m.initial_velocity_max) * 0.5
		var flown: float = EffectLibrary.travel(speed, m.damping_max * 0.05, e.lifetime * 0.5) if m.particle_flag_damping_as_friction \
			else speed * 0.5 * e.lifetime / (1.0 + m.damping_max * e.lifetime * 0.5)
		var spread: float = m.emission_sphere_radius + maxf(box.x, maxf(box.y, box.z)) + flown
		var r: float = maxf((spread + size) / dist * focal, 1.0)
		var quad: float = minf(size / dist * focal, r * 2.0)
		var card: Vector2 = (e.draw_pass_1 as QuadMesh).size if e.draw_pass_1 is QuadMesh else Vector2.ONE
		var density: float = n * quad * quad * card.x * card.y / (PI * r * r)  # quads over a pixel of the disc
		density *= minf(PI * r * r / (cell.x * cell.y), 1.0)  # a disc smaller than a cell: averaged over it
		var c: Vector2 = cam.unproject_position(at)
		var lo := Vector2i(floori((c.x - r) / cell.x), floori((c.y - r) / cell.y)).clamp(Vector2i.ZERO, GRID - Vector2i.ONE)
		var hi := Vector2i(floori((c.x + r) / cell.x), floori((c.y + r) / cell.y)).clamp(Vector2i.ZERO, GRID - Vector2i.ONE)
		for y: int in range(lo.y, hi.y + 1):
			for x: int in range(lo.x, hi.x + 1):
				if (Vector2(x + 0.5, y + 0.5) * cell).distance_to(c) <= maxf(r, cell.x * 0.5):
					layers[y * GRID.x + x] += density
	var covered := PackedFloat32Array()
	var coverage: float = 0.0
	for v: float in layers:
		coverage += minf(v, 1.0) / layers.size()  # a cell's share its particles cover
		if v > 0.01:
			covered.append(v)
	covered.sort()
	var mean: float = 0.0
	for v: float in covered:
		mean += v / covered.size()
	return {"emitters": emitters.size(), "particles": particles, "coverage": coverage,
		"overdraw_mean": mean, "overdraw_p95": covered[int(covered.size() * 0.95)] if not covered.is_empty() else 0.0}
