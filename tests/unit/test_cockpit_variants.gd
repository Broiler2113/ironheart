extends GutTest
## Spec v2.1 X3 acceptance tests:
## - All cockpits (panoramic_canopy, wide_visor, dome, narrow_slit) build cleanly
##   with required nodes Camera_Eye, GlassRegion_*, Strut_*, Screen_S1..S7,
##   Panel_*, Light_*.
## - Section 2.3 automated checks per cockpit:
##   1. All 7 screens S1..S7 exist and have a mesh and SubViewport texture binding.
##   2. Every screen meets minimum angular readability size from default eye.
##   3. Every screen is unobstructed from default eye (raycast against struts) and
##      within defined look-angle comfort zones (S1/S2/S4 lower-forward; S3/S5/S6/S7
##      within head-turn reach).
##   4. All 12 v2 7.3 panel controls are reachable by the hand cursor in panel mode.
## - Exposure multiplier math (panoramic_canopy > 1, dome > 1, narrow_slit < 1).
## - Cockpit component max HP is identical across all cockpits.
## - Shattering one glass pane removes HUD projection on that pane only.
## - Shop/Hangar cockpit buy, install swap, sell, and SaveManager v9 persistence
##   plus v8 -> v9 migration.

const REQUIRED_COCKPITS: Array[StringName] = [
	&"panoramic_canopy", &"wide_visor", &"dome", &"narrow_slit"
]
const MIN_SCREEN_ANGULAR_DEG: float = 8.0

var _rng: Dictionary
var _path: String


func before_each() -> void:
	_rng = RunRng.save_state()
	_path = SaveManager.run_path
	SaveManager.run_path = "user://test_saves/cockpit_variants.json"
	RunState.new_run(42)


func after_each() -> void:
	SaveManager.clear_run()
	SaveManager.run_path = _path
	RunRng.load_state(_rng)
	RunState.active = false


