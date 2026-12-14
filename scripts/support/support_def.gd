class_name SupportDef
extends Resource
## A support call (spec v2 10): a catalog entry bought in the shop and
## carried in the deck. `effect` is what it does where it lands, `carrier`
## what brings it there (aircraft and drones can be shot down when
## `interceptable`). `spread` is the line length for LINE and the zone
## radius for BARRAGE, EMP and SMOKE; `count` the bombs, shells or drone
## shots; `duration` how long the payload lasts.

enum Effect { LINE, STRIKE, BARRAGE, SMOKE, EMP, FLARE, DRONES, REPAIR, SUPPLY }
enum Target { RETICLE, MAP, SELF }
enum Carrier { AIRCRAFT, SHELL, DRONE }

@export var id: StringName
@export var display_name: String
@export var description: String
@export var rarity: ItemCatalog.Rarity
@export var price: float
@export var effect: Effect
@export var target_mode: Target
@export var carrier: Carrier
## Seconds before it can be called again.
@export var cooldown: float
## Calls per mission; 0 = no limit.
@export var charges: int
## Seconds from the call to the payload.
@export var call_delay: float
@export var interceptable: bool
## Its blasts hurt the mech too.
@export var danger_close: bool
## Once per run, and calling it spends the whole deck for the mission (Hail Mary).
@export var once_per_run: bool
@export var damage: float
@export var damage_type: DamageInfo.Type
@export var radius: float
@export var spread: float
@export var count: int
@export var duration: float
## HP healed (REPAIR) or repair charges given (SUPPLY).
@export var amount: float
