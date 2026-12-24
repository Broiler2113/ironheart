class_name IconLibrary
extends RefCounted
## The HUD's and the console screens' icons (Game-Icons.net, CC-BY 3.0,
## tools/fetch_icons.py: assets/ui/icons/<id>.svg) and their fonts.

static var _cache: Dictionary[StringName, Texture2D] = {}


## The icon `id`, or null when there is none.
static func get_icon(id: StringName) -> Texture2D:
	if not _cache.has(id):
		var p: String = "res://assets/ui/icons/%s.svg" % id
		_cache[id] = load(p) as Texture2D if ResourceLoader.exists(p) else null
	return _cache[id]


static func hud_font(slot_id: String = "ui.font.hud_mono") -> Font:
	var p: String = ContentRegistry.resolve_path(slot_id)
	if p != "" and p.ends_with(".ttf") and ResourceLoader.exists(p):
		var f: Font = load(p) as Font
		if f != null:
			return f
	return ThemeDB.fallback_font