func test_all_cockpits_pass_section_2_3_layout_and_reachability_checks() -> void:
	var bank: CockpitBank = CockpitBank.get_bank()
	assert_not_null(bank)
	assert_eq(bank.all_ids(), REQUIRED_COCKPITS, "these and no other, none with metal before the aim (user request)")
	var base_stats: MechStats = load(Mech.STATS_PATH) as MechStats
	var head_yaw_max: float = base_stats.head_yaw_limit_deg + 40.0
	var head_pitch_max: float = base_stats.head_pitch_limit_deg + 35.0
	var panel_pitch_rad: float = -deg_to_rad(base_stats.panel_pitch_deg)
	var panel_basis := Basis(Vector3.RIGHT, panel_pitch_rad)
	var sun: DirectionalLight3D = EnvironmentBuilder.build(add_child_autofree(Node3D.new()) as Node3D).sun

	for cid: StringName in REQUIRED_COCKPITS:
		var cdef: CockpitDef = bank.get_def(cid)
		assert_not_null(cdef, "CockpitDef '%s' exists" % cid)
		assert_eq(cdef.id, cid)

		var cp := Cockpit.new()
		add_child_autofree(cp)
		cp.build(cdef)

		# Required structural nodes (spec v2.1 6.1).
		assert_not_null(cp.get_node_or_null("Camera_Eye"), "%s has Camera_Eye" % cid)
		assert_not_null(cp.get_node_or_null("Light_Interior"), "%s has Light_Interior" % cid)
		assert_not_null(cp.get_node_or_null("Light_ImpactFlash"), "%s has Light_ImpactFlash" % cid)
		assert_gt(cp.glass_regions.size(), 0, "%s has GlassRegion_*" % cid)
		assert_gt(cp.strut_boxes.size(), 0, "%s has Strut_*" % cid)
		assert_not_null(cp.get_node_or_null("Strut_0"), "%s keeps named Strut_0 node" % cid)
		assert_eq(cp.controls.size(), Cockpit.PANEL.size(), "%s has all 12 v2 7.3 panel controls" % cid)
		var sunlit := cp.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool:
			return (m.layers & sun.light_cull_mask) != 0)
		assert_eq(sunlit, [], "%s: the sun does not shine through the walls" % cid)

		# 1-3: Required screens S1..S7 checks.
		assert_eq(cp.screens.size(), 7, "%s has all 7 required screens" % cid)
		for sid: StringName in CockpitScreen.SCREEN_IDS:
			var scr: CockpitScreen = cp.screen_by_id(sid)
			var quad: MeshInstance3D = cp.screen_quad_by_id(sid)
			assert_not_null(scr, "%s has screen %s" % [cid, sid])
			assert_not_null(quad, "%s has mesh Screen_%s" % [cid, sid])
			assert_not_null(quad.mesh, "%s Screen_%s has mesh" % [cid, sid])
			var smat: StandardMaterial3D = quad.material_override as StandardMaterial3D
			assert_not_null(smat, "%s Screen_%s has material" % [cid, sid])
			assert_true(smat.albedo_texture is ViewportTexture, "%s Screen_%s binds SubViewport texture" % [cid, sid])

			# Minimum angular readability size from default eye.
			var sz: Vector2 = cp.screen_sizes.get(sid, Vector2.ZERO) as Vector2
			var to_scr: Vector3 = quad.position - cp.eye_position
			var dist: float = to_scr.length()
			assert_gt(dist, 0.3, "%s %s is not inside the eye" % [cid, sid])
			var ang_w: float = rad_to_deg(2.0 * atan2(sz.x * 0.5, dist))
			var ang_h: float = rad_to_deg(2.0 * atan2(sz.y * 0.5, dist))
			assert_gte(ang_w, MIN_SCREEN_ANGULAR_DEG, "%s %s angular width %.1f deg >= %.1f" % [cid, sid, ang_w, MIN_SCREEN_ANGULAR_DEG])
			assert_gte(ang_h, MIN_SCREEN_ANGULAR_DEG * 0.75, "%s %s angular height %.1f deg readable" % [cid, sid, ang_h])

			# Unobstructed raycast from eye to screen center (no strut between eye and screen).
			var ray_dir: Vector3 = to_scr.normalized()
			for box: AABB in cp.strut_boxes:
				var hit: Variant = box.intersects_ray(cp.eye_position, ray_dir)
				if hit != null:
					var hit_d: float = (hit as Vector3).distance_to(cp.eye_position)
					assert_gt(hit_d, dist - 0.02, "%s %s must not be occluded by a strut (hit at %.2f vs screen %.2f)" % [cid, sid, hit_d, dist])

			# Comfortable look-angle check:
			# S1, S2, S4 must be in lower-forward view (|yaw| <= 45 deg, pitch in [-48, +5] deg).
			# S3, S5, S6, S7 allowed in side zones reachable with head turn.
			var yaw_deg: float = rad_to_deg(atan2(ray_dir.x, -ray_dir.z))
			var pitch_deg: float = rad_to_deg(asin(clampf(ray_dir.y, -1.0, 1.0)))
			if sid == &"S1" or sid == &"S2" or sid == &"S4":
				assert_lte(absf(yaw_deg), 45.0, "%s %s within lower-forward yaw (%.1f deg)" % [cid, sid, yaw_deg])
				assert_between(pitch_deg, -48.0, 5.0, "%s %s within lower-forward pitch (%.1f deg)" % [cid, sid, pitch_deg])
			else:
				assert_lte(absf(yaw_deg), head_yaw_max, "%s %s reachable with head yaw (%.1f deg)" % [cid, sid, yaw_deg])
				assert_lte(absf(pitch_deg), head_pitch_max, "%s %s reachable with head pitch (%.1f deg)" % [cid, sid, pitch_deg])

		# 4: Every panel control reachable by hand cursor in panel mode (inside default 90 deg HFOV / 58.7 deg VFOV).
		var half_hfov_rad: float = deg_to_rad(Settings.fov * 0.5)
		var half_vfov_rad: float = deg_to_rad(Settings.vertical_fov(Settings.fov) * 0.5)
		for ctrl: PanelControl in cp.controls:
			assert_not_null(cp.console_top.get_node_or_null(NodePath(ctrl.name)), "%s has %s" % [cid, ctrl.name])
			var local_ctrl: Vector3 = cp.to_local(ctrl.global_position)
			var cam_rel: Vector3 = panel_basis.inverse() * (local_ctrl - cp.eye_position)
			assert_lt(cam_rel.z, -0.2, "%s %s is in front of panel camera" % [cid, ctrl.name])
			var nx: float = absf(cam_rel.x / (-cam_rel.z * tan(half_hfov_rad)))
			var ny: float = absf(cam_rel.y / (-cam_rel.z * tan(half_vfov_rad)))
			assert_lt(nx, 0.96, "%s %s horizontally reachable in panel mode (nx=%.2f)" % [cid, ctrl.name, nx])
			assert_lt(ny, 0.96, "%s %s vertically reachable in panel mode (ny=%.2f)" % [cid, ctrl.name, ny])


