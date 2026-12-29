extends GutTest
## The radio's director (spec v2.6 3): who may speak when, and what may be said at all.

## Never on the radio (spec v2.6 3.6): the dead, an enemy's health, slowed time, what the game no longer has.
const BANNED: Array[String] = ["killed", "kills", "dead", "deaths?", "died", "dying", "casualt\\w*", "bodies", "corpses?", "body count", "victims?", "wounded civilians",
	"health", "hit ?points", "hp", "per ?cent left", "slow motion", "time dilation", "swarm", "minions?", "h[i]ve", "coast\\w*", "harbou?r", "beach", "ocean",
	"norton", "symantec", "internal battery"]
## Ids that scripts put together.
const FAMILIES: Array[String] = ["phase_", "lost_", "weather_", "timer_"]

var _said: Array[String] = []
var _cfg: CommsConfig


func before_each() -> void:
	Settings.comms_voice = false
	Settings.chatter = Settings.Chatter.NORMAL
	_cfg = load(CommsConfig.PATH) as CommsConfig
	Comms._rest.clear()
	Comms._heard.clear()
	Comms._once.clear()
	Comms._wait.clear()
	Comms._now = null
	Comms._ends = Comms._clock - 60.0
	Comms._budget = 5
	Comms.intensity = 0.0
	_said.clear()
	Events.comms.connect(_hear)


func after_each() -> void:
	Events.comms.disconnect(_hear)
	Settings.comms_voice = true
	Settings.chatter = Settings.Chatter.NORMAL
	Comms.intensity = 0.0
	Comms._now = null
	Comms._wait.clear()


func _hear(text: String, _d: float) -> void:
	_said.append(text)


func _pass_time(sec: float) -> void:
	for i: int in ceili(sec / 0.1):
		Comms._probed_process(0.1)


func test_the_important_cuts_in_and_the_rest_waits_its_turn() -> void:
	assert_true(Comms.say(&"heat_warning"))
	assert_eq(_said.size(), 1)
	Comms.say(&"staggered")
	assert_eq(_said.size(), 1, "tactical talk does not talk over a warning")
	assert_true(Comms.say(&"cockpit_warning"))
	assert_eq(_said.size(), 2, "a critical line cuts in at once")
	assert_true(_said[1].contains(": "), "with its speaker's tag")
	Comms.say(&"emergency_power")
	assert_eq(_said.size(), 2, "another critical one lets it finish")
	Comms.say(&"beam")
	assert_eq(_said.size(), 3, "but not one that is of no use later")


func test_an_event_keeps_quiet_after_a_line_and_words_do_not_come_twice() -> void:
	var e: CommsEvent = Comms._events[&"overheat"]
	assert_true(Comms.say(&"overheat"))
	assert_false(Comms.say(&"overheat"), "its cooldown")
	assert_false(Comms.say(&"heat_ok"), "holds for lesser news of the same kind")
	for i: int in e.lines.size() - 1:
		_pass_time(e.cooldown + 12.0)
		Comms.say(&"overheat")
	assert_eq(_said.size(), e.lines.size())
	for i: int in _said.size():
		assert_eq(_said.count(_said[i]), 1, "nothing heard twice while there are other lines: " + _said[i])


func test_chat_stops_when_it_gets_hot_and_has_a_budget() -> void:
	Comms.intensity = 0.9
	assert_false(Comms.say(&"quiet"), "nobody chats in a hot fight")
	Comms.intensity = 0.0
	Comms._budget = 0
	assert_false(Comms.say(&"quiet"), "nor without end")
	Comms._budget = 5
	assert_true(Comms.say(&"quiet"))
	assert_eq(Comms._budget, 4)
	Comms.intensity = 0.9
	assert_true(Comms.say(&"cockpit_warning"), "a critical line is always said")


func test_facts_fill_the_words_and_choose_them() -> void:
	var l := CommsLine.new()
	l.text = "It lost its {part}!"
	assert_false(Comms.fits(l, {}), "a line without its fact is not said")
	assert_true(Comms.fits(l, {"part": "tail"}))
	l.conditions = {&"time": "night,dusk"}
	assert_false(Comms.fits(l, {"part": "tail", "time": &"day"}))
	assert_true(Comms.fits(l, {"part": "tail", "time": &"night"}))
	Comms.say(&"part_severed", {"part": "left arm"})
	assert_false(_said[0].contains("{"), _said[0])


func test_an_event_costs_little() -> void:
	var t0: int = Time.get_ticks_usec()
	for i: int in 200:
		Comms._rest.clear()
		Comms._now = null
		Comms._ends = -60.0
		Comms.say(&"cockpit_warning")
	assert_lt((Time.get_ticks_usec() - t0) / 200000.0, 1.0, "ms an event, synthesis off (budget .2 on a desktop)")


func test_every_event_is_reached_and_has_enough_lines() -> void:
	var code: String = FileAccess.get_file_as_string("res://data/game/flow_stats.tres")
	for dir: String in ["res://scripts", "res://autoload"]:
		code += _all_code(dir)
	var total: int = 0
	for b: CommsBank in _cfg.banks:
		for e: CommsEvent in b.events:
			total += e.lines.size()
			assert_gte(e.lines.size(), 1 if e.lines.size() > 0 and e.lines[0].text == "{text}" else 2, String(e.id))
			var made: bool = FAMILIES.any(func(f: String) -> bool: return String(e.id).begins_with(f))
			if not b.resource_path.ends_with("desk.tres") and not made:  # the desk's come with U6
				assert_true(code.contains("&\"%s\"" % e.id), "nothing ever says '%s'" % e.id)
	assert_gte(total, 400, "lines (spec v2.6 3.6)")


func test_nothing_banned_is_said() -> void:
	var ban := RegEx.create_from_string("(?i)\\b(%s)\\b" % "|".join(BANNED))
	var share := RegEx.create_from_string("(?i)\\d+ ?(%|percent)")
	for b: CommsBank in _cfg.banks:
		for e: CommsEvent in b.events:
			for l: CommsLine in e.lines:
				for t: String in [l.text, l.short]:
					var m: RegExMatch = ban.search(t)
					assert_null(m, "%s: '%s' in \"%s\"" % [e.id, m.get_string() if m else "", t])
					assert_null(share.search(t), "%s: no percentages: \"%s\"" % [e.id, t])
				assert_true(l.short == "" or l.short.length() < l.text.length(), "%s: \"%s\" is not shorter" % [e.id, l.short])


func test_the_reader_knows_every_word() -> void:
	var token := RegEx.create_from_string("[a-z][a-z']*")
	for b: CommsBank in _cfg.banks:
		for e: CommsEvent in b.events:
			for l: CommsLine in e.lines:
				for m: RegExMatch in token.search_all(RegEx.create_from_string("\\{\\w+\\}").sub(l.text + " " + l.short, " ", true).to_lower()):
					assert_true(SamReciter.knows(m.get_string()), "%s: '%s' is in no dictionary: run tools/sam_render.gd" % [e.id, m.get_string()])


func _all_code(dir: String) -> String:
	var out: String = ""
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out += FileAccess.get_file_as_string(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		out += _all_code(dir.path_join(d))
	return out
