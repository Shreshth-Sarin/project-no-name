class_name HideoutMenu
extends CanvasLayer
## The hideout's menus (prototype renderHideout()). The tree pauses while one is open; Esc or LEAVE closes it.
##
## Dec 16: three separate menus instead of one menu with JEWELRY / TAPES tabs, each opened at its own spot:
##   shop    the shop counter: buy jewelry with the cash from fights and wear it (each worn piece = +4 % rep, "drip").
##   closet  the clothes rack and the mirror: the player kit's clothes plus the boss and goon pieces that turned up
##           after your runs (scripts/chr/closet.gd). Found pieces are bought here, then worn like the rest.
##   tapes   the radio / TV corner (the boombox): the tapes you found, one per level. Nothing else lives there.
## Shop and closet show a character portrait on the left (its own little 3D world in a SubViewport: the player kit,
## lit like a shop window, drag to turn it). Picking an item tries it on the portrait first (the camera moves in on
## that slot), then you confirm.
## Dec 16: the list keeps its scroll position when you click something (it used to rebuild and jump to the top).

signal closed

## Prototype JEWELRY (same ids as the player kit's jewelry pieces).
const JEWELRY := [
	{ id = "gold_chain", slot = "neck", name = "Gold rope chain", price = 400 },
	{ id = "cuban", slot = "neck", name = "Cuban link", price = 900 },
	{ id = "diamond_chain", slot = "neck", name = "Diamond chain", price = 2500 },
	{ id = "gold_watch", slot = "wristL", name = "Gold watch", price = 600 },
	{ id = "iced_watch", slot = "wristL", name = "Iced-out watch", price = 3000 },
	{ id = "gold_bracelet", slot = "wristR", name = "Gold bracelet", price = 250 },
	{ id = "tennis", slot = "wristR", name = "Diamond tennis bracelet", price = 1200 },
	{ id = "gold_rings", slot = "rings", name = "Gold rings", price = 150 },
	{ id = "diamond_rings", slot = "rings", name = "Diamond rings", price = 900 },
	{ id = "shades", slot = "face", name = "Black shades", price = 150 },
	{ id = "aviators", slot = "face", name = "Gold aviators", price = 500 },
	{ id = "durag", slot = "head", name = "Durag", price = 80 },
	{ id = "cap", slot = "head", name = "Fitted cap", price = 120 },
]
const SLOTS := [["neck", "NECK"], ["wristL", "LEFT WRIST"], ["wristR", "RIGHT WRIST"], ["rings", "RINGS"], ["face", "FACE"], ["head", "HEAD"]]
## Tapes: hideout_track index -> [title, MusicTrack]. Index 0 is always yours.
const TAPES := [
	["Fire Escape Keys", "res://data/audio/music/fire_escape_keys.tres"],
	["Gully Rhodes (Skid Row)", "res://data/audio/music/gully_rhodes.tres"],
	["Corner Soul", "res://data/audio/music/corner_soul.tres"],
]
const KIT := "res://art/chr/NN_chr_player_v2_kit.glb"
## Portrait camera per slot: [position, look-at, fov]. The kit stands at the origin facing +Z, 1.87 m tall.
const SHOTS := {
	full = [Vector3(0.0, 1.0, 3.3), Vector3(0.0, 0.93, 0.0), 34.0],
	head = [Vector3(0.0, 1.72, 1.25), Vector3(0.0, 1.62, 0.0), 34.0],
	neck = [Vector3(0.0, 1.5, 1.15), Vector3(0.0, 1.38, 0.0), 34.0],
	hands = [Vector3(0.0, 1.05, 2.45), Vector3(0.0, 0.95, 0.0), 36.0],
}
## Which shot a slot gets (shop jewelry slots and closet slots).
const SLOT_SHOT := { neck = "neck", face = "head", head = "head", wristL = "hands", wristR = "hands", rings = "hands",
		hair = "head", mouth = "head", ear = "head", pin = "neck", hands = "hands", arms = "hands" }
