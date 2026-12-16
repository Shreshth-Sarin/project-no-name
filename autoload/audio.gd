extends Node
## Audio — every sound in the game. Autoload "Audio". Port of the prototype's audio (game.js SFX, duck(), musicLP(),
## the boom-bap `music` engine and its intensity), built to be extended without code:
##
##   SFX     Game code fires named events: Fight.play("hit", [heavy, pan]). Each name is a SfxEvent resource in
##           data/audio/sfx/<name>.tres (streams, variants, pitch spread, voices, pan argument...). Missing names are
##           reported once and ignored. New sound = new .tres; your own files = drag them into a .tres.
##   MUSIC   A MusicTrack resource (data/audio/music/<id>.tres): one loop per intensity level + the boss drop.
##           music_play(track) starts it; the intensity follows the fight on its own (prototype heat: hits, parries,
##           kills and how many goons are up raise it, it cools down over time); music_boss_drop() /
##           music_end_boss() switch to the boss loop and back.
##   BUSES   Master → Music (low-pass for slow-mo / death / pause), SFX, UI. Volumes = settings master / music / sfx.
##           The layout is res://default_bus_layout.tres (editor: Audio tab at the bottom); missing buses are added.
##
## The sounds shipped now are the prototype's synth, rendered offline by tools/audio/render_sfx.py and
## render_music.py (same code, numpy). Re-run them to tweak; your own files can replace any of them.
## Godot notes: AudioStreamPlayer = Unity AudioSource; a bus = an AudioMixer group; AudioStreamPlayer2D is used for
## SFX only so they can be panned (placed left / right of the screen centre).
##
## Dec 16 (start-up hitch): music_play() used to start every intensity loop at 0 dB in the same frame that loaded the
## scene. Their real volumes were only set in the next _process, so all the loops blared together through the long
## loading frame(s) - the big glitch at game start (and a smaller one on every scene change). Now a new track's
## players start silent, wait until the game has drawn a frame and the frame time has settled (SETTLE_*), and then
## fade in (fade_in seconds).

const SFX_DIR := "res://data/audio/sfx/"
const VOICE_POOL := 24
const DEFAULT_LP := 20000.0
const FADE_IN_S := 1.2           ## default music fade-in after a track starts (s)
const SETTLE_FRAMES := 3         ## frames in a row that must be quicker than SETTLE_MS before the music starts
const SETTLE_MS := 50.0
const SETTLE_MAX_MS := 2500.0    ## start anyway after this long
const SILENT_DB := -80.0

var events := {}                 ## name -> SfxEvent
var heat := 0.0                  ## prototype G.heat (0..5)
var auto_intensity := true       ## music intensity follows the fight (off: set_intensity() decides)

var _voices: Array[AudioStreamPlayer2D] = []
var _busy := {}                  ## name -> Array of playing voices
var _last_play := {}             ## name -> real ms
var _warned := {}

var track: MusicTrack
var _layers: Array[AudioStreamPlayer] = []
var _boss: AudioStreamPlayer
var _level := 0                  ## intensity layer playing
var _target := 0.0
var _in_boss := false
var _fade := {}                  ## player -> [from_lin, to_lin, t0, secs]
var _music_gain := 1.0           ## master fade for the whole track (0..1)
var _duck := 1.0
var _duck_t0 := -1e9
var _duck_amt := 1.0
var _duck_ms := 0.0
var _lp_target := DEFAULT_LP
var _lp_hold_until := -1e9
var _lp := DEFAULT_LP
var _lp_fx: AudioEffectLowPassFilter
var _start_token := 0            ## the pending start of the current track (music_play / music_stop cancel older ones)
var _gain_fade := []             ## [from, to, t0_ms, secs] for _music_gain, or []
var _started := false            ## the current track's loops are playing


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	_load_events()
	for i in VOICE_POOL:
		var v := AudioStreamPlayer2D.new()
		v.max_distance = 1e6
		v.attenuation = 0.0
		v.panning_strength = 1.0
		add_child(v)
		_voices.append(v)
	Fight.sfx.connect(play)
	GameData.cfg_changed.connect(func(_k, _v): _apply_volumes())
	_apply_volumes()


