class_name AttackTimer
extends RefCounted
## Radial attack timer drawn next to each enemy attack arrow (Dec 10, NOT in the prototype).
## Why: in the dithered PS2 image the wind-up animation alone doesn't show *when* a hit lands, so parries felt random.
## CombatHUD._draw_markers() calls draw_ring() beside the on-screen marker (arrow / diamond / red ring) and beside
## the off-screen arrows. It runs on the fight clock (Fight.now), so hitstop, slow-mo, feints, the mercy push and
## cutaway pauses move it exactly like the real hit.
##
## The ring: a track that fills clockwise from 12 o'clock and is full at impact. The last stretch (yellow; red for
## unblockables) is the window: the parry window setting (×1.6 with RUSH), or the 200 ms slip i-frames for an
## unblockable. The fill turns that colour once it is inside the window. Nothing is drawn inside the ring.
## The late-parry grace after impact is extra forgiveness and is not drawn.
## Setting: "attack_timer" (on / off).

const PAPER := Color("#f2ead8")
const SLIP_MS := 200.0        ## player slip i-frames (PlayerCombat.try_dodge)


## Window length (ms) for this attack, from the player's current state.
static func window_ms(a: Dictionary) -> float:
	var c := Fight.combat as PlayerCombat
	var rush := c != null and Fight.now < c.rush_until
	if a.unblockable:
		return SLIP_MS * (1.5 if rush else 1.0)
	return float(GameData.cfg_get("parry_window")) * (1.6 if rush else 1.0)


## Draws the ring for enemy e (in state "windup") at screen point `at`, radius r px.
## hue = the marker colour (yellow / red), col = what the marker shows right now (white while feinting).
static func draw_ring(ci: CanvasItem, e, at: Vector2, r: float, hue: Color, col: Color, alpha: float) -> void:
	var a: Dictionary = e.atk
	var total := maxf(1.0, float(a.windup))
	var rem := clampf(float(e.st) + total - Fight.now, 0.0, total)
	var win := window_ms(a)
	var zf := clampf(win / total, 0.0, 1.0)
	var p := 1.0 - rem / total
	var in_zone := rem <= win
	var th := maxf(3.0, r * 0.3)
	var a0 := -PI * 0.5
	ci.draw_arc(at, r, 0.0, TAU, 40, Color(0, 0, 0, 0.85 * alpha), th + 3.0, true)          # black outline, like the arrows
	ci.draw_arc(at, r, 0.0, TAU, 40, Color(PAPER, 0.18 * alpha), th, true)                  # track
	if zf > 0.0:
		ci.draw_arc(at, r, a0 + TAU * (1.0 - zf), a0 + TAU, _pts(zf), Color(hue, 0.6 * alpha), th, true)   # window
	if p > 0.002:
		var fill := Color.WHITE if col == Color.WHITE else (hue if in_zone else PAPER)   # white = feint flash
		ci.draw_arc(at, r, a0, a0 + TAU * p, _pts(p), Color(fill, alpha), th, true)


static func _pts(frac: float) -> int:
	return maxi(4, int(48.0 * frac))
