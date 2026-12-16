extends Node
## GameData — settings + save, ported from the prototype (game.js: DEFAULTS / SCHEMA / noname_cfg3, SAVE / noname_save1).
## Registered as an autoload named "GameData", so any script can call GameData.cfg_get("parry_window").
##
## Prototype → Godot key names: camelCase → snake_case (parryWindow → parry_window).
## Dropped from the prototype: artStyle (PS2 is decided), autoFull (browser-only fullscreen hack).
## Storage: ConfigFile (INI-style text) under user://. Not .tres: loading a Resource from disk can run
## embedded scripts, so it is the wrong format for files players can edit or share.

signal cfg_changed(key: String, value: Variant)
signal save_changed

const CFG_PATH := "user://noname_cfg.cfg"
const SAVE_PATH := "user://noname_save1.cfg"
const CFG_VERSION := 1
const SAVE_VERSION := 1

## Prototype DEFAULTS, same numbers.
const DEFAULTS := {
	"parry_window": 150.0,   # ms
	"parry_grace": 40.0,     # ms
	"enemy_speed": 1.0,      # ×
	"max_attackers": 2,
	"hitstop": 1.0,          # ×
	"shake": 1.0,            # ×
	"sens": 2.2,             # prototype: yaw rad per px = sens * 0.0011
	"fov": 80.0,             # degrees, vertical (Three.js and Godot both use vertical FOV)
	"master": 0.9,           # NOT in the prototype (Dec 7): master volume
	"music": 0.7,
	"sfx": 0.9,
	"stance_mode": "flick",  # flick | wheel | pitch. No number keys (1/2/3 dropped 2026-12-01): stance comes from the mouse
	"flick_px": 50.0,        # px of vertical mouse travel per stance step
	"touch_ui": "auto",      # auto | on | off
	"touch_sens": 1.6,
	"touch_layout": "buttons", # buttons | swipe
	"parry_cancel": true,
	"timing": true,
	"stance_hud": true,
	"attack_timer": true,    # NOT in the prototype (Dec 10): radial attack timer next to each attack arrow
	"audio_tells": true,
	"soft_lock": true,
	"parry_kill": true,      # NOT in the prototype (added 2026-12-03): parrying a goon (not a boss) plays the kill cinematic
	"armor_parry": "height", # NOT in the prototype (2026-12-04): what a parry does to an armored goon (see SCHEMA)
	"gore": true,            # dismemberment + blood (the brief flags gore against the store age rating)
	"fullscreen": false,     # PC window (Dec 7)
}