## Nothing outside may be drawn over the cabin, however close it comes: every
## piece of it lies in the front of the depth range.
func test_all_of_the_cabin_is_drawn_in_front_of_the_world() -> void:
	for cid: StringName in REQUIRED_COCKPITS:
		var cp := Cockpit.new()
		add_child_autofree(cp)
		cp.build(CockpitBank.get_bank().get_def(cid))
		var bad: PackedStringArray = []
		for n: Node in cp.find_children("*", "GeometryInstance3D", true, false):
			var front: bool = (n as GeometryInstance3D).layers == Layers.RENDER_CABIN
			if n is Label3D:
				front = front and (n as Label3D).no_depth_test
			else:
				var mi := n as MeshInstance3D
				for i: int in mi.get_surface_override_material_count():
					var m: Material = mi.get_active_material(i)
					var depth: float = 1.0
					if m is ShaderMaterial:
						depth = (m as ShaderMaterial).get_shader_parameter(&"in_front")
					elif m is BaseMaterial3D and (m as BaseMaterial3D).use_z_clip_scale:
						depth = (m as BaseMaterial3D).z_clip_scale
					front = front and is_equal_approx(depth, Cockpit.IN_FRONT)
			if not front:
				bad.append(String(cp.get_path_to(n)))
		assert_eq(", ".join(bad), "", "%s: all of the cabin is drawn in front" % cid)


func test_what_dangles_hangs_from_metal_and_never_reaches_the_glass() -> void:
	for d: CockpitDef in CockpitBank.get_bank().cockpits:
		var cp := Cockpit.new()
		add_child_autofree(cp)
		cp.build(d)
		var shell := cp.find_child("Shell", true, false) as MeshInstance3D
		var metal: TriangleMesh = shell.mesh.generate_triangle_mesh()
		for i: int in cp._hangers.size():
			var hook: Vector3 = cp._hangers[i].global_position
			var to_shell: Transform3D = shell.global_transform.affine_inverse()
			var hit: Dictionary = metal.intersect_ray(to_shell * (hook + Vector3.DOWN * 0.06), to_shell.basis * Vector3.UP)
			assert_true(not hit.is_empty() and (shell.global_transform * (hit["position"] as Vector3)).distance_to(hook) < 0.08,
				"%s: hanger %d hangs from the ceiling or a frame" % [d.id, i])
		var nearest: float = INF
		for step: int in 600:
			if step % 60 == 0:
				cp._kick(Vector2(9.0, 7.0 if step % 120 == 0 else -7.0))
			cp._update_hangers(1.0 / 60.0)
			for i: int in cp._hangers.size():
				var end: Vector3 = cp._hangers[i].transform * (Vector3.DOWN * cp._hang_reach[i])
				for g: GlassRegion in cp.glass_regions:
					nearest = minf(nearest, ((end - g.local_center) * g.local_basis).z)
		assert_gt(nearest, 0.05, "%s: however hard it is shaken, nothing touches the glass" % d.id)