const TITLES := { shop = "THE STASH", closet = "THE CLOSET", tapes = "TAPE DECK" }
const HINTS := {
	shop = "Jewelry. Every piece you wear: +4 % rep.",
	closet = "What you wear. Bosses and goons leave theirs behind: it turns up here after the run.",
	tapes = "One tape is hidden in every level. Pick what plays in the hideout.",
}

var body                      ## PlayerBody in the hideout, re-dressed after a change
var extra_bodies: Array = []  ## more things to re-dress (the MirrorDouble): anything with redress()
var mode := "shop"            ## "shop" | "closet" | "tapes"
var _root: Control
var _cash: Label
var _scroll: ScrollContainer
var _list: VBoxContainer
var _detail_slot: Control     ## where the confirm bar goes
var _cap: Label
var _sel := {}                ## the item being tried on ({} = none): a JEWELRY entry (shop) or a Closet item (closet)
var _scroll_mem := {}         ## mode -> scroll position, kept while the hideout is loaded
var _portrait: PlayerBody
var _pivot: Node3D
var _pcam: Camera3D
var _yaw := 0.0
var _yaw_v := 0.0
var _dragging := false
var _shot := "full"
var _shot_k := 1.0
var _shot_from := []


func _init() -> void:
	layer = 41
	process_mode = Node.PROCESS_MODE_ALWAYS


## which: "shop" | "closet" | "tapes" ("jewelry" = "shop", the old name).
func open(which := "shop") -> void:
	mode = "shop" if which == "jewelry" else which
	_sel = {}
	_shot = "full"
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()


func close() -> void:
	if _root:
		if _scroll:
			_scroll_mem[mode] = _scroll.scroll_vertical
		_root.queue_free()
		_root = null
		_portrait = null
		_pcam = null
		_cap = null
		_scroll = null
		_list = null
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit()


func is_open() -> bool:
	return _root != null


# ───────────── layout ─────────────