## Prototype SCHEMA: drives the tuning panel. Ranges/steps/hints copied as-is.
const SCHEMA := [
	{ k = "parry_window", label = "Parry window", min = 50, max = 320, step = 5, unit = "ms", hint = "How long after pressing guard a hit still counts as a perfect deflect" },
	{ k = "parry_grace", label = "Late-parry grace", min = 0, max = 100, step = 5, unit = "ms", hint = "Hits resolve this late, so a press slightly after impact still parries" },
	{ k = "enemy_speed", label = "Enemy attack speed", min = 0.6, max = 1.6, step = 0.05, unit = "×", hint = ">1 = shorter windups (harder)" },
	{ k = "max_attackers", label = "Max simultaneous attackers", min = 1, max = 4, step = 1, unit = "", hint = "Sifu-style attack tokens for the horde" },
	{ k = "hitstop", label = "Hitstop", min = 0, max = 2.5, step = 0.1, unit = "×", hint = "Freeze frames on impacts" },
	{ k = "shake", label = "Screen shake", min = 0, max = 2, step = 0.1, unit = "×", hint = "" },
	{ k = "sens", label = "Mouse sensitivity", min = 0.4, max = 6, step = 0.1, unit = "", hint = "" },
	{ k = "fov", label = "Field of view", min = 65, max = 105, step = 1, unit = "°", hint = "" },
	{ k = "master", label = "Master volume", min = 0, max = 1, step = 0.05, unit = "", hint = "" },
	{ k = "music", label = "Music", min = 0, max = 1, step = 0.05, unit = "", hint = "" },
	{ k = "sfx", label = "SFX", min = 0, max = 1, step = 0.05, unit = "", hint = "" },
	{ k = "stance_mode", label = "Stance input", options = [["flick", "Mouse flick up/down (For Honor style)"], ["wheel", "Scroll wheel, free look"], ["pitch", "Look height: aim at head / body / legs"]] },
	{ k = "flick_px", label = "Guard flick distance", min = 16, max = 140, step = 2, unit = "px", hint = "Mouse travel per stance step. Lower = twitchier" },
	{ k = "touch_ui", label = "Touch controls", options = [["auto", "Auto (on for phones / tablets)"], ["on", "Always on"], ["off", "Off"]] },
	{ k = "touch_layout", label = "Touch layout", options = [["buttons", "Buttons (guard pad + attack buttons)"], ["swipe", "Swipe (hold = guard, swipe = attack / slip)"]] },
	{ k = "touch_sens", label = "Touch turn speed", min = 0.5, max = 4, step = 0.1, unit = "×", hint = "" },
	{ k = "parry_cancel", label = "Guard cancels punch recovery", bool = true },
	{ k = "soft_lock", label = "Duel soft-lock (camera drifts to boss)", bool = true },
	{ k = "parry_kill", label = "Third-person kill on goon finishers and the last goon's parry (not in the prototype)", bool = true },
	{ k = "armor_parry", label = "Parrying an armored goon", options = [["height", "Breaks the armor at the attack's height; a parry at a bare height kills"], ["all", "First parry knocks all armor off, the next one kills"], ["piece", "Each parry knocks one piece off; kills once no armor is left"]] },
	{ k = "gore", label = "Gore (dismemberment, blood)", bool = true },
	{ k = "fullscreen", label = "Fullscreen (PC)", bool = true },
	{ k = "timing", label = "Timing readout (ms early / late)", bool = true },
	{ k = "stance_hud", label = "Stance / threat HUD under crosshair", bool = true },
	{ k = "attack_timer", label = "Attack timer ring next to attack arrows (not in the prototype)", bool = true },
	{ k = "audio_tells", label = "Audio tell per attack height", bool = true },
]

## Prototype SAVE (noname_save1) shape. hideout_track was an untyped extra in the prototype.
const SAVE_DEFAULTS := {
	"unlocked": 1,
	"best": [],         # best rep per level index
	"done": [],         # bool per level index
	"intro_seen": false,
	"cash": 0,
	"owned": {},        # jewel id -> true
	"equip": {},        # slot -> jewel id
	"tapes": {},        # level index -> true
	"hideout_track": 0,
	"look": {},          # player look (PlayerBody.DEFAULT_LOOK shape, kit v2); empty = default. Added 2026-12-03
	"world": {},         # country id -> how many levels taken (0..7) on the world map (globe C2). Added 2026-12-05
	"taken": {},         # country id -> [level numbers taken], any order (neighbour unlocks). Added 2026-12-15
	"closet": {},        # closet item key -> "found" | "owned" (boss / goon pieces, scripts/chr/closet.gd). Added 2026-12-16
	"outfit": {},        # closet slot -> boss / goon item key worn. Added 2026-12-16
}

