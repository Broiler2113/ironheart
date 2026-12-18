class_name IconLibrary
extends RefCounted
## Central lookup for CC-BY 3.0 Game-Icons.net SVGs under res://assets/ui/icons/
## and retro-industrial HUD overlay textures under res://assets/textures/ui/.

const ICON_MAP: Dictionary = {
	&"minigun": "res://assets/ui/icons/icon_weapon_rifle.svg",
	&"rotary": "res://assets/ui/icons/icon_weapon_rifle.svg",
	&"cannon": "res://assets/ui/icons/icon_weapon_cannon.svg",
	&"autocannon": "res://assets/ui/icons/icon_weapon_cannon.svg",
	&"missile": "res://assets/ui/icons/icon_weapon_missile.svg",
	&"laser": "res://assets/ui/icons/icon_weapon_laser.svg",
	&"plasma": "res://assets/ui/icons/icon_weapon_laser.svg",
	&"rifle": "res://assets/ui/icons/icon_weapon_rifle.svg",
	&"shotgun": "res://assets/ui/icons/icon_weapon_shotgun.svg",
	&"flamer": "res://assets/ui/icons/icon_weapon_flamer.svg",
	&"melee": "res://assets/ui/icons/icon_weapon_fist.svg",
	&"kinetic": "res://assets/ui/icons/icon_weapon_cannon.svg",
	&"explosive": "res://assets/ui/icons/icon_dmg_explosive.svg",
	&"fire": "res://assets/ui/icons/icon_dmg_fire.svg",
	&"acid": "res://assets/ui/icons/icon_dmg_acid.svg",
	&"shock": "res://assets/ui/icons/icon_dmg_plasma.svg",
	&"head": "res://assets/ui/icons/icon_slot_head.svg",
	&"torso": "res://assets/ui/icons/icon_slot_torso.svg",
	&"arms": "res://assets/ui/icons/icon_weapon_fist.svg",
	&"legs": "res://assets/ui/icons/icon_slot_torso.svg",
	&"back": "res://assets/ui/icons/icon_slot_utility.svg",
	&"shoulder": "res://assets/ui/icons/icon_weapon_missile.svg",
	&"utility": "res://assets/ui/icons/icon_slot_utility.svg",
	&"shield": "res://assets/ui/icons/icon_slot_shield.svg",
	&"heat": "res://assets/ui/icons/icon_dmg_fire.svg",
	&"repair": "res://assets/ui/icons/icon_slot_utility.svg",
	&"radar": "res://assets/ui/icons/icon_status_radar.svg",
	&"target": "res://assets/ui/icons/icon_status_radar.svg",
	&"warning": "res://assets/ui/icons/icon_status_warning.svg",
	&"skull": "res://assets/ui/icons/icon_status_skull.svg",
	&"emp": "res://assets/ui/icons/icon_dmg_plasma.svg",
	&"airstrike": "res://assets/ui/icons/icon_support_heli.svg",
	&"tank": "res://assets/ui/icons/icon_weapon_cannon.svg",
	&"heli": "res://assets/ui/icons/icon_support_heli.svg",
	&"city": "res://assets/ui/icons/icon_biome_city.svg",
	&"forest": "res://assets/ui/icons/icon_biome_forest.svg",
	&"mountains": "res://assets/ui/icons/icon_biome_mountain.svg",
	&"volcanic": "res://assets/ui/icons/icon_biome_volcano.svg",
	&"tundra": "res://assets/ui/icons/icon_biome_snow.svg",
	&"desert": "res://assets/ui/icons/icon_biome_desert.svg",
	&"swamp": "res://assets/ui/icons/icon_biome_swamp.svg",
	&"dam": "res://assets/ui/icons/icon_biome_city.svg",
	&"shop": "res://assets/ui/icons/icon_slot_utility.svg",
}

static var _cache: Dictionary = {}


static func get_icon(id: StringName) -> Texture2D:
	if _cache.has(id):
		return _cache[id] as Texture2D
	var p: String = str(ICON_MAP.get(id, ""))
	var tex: Texture2D = load(p) as Texture2D if p != "" and ResourceLoader.exists(p) else null
	_cache[id] = tex
	return tex


static func hud_font(slot_id: String = "ui.font.hud_mono") -> Font:
	var p: String = ContentRegistry.resolve_path(slot_id)
	if p != "" and p.ends_with(".ttf") and ResourceLoader.exists(p):
		var f: Font = load(p) as Font
		if f != null:
			return f
	return ThemeDB.fallback_font


static func overlay(name_key: String) -> Texture2D:
	var key: StringName = StringName("ov_" + name_key)
	if _cache.has(key):
		return _cache[key] as Texture2D
	var p: String = "res://assets/textures/ui/hud_%s.png" % name_key
	var tex: Texture2D = load(p) as Texture2D if ResourceLoader.exists(p) else null
	_cache[key] = tex
	return tex