func test_exposure_multiplier_math_and_identical_cockpit_component_hp() -> void:
	var bank: CockpitBank = CockpitBank.get_bank()
	var canopy: CockpitDef = bank.get_def(&"panoramic_canopy")
	var dome: CockpitDef = bank.get_def(&"dome")
	var slit: CockpitDef = bank.get_def(&"narrow_slit")
	assert_gt(canopy.exposure_multiplier(), 1.2, "panoramic canopy has > 1.0 exposure")
	assert_gt(dome.exposure_multiplier(), 1.1, "dome has > 1.0 exposure")
	assert_lt(slit.exposure_multiplier(), 0.6, "narrow slit has < 1.0 exposure")
	assert_gt(canopy.view_coverage().x, slit.view_coverage().x, "canopy has wider horizontal view than slit")
	assert_gt(dome.view_coverage().y, slit.view_coverage().y, "dome has taller vertical view than slit")

	# Cockpit component max HP is identical across all cockpits (spec v2.1 2.5).
	var base_stats: MechStats = load(Mech.STATS_PATH) as MechStats
	var base_hp: float = MechIntegrity.new(base_stats, 3).max_hp(&"cockpit")
	for cid: StringName in REQUIRED_COCKPITS:
		RunState.owned_cockpits = [cid]
		RunState.cockpit_id = cid
		var resolved: MechStats = RunState.mech_stats()
		var hp_val: float = MechIntegrity.new(resolved, 3).max_hp(&"cockpit")
		assert_eq(hp_val, base_hp, "cockpit component max HP identical for %s" % cid)


func test_the_aim_is_never_behind_metal_and_panes_shatter_one_by_one() -> void:
	var bank: CockpitBank = CockpitBank.get_bank()
	var cp := Cockpit.new()
	add_child_autofree(cp)
	for cid: StringName in REQUIRED_COCKPITS:
		cp.swap_cockpit(bank.get_def(cid))
		var ahead: Vector3 = cp.to_global(cp.eye_position + Vector3(0.0, 0.0, -40.0))
		assert_true(bool(cp.project_world_to_glass(ahead, cp.to_global(cp.eye_position))["visible"]), "%s: glass dead ahead" % cid)

	# Two of the canopy's panes both project cleanly.
	cp.swap_cockpit(bank.get_def(&"panoramic_canopy"))
	var eye_w: Vector3 = cp.to_global(cp.eye_position)
	var left_dir: Vector3 = (cp.glass_regions[0].local_center - cp.eye_position).normalized()
	var right_dir: Vector3 = (cp.glass_regions[1].local_center - cp.eye_position).normalized()
	var left_pt: Vector3 = cp.to_global(cp.eye_position + left_dir * 40.0)
	var right_pt: Vector3 = cp.to_global(cp.eye_position + right_dir * 40.0)
	assert_true(bool(cp.project_world_to_glass(left_pt, eye_w)["visible"]))
	assert_true(bool(cp.project_world_to_glass(right_pt, eye_w)["visible"]))

	# Shattering only the first removes HUD projection there while the other stays active.
	cp.glass_regions[0].apply_damage(999.0)
	assert_false(bool(cp.project_world_to_glass(left_pt, eye_w)["visible"]), "a shattered pane loses HUD projection")
	assert_true(bool(cp.project_world_to_glass(right_pt, eye_w)["visible"]), "an intact one keeps it")