# ───────────── setup ─────────────

func _ensure_buses() -> void:
	for b in ["Music", "SFX", "UI"]:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
	var mi := AudioServer.get_bus_index("Music")
	for e in AudioServer.get_bus_effect_count(mi):
		if AudioServer.get_bus_effect(mi, e) is AudioEffectLowPassFilter:
			_lp_fx = AudioServer.get_bus_effect(mi, e)
	if _lp_fx == null:
		_lp_fx = AudioEffectLowPassFilter.new()
		AudioServer.add_bus_effect(mi, _lp_fx)
	_lp_fx.cutoff_hz = DEFAULT_LP


func _load_events() -> void:
	var files: PackedStringArray = ResourceLoader.list_directory(SFX_DIR)
	for f in files:
		var fn := f.trim_suffix(".remap")
		if not fn.ends_with(".tres") and not fn.ends_with(".res"):
			continue
		var ev := load(SFX_DIR + fn) as SfxEvent
		if ev:
			events[fn.get_basename()] = ev


func _apply_volumes() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, float(GameData.cfg_get("master")))))
	var sfx := linear_to_db(maxf(0.0001, float(GameData.cfg_get("sfx"))))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), sfx)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("UI"), sfx)


# ───────────── SFX ─────────────

## Play a named event (also what Fight.play() reaches through the Fight.sfx signal).
@warning_ignore("shadowed_variable_base_class")
func play(name: String, args: Array = []) -> void:
	var ev: SfxEvent = events.get(name)
	if ev == null:
		if not _warned.has(name):
			_warned[name] = true
			push_warning("Audio: no sound event '%s' (add %s%s.tres)" % [name, SFX_DIR, name])
		return
	if ev.requires_setting != "" and not GameData.cfg_get(ev.requires_setting):
		return
	var now := Fight.real_ms()
	if ev.cooldown_ms > 0.0 and now - float(_last_play.get(name, -1e9)) < ev.cooldown_ms:
		return
	_last_play[name] = now
	var stream := ev.pick(args)
	if stream == null:
		return
	var busy: Array = _busy.get(name, [])
	@warning_ignore("confusable_local_declaration")
	busy = busy.filter(func(v): return v.playing)
	if busy.size() >= ev.max_voices:
		busy.pop_front().stop()
	var v := _free_voice()
	v.stream = stream
	v.bus = ev.bus
	v.volume_db = ev.volume_db
	var pitch := 1.0 + randf_range(-ev.pitch_spread, ev.pitch_spread)
	if ev.pitch_arg >= 0 and ev.pitch_arg < args.size():
		pitch += minf(float(args[ev.pitch_arg]) - 1.0, float(ev.pitch_cap)) * ev.pitch_per_unit
	v.pitch_scale = maxf(0.05, pitch)
	var pan := 0.0
	if ev.pan_arg >= 0 and ev.pan_arg < args.size():
		pan = clampf(float(args[ev.pan_arg]), -1.0, 1.0)
	var vs := get_viewport().get_visible_rect().size
	v.position = Vector2(vs.x * 0.5 + pan * vs.x * 0.5, vs.y * 0.5)
	v.play()
	busy.append(v)
	_busy[name] = busy
	if ev.music_duck > 0.0:
		duck(ev.music_duck, ev.music_duck_ms)
	if ev.heat > 0.0:
		add_heat(ev.heat)


func _free_voice() -> AudioStreamPlayer2D:
	for v in _voices:
		if not v.playing:
			return v
	var oldest := _voices[0]                    # all busy: steal the one that has played longest
	for v in _voices:
		if v.get_playback_position() > oldest.get_playback_position():
			oldest = v
	oldest.stop()
	return oldest


func add_heat(a: float) -> void:
	heat = minf(5.0, heat + a)


# ───────────── music ─────────────

