class_name HudDraw
extends RefCounted
## Draws the glass HUD and console screens from real UI art (spec v2.4 6.6,
## R4): Kenney CC0 crosshair glyphs, sci-fi bars and panels and pattern
## textures, derived into assets/ui/hud/ by tools/derive_hud_art.py. Code only
## lays out and tints; every visible mark is one of those textures. Corners
## are computed here, so these work under a caller's draw transform.

const DIR: String = "res://assets/ui/hud/%s.png"
## Nine-patch margins in source pixels (bars 192x32, panels 128x128).
const BAR_MARGIN: float = 10.0
const PANEL_MARGIN: float = 22.0

static var _tex: Dictionary = {}


## How far what is drawn now is faded in (HudCanvas._layer).
static var fade: float = 1.0


static func tex(id: StringName) -> Texture2D:
	if not _tex.has(id):
		_tex[id] = load(DIR % id) as Texture2D
	return _tex[id] as Texture2D


## A glyph centred on `at`, `width` px across (height keeps the aspect),
## turned by `angle` radians.
static func glyph(ci: CanvasItem, id: StringName, at: Vector2, width: float, col: Color, angle: float = 0.0) -> void:
	col.a *= fade
	var t: Texture2D = tex(id)
	var half := Vector2(width, width * float(t.get_height()) / float(t.get_width())) * 0.5
	if angle == 0.0:
		ci.draw_texture_rect(t, Rect2(at - half, half * 2.0), false, col)
		return
	var x: Vector2 = Vector2.from_angle(angle) * half.x
	var y: Vector2 = Vector2.from_angle(angle + PI * 0.5) * half.y
	_quad(ci, t, PackedVector2Array([at - x - y, at + x - y, at + x + y, at - x + y]), col)


## The icon `id` (IconLibrary) centred on `at`, `width` px across; draws
## nothing for an id without one.
static func icon(ci: CanvasItem, id: StringName, at: Vector2, width: float, col: Color) -> void:
	col.a *= fade
	var t: Texture2D = IconLibrary.get_icon(id)
	if t != null:
		ci.draw_texture_rect(t, Rect2(at - Vector2(width, width) * 0.5, Vector2(width, width)), false, col)


## The line piece stretched from `a` to `b`, `width` px thick.
static func seg(ci: CanvasItem, a: Vector2, b: Vector2, width: float, col: Color) -> void:
	var d: Vector2 = b - a
	if d.length_squared() < 0.25:
		return
	var n: Vector2 = d.orthogonal().normalized() * width * 0.5
	_quad(ci, tex(&"line"), PackedVector2Array([a + n, b + n, b - n, a - n]), col)


static func path(ci: CanvasItem, pts: PackedVector2Array, width: float, col: Color, closed: bool = false) -> void:
	for i: int in pts.size() - 1:
		seg(ci, pts[i], pts[i + 1], width, col)
	if closed and pts.size() > 2:
		seg(ci, pts[pts.size() - 1], pts[0], width, col)


## Every other piece of a path: a dashed line made of the same piece.
static func dashed(ci: CanvasItem, a: Vector2, b: Vector2, width: float, col: Color, dash: float = 8.0) -> void:
	var dist: float = a.distance_to(b)
	var n: int = maxi(int(dist / dash), 1)
	for i: int in range(0, n, 2):
		seg(ci, a.lerp(b, float(i) / float(n)), a.lerp(b, minf(float(i + 1) / float(n), 1.0)), width, col)


## A ring of line pieces around `c`, lit from 12 o'clock clockwise up to
## `frac` (a segmented gauge for charge, scan and lock progress).
static func gauge(ci: CanvasItem, c: Vector2, r: float, frac: float, col: Color, pieces: int = 24, width: float = 3.0) -> void:
	var lit: int = roundi(clampf(frac, 0.0, 1.0) * float(pieces))
	var step: float = TAU / float(pieces)
	for i: int in lit:
		var a0: float = -PI * 0.5 + float(i) * step
		seg(ci, c + Vector2.from_angle(a0) * r, c + Vector2.from_angle(a0 + step * 0.7) * r, width, col)


## A flat rectangle of the line piece, filled or as a `width` px outline
## (the console screens' plain look).
static func flat(ci: CanvasItem, r: Rect2, col: Color, filled: bool = true, width: float = 1.0) -> void:
	if filled:
		_quad(ci, tex(&"line"), PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), col)
		return
	var h: float = width * 0.5
	var o: Rect2 = r.grow(h)
	flat(ci, Rect2(o.position, Vector2(o.size.x, width)), col)
	flat(ci, Rect2(Vector2(o.position.x, o.end.y - width), Vector2(o.size.x, width)), col)
	flat(ci, Rect2(o.position + Vector2(0.0, width), Vector2(width, o.size.y - width * 2.0)), col)
	flat(ci, Rect2(Vector2(o.end.x - width, o.position.y + width), Vector2(width, o.size.y - width * 2.0)), col)


