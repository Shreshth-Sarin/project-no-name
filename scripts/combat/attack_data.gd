class_name AttackData
extends Resource
## One player move. Port of game.js ATK (fists); weapon movesets (MV) will be more of these later.
## Edit the .tres files in res://data/attacks/ in the Inspector.

@export var id: StringName
@export_group("Timing (ms)")
@export var windup_ms := 100.0
@export var active_ms := 80.0
@export var recovery_ms := 250.0
@export_group("Hit")
@export var damage := 10.0
@export var posture := 10.0
@export var range_m := 2.0          ## reach for hit detection (metres from the player)
@export var arc_rad := 0.5          ## half-angle of the hit cone
@export var max_targets := 1


func total_ms() -> float:
	return windup_ms + active_ms + recovery_ms
