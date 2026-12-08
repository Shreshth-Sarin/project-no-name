class_name MusicTrack
extends Resource
## A level's music: loops for each intensity level plus the boss drop. data/audio/music/<id>.tres.
## Prototype: one boom-bap track per level whose layers come in as the fight heats up (Ape Out style), and a faster,
## darker version for the boss. Here each intensity level is its own loop; they all have the same length and start on
## the downbeat, and Audio crossfades between them in sync (a new level comes in on the next beat).
## Your own music: export your stems / mixes as loops of equal length (.ogg, loop on), put them in `layers` from
## calmest to wildest (any count, 1 is fine) and the boss version in `boss`. Set bpm so changes land on the beat.

@export var title := ""
@export var bpm := 88.0
@export var boss_bpm := 102.0
## Intensity 0 (calm, between waves) ... last (full fight). Same length, all loops.
@export var layers: Array[AudioStream] = []
## The boss fight's loop (starts at once on the drop, with a crash).
@export var boss: AudioStream
@export_range(-30.0, 6.0, 0.5) var volume_db := 0.0