func test_glass_hud_keeps_to_the_glass_in_every_cockpit() -> void:
	# User requests: a window split by pillars or frames never cuts the glass
	# HUD's widgets, and nothing of it shows on the metal.
	for d: CockpitDef in CockpitBank.get_bank().cockpits:
		var cp := Cockpit.new()
		add_child_autofree(cp)
		cp.build(d)
		var solid: Array = []  # [TriangleMesh, cockpit-to-mesh transform]
		for mi: MeshInstance3D in cp.find_children("*", "MeshInstance3D", true, false):
			var where: String = cp.get_path_to(mi)
			var swings: bool = where.contains("Hanger") or where.contains("Wiper")
			if not String(mi.name).contains("Glass") and not swings and mi.mesh != null:
				solid.append([mi.mesh.generate_triangle_mesh(), mi.global_transform.affine_inverse() * cp.global_transform])
		for r: GlassRegion in cp.glass_regions:
			assert_true(cp.hud_rect.grow(0.001).encloses(r.opening), "%s: pane %s lies on the HUD's canvas" % [d.id, r.id])
			var blocked := PackedVector2Array()
			for iy: int in 13:
				for ix: int in 25:
					var at: Vector2 = r.opening.grow(-0.005).position + r.opening.grow(-0.005).size * Vector2(float(ix) / 24.0, float(iy) / 12.0)
					var dir := Vector3(at.x, at.y, -1.0)
					if solid.any(func(m: Array) -> bool:
							var xf: Transform3D = m[1]
							return not (m[0] as TriangleMesh).intersect_ray(xf * cp.eye_position, (xf.basis * dir).normalized()).is_empty()):
						blocked.append(at)
			assert_eq(blocked.size(), 0, "%s: nothing in front of pane %s (blocked at %s)" % [d.id, r.id, blocked])
			if r.more_glass.has_area():  # the lines on the world; the shader takes the consoles out
				var metal: int = 0
				for i: int in 24 * 16:
					var at: Vector2 = r.more_glass.position + r.more_glass.size * Vector2((float(i % 24) + 0.5) / 24.0, (floorf(float(i) / 24.0) + 0.5) / 16.0)
					var dir := Vector3(at.x, at.y, -1.0)
					if not cp.screen_quads.any(func(q: MeshInstance3D) -> bool: return _on_quad(cp, q, dir)) and solid.any(func(m: Array) -> bool:
							var xf: Transform3D = m[1]
							return not (m[0] as TriangleMesh).intersect_ray(xf * cp.eye_position, (xf.basis * dir).normalized()).is_empty()):
						metal += 1
				assert_lt(metal, 12, "%s: the lines on pane %s stay off the metal (corners at most)" % [d.id, r.id])
		var hud: HudCanvas = cp.glass_hud
		hud._refresh_zones()
		assert_eq(hud.glass.size(), cp.glass_regions.size(), "%s: marks keep to its panes" % d.id)
		for g: Rect2 in hud.glass:
			assert_true(hud._shown(Rect2(g.get_center(), Vector2.ZERO).grow(20.0)), "%s: a mark on a pane shows" % d.id)
			assert_false(hud._shown(Rect2(g.position, Vector2.ZERO).grow(20.0)), "%s: one that sticks out over its frame does not" % d.id)
		_check_zones(cp, String(d.id))
		if cp.glass_regions.size() > 1:  # one pane gone: the rest take its widgets
			cp.glass_regions[0].apply_damage(999.0)
			_check_zones(cp, "%s without %s" % [d.id, cp.glass_regions[0].id])


## The cockpit ray `dir` from the eye meets console screen `q` or its frame.
func _on_quad(cp: Cockpit, q: MeshInstance3D, dir: Vector3) -> bool:
	var xf: Transform3D = q.global_transform.affine_inverse() * cp.global_transform
	var from: Vector3 = xf * cp.eye_position
	var to: Vector3 = xf.basis * dir
	var at: Vector3 = from - to * (from.z / to.z)
	var half: Vector2 = (q.mesh as QuadMesh).size * 0.5 * Cockpit.BEZEL_OUTER / Cockpit.BEZEL
	return from.z / to.z < 0.0 and absf(at.x) <= half.x and absf(at.y) <= half.y


