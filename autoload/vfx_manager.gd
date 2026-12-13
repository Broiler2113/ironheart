extends Node
## Named effects -> pooled instances (round-robin), light flashes, shockwave
## rings and a capped decal pool. Respects the gore setting (organic effects
## are swapped for non-organic ones when Off and thinned when Reduced) and
## the quality tier's particle multiplier and particle budget.

const GORE_SUBSTITUTE: Dictionary = {
	&"blood_puff": &"ichor_sparks",
	&"blood_spray": &"ichor_sparks",
	&"blood_mist": &"",
	&"gore_chunks": &"sparks",
	&"wound_ooze": &"",
	&"blood_fountain": &"ichor_fountain",
}
const REDUCED_RATIO: float = 0.35

var _pools: Dictionary = {}  ## effect -> {"nodes": Array[Node3D], "next": int}
var _flashes: Array[Dictionary] = []
var _rings: Array[Dictionary] = []
var _budget: Array[Vector2] = []  ## x = expiry time, y = particle count
var _decals: Array[Decal] = []
var _decal_next: int = 0
var _decal_textures: Dictionary = {}
var _time: float = 0.0
var _particle_mult: float = 1.0
var _max_particles: int = 20000
## Counters for tests and the debug overlay.
var spawned: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	Settings.changed.connect(_on_settings_changed)
	_on_settings_changed()


func _on_settings_changed() -> void:
	var q: QualityPreset = Settings.quality_preset()
	if not is_equal_approx(q.particle_mult, _particle_mult):
		clear()
	_particle_mult = q.particle_mult
	_max_particles = q.max_gpu_particles
	_resize_decals(q.decal_cap)


## Resolves what will actually be spawned for `effect` under the gore setting.
## Returns &"" when nothing organic may be shown.
func resolve(effect: StringName) -> StringName:
	if Settings.gore == Settings.Gore.OFF and EffectLibrary.is_organic(effect):
		return GORE_SUBSTITUTE.get(effect, &"") as StringName
	return effect


func spawn(effect: StringName, pos: Vector3, dir: Vector3 = Vector3.UP, scale: float = 1.0) -> void:
	var name_resolved: StringName = resolve(effect)
	if name_resolved == &"" or not EffectLibrary.has_effect(name_resolved):
		return
	var pool: Dictionary = _pool(name_resolved)
	var nodes: Array = pool["nodes"]
	var fx: Node3D = nodes[int(pool["next"])] as Node3D
	pool["next"] = (int(pool["next"]) + 1) % nodes.size()
	var count: int = int(fx.get_meta(&"particles"))
	if active_particles() + count > _max_particles and scale < 2.0:
		return
	var ratio: float = REDUCED_RATIO if Settings.gore == Settings.Gore.REDUCED and EffectLibrary.is_organic(name_resolved) else 1.0
	fx.global_transform = Transform3D(_basis_from_dir(dir), pos)
	for c: Node in fx.get_children():
		var p := c as GPUParticles3D
		if p:
			EffectLibrary.set_layer_scale(p, scale)
			p.amount_ratio = ratio
			p.restart()
			p.emitting = true
	if fx.has_meta(&"light"):
		var light: OmniLight3D = fx.get_meta(&"light") as OmniLight3D
		_flashes.append({"light": light, "t": 0.0, "dur": float(fx.get_meta(&"light_time")),
			"energy": float(fx.get_meta(&"light_energy")) * sqrt(scale), "range": light.omni_range})
	if fx.has_meta(&"ring"):
		_rings.append({"ring": fx.get_meta(&"ring"), "t": 0.0, "radius": float(fx.get_meta(&"ring_radius")) * scale})
	_budget.append(Vector2(_time + float(fx.get_meta(&"life")), float(count) * ratio))
	spawned[name_resolved] = int(spawned.get(name_resolved, 0)) + 1


## Continuous effect (stump fountains, fires, steam) parented to `parent` at
## `local_pos`, emitting along `dir` (parent space). Stops emitting after
## `duration` seconds (0 = keeps going). Null when the gore setting hides it.
func attach(effect: StringName, parent: Node3D, local_pos: Vector3 = Vector3.ZERO, dir: Vector3 = Vector3.UP, duration: float = 0.0) -> GPUParticles3D:
	var e: StringName = resolve(effect)
	if e == &"" or not EffectLibrary.CONTINUOUS.has(e):
		return null
	var p: GPUParticles3D = EffectLibrary.continuous(e, _particle_mult)
	if Settings.gore == Settings.Gore.REDUCED and EffectLibrary.is_organic(e):
		p.amount_ratio = REDUCED_RATIO
	p.position = local_pos
	p.basis = _basis_from_dir(dir)
	parent.add_child(p)
	p.emitting = true
	spawned[e] = int(spawned.get(e, 0)) + 1
	if duration > 0.0:
		get_tree().create_timer(duration, false).timeout.connect(_stop_emitting.bind(p))
	return p


