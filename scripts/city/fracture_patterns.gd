class_name FracturePatterns
extends Resource
## Pre-baked fracture patterns (spec v2 13.2): Voronoi-style shard sets of a
## unit box, baked by tools/gen_fracture.gd into
## data/city/fracture_patterns.tres. Each pattern is a flat list of pairs,
## shard centre then half size, in a box from -0.5 to 0.5. Buildings scale
## one to a falling section or a broken cell for its debris.

const SAMPLES: int = 10  ## voxel samples per axis when baking

@export var patterns: Array[PackedVector3Array] = []


## Bakes `count` patterns of `shards` shards each: random seed points, every
## sample of the box goes to its nearest seed, and each shard is its
## samples' bounding box. Deterministic for a given seed.
static func generate(count: int, shards: int, p_seed: int) -> FracturePatterns:
	var out := FracturePatterns.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	for k: int in count:
		var seeds: PackedVector3Array = []
		for s: int in shards:
			seeds.append(Vector3(rng.randf(), rng.randf(), rng.randf()) - Vector3.ONE * 0.5)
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
					for s: int in shards:
						if p.distance_squared_to(seeds[s]) < p.distance_squared_to(seeds[best]):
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