## Start a track (MusicTrack or a path to one). Same track already playing: nothing changes.
## The loops start once the game has drawn a frame and runs smoothly again, then fade in over fade_in seconds.
func music_play(t, intensity := 0, fade_in := FADE_IN_S) -> void:
	if t is String:
		t = load(t)
	if t == null or t == track:
		return
	music_stop(0.0)
	track = t
	_music_gain = 0.0
	_gain_fade = []
	_started = false
	_in_boss = false
	for s in track.layers:
		var p := AudioStreamPlayer.new()
		p.stream = _looping(s)
		p.bus = &"Music"
		p.volume_db = SILENT_DB
		add_child(p)
		_layers.append(p)
	_boss = AudioStreamPlayer.new()
	_boss.bus = &"Music"
	_boss.volume_db = SILENT_DB
	if track.boss:
		_boss.stream = _looping(track.boss)
	add_child(_boss)
	_level = clampi(intensity, 0, maxi(0, _layers.size() - 1))
	_target = _level
	for i in _layers.size():
		_set_lin(_layers[i], 1.0 if i == _level else 0.0)
	_start_token += 1
	_start_when_settled(_start_token, fade_in)


## Waits for a drawn frame and SETTLE_FRAMES quick frames in a row (scene loads and shader compiles are over), then
## starts the loops together and fades the track in.
func _start_when_settled(token: int, fade_in: float) -> void:
	await RenderingServer.frame_post_draw
	var t0 := Time.get_ticks_msec()
	var last := t0
	var good := 0
	while good < SETTLE_FRAMES and Time.get_ticks_msec() - t0 < SETTLE_MAX_MS:
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		good = good + 1 if now - last < SETTLE_MS else 0
		last = now
	if token != _start_token or track == null:
		return
	for p in _layers:
		p.play()
	_started = true
	_gain_fade = [0.0, 1.0, Fight.real_ms(), maxf(fade_in, 0.01)]


func music_stop(fade_s := 0.6) -> void:
	if track == null:
		return
	var old: Array = _layers.duplicate()
	old.append(_boss)
	_start_token += 1                              # a start still waiting for the frame rate is cancelled
	_started = false
	track = null
	_layers.clear()
	_boss = null
	_in_boss = false
	for p: AudioStreamPlayer in old:
		if p == null:
			continue
		if fade_s <= 0.0:
			p.queue_free()
		else:
			_fade_to(p, 0.0, fade_s)
			get_tree().create_timer(fade_s + 0.05, true, false, true).timeout.connect(p.queue_free)


## Boss fight: the boss loop starts now (not on the bar), with a crash on the one (prototype music.bossDrop()).
func music_boss_drop() -> void:
	if track == null or _boss == null or _boss.stream == null or _in_boss or not _started:
		return
	_in_boss = true
	for p in _layers:
		_fade_to(p, 0.0, 0.08)
	_set_lin(_boss, 1.0)
	_boss.play()
	play("crash", [0.3])


## The boss is down: back to the level's loops, calm (prototype: wantBoss = false, target 1).
func music_end_boss() -> void:
	if not _in_boss:
		return
	_in_boss = false
	_fade_to(_boss, 0.0, 1.5)
	_level = 1 if _layers.size() > 1 else 0
	_target = _level
	_fade_to(_layers[_level], 1.0, 1.5)


func set_intensity(v: float) -> void:
	_target = v


## Music dips to amt (0..1) and comes back over ms (prototype duck()).
func duck(amt: float, ms: float) -> void:
	_duck_amt = amt
	_duck_ms = maxf(ms, 1.0)
	_duck_t0 = Fight.real_ms()


## Low-pass the music to freq Hz (prototype musicLP()); holds for hold_ms, then slow-mo / pause rules take over.
func music_lowpass(freq: float, _tc := 0.08, hold_ms := 1500.0) -> void:
	_lp_target = freq
	_lp_hold_until = Fight.real_ms() + hold_ms


func _looping(s: AudioStream) -> AudioStream:
	if s == null:
		return null
	if "loop" in s:
		s.loop = true
	return s