func _stop_emitting(p: GPUParticles3D) -> void:
	if is_instance_valid(p):
		p.emitting = false


func active_particles() -> int:
	var total: float = 0.0
	for b: Vector2 in _budget:
		total += b.y
	return int(total)


## Places a decal from the capped pool. kind: &"blood", &"crack", &"scorch",
## &"acid". Blood needs gore Full (Reduced has no persistent decals).
func decal(kind: StringName, pos: Vector3, normal: Vector3, size: float) -> bool:
	if kind == &"blood" and Settings.gore != Settings.Gore.FULL:
		return false
	if _decals.is_empty():
		return false
	var d: Decal = _decals[_decal_next]
	_decal_next = (_decal_next + 1) % _decals.size()
	d.texture_albedo = _decal_texture(kind)
	d.size = Vector3(size, size * 0.6, size)
	d.modulate = {&"blood": Color(0.45, 0.02, 0.02), &"crack": Color(0.15, 0.14, 0.13), &"scorch": Color(0.05, 0.04, 0.04), &"acid": Color(0.35, 0.8, 0.1)}.get(kind, Color.WHITE) as Color
	d.global_transform = Transform3D(_basis_from_dir(normal).rotated(normal.normalized(), randf() * TAU), pos)
	d.visible = true
	spawned[StringName("decal_" + String(kind))] = int(spawned.get(StringName("decal_" + String(kind)), 0)) + 1
	return true


func clear() -> void:
	for effect: StringName in _pools:
		for n: Node3D in (_pools[effect]["nodes"] as Array):
			n.queue_free()
	_pools.clear()
	_flashes.clear()
	_rings.clear()
	_budget.clear()
	for d: Decal in _decals:
		d.visible = false


func _process(delta: float) -> void:
	_time += delta
	var i: int = _budget.size() - 1
	while i >= 0:
		if _budget[i].x < _time:
			_budget.remove_at(i)
		i -= 1
	i = _flashes.size() - 1
	while i >= 0:
		var f: Dictionary = _flashes[i]
		var light: OmniLight3D = f["light"] as OmniLight3D
		f["t"] = float(f["t"]) + delta
		var k: float = 1.0 - float(f["t"]) / float(f["dur"])
		if k <= 0.0 or not is_instance_valid(light):
			if is_instance_valid(light):
				light.visible = false
			_flashes.remove_at(i)
		else:
			light.visible = true
			light.light_energy = float(f["energy"]) * k * k
		i -= 1
	i = _rings.size() - 1
	while i >= 0:
		var r: Dictionary = _rings[i]
		var ring: MeshInstance3D = r["ring"] as MeshInstance3D
		r["t"] = float(r["t"]) + delta
		var t: float = float(r["t"]) / 0.45
		if t >= 1.0 or not is_instance_valid(ring):
			if is_instance_valid(ring):
				ring.visible = false
			_rings.remove_at(i)
		else:
			ring.visible = true
			var rad: float = float(r["radius"]) * (0.15 + 0.85 * sqrt(t))
			ring.scale = Vector3(rad, rad * 0.4, rad)
			(ring.material_override as StandardMaterial3D).albedo_color.a = 0.6 * (1.0 - t)
		i -= 1


func _pool(effect: StringName) -> Dictionary:
	if not _pools.has(effect):
		var size: int = int((EffectLibrary.SPECS[effect] as Dictionary).get("pool", 8))
		var nodes: Array[Node3D] = []
		for i: int in size:
			var fx: Node3D = EffectLibrary.build(effect, _particle_mult)
			add_child(fx)
			nodes.append(fx)
		_pools[effect] = {"nodes": nodes, "next": 0}
	return _pools[effect] as Dictionary


func _resize_decals(cap: int) -> void:
	while _decals.size() > cap:
		var d: Decal = _decals.pop_back() as Decal
		d.queue_free()
	while _decals.size() < cap:
		var d := Decal.new()
		d.visible = false
		d.cull_mask = 1
		d.upper_fade = 0.3
		d.lower_fade = 0.3
		add_child(d)
		_decals.append(d)
	_decal_next = 0


func _decal_texture(kind: StringName) -> Texture2D:
	if not _decal_textures.has(kind):
		_decal_textures[kind] = ProceduralTextures.decal(kind)
	return _decal_textures[kind] as Texture2D


static func _basis_from_dir(dir: Vector3) -> Basis:
	var y: Vector3 = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	var ref: Vector3 = Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x: Vector3 = ref.cross(y).normalized()
	return Basis(x, y, x.cross(y))