## Every fixed widget's zone lies on one intact pane and off the others' zones.
func _check_zones(cp: Cockpit, what: String) -> void:
	var hud: HudCanvas = cp.glass_hud
	var open: Array[Rect2] = cp.hud_panes()
	if open.all(func(p: Rect2) -> bool: return p.size.x < 220.0):
		return  # only slivers of side glass are left in view
	hud.lay_out(open, cp.hud_px(Vector2.ZERO), true)  # stunned: its triangle has a corner to itself
	assert_almost_eq(hud.stun.size.x, minf(HudCanvas.STUN_W, hud.stun.size.y / 0.866), 0.1, "%s: a triangle" % what)
	var zones: Array[Rect2] = [hud.stun, hud.nav, hud.foot]  # the repair menu stays away where it would cover it
	zones.append_array(hud.alerts.filter(func(z: Rect2) -> bool: return z.has_area()))
	for i: int in zones.size():
		assert_true(i == 0 or not zones[i].intersects(hud.stun), "%s: zone %d keeps off the triangle" % [what, i])
	assert_true(open.any(func(p: Rect2) -> bool: return p.encloses(hud.stun)), "%s: the triangle lies on one pane" % what)
	hud.lay_out(open, cp.hud_px(Vector2.ZERO))
	assert_false(hud.stun.has_area(), "%s: and is gone after" % what)
	zones = [hud.nav, hud.foot]
	zones.append_array(hud.alerts.filter(func(z: Rect2) -> bool: return z.has_area()))
	for i: int in zones.size():
		assert_true(open.any(func(p: Rect2) -> bool: return p.encloses(zones[i])), "%s: zone %d %s lies on one pane" % [what, i, zones[i]])
		for j: int in i:
			assert_false(zones[i].intersects(zones[j]), "%s: zones %d and %d apart" % [what, i, j])
	assert_true(open.any(func(p: Rect2) -> bool: return p.encloses(hud.side)), "%s: the repair menu lies on one pane" % what)
	if not cp.glass_regions.any(func(r: GlassRegion) -> bool: return r.shattered):
		assert_gte(hud.nav.size.x, 340.0, "%s: room for the compass" % what)
		assert_gte(minf(hud.side.size.x, hud.foot.size.x), 340.0, "%s: room for the repair menu and prompts" % what)
		assert_gte(hud.side.size.y, 208.0, "%s: room for the repair menu's rows" % what)
		assert_true(hud.alerts.any(func(z: Rect2) -> bool: return z.size.y >= 96.0), "%s: room for a phase card" % what)


func test_glass_hud_shows_where_the_eye_looks() -> void:
	# The canvas position of a world point (drawing) and the canvas position the
	# shader finds under that point's pixel are the same, head turned and shaken.
	var cp := Cockpit.new()
	add_child_autofree(cp)
	cp.build(CockpitBank.get_bank().get_def(&"dome"))
	cp.rotation = Vector3(0.2, 1.1, 0.0)
	var cam := Camera3D.new()
	cp.add_child(cam)
	cam.fov = Settings.vertical_fov(100.0)
	cam.position = cp.eye_position + Vector3(0.04, -0.03, 0.02)
	cam.rotation = Vector3(-0.1, 0.25, 0.05)
	cam.make_current()
	var view: Vector2 = get_viewport().get_visible_rect().size
	var to_canvas: Basis = cp.hud_projection(cam, view.x / view.y)
	for at: Vector3 in [Vector3(0, 0, -50), Vector3(-30, 8, -60), Vector3(20, -9, -35)]:
		var world: Vector3 = cp.to_global(cp.eye_position + at)
		var px: Vector2 = cam.unproject_position(world) / view
		var q: Vector3 = to_canvas * Vector3(px.x, px.y, 1.0)
		var drawn: Vector2 = cp.project_world_to_glass(world, cam.global_position)["uv"]
		assert_almost_eq(Vector2(q.x, q.y) / q.z, drawn, Vector2(0.001, 0.001), "point %s" % at)


