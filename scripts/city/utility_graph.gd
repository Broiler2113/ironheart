class_name UtilityGraph
extends RefCounted
## The city's utilities (spec v2 13.5) as a graph evaluated on events, not
## every frame. Power: a plant at the map edge feeds substations through
## lines (a minimum spanning tree), each district (block) hangs off its
## nearest substation; cutting a substation darkens every district no
## longer connected to the plant. Gas: gas nodes (tanks, pumps) on mains
## from the plant; a gas node going off reaches the nodes a few hops along
## its mains. Pure logic: City builds it from the plan and the props.

enum Kind { PLANT, SUBSTATION, DISTRICT, GAS }

var kinds := PackedInt32Array()
var pos := PackedVector2Array()
var links: Array = []  ## node -> Array[int] of neighbours
var cut := PackedByteArray()


func add(kind: int, p: Vector2) -> int:
	kinds.append(kind)
	pos.append(p)
	var none: Array[int] = []
	links.append(none)
	cut.append(0)
	return kinds.size() - 1


func link(a: int, b: int) -> void:
	(links[a] as Array[int]).append(b)
	(links[b] as Array[int]).append(a)


## Nodes still connected to a plant through uncut power nodes.
func powered() -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(kinds.size())
	var queue: Array[int] = []
	for i: int in kinds.size():
		if kinds[i] == Kind.PLANT and cut[i] == 0:
			seen[i] = 1
			queue.append(i)
	while not queue.is_empty():
		var n: int = queue.pop_back()
		for m: int in links[n] as Array[int]:
			if seen[m] == 0 and cut[m] == 0 and kinds[m] != Kind.GAS:
				seen[m] = 1
				queue.append(m)
	return seen


## Cuts a node. Returns the districts it left without power.
func cut_node(n: int) -> PackedInt32Array:
	var before: PackedByteArray = powered()
	cut[n] = 1
	var after: PackedByteArray = powered()
	var dark := PackedInt32Array()
	for i: int in kinds.size():
		if kinds[i] == Kind.DISTRICT and before[i] == 1 and after[i] == 0:
			dark.append(i)
	return dark


## Gas nodes within `hops` of gas node `n` along the mains (not `n`).
func gas_chain(n: int, hops: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var depth: Dictionary = {n: 0}
	var queue: Array[int] = [n]
	while not queue.is_empty():
		var a: int = queue.pop_front()
		if int(depth[a]) >= hops:
			continue
		for b: int in links[a] as Array[int]:
			if kinds[b] == Kind.GAS and not depth.has(b):
				depth[b] = int(depth[a]) + 1
				queue.append(b)
				out.append(b)
	return out


func nearest(kind: int, p: Vector2) -> int:
	var best: int = -1
	for i: int in kinds.size():
		if kinds[i] == kind and (best < 0 or p.distance_squared_to(pos[i]) < p.distance_squared_to(pos[best])):
			best = i
	return best


## Builds the network: power plant and gas main at `plant`, substations
## and gas nodes joined to it by minimum spanning trees, and each district
## (block centre) linked to its nearest substation within `reach`, else
## straight to the plant (fed from beyond the map).
static func build(plant: Vector2, substations: PackedVector2Array, districts: PackedVector2Array, gas: PackedVector2Array,
		reach: float) -> UtilityGraph:
	var g := UtilityGraph.new()
	var p: int = g.add(Kind.PLANT, plant)
	var subs: Array[int] = [p]
	for s: Vector2 in substations:
		subs.append(g.add(Kind.SUBSTATION, s))
	g._span(subs)
	for d: Vector2 in districts:
		var di: int = g.add(Kind.DISTRICT, d)
		var s: int = g.nearest(Kind.SUBSTATION, d)
		g.link(di, s if s >= 0 and d.distance_to(g.pos[s]) <= reach else p)
	var main: Array[int] = [g.add(Kind.GAS, plant)]
	for q: Vector2 in gas:
		main.append(g.add(Kind.GAS, q))
	g._span(main)
	return g


## Prim's minimum spanning tree over `nodes`, rooted at the first.
func _span(nodes: Array[int]) -> void:
	var inside: Array[int] = [nodes[0]]
	var rest: Array[int] = nodes.slice(1)
	while not rest.is_empty():
		var best_a: int = -1
		var best_b: int = -1
		var best_d: float = INF
		for a: int in inside:
			for b: int in rest:
				var d: float = pos[a].distance_squared_to(pos[b])
				if d < best_d:
					best_d = d
					best_a = a
					best_b = b
		link(best_a, best_b)
		inside.append(best_b)
		rest.erase(best_b)
