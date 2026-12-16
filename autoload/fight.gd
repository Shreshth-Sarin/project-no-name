extends Node
## Fight — the shared combat clock, screen feedback and helpers. Autoload "Fight".
## Port of game.js: `now`, frame() time scaling, hitstop(), slowmo(), shake(), FX {}, findTarget(), angTo(),
## distTo(), panFor(), callout(), readout(), the `pending` hit list and G.stats.
##
## Time: `Fight.now` is game time in ms. It stops during hitstop and slows during slow-mo, exactly like the
## prototype's `now`, and Engine.time_scale follows it so physics and animation freeze too.
## Real-time things (camera shake decay, mouse look) keep running during hitstop.

signal callout_shown(text: String, style: String)     ## big centre text: "PARRY", "GUARD BROKEN" ...
signal readout_shown(text: String, style: String)     ## timing line under the crosshair: "PARRY · 32ms early"
signal sfx(name: String, args: Array)                 ## sound hook: no audio yet (prototype SFX.* names)
signal banner_shown(title: String, sub: String)       ## black band across the screen: "SPARRING", "LEVEL 1" ...
@warning_ignore("unused_signal")
signal enemy_killed(enemy, dir: Vector3)              ## an enemy went down for good (Loot drops cash / stims)
@warning_ignore("unused_signal")
signal picked_up(text: String, color: Color)          ## loot pickup pop for the HUD: "+$24", "+ PATCH"
@warning_ignore("unused_signal")
signal tracer(from: Vector3, to: Vector3)             ## a bullet line, drawn crisp over the PS2 image for 90 ms
@warning_ignore("unused_signal")
signal screen_splat(amount: float)                    ## blood on the screen (close kills, getting shot)
@warning_ignore("unused_signal")
signal emote(who: Node3D, text: String, style: String) ## a comic pop over someone's head ("HUH?!"), see CombatHUD
@warning_ignore("unused_signal")
signal weapon_changed(id: String)                     ## the player picked up / dropped / broke a weapon ("" = fists)
@warning_ignore("unused_signal")
signal weapon_dropped(id: String, at: Vector3, ammo: int) ## a weapon falls to the floor (Loot makes it a pickup)
@warning_ignore("unused_signal")
signal damage_shown(at: Vector3, amount: float, style: String)  ## floating damage number (Dec 7): "" | "big" | "kill"
@warning_ignore("unused_signal")
signal subtitle(text: String)                         ## cutscene line (typewriter, bottom of the letterbox); "" clears

var now := 0.0                ## game time, ms
var time_scale := 1.0         ## 0 during hitstop, < 1 during slow-mo
var rdt := 0.0                ## real frame time, s (capped at 50 ms like the prototype)

# feedback values (prototype FX), read by the camera, PS2View and HUD
var trauma := 0.0
var fov_kick := 0.0
var roll := 0.0
var pitch_kick := 0.0
var flash := 0.0
var hitfx                          ## HitFX in the current scene (impact / parry flashes), or null
var hurt := 0.0

var _hitstop_until := 0.0
var _slow_until := 0.0
var _slow_start := 0.0
var _slow_scale := 1.0
var _slow_active := false
var _last_real := 0.0

## Set by the arena / level: the player (FPPlayer) and its PlayerCombat, and every live enemy.
var player: Node3D
var combat: Node
var enemies: Array = []
## Hits waiting for the late-parry grace window to pass (prototype `pending`): { e, a, at }.
var pending: Array = []
var stats := {}
var mode := "practice"        ## "practice" = no damage to the player (Spar)
## A cinematic is playing (ParryKill): player input is ignored, the HUD shows letterbox bars only.
var cinematic := false
## Extra time scale a cinematic sets (slow motion it controls itself, on top of hitstop / slowmo()).
var cine_scale := 1.0
var cine_target                    ## the enemy a cutaway is about; everyone else holds still while Fight.cinematic (Dec 7)
var spawns_left := 0               ## enemies still to come in the current wave (level sets it; "last goon" = 0 and nobody else up)
## Arena walls and props as XZ rectangles (Rect2: x→world x, y→world z), for enemies, which move without physics
## (prototype colliders + collide()). The level fills this; the player uses real StaticBody3D walls.
var boxes: Array[Rect2] = []
## Height band of each box (x = bottom, y = top, world metres), same order as boxes (Dec 11, multi-storey levels).
## Empty = no bands (Spar, hideout): every box counts, like the prototype. With bands, a box only blocks a body
## whose feet are below its top - 0.35 and above its bottom - 1.8 (kerbs and upper storeys don't block).
var box_y: PackedVector2Array = PackedVector2Array()
## The level's floor query (level_alley.gd): fn(x, z, ref_y) -> floor height under (x, z) near ref_y.
## Not set = flat floor at 0 (Spar, hideout).
var ground_fn := Callable()
## Breakable props (Breakable nodes) that the player's punches hit like enemies.
var breakables: Array = []
## The level's HordeDirector (attack tokens) or null (Spar, hideout).
var horde: Node = null
## The level's GoreFX (blood, sparks, splats) or null.
var gore: Node = null
## Most gunners aiming at you at once (prototype level maxGuns; L1 1).
var max_guns := 1
## Environment kill volumes: { aabb: AABB, kind: "fan", name } (level fills it). Thrown goons die in them.
var hazards: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100           # tick the clock before everything else
	_last_real = real_ms()
	new_stats()


