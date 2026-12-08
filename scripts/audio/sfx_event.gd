class_name SfxEvent
extends Resource
## One sound event, e.g. "hit" or "parry": the files it can play and how. Lives in data/audio/sfx/<event>.tres;
## the event's name is the file name, and game code fires it with Fight.play("<event>", args).
## To use your own sound: drop the .wav / .ogg into audio/sfx/ (or anywhere), open the .tres in the Inspector and
## drag it into Streams (or a Variants list). No code changes. A new event = a new .tres with a new name.
## Unity / Unreal: a ScriptableObject sound cue / a MetaSound or SoundCue asset.

## Played when the event has no variants (or none match): one picked at random each time.
@export var streams: Array[AudioStream] = []
## Variant name -> list of streams, picked by a Fight.play() argument (see variant_arg). Example, "hit":
## { "light": [...], "heavy": [...] } with variant_arg 0 (the first argument is "heavy?").
@export var variants: Dictionary = {}
## Which argument of Fight.play(name, args) picks the variant (-1 = none). Its value is turned into a string
## ("true", "2", "bat") and looked up in variant_map first, then in variants.
@export var variant_arg := -1
## Argument value (as text) -> variant name. Example: { "true": "heavy", "false": "light" }.
@export var variant_map: Dictionary = {}
## Which argument is the stereo pan (-1..1, Fight.pan_for(enemy)); -1 = centred.
@export var pan_arg := -1
@export_range(-40.0, 12.0, 0.5) var volume_db := 0.0
## Random pitch spread: each play is pitched by 1 ± this.
@export_range(0.0, 0.5, 0.01) var pitch_spread := 0.0
## Optional: an argument that raises the pitch (parry chain): pitch += min(value - 1, pitch_cap) × pitch_per_unit.
@export var pitch_arg := -1
@export var pitch_per_unit := 0.0
@export var pitch_cap := 4
## Most copies playing at once; a new one stops the oldest.
@export_range(1, 16) var max_voices := 4
## Ignore plays closer together than this (footsteps).
@export var cooldown_ms := 0.0
## Audio bus: SFX, UI, Music (Project > Audio tab at the bottom of the editor).
@export var bus: StringName = &"SFX"
## Only plays while this GameData setting is on (e.g. "audio_tells").
@export var requires_setting := ""
## Ducks the music while it plays (prototype duck()): music drops to this share, then recovers over music_duck_ms.
@export_range(0.0, 1.0, 0.05) var music_duck := 0.0
@export var music_duck_ms := 0.0
## Adds to the fight's heat, which drives the music's intensity (prototype heat()).
@export var heat := 0.0


func pick(args: Array) -> AudioStream:
	var list: Array = streams
	if variant_arg >= 0 and variant_arg < args.size():
		var key := str(args[variant_arg]).to_lower()
		key = String(variant_map.get(key, key))
		if variants.has(key):
			list = variants[key]
	elif streams.is_empty() and not variants.is_empty():
		list = variants.values()[0]
	if list.is_empty():
		return null
	return list.pick_random()
