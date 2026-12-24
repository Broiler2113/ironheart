class_name ScreenArt
extends Resource
## The console screens' drawings of the game's own models (the mech, the kaiju
## body plans, the weapons, and both from above for the map), cut into a line
## and a fill sprite per body part so each part takes its own colour. Written
## with its atlas by tools/derive_screen_art.py.

static var _art: ScreenArt = null

@export var atlas: Texture2D
## Drawing -> {size: Vector2, metres: float (per pixel), parts: {part:
## [line Rect2, line offset, fill Rect2, fill offset]}, points: {name: Vector2}}.
@export var plots: Dictionary = {}


static func art() -> ScreenArt:
	if _art == null:
		_art = load("res://data/art/screen_art.tres") as ScreenArt
	return _art


static func has(id: StringName) -> bool:
	return art().plots.has(id)


static func size_of(id: StringName) -> Vector2:
	return art().plots[id]["size"]


static func metres(id: StringName) -> float:
	return art().plots[id]["metres"]


static func parts(id: StringName) -> Array:
	return (art().plots[id]["parts"] as Dictionary).keys()


## From the drawing's pixels to the canvas: fitted into `box`, on its bottom edge.
static func fit(id: StringName, box: Rect2, flip: bool = false) -> Transform2D:
	var s: Vector2 = size_of(id)
	var k: float = minf(box.size.x / s.x, box.size.y / s.y)
	var at := Vector2(box.get_center().x - s.x * k * 0.5, box.end.y - s.y * k)
	if flip:
		return Transform2D(Vector2(-k, 0.0), Vector2(0.0, k), at + Vector2(s.x * k, 0.0))
	return Transform2D(Vector2(k, 0.0), Vector2(0.0, k), at)


## Where a named point of the drawing lands under `xf` (a part's aim point, an eye, a muzzle).
static func point(id: StringName, at: StringName, xf: Transform2D) -> Vector2:
	return xf * ((art().plots[id]["points"] as Dictionary).get(at, size_of(id) * 0.5) as Vector2)


## One part under `xf` (see fit), or the whole drawing with part &"".
static func draw(ci: CanvasItem, id: StringName, part: StringName, xf: Transform2D, line: Color, fill: Color = Color.TRANSPARENT) -> void:
	ci.draw_set_transform_matrix(xf)
	var tex: Texture2D = art().atlas
	var all: Dictionary = art().plots[id]["parts"]
	for p: StringName in all:
		if part != &"" and p != part:
			continue
		var s: Array = all[p]
		if fill.a > 0.0:
			ci.draw_texture_rect_region(tex, Rect2(s[3] as Vector2, (s[2] as Rect2).size), s[2], fill)
		if line.a > 0.0:
			ci.draw_texture_rect_region(tex, Rect2(s[1] as Vector2, (s[0] as Rect2).size), s[0], line)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)
