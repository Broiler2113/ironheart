class_name SalvageOffer
extends RefCounted
## Post-fight rare module salvage selection from defeated enemy mechs (spec v2.1 3.7).
## Offers up to 3 candidate modules (guaranteed clean disarms + Rival drops + rolls);
## the player keeps ONE and all other candidates convert to credits at sell value.

var candidates: Array[ModuleInstance] = []
var sources: Array[String] = []
var guaranteed: Array[bool] = []
var resolved: bool = false
var kept_index: int = -1
var credits_earned: int = 0


func is_empty() -> bool:
	return candidates.is_empty()


func size() -> int:
	return candidates.size()


func add_candidate(m: ModuleInstance, source_label: String, is_guaranteed: bool = false) -> void:
	if m == null:
		return
	candidates.append(m)
	sources.append(source_label)
	guaranteed.append(is_guaranteed)


## Computes the credit sell value for candidate `i` at `depth`.
func candidate_sell_value(i: int, depth: int) -> int:
	if i < 0 or i >= candidates.size():
		return 0
	return roundi(Shop.module_price(candidates[i], depth) * EconomyConfig.get_config().sell_share)


## Claims candidate `index`: adds it to RunState.inventory (when apply_to_run is true)
## and converts all unchosen candidates into credits at sell value.
func claim(index: int, depth: int, apply_to_run: bool = true) -> Dictionary:
	if resolved or index < 0 or index >= candidates.size():
		return {}
	var kept: ModuleInstance = candidates[index]
	var converted: Array[ModuleInstance] = []
	var credits: int = 0
	for i: int in candidates.size():
		if i == index:
			continue
		converted.append(candidates[i])
		credits += candidate_sell_value(i, depth)
	resolved = true
	kept_index = index
	credits_earned = credits
	if apply_to_run and RunState.active:
		RunState.inventory.append(kept)
		RunState.money += credits
	return {
		"kept": kept,
		"credits": credits,
		"converted": converted,
	}
