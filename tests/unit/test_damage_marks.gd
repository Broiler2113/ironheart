extends GutTest
## Damage marks (spec v2 14, M9): the cap merges, repair takes marks off in
## proportion and puts the plate back. The save round trip is in
## test_run_state.


func test_full_marks_merge_into_the_nearest() -> void:
	var m := DamageMarks.new(2.0)
	for i: int in DamageMarks.MAX:
		m.add(Vector3(float(i) * 10.0, 0.0, 0.0), 0.5, 0.1, DamageMarks.Type.DENT)
	m.add(Vector3(31.0, 0.0, 0.0), 0.5, 0.2, DamageMarks.Type.CRACK)
	assert_eq(m.size(), DamageMarks.MAX, "never more than MAX marks")
	var i: int = m.nearest(Vector3(30.5, 0.0, 0.0))
	assert_almost_eq(m.pos[i].x, 30.5, 0.01, "merged between the two")
	assert_almost_eq(m.radius[i], 1.0, 0.01, "grown to cover both")
	assert_almost_eq(m.depth[i], 0.2, 0.001, "keeps the deeper")
	assert_eq(m.type[i], DamageMarks.Type.CRACK)
	for k: int in 20:
		m.add(Vector3(30.0 + float(k), 0.0, 0.0), 0.5, 0.1, DamageMarks.Type.DENT)
	assert_true(m.radius[m.nearest(Vector3(30.0, 0.0, 0.0))] <= 2.0, "merges stop at max_radius")


func test_repair_removes_marks_in_proportion_oldest_first() -> void:
	var m := DamageMarks.new()
	for i: int in 10:
		m.add(Vector3(float(i), 0.0, 0.0), 0.5, 0.1, DamageMarks.Type.DENT)
	m.repair(0.5)
	assert_eq(m.size(), 5)
	assert_almost_eq(m.pos[0].x, 5.0, 0.001, "the oldest went first")
	m.repair(0.0)
	assert_eq(m.size(), 5)
	m.repair(1.0)
	assert_eq(m.size(), 0)


func test_hits_pick_the_mark_type() -> void:
	assert_eq(DamageMarks.kind_for(DamageInfo.Type.KINETIC, 50.0, false), DamageMarks.Type.DENT)
	assert_eq(DamageMarks.kind_for(DamageInfo.Type.KINETIC, 400.0, false), DamageMarks.Type.CRACK)
	assert_eq(DamageMarks.kind_for(DamageInfo.Type.FIRE, 50.0, false), DamageMarks.Type.SCORCH)
	assert_eq(DamageMarks.kind_for(DamageInfo.Type.ACID, 50.0, false), DamageMarks.Type.CHIP)
	assert_eq(DamageMarks.kind_for(DamageInfo.Type.KINETIC, 50.0, true), DamageMarks.Type.WOUND)
	assert_eq(DamageMarks.kind_for(DamageInfo.Type.PLASMA, 50.0, true), DamageMarks.Type.SCORCH)


func test_repair_takes_marks_off_and_puts_the_plate_back() -> void:
	var stats: MechStats = load("res://data/mech/mech_stats.tres") as MechStats
	var m := MechIntegrity.new(stats, 3)
	for i: int in 10:
		(m.marks[&"legs"] as DamageMarks).add(Vector3(float(i), 0.0, 0.0), 0.5, 0.1, DamageMarks.Type.DENT)
	m.hp[&"legs"] = 0.0
	assert_true(m.plate_gone(&"legs"))
	assert_true(m.start_repair(&"legs"))
	m.tick(stats.repair_duration + 0.1)
	assert_false(m.plate_gone(&"legs"), "the repair bolts a plate back on")
	# Repaired 0 -> repair_amount of the part: that share of the marks goes.
	assert_eq((m.marks[&"legs"] as DamageMarks).size(), 10 - ceili(10.0 * stats.repair_amount))