func real_ms() -> float:
	return Time.get_ticks_usec() / 1000.0


## Combo counter (Dec 8): +1 for every hit you land (punch, weapon, bullet, throw, wall splat, finisher) and every
## parry. Getting hit breaks it; so does 3.5 s without adding to it (prototype chain timeout, G.multT 3500).
const COMBO_TIMEOUT := 3500.0
var combo := 0
var combo_t := -1e9                  ## Fight.now of the last increment
var combo_last := ""                 ## what the last increment was: "HIT" | "PARRY" | "KILL" ...


func combo_add(why := "HIT") -> void:
	if now - combo_t > COMBO_TIMEOUT:
		combo = 0
	combo += 1
	combo_t = now
	combo_last = why
	if stats.has("max_combo"):
		stats.max_combo = maxi(int(stats.max_combo), combo)


func combo_break() -> void:
	combo = 0
	combo_t = -1e9


func new_stats() -> void:
	combo_break()
	stats = { parries = 0, blocks = 0, hits = 0, slips = 0, offsets = [], early = [], wrong_height = 0, no_guard = 0,
			finishers = 0, kills = 0, throws = 0, splats = 0, dodges = 0, bullet_hits = 0, shots_fired = 0, cash = 0,
			stims = 0, deaths = 0, max_combo = 0 }


# ───────────── time ─────────────

func hitstop(ms: float) -> void:
	_hitstop_until = maxf(_hitstop_until, real_ms() + ms * float(GameData.cfg_get("hitstop")))


func slowmo(scale: float, ms: float) -> void:
	_slow_scale = scale
	_slow_start = real_ms()
	_slow_until = real_ms() + ms
	_slow_active = true


func shake(amount: float) -> void:
	trauma = minf(1.0, trauma + amount * float(GameData.cfg_get("shake")))


func glitch(amount: float) -> void:
	var v := get_tree().get_first_node_in_group(&"ps2_view")
	if v:
		v.fx_glitch(amount)


func _process(_delta: float) -> void:
	var rn := real_ms()
	rdt = minf(50.0, rn - _last_real) / 1000.0
	_last_real = rn
	if get_tree().paused:                 # pause menu: the fight clock stops, nothing decays
		time_scale = 0.0
		return
	var ts := 1.0
	if rn < _hitstop_until:
		ts = 0.0
	elif rn < _slow_until:
		var k := (rn - _slow_start) / (_slow_until - _slow_start)
		ts = lerpf(_slow_scale, 1.0, k * k * k)
	elif _slow_active:
		_slow_active = false
	ts *= cine_scale
	time_scale = ts
	Engine.time_scale = maxf(ts, 0.0001)    # 0 exactly would stall some timers
	now += rdt * 1000.0 * ts
	# prototype updateCamera(): feedback decays in real time
	trauma = maxf(0.0, trauma - rdt * 1.7)
	fov_kick = damp(fov_kick, 0.0, 7.0, rdt)
	roll = damp(roll, 0.0, 6.0, rdt)
	pitch_kick = damp(pitch_kick, 0.0, 8.0, rdt)
	flash = damp(flash, 0.0, 9.0, rdt)
	hurt = damp(hurt, 0.0, 3.0, rdt)
	_update_pending()


# ───────────── helpers (prototype utils) ─────────────

func damp(a: float, b: float, k: float, dt: float) -> float:
	return lerpf(a, b, 1.0 - exp(-k * dt))


func wrap_angle(a: float) -> float:
	return wrapf(a, -PI, PI)


## Floor height under (x, z) for a body standing at ref (enemies, loot): 0 on flat levels. Steps up to 0.6 m are
## taken (stairs, the stage deck); anything higher is a wall and returns ref. Drops of any height are returned.
func ground_at(x: float, z: float, ref: float) -> float:
	if not ground_fn.is_valid():
		return 0.0
	return ground_fn.call(x, z, ref)


## Prototype collide() / pushOut(): push a circle of radius r out of every box (closest-point test).
## foot: the body's floor height; boxes outside its height band are ignored (see box_y). NAN = every box.
func collide(pos: Vector3, r: float, foot := NAN) -> Vector3:
	var banded := not is_nan(foot) and box_y.size() == boxes.size()
	for bi in boxes.size():
		var b := boxes[bi]
		if banded:
			var by := box_y[bi]
			if by.y < foot + 0.35 or by.x > foot + 1.8:
				continue
		var cx := clampf(pos.x, b.position.x, b.end.x)
		var cz := clampf(pos.z, b.position.y, b.end.y)
		var dx := pos.x - cx
		var dz := pos.z - cz
		var d2 := dx * dx + dz * dz
		if d2 >= r * r:
			continue
		if d2 > 1e-8:
			var d := sqrt(d2)
			pos.x += dx / d * (r - d)
			pos.z += dz / d * (r - d)
			continue
		var l := pos.x - b.position.x
		var rr := b.end.x - pos.x
		var t := pos.z - b.position.y
		var bb := b.end.y - pos.z
		var m := minf(minf(l, rr), minf(t, bb))
		if m == l: pos.x = b.position.x - r
		elif m == rr: pos.x = b.end.x + r
		elif m == t: pos.z = b.position.y - r
		else: pos.z = b.end.y + r
	return pos


