class_name MeshUtil
extends RefCounted
## Primitive mesh and material helpers for the procedural placeholder art.


static func mat(color: Color, roughness: float = 0.8, metallic: float = 0.0, emission: Color = Color.BLACK, emission_energy: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	if emission != Color.BLACK:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	return m


static func unshaded(color: Color, transparent: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	if transparent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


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


static func box(size: Vector3, material: Material, parent: Node3D, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return add(box_mesh(size), material, parent, pos, rot_deg)


static func cylinder(top_r: float, bottom_r: float, height: float, material: Material, parent: Node3D, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO, segments: int = 12) -> MeshInstance3D:
	return add(cylinder_mesh(top_r, bottom_r, height, segments), material, parent, pos, rot_deg)


static func sphere(radius: float, material: Material, parent: Node3D, pos: Vector3 = Vector3.ZERO, segments: int = 16) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = segments
	m.rings = maxi(segments >> 1, 4)
	return add(m, material, parent, pos)


static func capsule(radius: float, height: float, material: Material, parent: Node3D, pos: Vector3 = Vector3.ZERO, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = maxf(height, radius * 2.0)
	m.radial_segments = 16
	m.rings = 6
	return add(m, material, parent, pos, rot_deg)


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


## Merges the plain mesh pieces directly under `parent` (no children of
## their own, not in `keep`) that share a material and shadow setting into
## one MeshInstance3D: one draw call, and one per shadow cascade, instead of
## one per piece. Run it once a static assembly is built; pieces code moves
## or hides on their own go in `keep`.
static func batch(parent: Node3D, keep: Array = []) -> void:
	var groups: Dictionary = {}  # "material id:shadow" -> Array of pieces
	for c: Node in parent.get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi.get_child_count() > 0 or keep.has(mi) or mi.material_override == null \
				or mi.mesh == null or mi.mesh.get_surface_count() != 1 or not mi.visible:
			continue
		var key: String = "%d:%d" % [mi.material_override.get_instance_id(), mi.cast_shadow]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(mi)
	for key: String in groups:
		var pieces: Array = groups[key]
		if pieces.size() < 2:
			continue
		var parts: Array = []
		for mi: MeshInstance3D in pieces:
			parts.append([mi.mesh, mi.transform])
		var first: MeshInstance3D = pieces[0]
		var one := MeshInstance3D.new()
		one.name = "Batch"
		one.mesh = merged(parts, first.material_override)
		one.cast_shadow = first.cast_shadow
		parent.add_child(one)
		for mi: MeshInstance3D in pieces:
			parent.remove_child(mi)
			mi.free()


## batch() on `root` and every node under it.
static func batch_tree(root: Node3D, keep: Array = []) -> void:
	var nodes: Array[Node] = root.find_children("*", "Node3D", true, false)
	nodes.push_front(root)
	for n: Node in nodes:
		if is_instance_valid(n) and n.get_child_count() > 1:
			batch(n as Node3D, keep)


static func box_mesh(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func cylinder_mesh(top_r: float, bottom_r: float, height: float, segments: int = 12) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	return m
