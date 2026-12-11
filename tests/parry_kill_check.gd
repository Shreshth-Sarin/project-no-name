extends Node
## Parry kill cinematic check: the partner attacks, we parry at the right height, then follow the sequence.
## Prints the timeline (real seconds): camera, time scale, enemy state/height/distance, body view.
## On the PC it saves tests/_out/pk_*.png at: over the shoulder, impact, flight, back in first person.

var shots := DisplayServer.get_name() != "headless"


func _ready() -> void:
	add_child(load("res://scenes/main.tscn").instantiate())
	await _frames(30)
	var pc: PlayerCombat = Fight.combat
	var p: FPPlayer = Fight.player
	var e: Enemy = Fight.enemies[0]
	while true:                       # wait for a parryable attack (not the red unblockable)
		e.next_atk_t = Fight.now
		while e.state != "windup":
			await _frames(1)
		e.combo = []
		if not e.atk.unblockable:
			break
		while e.state == "windup" or e.state == "strike":
			await _frames(1)
	while Fight.now < e.st + e.atk.windup - 60.0:
		await _frames(1)
	pc.set_stance(e.atk.height)       # after any feint has changed the height
	pc.guard_down()
	var t0 := Fight.real_ms()
	var start_pos := e.global_position
	var taken := {}
	while Fight.real_ms() - t0 < 4500.0:
		await _frames(1)
		var t := (Fight.real_ms() - t0) / 1000.0
		@warning_ignore("unused_variable")
		var vp := get_viewport()
		var cam := p.get_parent().get_node_or_null("ParryKillCam") as Camera3D
		var body = p.get_node("Body")
		if int(t * 10) != int((t - 0.017) * 10) or t < 0.02:
			print("t=%.2f cine=%s scale=%.2f cam=%s fp=%s enemy=%s y=%.2f moved=%.2f" % [t, Fight.cinematic, Fight.time_scale,
				"cine" if cam and cam.current else "fp", body.first_person, e.state, e.y, e.global_position.distance_to(start_pos)])
		if cam and not taken.has("shoulder") and t > 0.5 and e.state != "dead":
			taken.shoulder = true
			await _shot("pk_1_shoulder")
		if e.state == "dead" and not taken.has("impact"):
			taken.impact = true
			await _shot("pk_2_impact")
		if e.state == "dead" and not taken.has("flight") and e.y > 0.8:
			taken.flight = true
			await _shot("pk_3_flight")
		if taken.has("impact") and not Fight.cinematic and not taken.has("back"):
			taken.back = true
			print("back in first person at t=%.2f" % t)
			await _shot("pk_4_back")
	await get_tree().create_timer(3.5).timeout
	var partner := get_tree().root.find_child("SparPartner", true, false) as Enemy
	print("respawned partner: ", partner != null and partner != e and partner.state != "dead", " (", partner.state if partner else "none", ")  stats finishers ", Fight.stats.finishers)
	print("PARRY_KILL_DONE")
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


@warning_ignore("shadowed_variable_base_class")
func _shot(name: String) -> void:
	if not shots:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tests/_out/%s.png" % name)
