class_name RunMap
extends RefCounted
## The run's node map (spec v2 5.2): regions of rows, each row a few nodes
## in lanes, every node linked to the nodes of the next row in its own or
## a neighbouring lane (each node has a way in and a way on), the last row
## the Apex Hunt. Built from a seed alone (hash of the run seed and "map"),
## so a save keeps only the path taken.

enum Type { HUNT, ELITE, CONTRACT, DEPOT, MARKET, EVENT, APEX }

const TYPE_NAMES: PackedStringArray = ["Hunt", "Elite Hunt", "Contract", "Repair Depot", "Black Market", "Event", "Apex Hunt"]


class MapNode:
	var type: Type = Type.HUNT
	var region: int = 0
	var row: int = 0
	var lane: int = 0
	var next: PackedInt32Array = []
	## Combat nodes: the mission (MissionDef id), its bonus objective, the
	## monster's size class; the seed of its monster and weather. Events: the
	## event's id.
	var mission: StringName = &""
	var bonus: StringName = &""
	var size: int = 0
	var node_seed: int = 0
	var event: StringName = &""
	## The biome (BiomeDef id) the node's mission is fought in.
	var biome: StringName = &"city"
	## Mid-mission enemy mech lance ambush event (spec v2.1 3.6).
	var ambush: bool = false

	func combat() -> bool:
		return type == Type.HUNT or type == Type.ELITE or type == Type.CONTRACT or type == Type.APEX


var nodes: Array[MapNode] = []
## Node indices per row.
var rows: Array[PackedInt32Array] = []


static func generate(p_seed: int, cfg: RunMapConfig = RunMapConfig.get_config()) -> RunMap:
	var r := RandomNumberGenerator.new()
	r.seed = p_seed
	var m := RunMap.new()
	for region: int in cfg.regions:
		for _k: int in r.randi_range(cfg.rows.x, cfg.rows.y):
			m._add_row(r, cfg, region)
	m._node(r, cfg, cfg.regions - 1, Type.APEX, floori(cfg.lanes / 2.0))
	m.rows.append(PackedInt32Array([m.nodes.size() - 1]))
	for i: int in m.rows.size() - 1:
		m._link(m.rows[i], m.rows[i + 1])
	return m


func _add_row(r: RandomNumberGenerator, cfg: RunMapConfig, region: int) -> void:
	var lanes: Array = range(cfg.lanes)
	var row := PackedInt32Array()
	var n: int = mini(r.randi_range(cfg.width.x, cfg.width.y), cfg.lanes)
	var picked: Array = []
	for _k: int in n:
		picked.append(lanes.pop_at(r.randi_range(0, lanes.size() - 1)))
	picked.sort()
	for lane: int in picked:
		_node(r, cfg, region, _type(r, cfg), lane)
		row.append(nodes.size() - 1)
	rows.append(row)


func _type(r: RandomNumberGenerator, cfg: RunMapConfig) -> Type:
	var at: int = rows.size()
	if at == 0:
		return Type.HUNT
	var w: PackedFloat32Array = cfg.type_weights.duplicate()
	if at < cfg.elite_row:
		w[Type.ELITE] = 0.0
	if at < cfg.service_row:
		w[Type.DEPOT] = 0.0
		w[Type.MARKET] = 0.0
		w[Type.EVENT] = 0.0
	return MonsterGenerator.pick(r, Array(w)) as Type


func _node(r: RandomNumberGenerator, cfg: RunMapConfig, region: int, type: Type, lane: int) -> MapNode:
	var n := MapNode.new()
	n.type = type
	n.region = region
	n.row = rows.size()
	n.lane = lane
	n.node_seed = r.randi()
	n.biome = biome_for(n)
	nodes.append(n)
	if n.combat():
		var mission: MissionDef = cfg.missions[0]
		if type == Type.CONTRACT:
			var contracts: Array = cfg.missions.slice(1)
			mission = contracts[MonsterGenerator.pick(r, MonsterGenerator.weights(contracts))]
		n.mission = mission.id
		n.bonus = mission.bonuses[r.randi_range(0, mission.bonuses.size() - 1)] if not mission.bonuses.is_empty() else &""
		var sizes: Array[SizeClass] = MonsterGenConfig.get_config().sizes
		n.size = MonsterGenerator.pick(r, sizes.map(func(c: SizeClass) -> float:
			return c.region_weights[mini(region, c.region_weights.size() - 1)]))
		if type == Type.ELITE:
			n.size = mini(n.size + 1, sizes.size() - 1)
		elif type == Type.APEX:
			n.size = mini(cfg.apex_size, sizes.size() - 1)
		if n.row > 0 and type != Type.APEX and not mission.is_mech_mission():
			var ar := RandomNumberGenerator.new()
			ar.seed = hash([n.node_seed, &"ambush"])
			n.ambush = ar.randf() < DropConfig.get_config().ambush_chance
	elif type == Type.EVENT:
		n.event = cfg.events[MonsterGenerator.pick(r, MonsterGenerator.weights(cfg.events))].id
	return n


## A biome from those the node's region allows, by weight, from the
## node's own seed.
static func biome_for(n: MapNode) -> StringName:
	var pool: Array = BiomeDef.all().filter(func(b: BiomeDef) -> bool: return b.regions.has(n.region))
	if pool.is_empty():
		return &"city"
	var r := RandomNumberGenerator.new()
	r.seed = hash([n.node_seed, &"biome"])
	return (pool[MonsterGenerator.pick(r, MonsterGenerator.weights(pool))] as BiomeDef).id


## Each node goes on to the next row's nodes in its own or a neighbouring
## lane (else the nearest); a node nothing leads to gets the nearest way in.
func _link(from: PackedInt32Array, to: PackedInt32Array) -> void:
	for a: int in from:
		for b: int in to:
			if absi(nodes[a].lane - nodes[b].lane) <= 1:
				nodes[a].next.append(b)
		if nodes[a].next.is_empty():
			nodes[a].next.append(_nearest(nodes[a].lane, to))
	for b: int in to:
		var reached: bool = false
		for a: int in from:
			reached = reached or nodes[a].next.has(b)
		if not reached:
			nodes[_nearest(nodes[b].lane, from)].next.append(b)


func _nearest(lane: int, among: PackedInt32Array) -> int:
	var best: int = among[0]
	for i: int in among:
		if absi(nodes[i].lane - lane) < absi(nodes[best].lane - lane):
			best = i
	return best


## The node's short map label: the type, or a contract's mission.
func label(i: int) -> String:
	var n: MapNode = nodes[i]
	if n.type == Type.CONTRACT:
		return RunMapConfig.get_config().mission(n.mission).display_name
	return TYPE_NAMES[n.type]
