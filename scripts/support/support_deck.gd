class_name SupportDeck
extends RefCounted
## The supports carried into a fight (spec v2 10.1): a slot per support with
## its cooldown and charges. A once-per-run support (Hail Mary) is refused
## if `used_once` names it and, once called, spends the whole deck for the
## mission. Severs, staggers and perfect blocks cut every cooldown (reduce).


class Slot:
	extends RefCounted
	var def: SupportDef = null
	var cooldown_left: float = 0.0
	var charges_left: int = -1  ## -1 = no limit


var slots: Array[Slot] = []
var spent: bool = false
var used_once: Array[StringName] = []


func setup(ids: Array[StringName], size: int, p_used_once: Array[StringName]) -> void:
	slots.clear()
	spent = false
	used_once = p_used_once.duplicate()
	for id: StringName in ids.slice(0, maxi(size, 0)):
		var d: SupportDef = ItemCatalog.get_catalog().support(id)
		if d == null:
			continue
		var s := Slot.new()
		s.def = d
		s.charges_left = d.charges if d.charges > 0 else -1
		slots.append(s)


func ready(i: int) -> bool:
	if spent or i < 0 or i >= slots.size():
		return false
	var s: Slot = slots[i]
	return s.cooldown_left <= 0.0 and s.charges_left != 0 and not (s.def.once_per_run and used_once.has(s.def.id))


## Spends slot `i`; null when it is not ready.
func use(i: int) -> SupportDef:
	if not ready(i):
		return null
	var s: Slot = slots[i]
	s.cooldown_left = s.def.cooldown
	if s.charges_left > 0:
		s.charges_left -= 1
	if s.def.once_per_run:
		used_once.append(s.def.id)
		spent = true
	return s.def


## "READY", "SPENT" or the seconds left, plus charges when limited.
func status(i: int) -> String:
	var s: Slot = slots[i]
	var text: String = "READY"
	if spent or s.charges_left == 0 or (s.def.once_per_run and used_once.has(s.def.id)):
		return "SPENT"
	if s.cooldown_left > 0.0:
		text = "%ds" % ceili(s.cooldown_left)
	return text + (" x%d" % s.charges_left if s.charges_left > 0 else "")


func update(delta: float) -> void:
	for s: Slot in slots:
		s.cooldown_left = maxf(s.cooldown_left - delta, 0.0)


## Cuts every running cooldown by `share` of what is left.
func reduce(share: float) -> void:
	for s: Slot in slots:
		s.cooldown_left *= 1.0 - clampf(share, 0.0, 1.0)