func test_shop_hangar_swap_and_save_load_migration() -> void:
	# Verify shop can offer cockpits without duplicating owned ones.
	var saw_cockpit: bool = false
	for g: int in 200:
		for it: Shop.Item in Shop.generate(17, g, 2, 0.0, 0, [], false, [&"wide_visor"]):
			if it.kind == Shop.Kind.COCKPIT:
				saw_cockpit = true
				assert_ne(it.id, &"wide_visor", "owned cockpit not re-offered")
	assert_true(saw_cockpit, "shop offers unowned cockpits")

	# Buy a cockpit directly through Shop slot, swap in RunState, and verify cockpit swap updates view & exposure.
	RunState.money = 5000
	var offer := Shop.Item.new()
	offer.kind = Shop.Kind.COCKPIT
	offer.id = &"panoramic_canopy"
	offer.price = 900
	RunState.shop.stock[0] = offer
	assert_true(RunState.buy(0), "buying a cockpit succeeds")
	assert_true(RunState.owned_cockpits.has(&"panoramic_canopy"))
	assert_true(RunState.install_cockpit(&"panoramic_canopy"))
	assert_eq(RunState.cockpit_id, &"panoramic_canopy")

	var cp := Cockpit.new()
	add_child_autofree(cp)
	cp.build(CockpitBank.get_bank().get_def(&"narrow_slit"))
	var old_cov: Vector2 = cp.view_coverage
	var old_exp: float = cp.exposure_multiplier
	cp.swap_cockpit(CockpitBank.get_bank().get_def(RunState.cockpit_id))
	assert_gt(cp.view_coverage.x, old_cov.x, "swapping cockpit updates view coverage")
	assert_gt(cp.exposure_multiplier, old_exp, "swapping cockpit updates exposure multiplier")

	# Save & reload preserves installed and owned cockpits.
	assert_eq(SaveManager.save_run(), OK)
	RunState.new_run(99)
	assert_eq(RunState.cockpit_id, CockpitBank.DEFAULT_ID)
	assert_true(SaveManager.load_run())
	assert_eq(RunState.cockpit_id, &"panoramic_canopy", "reloaded run restores installed cockpit")
	assert_true(RunState.owned_cockpits.has(&"wide_visor") and RunState.owned_cockpits.has(&"panoramic_canopy"))

	# Selling spare cockpit works; selling installed cockpit is refused.
	assert_false(RunState.sell_cockpit(&"panoramic_canopy"), "cannot sell currently installed cockpit")
	var before_money: int = RunState.money
	assert_true(RunState.sell_cockpit(&"wide_visor"), "can sell spare cockpit")
	assert_gt(RunState.money, before_money)

	# SaveManager v8 -> v9 migration fills defaults cleanly.
	var v8: Dictionary = {"version": 8, "data": {"rng": {}, "depth": 1, "money": 100, "missions": 1, "mech": {},
		"loadout": {}, "inventory": [], "relics": [], "consumables": [], "shop": {"stock": [], "locked": false,
		"index": 0, "rerolls": 0, "pity": 0, "black_market": false}, "supports": [], "used_once": [],
		"scouted": false, "path": [], "pending": false, "market": {}, "complete": false,
		"chassis": "chassis_standard", "perks": [], "heat": 0, "paint": "paint_gunmetal"}}
	var migrated: Dictionary = SaveManager.migrate(v8)
	assert_eq(int(migrated["version"]), SaveManager.VERSION)
	var md: Dictionary = migrated["data"] as Dictionary
	assert_eq(str(md["cockpit_id"]), String(CockpitBank.DEFAULT_ID))
	assert_true((md["owned_cockpits"] as Array).has(String(CockpitBank.DEFAULT_ID)))

	# v10 -> v11: a run in a cockpit that is gone goes on in the default one, and the shop's offer of it with it.
	var offers: Dictionary = {"stock": [{"kind": 4, "id": "quad_pane"}, {}, {"kind": 1, "id": "x"}]}
	var v10: Dictionary = {"version": 10, "data": {"cockpit_id": "split_dual_pane", "owned_cockpits": ["split_dual_pane", "dome"],
		"shop": offers, "market": {}}}
	md = SaveManager.migrate(v10)["data"] as Dictionary
	assert_eq(str(md["cockpit_id"]), String(CockpitBank.DEFAULT_ID))
	assert_eq(md["owned_cockpits"], ["dome"])
	assert_eq((md["shop"] as Dictionary)["stock"], [{}, {}, {"kind": 1, "id": "x"}])
