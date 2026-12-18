class_name HudStrings
extends RefCounted
## Localisation-ready HUD alert and technical label table (spec v2.1 1.7).
## Routes strings through TranslationServer.translate() and provides optional
## decorative secondary technical labels.

const STRINGS: Dictionary = {
	&"HUD_WARNING": ["WARNING", "ALERT // 01"],
	&"HUD_LOCK_WARNING": ["LOCK WARNING", "MISSILE TRACK"],
	&"HUD_EMERGENCY_POWER": ["INTERNAL BATTERY", "RESERVE PWR"],
	&"HUD_SHUTDOWN": ["SYSTEM SHUTDOWN", "REBOOT SEQ"],
	&"HUD_SCAN_COMPLETE": ["ANALYSIS COMPLETE", "S3 UPDATED"],
	&"HUD_SCAN_INTERRUPTED": ["SCAN INTERRUPTED", "ECM / SMOKE"],
	&"HUD_SYNC_PEAK": ["SYNC OVERDRIVE", "RATIO > 120%"],
	&"HUD_SYNC_LOW": ["SYNC DESYNC", "LATENCY WARN"],
	&"HUD_OBSTRUCTED": ["OBSTRUCTED", "STRUT MASK"],
	&"HUD_PATTERN": ["PATTERN", "ATK TELEGRAPH"],
}


static func primary(key: StringName) -> String:
	var fallback: String = str((STRINGS.get(key, [String(key), ""]) as Array)[0])
	var translated: String = TranslationServer.translate(key)
	return translated if translated != String(key) else fallback


static func secondary(key: StringName) -> String:
	var pair: Array = STRINGS.get(key, ["", ""]) as Array
	return str(pair[1]) if pair.size() > 1 else ""