## Builds the frame once per open; _refresh() only swaps the list rows and the confirm bar, so the scroll stays put.
func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_root.add_child(UIKit.shade())
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(cc)
	var tapes := mode == "tapes"
	var p := UIKit.panel(Vector2(640, 460) if tapes else Vector2(1060, 600))
	cc.add_child(p)
	var row := UIKit.hbox(22)
	p.add_child(row)
	if not tapes:
		row.add_child(_build_portrait())
	var v := UIKit.vbox(10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	var head := UIKit.hbox()
	head.add_child(UIKit.label(TITLES.get(mode, "THE HIDEOUT"), 34, UIKit.PAPER, 6))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_cash = UIKit.label("", 16, UIKit.GOOD)
	head.add_child(_cash)
	v.add_child(head)
	var hint := UIKit.label(HINTS.get(mode, ""), 13, UIKit.DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size.y = 300 if tapes else 330
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_scroll)
	_list = UIKit.vbox(4)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_detail_slot = UIKit.vbox(0)
	v.add_child(_detail_slot)
	var foot := UIKit.hbox()
	foot.add_child(UIKit.button("LEAVE  (Esc)", close, 16))
	if not tapes:
		foot.add_child(UIKit.button("+$1,000 (PLAYTEST)", func():
			GameData.save["cash"] = int(GameData.save.get("cash", 0)) + 1000
			GameData.save_soon()
			Fight.play("cash")
			_refresh(), 14, UIKit.DIM))
	v.add_child(foot)
	_refresh()
	_restore_scroll(int(_scroll_mem.get(mode, 0)))


## Rebuilds the rows and the confirm bar in place. The ScrollContainer stays, and its position is put back.
func _refresh() -> void:
	if _list == null:
		return
	var keep := _scroll.scroll_vertical
	for c in _list.get_children():
		_list.remove_child(c)                       # out of the layout now (the button being clicked is one of them)
		c.queue_free()
	for c in _detail_slot.get_children():
		_detail_slot.remove_child(c)
		c.queue_free()
	var cash := int(GameData.save.get("cash", 0))
	_cash.text = "$%s · DRIP +%d%% REP" % [_thousands(cash), roundi(drip_bonus() * 100.0)]
	match mode:
		"shop":
			_jewelry(_list)
			_detail_slot.add_child(_shop_detail(cash))
		"closet":
			_closet(_list)
			_detail_slot.add_child(_closet_detail(cash))
		_:
			_tapes(_list)
	if _cap:
		_cap.text = _portrait_caption()
	_dress_portrait()
	_restore_scroll(keep)


## Put the scroll back once the new rows are laid out (the container sorts them at the end of the frame).
func _restore_scroll(v: int) -> void:
	if _scroll == null:
		return
	_scroll.scroll_vertical = v
	var sc := _scroll
	await get_tree().process_frame
	if is_instance_valid(sc):
		sc.scroll_vertical = v


## The left column: a SubViewport with its own 3D world (Godot's way to show a 3D model inside UI; Unity: a render
## texture + a second camera, Unreal: a scene capture).
func _build_portrait() -> Control:
	var col := UIKit.vbox(6)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(330, 520)
	svc.mouse_filter = Control.MOUSE_FILTER_STOP
	svc.gui_input.connect(_portrait_input)
	col.add_child(svc)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.msaa_3d = Viewport.MSAA_2X
	sv.audio_listener_enable_3d = false
	svc.add_child(sv)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.06, 0.045, 0.055)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.33, 0.36)
	env.ambient_light_energy = 0.9
	var we := WorldEnvironment.new()
	we.environment = env
	sv.add_child(we)
	var key := DirectionalLight3D.new()                  # warm key from the upper left (the hideout bulb)
	key.light_color = Color("#ffd9a0")
	key.light_energy = 1.25
	key.rotation = Vector3(deg_to_rad(-32.0), deg_to_rad(-35.0), 0.0)
	sv.add_child(key)
	var rim := OmniLight3D.new()                          # cool rim from behind so the silhouette reads
	rim.light_color = Color("#4cc9f0")
	rim.light_energy = 2.2
	rim.omni_range = 4.0
	rim.position = Vector3(0.9, 1.9, -1.3)
	sv.add_child(rim)
	var floor_mesh := MeshInstance3D.new()                # a dark round floor spot
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.75
	cyl.bottom_radius = 0.75
	cyl.height = 0.02
	floor_mesh.mesh = cyl
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.13, 0.1, 0.11)
	floor_mesh.material_override = fm
	floor_mesh.position.y = -0.01
	sv.add_child(floor_mesh)
	_pivot = Node3D.new()
	_pivot.rotation.y = _yaw
	sv.add_child(_pivot)
	var kit := (load(KIT) as PackedScene).instantiate()
	kit.set_script(PlayerBody)
	_portrait = kit as PlayerBody
	_portrait.first_person = false
	_portrait.try_on = true                               # closet pieces you haven't bought can be tried on
	_portrait.process_mode = Node.PROCESS_MODE_ALWAYS     # the menu pauses the game; a skinned body needs its skeleton to keep updating
	_pivot.add_child(_portrait)
	_portrait.play_idle()
	_pcam = Camera3D.new()
	_pcam.current = true
	sv.add_child(_pcam)
	_apply_shot(1.0)
	_cap = UIKit.label(_portrait_caption(), 13, UIKit.DIM)
	_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_cap)
	return col


func _portrait_caption() -> String:
	if _sel.is_empty():
		return "DRAG TO TURN"
	return "TRYING ON · %s" % String(_sel.name).to_upper()


func _portrait_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		_dragging = ev.pressed
	elif ev is InputEventMouseMotion and _dragging:
		_yaw += ev.relative.x * 0.012
		_yaw_v = ev.relative.x * 0.6
	elif ev is InputEventScreenDrag:
		_yaw += ev.relative.x * 0.012


