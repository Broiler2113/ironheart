class_name VoronoiShatter
extends RefCounted
## Spec v2.3 6.3 hero set pieces: a box cut at runtime into convex Voronoi
## cells around random seeds. Each cell is the box clipped by the bisector
## planes to its nearest seeds, nearest first, until no farther seed's
## bisector can reach the cell's farthest corner (exact). Pure geometry:
## runtime cuts of a real building section (derived, spec v2.4 1.3), worn
## with its sourced rubble material; no authored art.

const FIRST: int = 8  ## bisectors cut before the first check


## Cell k of a box of half extents `half` cut around `seeds`: [corner
## points, faces] (box local; faces as in `faces`), or [] if it is empty.
static func cell(half: Vector3, seeds: PackedVector3Array, k: int) -> Array:
	var planes: Array[Plane] = Geometry3D.build_box_planes(half)
	var s: Vector3 = seeds[k]
	var order: Array[int] = []
	for j: int in seeds.size():
		if j != k:
			order.append(j)
	order.sort_custom(func(a: int, b: int) -> bool: return s.distance_squared_to(seeds[a]) < s.distance_squared_to(seeds[b]))
	var pts := PackedVector3Array()
	var n: int = 0
	while true:
		var upto: int = mini(maxi(n * 2, FIRST), order.size())
		for q: int in range(n, upto):
			var nrm: Vector3 = (seeds[order[q]] - s).normalized()
			planes.append(Plane(nrm, nrm.dot((seeds[order[q]] + s) * 0.5)))
		n = upto
		pts = Geometry3D.compute_convex_mesh_points(planes)
		if pts.size() < 4 or n >= order.size():
			break
		var r: float = 0.0
		for p: Vector3 in pts:
			r = maxf(r, s.distance_to(p))
		if s.distance_to(seeds[order[n]]) * 0.5 >= r:
			break  # every farther bisector misses the cell
	return [pts, faces(pts, planes)] if pts.size() >= 4 else []


## A closed triangle mesh from a cell's faces, centred on its centroid
## (returned in meta "centroid").
static func mesh(pts: PackedVector3Array, cell_faces: Array) -> ArrayMesh:
	var c: Vector3 = centroid(pts)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for f: Array in cell_faces:
		var n: Vector3 = f[0]
		var ring: PackedVector3Array = f[1]
		var u: Vector3 = n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
		var v: Vector3 = n.cross(u)
		for t: int in range(1, ring.size() - 1):
			for p: Vector3 in [ring[0], ring[t + 1], ring[t]]:  # clockwise seen from outside: Godot's front face
				verts.append(p - c)
				normals.append(n)
				uvs.append(Vector2(p.dot(u), p.dot(v)) * 0.25)
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	m.set_meta(&"centroid", c)
	return m


## A convex cell's faces from the planes that cut it: [outward normal,
## corners counter-clockwise seen from outside] for every plane three or
## more corners lie on.
static func faces(pts: PackedVector3Array, planes: Array[Plane]) -> Array:
	var out: Array = []
	for pl: Plane in planes:
		var on := PackedVector3Array()
		for p: Vector3 in pts:
			if absf(pl.distance_to(p)) < 1e-3:
				on.append(p)
		if on.size() >= 3:
			out.append([pl.normal, _wind(on, pl.normal)])
	return out


## Face corners sorted counter-clockwise about the face normal.
static func _wind(on: PackedVector3Array, nrm: Vector3) -> PackedVector3Array:
	var fc: Vector3 = centroid(on)
	var u: Vector3 = (on[0] - fc).normalized()
	var v: Vector3 = nrm.cross(u)
	var idx: Array[int] = []
	for i: int in on.size():
		idx.append(i)
	idx.sort_custom(func(a: int, b: int) -> bool:
		return atan2((on[a] - fc).dot(v), (on[a] - fc).dot(u)) < atan2((on[b] - fc).dot(v), (on[b] - fc).dot(u)))
	var out := PackedVector3Array()
	for i: int in idx:
		out.append(on[i])
	return out


static func centroid(pts: PackedVector3Array) -> Vector3:
	var c := Vector3.ZERO
	for p: Vector3 in pts:
		c += p
	return c / float(maxi(pts.size(), 1))


## A cell's volume (tetrahedra from its centroid).
static func volume(pts: PackedVector3Array, cell_faces: Array) -> float:
	var c: Vector3 = centroid(pts)
	var v: float = 0.0
	for f: Array in cell_faces:
		var ring: PackedVector3Array = f[1]
		for t: int in range(1, ring.size() - 1):
			v += absf((ring[0] - c).dot((ring[t] - c).cross(ring[t + 1] - c))) / 6.0
	return v