## A filled convex polygon of the line piece (markers, dots).
static func poly(ci: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
	var uvs := PackedVector2Array()
	uvs.resize(pts.size())
	_fan(ci, tex(&"line"), pts, uvs, col)


## A dot: a filled `sides`-gon of radius `r`.
static func dot(ci: CanvasItem, c: Vector2, r: float, col: Color, sides: int = 10) -> void:
	var pts := PackedVector2Array()
	for i: int in sides:
		pts.append(c + Vector2.from_angle(TAU * float(i) / float(sides)) * r)
	poly(ci, pts, col)


## A circle of `pieces` line pieces.
static func arc(ci: CanvasItem, c: Vector2, r: float, width: float, col: Color, pieces: int = 40) -> void:
	var pts := PackedVector2Array()
	for i: int in pieces:
		pts.append(c + Vector2.from_angle(TAU * float(i) / float(pieces)) * r)
	path(ci, pts, width, col, true)


## A nine-patch panel (`id` one of panel, panel_notch, panel_notches, panel_tab).
static func panel(ci: CanvasItem, rect: Rect2, col: Color, id: StringName = &"panel") -> void:
	_nine(ci, tex(id), rect, PANEL_MARGIN, col)


## A track with a fill bar over `frac` of it.
static func bar(ci: CanvasItem, rect: Rect2, frac: float, col: Color, vertical: bool = false) -> void:
	_nine(ci, tex(&"bar_fill"), rect, BAR_MARGIN, Color(col, 0.18))
	var f: float = clampf(frac, 0.0, 1.0)
	if f <= 0.0:
		return
	var lit: Rect2 = Rect2(rect.position.x, rect.end.y - rect.size.y * f, rect.size.x, rect.size.y * f) if vertical \
		else Rect2(rect.position, Vector2(rect.size.x * f, rect.size.y))
	_nine(ci, tex(&"bar_fill"), lit, BAR_MARGIN, col)


## A pattern (triangles, hatch, static) tiled over `rect` at `tile` px per repeat,
## shifted by `offset` px.
static func pattern(ci: CanvasItem, id: StringName, rect: Rect2, col: Color, tile: float = 64.0, offset: Vector2 = Vector2.ZERO) -> void:
	col.a *= fade
	var t: Texture2D = tex(id)
	var k: float = float(t.get_width()) / tile
	ci.draw_texture_rect_region(t, rect, Rect2((rect.position + offset) * k, rect.size * k), col)


## A pattern filling a world-shaped polygon (danger zones), mapped in screen
## space at `tile` px per repeat.
static func fill(ci: CanvasItem, id: StringName, pts: PackedVector2Array, col: Color, tile: float = 48.0) -> void:
	if pts.size() < 3:
		return
	var uvs := PackedVector2Array()
	for p: Vector2 in pts:
		uvs.append(p / tile)
	var colors := PackedColorArray([Color(col, col.a * fade)])
	RenderingServer.canvas_item_add_polygon(ci.get_canvas_item(), pts, colors, uvs, tex(id).get_rid())


static func _quad(ci: CanvasItem, t: Texture2D, pts: PackedVector2Array, col: Color) -> void:
	_fan(ci, t, pts, PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]), col)


## A convex outline as a triangle fan. canvas_item_add_polygon would work the
## triangles out itself, and print an error for a sliver (a nearly empty bar).
static func _fan(ci: CanvasItem, t: Texture2D, pts: PackedVector2Array, uvs: PackedVector2Array, col: Color) -> void:
	var tris := PackedInt32Array()
	for i: int in range(1, pts.size() - 1):
		tris.append_array([0, i, i + 1])
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), tris, pts, PackedColorArray([Color(col, col.a * fade)]), uvs,
		PackedInt32Array(), PackedFloat32Array(), t.get_rid())


static func _nine(ci: CanvasItem, t: Texture2D, rect: Rect2, margin: float, col: Color) -> void:
	var m: float = minf(margin, minf(rect.size.x, rect.size.y) * 0.5)
	RenderingServer.canvas_item_add_nine_patch(ci.get_canvas_item(), rect, Rect2(Vector2.ZERO, t.get_size()),
		t.get_rid(), Vector2(m, m), Vector2(m, m), RenderingServer.NINE_PATCH_STRETCH,
		RenderingServer.NINE_PATCH_STRETCH, true, Color(col, col.a * fade))
