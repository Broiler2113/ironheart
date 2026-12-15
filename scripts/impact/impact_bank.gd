class_name ImpactBank
extends Resource
## Collection of all ImpactProfile definitions (data/impact/impact_bank.tres).

@export var profiles: Array[ImpactProfile] = []


func get_profile(profile_id: StringName) -> ImpactProfile:
	for p: ImpactProfile in profiles:
		if p and p.id == profile_id:
			return p
	return null