func player_yaw() -> float:
	return player.yaw if player else 0.0


## Prototype angTo(e): angle from the player's facing to the enemy (0 = straight ahead, + = to the left).
func ang_to(e: Node3D) -> float:
	var p := player.global_position
	return wrap_angle(atan2(-(e.global_position.x - p.x), -(e.global_position.z - p.z)) - player_yaw())


func dist_to(e: Node3D) -> float:
	var d := e.global_position - player.global_position
	return Vector2(d.x, d.z).length()


func pan_for(e: Node3D) -> float:
	return clampf(-ang_to(e) / 1.3, -1.0, 1.0) * 0.85


func hittable(e) -> bool:
	return is_instance_valid(e) and e.inside and not (e.state in ["dead", "thrown", "grabbed", "enter", "cs"])


## Prototype findTarget(range, arc, filter).
func find_target(range_m: float, arc: float, filter := Callable()) -> Node3D:
	var best: Node3D = null
	var bs := 1e9
	for e in enemies:
		if not hittable(e) or (filter.is_valid() and not filter.call(e)):
			continue
		var d := dist_to(e)
		var a := absf(ang_to(e))
		if d > range_m + 0.3 * e.scale_f or a > arc:
			continue
		var s := d + a * 1.6
		if s < bs:
			bs = s
			best = e
	return best


func nearest_enemy(range_m: float) -> Node3D:
	var best: Node3D = null
	var bd := range_m
	for e in enemies:
		if not hittable(e):
			continue
		var d := dist_to(e)
		if d < bd:
			bd = d
			best = e
	return best


## Blood / sparks helpers that do nothing when there is no GoreFX in the scene.
func burst(pos: Vector3, dir: Vector3, n: int, spd: float) -> void:
	if gore: gore.burst(pos, dir, n, spd)


## Hit flash (HitFX): kind "light" | "heavy" | "blade" | "blunt" | "block". Safe to call with no HitFX in the scene.
func impact(pos: Vector3, dir: Vector3, kind := "light") -> void:
	if hitfx and is_instance_valid(hitfx):
		hitfx.impact(pos, dir, kind)


func parry_fx(pos: Vector3, big := false) -> void:
	if hitfx and is_instance_valid(hitfx):
		hitfx.parry(pos, big)


## Where an enemy's attack meets your guard: in front of your eyes, at the attack's height (prototype contactPoint).
func contact_point(height: int) -> Vector3:
	if player == null or not is_instance_valid(player):
		return Vector3.ZERO
	var cam: Camera3D = player.camera
	var f := -cam.global_basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	return Vector3(cam.global_position.x, player.global_position.y, cam.global_position.z) + f * 0.62 + Vector3.UP * [1.55, 1.25, 0.95][clampi(height, 0, 2)]


func sparks(pos: Vector3, color: Color, n: int, spd := 3.0, grav := 9.0) -> void:
	if gore: gore.sparks(pos, color, n, spd, grav)


func aimers() -> int:
	var n := 0
	for e in enemies:
		if is_instance_valid(e) and e.state == "aim":
			n += 1
	return n


func callout(text: String, style := "") -> void:
	callout_shown.emit(text, style)


func banner(title: String, sub: String) -> void:
	banner_shown.emit(title, sub)


func readout(text: String, style := "") -> void:
	if GameData.cfg_get("timing"):
		readout_shown.emit(text, style)


@warning_ignore("shadowed_variable_base_class")
func play(name: String, args: Array = []) -> void:
	sfx.emit(name, args)


func fmt_off(o: float) -> String:
	return "dead on" if absf(o) < 12.0 else "%dms %s" % [roundi(absf(o)), "early" if o < 0.0 else "late"]


# ───────────── enemy hits waiting for the grace window (prototype updatePending) ─────────────

func drop_pending(e) -> void:
	for i in range(pending.size() - 1, -1, -1):
		if pending[i].e == e:
			pending.remove_at(i)


func _update_pending() -> void:
	if combat == null:
		return
	for i in range(pending.size() - 1, -1, -1):
		var p: Dictionary = pending[i]
		if not is_instance_valid(p.e) or p.e.state in ["dead", "grabbed", "thrown"] or p.get("void", false):
			pending.remove_at(i)              # void: cancelled by the mercy window after a hit (PlayerCombat._on_hit)
			continue
		if now < p.at:
			continue
		pending.remove_at(i)
		combat.resolve_pending(p.e, p.a)