func _process(delta: float) -> void:
	if _portrait == null or not is_instance_valid(_pivot):
		return
	if not _dragging:
		_yaw_v = lerpf(_yaw_v, 0.0, 1.0 - exp(-4.0 * delta))
		_yaw += _yaw_v * delta
		_yaw += sin(Time.get_ticks_msec() * 0.0006) * 0.12 * delta    # a slow idle sway
	_pivot.rotation.y = _yaw
	if _shot_k < 1.0:
		_shot_k = minf(1.0, _shot_k + delta * 2.6)
		_apply_shot(_shot_k)


func _set_shot(s: String) -> void:
	if s == _shot:
		return
	_shot_from = [_pcam.position, _pcam.position - _pcam.basis.z * (_pcam.position.distance_to((SHOTS[_shot][1] as Vector3))), _pcam.fov] if _pcam else []
	_shot = s
	_shot_k = 0.0 if _shot_from.size() > 0 else 1.0


func _apply_shot(k: float) -> void:
	if _pcam == null:
		return
	var to: Array = SHOTS[_shot]
	var e := 1.0 - pow(1.0 - k, 3.0)
	var pos: Vector3 = to[0]
	var look: Vector3 = to[1]
	var fov: float = to[2]
	if k < 1.0 and _shot_from.size() == 3:
		var fl: Vector3 = _shot_from[1]
		pos = (_shot_from[0] as Vector3).lerp(pos, e)
		look = fl.lerp(look, e)
		fov = lerpf(_shot_from[2], fov, e)
	_pcam.fov = fov
	_pcam.look_at_from_position(pos, look, Vector3.UP)


## What the portrait wears: your saved look, jewelry and closet outfit, with the selected item tried on in its slot.
func _dress_portrait() -> void:
	if _portrait == null:
		return
	var lk: Dictionary = (GameData.save.get("look", {}) as Dictionary).duplicate(true)
	var eq: Dictionary = (GameData.save.get("equip", {}) as Dictionary).duplicate()
	var o: Dictionary = (GameData.save.get("outfit", {}) as Dictionary).duplicate()
	if not _sel.is_empty():
		if mode == "shop":
			eq[_sel.slot] = _sel.id
			o.erase(_sel.slot)
		elif _sel.src == "kit":
			o.erase(_sel.slot)
			if _sel.slot == "hair":
				var old: Variant = lk.get("hair", {})
				lk["hair"] = { "id": _sel.id, "color": old.get("color", "#0d0b0a") if old is Dictionary else "#0d0b0a" }
			else:
				lk[_sel.slot] = { "id": _sel.id, "colors": null }
		else:
			o[_sel.slot] = _sel.key
			eq.erase(_sel.slot)
	_portrait.equip = eq
	_portrait.outfit = o
	_portrait.apply_look(lk)


func _redress_world() -> void:
	if body and is_instance_valid(body):
		body.redress()
	for b in extra_bodies:
		if is_instance_valid(b):
			b.redress()


func _row(list: VBoxContainer, text: String, picked: bool, accent: Color, tag: String, tag_col: Color, cb: Callable) -> void:
	var b := UIKit.button("%s%s" % ["▶ " if picked else "", text], cb, 15, UIKit.GOOD if picked else accent)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var r := UIKit.hbox(10)
	r.add_child(b)
	var t := UIKit.label(tag, 14, tag_col)
	t.custom_minimum_size.x = 96
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	r.add_child(t)
	list.add_child(r)


func _select(it: Dictionary) -> void:
	_sel = it
	_set_shot(SLOT_SHOT.get(it.slot, "full"))
	Fight.play("ui")
	_refresh()


func _cancel() -> void:
	_sel = {}
	_set_shot("full")
	_refresh()


func _done() -> void:
	_redress_world()
	_sel = {}
	_set_shot("full")
	_refresh()


# ───────────── shop (jewelry) ─────────────

