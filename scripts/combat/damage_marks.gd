class_name DamageMarks
extends RefCounted
## Damage marks on one mech armor plate or monster body part (spec v2 14):
## up to MAX marks, each an object-space position, radius, depth and type,
## handed to the plate and skin shaders as uniform arrays. When full, a new
## mark merges into the nearest one. Saved compactly with to_array().

enum Type { DENT, SCORCH, CRACK, CHIP, WOUND, BLOOD }  ## BLOOD: a parcel on mech armor, running down (spec v2.9 5.3), depth: how big its drops are

const MAX: int = 32
## Kinetic hits at least this big crack a plate instead of denting it.
const CRACK_DAMAGE: float = 150.0

var pos := PackedVector3Array()
var radius := PackedFloat32Array()
var depth := PackedFloat32Array()
var type := PackedInt32Array()
var born := PackedFloat32Array()  ## when blood came (BloodField.time): it dries
## A merged mark grows to cover both, up to this radius (m).
var max_radius: float = 2.5


func _init(p_max_radius: float = 2.5) -> void:
	max_radius = p_max_radius


func size() -> int:
	return pos.size()


## The mark a hit leaves: armor dents (cracks when heavy), burns from heat
## and blasts, chips from acid; flesh opens a wound unless burnt.
static func kind_for(dmg_type: int, amount: float, organic: bool) -> int:
	match dmg_type:
		DamageInfo.Type.FIRE, DamageInfo.Type.PLASMA, DamageInfo.Type.SHOCK:
			return Type.SCORCH
		DamageInfo.Type.EXPLOSIVE:
			return Type.WOUND if organic and amount >= CRACK_DAMAGE else Type.SCORCH
		DamageInfo.Type.ACID:
			return Type.WOUND if organic else Type.CHIP
	if organic:
		return Type.WOUND
	return Type.CRACK if amount >= CRACK_DAMAGE else Type.DENT


func add(p: Vector3, r: float, d: float, t: int) -> void:
	if pos.size() < MAX:
		pos.append(p)
		radius.append(minf(r, max_radius))
		depth.append(d)
		type.append(t)
		born.append(VfxManager.blood.time if t == Type.BLOOD else 0.0)
		return
	var i: int = nearest(p, t == Type.BLOOD)
	var gap: float = pos[i].distance_to(p)
	var big: float = maxf(radius[i], r)
	if t == Type.BLOOD and type[i] == t:
		born[i] = VfxManager.blood.time
	else:  # (blood lies in the shape its place gives it: it stays)
		pos[i] = pos[i].lerp(p, r / (r + radius[i]))
	radius[i] = minf(big + gap * 0.5, max_radius)
	depth[i] = pow(pow(depth[i], 3.0) + pow(d, 3.0), 1.0 / 3.0) if t == Type.BLOOD and type[i] == t else maxf(depth[i], d)
	if t != Type.BLOOD:  # damage shows through blood merged over it
		type[i] = t if type[i] == Type.BLOOD else maxi(type[i], t)


## The mark nearest `p`: of its own sort (blood or not) if there is one.
func nearest(p: Vector3, wet: bool = false) -> int:
	var best: int = -1
	var best_d: float = INF
	for i: int in pos.size():
		var dd: float = pos[i].distance_squared_to(p) + (0.0 if (type[i] == Type.BLOOD) == wet else 1.0e6)
		if dd < best_d:
			best_d = dd
			best = i
	return best


## A repair that restores `share` (0..1) of the part takes off as big a
## share of its marks, oldest first.
func repair(share: float) -> void:
	var n: int = mini(ceili(float(pos.size()) * clampf(share, 0.0, 1.0)), pos.size())
	if n <= 0:
		return
	pos = pos.slice(n)
	radius = radius.slice(n)
	depth = depth.slice(n)
	type = type.slice(n)
	born = born.slice(n)


func clear() -> void:
	repair(1.0)


## Six numbers a mark (x, y, z, radius, depth, type), to the centimetre.
func to_array() -> Array:
	var out: Array = []
	for i: int in pos.size():
		out.append_array([snappedf(pos[i].x, 0.01), snappedf(pos[i].y, 0.01), snappedf(pos[i].z, 0.01),
				snappedf(radius[i], 0.01), snappedf(depth[i], 0.01), type[i]])
	return out


## Restores to_array() output, also after a JSON round trip.
func from_array(a: Array) -> void:
	clear()
	for k: int in range(0, a.size() - 5, 6):
		add(Vector3(float(a[k]), float(a[k + 1]), float(a[k + 2])), float(a[k + 3]), float(a[k + 4]), int(a[k + 5]))
	born.fill(0.0)  # it is long dry


## Uniforms for a shader working in the space `xf` maps part space into
## (identity when the mesh is the part): [vec4 xyz+radius, vec2 depth+type].
func uniforms(xf: Transform3D = Transform3D.IDENTITY) -> Array:
	var a := PackedVector4Array()
	var b := PackedVector2Array()
	a.resize(MAX)
	b.resize(MAX)
	for i: int in pos.size():
		var p: Vector3 = xf * pos[i]
		a[i] = Vector4(p.x, p.y, p.z, radius[i])
		b[i] = Vector2(depth[i], float(type[i]) + born[i])
	return [a, b]
