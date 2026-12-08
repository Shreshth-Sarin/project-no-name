class_name HordeDirector
extends Node
## Hands out attack tokens to horde goons. Port of game.js director() (Sifu-style crowd control).
##
## What a token is: permission to attack. Every goon in a level circles you at 2.8-4.3 m ("approach") and only
## steps in to throw a combo while it holds a token. At most `max_attackers` goons hold one at a time (setting
## "Max simultaneous attackers", prototype 2), so a crowd of five reads as "two fighting you, three waiting their
## turn", and every attack you see coming is one you can answer. A goon gives the token back when its combo ends,
## when you stagger, parry, break or kill it, or after 4.5 s without landing an attack.
## Bosses never take tokens (they fight on their own timer), and goons with a gun shoot on their own rules.
##
## Rules (prototype numbers):
##   - one new token at most every GRANT_GAP_MS (420 ms), so two attackers never start on the same frame
##   - the candidate: approaching, inside the area, its next_atk_t has passed, no gun; closest first, and goons
##     outside your view (cos(angle) < 0.3) count as 1.5 m further away, so you are rarely jumped from behind
##   - only within GRANT_RANGE (5.5 m)
##
## Godot note: a plain Node the level adds; Fight.horde points at it. Enemies read Fight.horde to know they are
## part of a crowd (Unity: a manager MonoBehaviour in the scene).

const GRANT_GAP_MS := 420.0
const GRANT_RANGE := 5.5

var last_grant := -1e9


func _enter_tree() -> void:
	Fight.horde = self


func _exit_tree() -> void:
	if Fight.horde == self:
		Fight.horde = null


## Goons currently holding a token, plus one for a boss who is fighting (Dec 7: in the boss court Ronnie + 2 crew
## all attacked at once; now the boss takes one of the max_attackers slots).
func attackers() -> int:
	var n := 0
	for e in Fight.enemies:
		if not is_instance_valid(e) or e.state == "dead":
			continue
		if e.is_boss:
			if not (e.state in ["cs", "broken", "down", "getup", "enter"]) and not e.def.get("practice", false):
				n += 1
		elif e.token:
			n += 1
	return n


func _process(_delta: float) -> void:
	if Fight.cinematic or Fight.player == null:
		return
	var now := Fight.now
	if attackers() >= int(GameData.cfg_get("max_attackers")) or now - last_grant < GRANT_GAP_MS:
		return
	var best = null
	var bs := 1e9
	for e in Fight.enemies:
		if not is_instance_valid(e) or e.is_boss or e.token or e.state != "approach" or now < e.next_atk_t \
				or not e.inside or e.has_gun():
			continue
		var s: float = e.dist + (1.5 if cos(Fight.ang_to(e)) < 0.3 else 0.0)
		if s < bs:
			bs = s
			best = e
	if best and best.dist < GRANT_RANGE:
		best.token = true
		best.token_t = now
		last_grant = now