## Level map per country (Dec 15): taking a level opens its neighbours. L01 is always open. Cities: world_map.gd PIN_SPOTS.
##   usa         L01 Los Angeles, L02 Seattle, L03 Denver, L04 Houston, L05 Chicago, L06 New York, L07 Washington
##   india       L01 Kochi, L02 Bengaluru, L03 Hyderabad, L04 Kolkata, L05 Mumbai, L06 Jaipur, L07 Delhi
##   japan       L01 Fukuoka, L02 Hiroshima, L03 Osaka, L04 Nagoya, L05 Sendai, L06 Sapporo, L07 Tokyo
##   brazil      L01 Porto Alegre, L02 São Paulo, L03 Rio, L04 Belo Horizonte, L05 Salvador, L06 Manaus, L07 Brasília
##   europe_tbd  (France for now) L01 Marseille, L02 Lyon, L03 Bordeaux, L04 Nantes, L05 Lille, L06 Strasbourg, L07 Paris
##   africa_tbd  (Nigeria for now) L01 Lagos, L02 Benin City, L03 Port Harcourt, L04 Enugu, L05 Kano, L06 Maiduguri, L07 Abuja
##   australia   L01 Perth, L02 Adelaide, L03 Melbourne, L04 Sydney, L05 Brisbane, L06 Darwin, L07 Canberra
const LEVEL_START := { "usa": 1, "india": 1, "japan": 1, "brazil": 1, "europe_tbd": 1, "africa_tbd": 1, "australia": 1 }
const LEVEL_LINKS := {
	"usa": { 1: [2, 3], 2: [1, 3], 3: [1, 2, 4, 5], 4: [3, 5], 5: [3, 4, 6], 6: [5, 7], 7: [6] },
	"india": { 1: [2, 5], 2: [1, 3, 5], 3: [2, 4, 5], 4: [3], 5: [1, 2, 3, 6], 6: [5, 7], 7: [6] },
	"japan": { 1: [2, 3], 2: [1, 3], 3: [1, 2, 4], 4: [3, 5, 7], 5: [4, 6, 7], 6: [5], 7: [4, 5] },
	"brazil": { 1: [2], 2: [1, 3, 4], 3: [2, 4], 4: [2, 3, 5], 5: [4, 6], 6: [5, 7], 7: [4, 6] },
	"europe_tbd": { 1: [2, 3], 2: [1, 6], 3: [1, 4], 4: [3, 5], 5: [4, 6], 6: [2, 5], 7: [4, 5] },
	"africa_tbd": { 1: [2], 2: [1, 3, 4], 3: [2, 4], 4: [2, 3, 5], 5: [4, 6], 6: [5], 7: [4, 5] },
	"australia": { 1: [2], 2: [1, 3, 6], 3: [2, 4], 4: [3, 5], 5: [4, 6], 6: [2, 5], 7: [3, 4] },
}
## The finale (L07, the country's leader) opens only once every other level is taken.
const FINALE_NEEDS_ALL := true
const FINALE := 7

var cfg: Dictionary = DEFAULTS.duplicate(true)
var save: Dictionary = SAVE_DEFAULTS.duplicate(true)

var _save_dirty := false
var _save_out := SAVE_PATH           # tests (scenes under res://tests/) read the real save but write to a copy
var _save_timer: Timer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps working while the tree is paused (pause menu)
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.4  # prototype persistSoon(): 400 ms debounce
	_save_timer.timeout.connect(write_save)
	add_child(_save_timer)
	for a in OS.get_cmdline_args():
		if String(a).begins_with("res://tests/"):
			_save_out = "user://noname_save_test.cfg"
	load_cfg()
	load_save()


# ───────────── settings ─────────────

func cfg_get(key: String) -> Variant:
	assert(cfg.has(key), "Unknown setting: %s" % key)
	return cfg[key]


## Clamps/snaps numbers to the schema, writes to disk, emits cfg_changed.
func cfg_set(key: String, value: Variant) -> void:
	assert(DEFAULTS.has(key), "Unknown setting: %s" % key)
	var s := schema_for(key)
	if s.has("min") and (value is float or value is int):
		value = clampf(snappedf(float(value), float(s.step)), float(s.min), float(s.max))
		if DEFAULTS[key] is int:
			value = int(value)
	if cfg[key] == value:
		return
	cfg[key] = value
	write_cfg()
	cfg_changed.emit(key, value)


func schema_for(key: String) -> Dictionary:
	for s in SCHEMA:
		if s.k == key:
			return s
	return {}


func reset_cfg() -> void:
	cfg = DEFAULTS.duplicate(true)
	write_cfg()
	for k in cfg:
		cfg_changed.emit(k, cfg[k])


