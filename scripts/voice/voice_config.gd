class_name VoiceConfig
extends Resource
## The voices, the reactions and what SAM must be told how to say
## (`data/voice/voices.tres`, spec v2.6 2).

const PATH: String = "res://data/voice/voices.tres"

@export var voices: Array[VoiceProfile] = []
@export var reactions: Array[ReactionProfile] = []
## Urgency 0..1 -> share of the reaction: its power (1 is even).
@export var urgency_curve: float
## A line said again: most its speed and pitch move.
@export var vary: Vector2i
## Seconds a line may take to be spoken by a worker before it stays a subtitle.
@export var patience: float
@export var cache_mb: float
## Word -> sounds, where the dictionary has none or the wrong ones.
@export var words: Dictionary[String, String] = {}

static var _config: VoiceConfig = null


static func get_config() -> VoiceConfig:
	if _config == null:
		_config = load(PATH) as VoiceConfig
	return _config


func voice(id: StringName) -> VoiceProfile:
	for v: VoiceProfile in voices:
		if v.id == id:
			return v
	return voices[0]


func reaction(id: StringName) -> ReactionProfile:
	for r: ReactionProfile in reactions:
		if r.id == id:
			return r
	return reactions[0]


## The speaker's knobs in this mood; `variation` (0: none) seeds the small
## differences of a line said again.
func knobs(v: VoiceProfile, r: ReactionProfile, urgency: float, variation: int = 0) -> Vector4i:
	var share: float = pow(clampf(urgency, 0.0, 1.0), urgency_curve)
	var out := Vector4i((Vector4(v.knobs) + Vector4(r.knobs) * share).round())
	if variation != 0:
		var rng := RandomNumberGenerator.new()
		rng.seed = variation
		out += Vector4i(rng.randi_range(-vary.x, vary.x), rng.randi_range(-vary.y, vary.y), 0, 0)
	return out.clampi(1, 255)