func _jewelry(list: VBoxContainer) -> void:
	var owned: Dictionary = GameData.save.get("owned", {})
	var equip: Dictionary = GameData.save.get("equip", {})
	for sl in SLOTS:
		list.add_child(UIKit.label(sl[1], 12, UIKit.CYAN))
		for j in JEWELRY:
			if j.slot != sl[0]:
				continue
			var on: bool = equip.get(j.slot, "") == j.id
			var own: bool = owned.get(j.id, false)
			var tag := "WEARING" if on else ("OWNED" if own else "$%s" % _thousands(int(j.price)))
			var picked: bool = not _sel.is_empty() and _sel.get("id") == j.id
			_row(list, j.name, picked, UIKit.CYAN if own else UIKit.DIM, tag, UIKit.GOOD if on else (UIKit.PAPER if own else UIKit.WARN), func(): _select(j))


## The confirm bar under the list: what you're trying on and what you can do with it.
func _shop_detail(cash: int) -> Control:
	var box := UIKit.panel()
	box.custom_minimum_size.y = 74
	var h := UIKit.hbox(10)
	box.add_child(h)
	if _sel.is_empty():
		h.add_child(UIKit.label("Pick a piece to try it on.", 15, UIKit.DIM))
		return box
	var owned: Dictionary = GameData.save.get("owned", {})
	var equip: Dictionary = GameData.save.get("equip", {})
	var own: bool = owned.get(_sel.id, false)
	var on: bool = equip.get(_sel.slot, "") == _sel.id
	var info := UIKit.vbox(2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UIKit.label(_sel.name, 18))
	var price := int(_sel.price)
	var sub := "%s · %s" % [_slot_name(_sel.slot), "yours" if own else "$" + _thousands(price)]
	if not own and cash < price:
		sub += " · need $%s more" % _thousands(price - cash)
	info.add_child(UIKit.label(sub, 13, UIKit.DIM if own or cash >= price else UIKit.HOT))
	h.add_child(info)
	if own:
		if on:
			h.add_child(UIKit.button("TAKE OFF", func(): _equip(_sel.slot, ""), 15, UIKit.WARN))
		else:
			h.add_child(UIKit.button("WEAR", func(): _equip(_sel.slot, _sel.id), 15, UIKit.GOOD))
	else:
		var b := UIKit.button("BUY  $%s" % _thousands(price), func(): _buy(_sel), 15, UIKit.GOOD)
		b.disabled = cash < price
		h.add_child(b)
	h.add_child(UIKit.button("CANCEL", _cancel, 15, UIKit.DIM))
	return box


func _buy(j: Dictionary) -> void:
	var cash := int(GameData.save.get("cash", 0))
	if cash < int(j.price):
		return
	GameData.save["cash"] = cash - int(j.price)
	GameData.save["owned"][j.id] = true
	Fight.play("cash")
	_equip(j.slot, j.id)


func _equip(slot: String, id: String) -> void:
	if id == "":
		GameData.save["equip"].erase(slot)
	else:
		GameData.save["equip"][slot] = id
		if GameData.save.get("outfit") is Dictionary:
			GameData.save["outfit"].erase(slot)            # a closet piece in this slot comes off (one per slot)
	GameData.save_soon()
	_done()


static func _slot_name(slot: String) -> String:
	for s in SLOTS:
		if s[0] == slot:
			return String(s[1]).capitalize()
	return slot


# ───────────── closet (clothes, boss and goon pieces) ─────────────

