class_name FractureSet
extends RefCounted
## Spec v2.8 3: how a kit's pieces break (tools/fracture_bake.py): per piece
## and variant the drawn fragments and, for the CPU, where each one is and how
## much of the piece it holds.

const VARIANTS: int = 4
const PATH: String = "res://assets/models/city/broken_%s.%s"
const FAR: float = 0.14  ## m: the error at which the plainly cut version stands in (Viewport.mesh_lod_threshold)

static var _pieces: Dictionary[String, Piece] = {}
static var _kits: Dictionary[String, bool] = {}
static var _mats: Dictionary[String, ShaderMaterial] = {}


## One way one piece breaks.
class Piece:
	var mesh: ArrayMesh = null
	var at: PackedVector3Array = PackedVector3Array()  ## the fragments' middles, in kit cells (Building.KIT_CELL)
	var share: PackedFloat32Array = PackedFloat32Array()  ## of the piece's volume
	var size: PackedFloat32Array = PackedFloat32Array()  ## longest side (m)
	var near: PackedInt64Array = PackedInt64Array()  ## which others each one touches, as bits
	var sides: PackedByteArray = PackedByteArray()  ## which of the cell's sides it reaches: +x -x +y -y +z -z
	var low: int = 0  ## all fragments, as bits: the first 24
	var high: int = 0  ## the rest


	## Those of the fragments `of` that reach a side of the cell (a way in its own space).
	func at_side(of: int, way: Vector3) -> int:
		var a: int = way.abs().max_axis_index()
		var out: int = 0
		for i: int in at.size():
			if of >> i & 1 and sides[i] >> (2 * a + int(way[a] < 0.0)) & 1:
				out |= 1 << i
		return out


	## Those of the fragments `of` that hang together with any of `from`.
	func holding(of: int, from: int) -> int:
		var out: int = from & of
		var was: int = 0
		while out != was:
			was = out
			for i: int in at.size():
				if out >> i & 1:
					out |= near[i] & of
		return out


## A piece of a kit ("panel", …). The towers' floors and pillars are the
## apartments' own; every kit has the same rooms (tools/furnish.py: "office", …).
static func piece(kit: String, piece_name: String, variant: int) -> Piece:
	for k: String in [kit, "rooms", "apartments"]:
		prewarm(k)
		var key: String = "%s:%s_%d" % [k, piece_name, variant]
		if _pieces.has(key):
			return _pieces[key]
	return null


## What pieces a kit has of its own.
static func names(kit: String) -> Array:
	prewarm(kit)
	return _pieces.keys().filter(func(k: String) -> bool: return k.begins_with(kit + ":") and k.ends_with("_0")).map(func(k: String) -> String: return k.trim_prefix(kit + ":").trim_suffix("_0"))


## All pieces of a kit at once (behind the loading screen: Building.prewarm).
static func prewarm(kit: String) -> void:
	if _kits.has(kit):
		return
	_kits[kit] = true
	var data: Dictionary = (load(PATH % [kit, "json"]) as JSON).data
	var root: Node = (load(PATH % [kit, "glb"]) as PackedScene).instantiate()
	var meshes: Dictionary[String, ArrayMesh] = {}
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		meshes[String(n.name)] = (n as MeshInstance3D).mesh as ArrayMesh
	for node: String in data:
		var p := Piece.new()
		var total: float = 0.0
		for s: Dictionary in data[node] as Array:
			var a: Array = s["at"]
			var h: Array = s["half"]
			var v: float = maxf(float(s["volume"]), float(h[0]) * float(h[1]) * float(h[2]) * 2.0)
			p.at.append(Vector3(float(a[0]), float(a[1]), float(a[2])))
			p.share.append(v)
			p.size.append(float(h[0]) * 2.0)
			p.near.append(int(s["near"]))
			p.sides.append(int(s["sides"]))
			total += v
		for i: int in p.share.size():
			p.share[i] /= total
			if i < 24:
				p.low |= 1 << i
			else:
				p.high |= 1 << (i - 24)
		p.mesh = _mesh(meshes[node], meshes[node + "_far"])
		_pieces["%s:%s" % [kit, node]] = p
	root.free()


## The piece with its plainly cut version as its level of detail.
static func _mesh(near: ArrayMesh, far: ArrayMesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for si: int in near.get_surface_count():
		var mat: String = near.surface_get_material(si).resource_name
		var a: Array = near.surface_get_arrays(si)
		var lods: Dictionary = {}
		for fi: int in far.get_surface_count():
			if far.surface_get_material(fi).resource_name != mat:
				continue
			var b: Array = far.surface_get_arrays(fi)
			var first: int = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var idx: PackedInt32Array = b[Mesh.ARRAY_INDEX]
			for k: int in idx.size():
				idx[k] += first
			for k: int in Mesh.ARRAY_MAX:
				if k != Mesh.ARRAY_INDEX and a[k] != null and b[k] != null:
					a[k].append_array(b[k])
			lods[FAR] = idx
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], lods, near.surface_get_format(si) & (0xFFF << Mesh.ARRAY_FORMAT_CUSTOM_BASE))  # what the four custom arrays hold
		out.surface_set_material(si, _material(mat))
	return out


static func _material(name: String) -> ShaderMaterial:
	if not _mats.has(name):
		var sm := ShaderMaterial.new()
		if name == "core":
			sm.shader = load("res://shaders/core_wreck.gdshader") as Shader
			for map: String in ["albedo", "normal", "orm"]:
				sm.set_shader_parameter(map + "_tex", load("res://assets/models/city/wreck_%s.jpg" % map))
		elif name == "rooms":
			sm.shader = load("res://shaders/room_wreck.gdshader") as Shader
			for map: String in ["albedo", "normal", "orm"]:
				sm.set_shader_parameter(map + "_tex", load("res://assets/models/city/rooms_%s.jpg" % map))
			sm.set_shader_parameter(&"palette", load("res://assets/models/city/rooms_palette.png"))
		else:
			var own: ShaderMaterial = Building.kit_shader(name.trim_prefix("kit_"))
			sm.shader = load(own.shader.resource_path.replace("_facade", "_wreck")) as Shader
			for u: Dictionary in own.shader.get_shader_uniform_list():
				sm.set_shader_parameter(u["name"] as String, own.get_shader_parameter(u["name"] as String))
			if name in ["kit_shed", "kit_tank"]:
				sm.set_shader_parameter(&"bend", 0.9)
		_mats[name] = sm
	return _mats[name]