func _set_lin(p: AudioStreamPlayer, lin: float) -> void:
	_fade.erase(p)
	p.set_meta(&"lin", lin)


func _fade_to(p: AudioStreamPlayer, lin: float, secs: float) -> void:
	if p == null:
		return
	_fade[p] = [float(p.get_meta(&"lin", 0.0)), lin, Fight.real_ms(), maxf(secs, 0.001)]


func _process(_delta: float) -> void:
	var rn := Fight.real_ms()
	var paused := get_tree().paused
	if not paused:
		heat = maxf(0.0, heat - Fight.rdt * 0.35)
	# intensity from the fight (prototype frame(): music.target)
	if auto_intensity and track and not _in_boss and not paused:
		var c = Fight.combat
		if c == null or Fight.player == null:
			_target = 0.0
		elif c.dead:
			_target = 0.0
		elif Fight.mode == "practice":
			_target = 1.5 + minf(1.5, heat)
		else:
			var alive := 0
			for e in Fight.enemies:
				if is_instance_valid(e) and not (e.state in ["dead", "cs"]) and e.inside and not e.is_boss:
					alive += 1
			_target = 1.0 + minf(1.5, alive * 0.35) + minf(2.0, heat * 0.7)
	# layer changes on the beat: up on the next beat, down on the next bar (prototype play(): s % 4 / s == 0)
	if track and not _in_boss and _layers.size() > 0:
		var want := clampi(roundi(_target), 0, _layers.size() - 1)
		if want != _level:
			var beat := 60.0 / maxf(track.bpm, 1.0)
			var pos := _layers[0].get_playback_position()
			var unit := beat if want > _level else beat * 4.0
			var frac := fposmod(pos, unit)
			if frac < 0.06 or unit - frac < 0.02:
				_fade_to(_layers[_level], 0.0, 0.35)
				_level = want
				_fade_to(_layers[_level], 1.0, 0.12)
	# fades
	for p in _fade.keys():
		if not is_instance_valid(p):
			_fade.erase(p)
			continue
		var f: Array = _fade[p]
		var k := clampf((rn - float(f[2])) / (float(f[3]) * 1000.0), 0.0, 1.0)
		p.set_meta(&"lin", lerpf(f[0], f[1], k))
		if k >= 1.0:
			_fade.erase(p)
	# track fade-in (Dec 16)
	if not _gain_fade.is_empty():
		var gk := clampf((rn - float(_gain_fade[2])) / (float(_gain_fade[3]) * 1000.0), 0.0, 1.0)
		_music_gain = lerpf(_gain_fade[0], _gain_fade[1], gk * gk * (3.0 - 2.0 * gk))
		if gk >= 1.0:
			_gain_fade = []
	# duck
	var dk := (rn - _duck_t0) / maxf(_duck_ms, 1.0)
	_duck = 1.0 if dk >= 1.0 else lerpf(_duck_amt, 1.0, clampf(dk, 0.0, 1.0))
	var base := float(GameData.cfg_get("music")) * 0.8 * _music_gain * _duck
	var tv: float = track.volume_db if track else 0.0
	for p in _layers + ([_boss] if _boss else []):
		if is_instance_valid(p):
			p.volume_db = linear_to_db(maxf(0.00001, float(p.get_meta(&"lin", 0.0)) * base)) + tv
	# low-pass: explicit (death) > pause > slow-mo > open (prototype slowmo(): 650 Hz under 0.4, else 1400)
	var lp := DEFAULT_LP
	if rn < _lp_hold_until:
		lp = _lp_target
	elif paused:
		lp = 900.0
	elif Fight.time_scale < 0.999 and Fight.time_scale > 0.0:
		lp = 650.0 if Fight.time_scale < 0.4 else 1400.0
	_lp = lerpf(_lp, lp, 1.0 - exp(-Fight.rdt * 14.0)) if lp < _lp else lerpf(_lp, lp, 1.0 - exp(-Fight.rdt * 5.0))
	if _lp_fx:
		_lp_fx.cutoff_hz = clampf(_lp, 80.0, DEFAULT_LP)