func load_cfg() -> void:
	var f := ConfigFile.new()
	if f.load(CFG_PATH) != OK:
		return  # first run: keep defaults
	for k in DEFAULTS:
		var v: Variant = f.get_value("cfg", k, DEFAULTS[k])
		if typeof(v) == typeof(DEFAULTS[k]) or (DEFAULTS[k] is float and v is int):
			cfg[k] = v


func write_cfg() -> void:
	var f := ConfigFile.new()
	f.set_value("meta", "version", CFG_VERSION)
	for k in cfg:
		f.set_value("cfg", k, cfg[k])
	var err := f.save(CFG_PATH)
	if err != OK:
		push_warning("GameData: could not write %s (%s)" % [CFG_PATH, error_string(err)])


# ───────────── save / progress ─────────────

## Call after changing GameData.save[...]; writes 400 ms later (batches bursts like cash pickups).
func save_soon() -> void:
	_save_dirty = true
	_save_timer.start()
	save_changed.emit()


func write_save() -> void:
	_save_dirty = false
	var f := ConfigFile.new()
	f.set_value("meta", "version", SAVE_VERSION)
	for k in save:
		f.set_value("save", k, save[k])
	var err := f.save(_save_out)
	if err != OK:
		push_warning("GameData: could not write %s (%s)" % [_save_out, error_string(err)])


func load_save() -> void:
	var f := ConfigFile.new()
	if f.load(SAVE_PATH) != OK:
		return
	for k in SAVE_DEFAULTS:
		var v: Variant = f.get_value("save", k, SAVE_DEFAULTS[k])
		if typeof(v) == typeof(SAVE_DEFAULTS[k]):
			save[k] = v.duplicate(true) if (v is Dictionary or v is Array) else v   # a missing key returns the const default (read-only)
	for cid in save["world"]:                         # saves from before Dec 15: n levels beaten = L01..Ln
		if not save["taken"].has(cid):
			var n := int(save["world"][cid])
			save["taken"][cid] = range(1, n + 1)


## World map progress (globe C2): how many levels of a country are taken, 0..7. 7 = the country is yours.
func beaten(country: String) -> int:
	return int(save["world"].get(country, 0))


## The level numbers taken in a country, sorted.
func taken(country: String) -> Array:
	var t: Array = save["taken"].get(country, []).duplicate()
	t.sort()
	return t


func has_taken(country: String, level: int) -> bool:
	return save["taken"].get(country, []).has(level)


## Can this level be played? START, a taken level (replay), or a neighbour of a taken one. The finale also
## needs every other level when FINALE_NEEDS_ALL. Countries without a level map: one at a time (L01, L02...).
func level_open(country: String, level: int) -> bool:
	if has_taken(country, level):
		return true
	var links: Dictionary = LEVEL_LINKS.get(country, {})
	if links.is_empty():
		return level <= beaten(country) + 1
	if level == FINALE and FINALE_NEEDS_ALL:
		for n in links:
			if int(n) != FINALE and not has_taken(country, int(n)):
				return false
		return true
	if level == int(LEVEL_START.get(country, 1)):
		return true
	for n in links.get(level, []):
		if has_taken(country, int(n)):
			return true
	return false


## The lowest-numbered level that is open and not taken yet (0 = everything is taken).
func next_level(country: String) -> int:
	for n in range(1, 8):
		if level_open(country, n) and not has_taken(country, n):
			return n
	return 0


## Records a win; never lowers progress. Returns how many levels were taken before (the map animates the new one).
func record_win(country: String, level: int) -> int:
	var old := beaten(country)
	if not has_taken(country, level):
		if not save["taken"].has(country):
			save["taken"][country] = []
		save["taken"][country].append(level)
		save["world"][country] = save["taken"][country].size()
		save_soon()
	return old


func reset_progress() -> void:
	save = SAVE_DEFAULTS.duplicate(true)
	write_save()
	save_changed.emit()


func _notification(what: int) -> void:
	# Flush a pending save when the game closes or the phone backgrounds the app.
	if (what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED) and _save_dirty:
		write_save()
