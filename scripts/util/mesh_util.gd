class_name MeshUtil
extends RefCounted
## Helpers for building with models: pivots, merging, materials.


static var _tex_cache: Dictionary = {}


## StandardMaterial3D wired to a real PBR texture trio (`<slug>_{albedo,normal,orm}.{jpg,png}`)
## under res://assets/textures/materials/ with world-space triplanar mapping so large
## surfaces (buildings, roads, terrain) stay crisp without UV stretching.
static func pbr_mat(slug: String, tint: Color = Color.WHITE, roughness: float = 0.9, metallic: float = 0.0,
		uv_scale: float = 0.2, triplanar: bool = true, vertex_color: bool = false, ext: String = "jpg") -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.roughness = roughness
	m.metallic = metallic
	m.vertex_color_use_as_albedo = vertex_color
	m.uv1_triplanar = triplanar
	m.uv1_world_triplanar = triplanar
	m.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	var base: String = "res://assets/textures/materials/%s" % slug
	var alb: Texture2D = _cached_tex("%s_albedo.%s" % [base, ext])
	var nrm: Texture2D = _cached_tex("%s_normal.%s" % [base, ext])
	var orm: Texture2D = _cached_tex("%s_orm.%s" % [base, ext])
	if alb != null:
		m.albedo_texture = alb
	if nrm != null:
		m.normal_enabled = true
		m.normal_texture = nrm
		m.normal_scale = 0.85
	if orm != null:
		m.roughness_texture = orm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.ao_enabled = true
		m.ao_texture = orm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.ao_light_affect = 0.65
		if metallic > 0.01:
			m.metallic_texture = orm
			m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	return m


static func _cached_tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	var tex: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_tex_cache[path] = tex
	return tex


## Gives the surfaces under `root` wearing the material named `mat_name` one
## copy of it, coloured and glowing (a kit lamp's lens, a control's
## indicator); null if none wears it.
static func retint(root: Node, mat_name: String, albedo: Color, emission: Color, energy: float) -> BaseMaterial3D:
	var copy: BaseMaterial3D = null
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for i: int in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if src == null or src.resource_name != mat_name:
				continue
			if copy == null:
				copy = src.duplicate() as BaseMaterial3D
				copy.albedo_color = albedo
				copy.emission_enabled = true
				copy.emission = emission
				copy.emission_energy_multiplier = energy
			mi.set_surface_override_material(i, copy)
	return copy


static func pivot(node_name: String, parent: Node3D, pos: Vector3 = Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	parent.add_child(n)
	return n


static func add(mesh: Mesh, material: Material, parent: Node3D, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


## Appends one surface to `am` (new when null): the given primitive meshes,
## each placed by its Transform3D ([mesh, xform] pairs), with `material`.
## For shared multi-part meshes (one draw call per surface).
static func merged(parts: Array, material: Material, am: ArrayMesh = null) -> ArrayMesh:
	if am == null:
		am = ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p: Array in parts:
		st.append_from(p[0] as Mesh, 0, p[1] as Transform3D)
	st.commit(am)
	am.surface_set_material(am.get_surface_count() - 1, material)
	return am


static var _scenes: Dictionary = {}  ## "path|node|xform" -> ArrayMesh


## A real model's meshes (a GLB; under its node `only` when given) merged
## into one ArrayMesh through `xf`: a surface per source material, which it
## keeps. Cached: callers that change materials duplicate it.
static func from_scene(path: String, only: String = "", xf := Transform3D.IDENTITY) -> ArrayMesh:
	var key: String = "%s|%s|%s" % [path, only, xf]
	if _scenes.has(key):
		return _scenes[key] as ArrayMesh
	var root: Node = (load(path) as PackedScene).instantiate()
	var by_mat: Dictionary = {}  ## Material -> SurfaceTool
	_gather(root if only == "" else root.find_child(only, true, false), xf, by_mat)
	root.free()
	# Through an ImporterMesh for LODs (the GLB's own are lost in the merge).
	var im := ImporterMesh.new()
	for mt: Material in by_mat:
		var st := by_mat[mt] as SurfaceTool
		st.index()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, mt)
	im.generate_lods(25.0, 60.0, [])
	var am: ArrayMesh = im.get_mesh()
	_scenes[key] = am
	return am


static func _gather(n: Node, xf: Transform3D, by_mat: Dictionary) -> void:
	var mi := n as MeshInstance3D
	if mi != null and mi.mesh != null:
		for si: int in mi.mesh.get_surface_count():
			var mt: Material = mi.mesh.surface_get_material(si)
			if not by_mat.has(mt):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				by_mat[mt] = st
			(by_mat[mt] as SurfaceTool).append_from(mi.mesh, si, xf)
	for c: Node in n.get_children():
		_gather(c, xf * (c as Node3D).transform if c is Node3D else xf, by_mat)
