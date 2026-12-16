class_name SoundBank
extends Resource
## Every named sound event and the mix numbers (data/audio/sound_bank.tres).

@export var events: Array[SoundEvent] = []
@export_group("Mix")
@export var muffled_cutoff_hz: float = 0.0  ## External bus low-pass with the glass intact
@export var open_cutoff_hz: float = 0.0  ## ... with the glass shattered
@export var proximity_alarm_range: float = 0.0  ## telegraphs closer than this sound the alarm
@export var max_sfx_voices: int = 48  ## concurrent 2D+3D SFX voice cap (Medium 48 / High 64)
@export_group("Music")
## Layer levels (ambient, percussion, full) for no fight (0) and phases 1-4.
@export var music_levels: Array[Vector3] = []
@export var music_fade_time: float = 0.0
@export_group("Ambience")
@export var siren_interval: Vector2 = Vector2.ZERO  ## random seconds between sirens
@export var boom_interval: Vector2 = Vector2.ZERO  ## distant explosions
@export var growl_interval: Vector2 = Vector2.ZERO  ## monster growls while it is alive
@export var thunder_interval: Vector2 = Vector2.ZERO  ## thunderclaps at full storm (longer in a lighter one)
@export var ambient_distance: Vector2 = Vector2.ZERO  ## sirens and booms, metres from the mech