func _closet(list: VBoxContainer) -> void:
	var cur := ""
	var found_any := false
	for it in Closet.visible_items():
		if it.slot != cur:
			cur = it.slot
			list.add_child(UIKit.label(Closet.slot_label(cur), 12, UIKit.CYAN))
		var st: String = Closet.state(it.key)
		var on: bool = Closet.worn(it.slot) == it.key
		if it.src != "kit":
			found_any = true
		var tag := "WEARING" if on else ("OWNED" if st == "owned" else "$%s" % _thousands(int(it.price)))
		var picked: bool = not _sel.is_empty() and _sel.get("key") == it.key
		var text: String = it.name if it.src == "kit" else "%s  ·  %s" % [it.name, it.from]
		_row(list, text, picked, UIKit.CYAN if st == "owned" else UIKit.DIM, tag,
				UIKit.GOOD if on else (UIKit.PAPER if st == "owned" else UIKit.WARN), func(): _select(it))
	if not found_any:
		var l := UIKit.label("Nothing from the street yet. Beat a boss, drop some goons: what they leave turns up here after the run.", 13, UIKit.DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(l)


func _closet_detail(cash: int) -> Control:
	var box := UIKit.panel()
	box.custom_minimum_size.y = 74
	var h := UIKit.hbox(10)
	box.add_child(h)
	if _sel.is_empty():
		h.add_child(UIKit.label("Pick a piece to try it on.", 15, UIKit.DIM))
		return box
	var st: String = Closet.state(_sel.key)
	var on: bool = Closet.worn(_sel.slot) == _sel.key
	var price := int(_sel.price)
	var info := UIKit.vbox(2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UIKit.label(_sel.name, 18))
	var sub := "%s · %s · %s" % [Closet.slot_label(_sel.slot).capitalize(), _sel.from, "yours" if st == "owned" else "$" + _thousands(price)]
	if st != "owned" and cash < price:
		sub += " · need $%s more" % _thousands(price - cash)
	info.add_child(UIKit.label(sub, 13, UIKit.DIM if st == "owned" or cash >= price else UIKit.HOT))
	h.add_child(info)
	if st != "owned":
		var b := UIKit.button("BUY  $%s" % _thousands(price), func():
			if Closet.buy(_sel.key):
				Fight.play("cash")
				Closet.wear(_sel.key)
				_done(), 15, UIKit.GOOD)
		b.disabled = cash < price
		h.add_child(b)
	elif not on:
		h.add_child(UIKit.button("WEAR", func():
			Closet.wear(_sel.key)
			_done(), 15, UIKit.GOOD))
	elif _sel.src != "kit":
		h.add_child(UIKit.button("TAKE OFF", func():
			Closet.take_off(_sel.slot)
			_done(), 15, UIKit.WARN))
	h.add_child(UIKit.button("CANCEL", _cancel, 15, UIKit.DIM))
	return box


# ───────────── tapes (the radio / TV corner) ─────────────

func _tapes(list: VBoxContainer) -> void:
	var found: Dictionary = GameData.save.get("tapes", {})
	var now := int(GameData.save.get("hideout_track", 0))
	if now >= 0 and now < TAPES.size():
		list.add_child(UIKit.label("NOW PLAYING · %s" % String(TAPES[now][0]).to_upper(), 13, UIKit.GOOD))
	for i in TAPES.size():
		var row := UIKit.hbox(10)
		var have: bool = i == 0 or found.has(str(i)) or found.has(i)
		var n := UIKit.label(("▶ " if have else "— ") + (TAPES[i][0] if have else "hidden somewhere out there"), 15, UIKit.PAPER if have else UIKit.DIM)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(n)
		if have:
			var playing := now == i
			row.add_child(UIKit.button("PLAYING" if playing else "PLAY", func():
				GameData.save["hideout_track"] = i
				GameData.save_soon()
				Audio.music_stop(0.2)
				Audio.music_play(TAPES[i][1], 1, 0.4)
				Fight.play("scratch")
				_refresh(), 14, UIKit.GOOD if playing else UIKit.CYAN))
		list.add_child(row)


static func drip_bonus() -> float:
	var n := 0
	for v in GameData.save.get("equip", {}).values():
		if v != "":
			n += 1
	return (n + Closet.worn_extras()) * 0.04


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


func _unhandled_input(event: InputEvent) -> void:
	if not is_open() or not event.is_action_pressed("pause"):
		return
	if not _sel.is_empty():
		_cancel()                                       # Esc first backs out of a try-on
	else:
		close()
	get_viewport().set_input_as_handled()
