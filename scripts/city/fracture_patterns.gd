class_name FracturePatterns
extends Resource
## Pre-baked fracture patterns (spec v2 13.2): Voronoi-style shard sets of a
## unit box, baked by tools/gen_fracture.gd into
## data/city/fracture_patterns.tres. Each pattern is a flat list of pairs,
## shard centre then half size, in a box from -0.5 to 0.5. Buildings scale
## one to a falling section or a broken cell for its debris.

const SAMPLES: int = 10  ## voxel samples per axis when baking

@export var patterns: Array[PackedVector3Array] = []


## Bakes `count` patterns of `shards` shards each: weighted Voronoi regions so
## at least 50% of mass stays in large chunks while producing many small shards
## (spec v2.1 4.5). Deterministic for a given seed.
static func generate(count: int, shards: int, p_seed: int) -> FracturePatterns:
	var out := FracturePatterns.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	var large_n: int = maxi(2, mini(3, floori(float(shards) / 3.0)))
	for k: int in count:
		var seeds: PackedVector3Array = []
		var weights: PackedFloat32Array = []
		# Anchor large chunks near opposite core octants with larger Voronoi weight.
		for s: int in large_n:
			var side: float = -0.22 if (s % 2 == 0) else 0.22
			var y_off: float = 0.16 if s == 2 else (-0.14 if s == 0 else 0.12)
			seeds.append(Vector3(
				clampf(side + rng.randf_range(-0.1, 0.1), -0.4, 0.4),
				clampf(y_off + rng.randf_range(-0.1, 0.1), -0.4, 0.4),
				clampf(rng.randf_range(-0.22, 0.22), -0.4, 0.4)))
			weights.append(0.0)
		# Place smaller shard seeds clustered around the outer fracture rim.
		for s: int in range(large_n, shards):
			var corner := Vector3(
				1.0 if (s & 1) != 0 else -1.0,
				1.0 if (s & 2) != 0 else -1.0,
				1.0 if (s & 4) != 0 else -1.0)
			seeds.append((corner * Vector3(
				rng.randf_range(0.32, 0.48),
				rng.randf_range(0.32, 0.48),
				rng.randf_range(0.32, 0.48))).clamp(Vector3.ONE * -0.48, Vector3.ONE * 0.48))
			weights.append(0.11)
		var lo: PackedVector3Array = []
		var hi: PackedVector3Array = []
		lo.resize(shards)
		hi.resize(shards)
		lo.fill(Vector3.ONE * INF)
		hi.fill(-Vector3.ONE * INF)
		for x: int in SAMPLES:
			for y: int in SAMPLES:
				for z: int in SAMPLES:
					var p: Vector3 = (Vector3(x, y, z) + Vector3.ONE * 0.5) / float(SAMPLES) - Vector3.ONE * 0.5
					var best: int = 0
					var best_d: float = p.distance_squared_to(seeds[0]) + weights[0]
					for s: int in range(1, shards):
						var d: float = p.distance_squared_to(seeds[s]) + weights[s]
						if d < best_d:
							best_d = d
							best = s
					lo[best] = lo[best].min(p)
					hi[best] = hi[best].max(p)
		var pattern: PackedVector3Array = []
		var cell: float = 0.5 / float(SAMPLES)
		for s: int in shards:
			if lo[s].x > hi[s].x:
				continue  # a seed that won no samples
			pattern.append((lo[s] + hi[s]) * 0.5)
			pattern.append((hi[s] - lo[s]) * 0.5 + Vector3.ONE * cell)
		out.patterns.append(pattern)
	return out


func shard_count(pattern: int) -> int:
	return patterns[pattern].size() >> 1


func center(pattern: int, shard: int) -> Vector3:
	return patterns[pattern][shard * 2]


func half_size(pattern: int, shard: int) -> Vector3:
	return patterns[pattern][shard * 2 + 1]


## Spec v2.3 6.3: the next fracture level of a `box`-sized piece: the
## pattern's shards scaled to fill exactly the box's volume. AABBs are local
## to the box's centre.
func split(pattern: int, box: Vector3) -> Array[AABB]:
	var total: float = 0.0
	for k: int in shard_count(pattern):
		total += shard_volume(pattern, k)
	var s: float = pow(1.0 / maxf(total, 0.0001), 1.0 / 3.0)
	var out: Array[AABB] = []
	for k: int in shard_count(pattern):
		var half: Vector3 = half_size(pattern, k) * s * box
		out.append(AABB(center(pattern, k) * box - half, half * 2.0))
	return out


func shard_volume(pattern: int, shard: int) -> float:
	var h: Vector3 = half_size(pattern, shard)
	return (h.x * 2.0) * (h.y * 2.0) * (h.z * 2.0)


## Fraction of total shard volume carried by the largest `top_fraction` chunks
## (spec v2.1 4.5 requires >= 0.50 in large chunks).
func large_chunk_mass_share(pattern: int, top_fraction: float = 0.35) -> float:
	var n: int = shard_count(pattern)
	if n == 0:
		return 0.0
	var vols: Array[float] = []
	var total: float = 0.0
	for s: int in n:
		var v: float = shard_volume(pattern, s)
		vols.append(v)
		total += v
	if total <= 0.0:
		return 0.0
	vols.sort()
	vols.reverse()
	var k: int = clampi(ceili(float(n) * top_fraction), 1, n)
	var large_sum: float = 0.0
	for i: int in k:
		large_sum += vols[i]
	return large_sum / total


## Count of small shards (volume <= threshold_ratio of the largest chunk).
func small_shard_count(pattern: int, threshold_ratio: float = 0.45) -> int:
	var n: int = shard_count(pattern)
	if n == 0:
		return 0
	var max_v: float = 0.0
	var vols: Array[float] = []
	for s: int in n:
		var v: float = shard_volume(pattern, s)
		vols.append(v)
		max_v = maxf(max_v, v)
	if max_v <= 0.0:
		return 0
	var small: int = 0
	for v: float in vols:
		if v <= max_v * threshold_ratio:
			small += 1
	return small
