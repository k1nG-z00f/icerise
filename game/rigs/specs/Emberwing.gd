extends "res://game/rigs/Skirmisher.gd"
## Skirmisher specialization: heat area damage. Keeps Dash.
## Cinder Bomb leaves a burning patch; Ignite makes every hit splash fire onto nearby raiders.

const EMBER := Color(1.0, 0.45, 0.15)
const BOMB_RANGE := 40.0
const BOMB_RADIUS := 5.0
const BOMB_DAMAGE := 30.0
const BURN_TICKS := 3
const BURN_DAMAGE := 12.0
const IGNITE_TIME := 8.0
const IGNITE_SPLASH := 0.35
const IGNITE_RADIUS := 3.5

var _burns: Array[Dictionary] = []   # {pos, next, left}
var _ignite_until := 0.0


func _init() -> void:
	id = "emberwing"
	title = "Emberwing"
	tagline = "Skirmisher specialization. Carries a heatcore burner; sets groups of raiders alight."
	color = EMBER
	max_health = 85.0
	max_shield = 50.0
	speed_mult = 1.15
	max_fuel = 120.0
	weapon_bonus_type = "smg"
	dtype = "heat"
	abilities = [
		{"name": "Dash", "desc": "Burst 8 m in your move direction. Resets on a kill.", "cooldown": 6.0},
		{"name": "Cinder Bomb", "desc": "Lob heatcore at your aim point: 30 damage in 5 m, then it burns for 3 s.", "cooldown": 10.0},
		{"name": "Ignite", "desc": "8 s: your hits splash 35% of their damage as fire onto raiders within 3.5 m.", "cooldown": 0.0},
	]


func on_hit(e: Enemy, dmg: float, _crit: bool) -> void:
	if now() >= _ignite_until:
		return
	for o in get_tree().get_nodes_in_group("enemies"):
		if o != e and not o.dead and o.global_position.distance_to(e.global_position) <= IGNITE_RADIUS:
			player.world.hit_enemy(o, dmg * IGNITE_SPLASH, false, o.global_position + Vector3(0, 1.2, 0), dtype)


func _activate(slot: int) -> bool:
	match slot:
		0:
			return super._activate(0)
		1:
			var p := aim_point(BOMB_RANGE)
			damage_area(p, BOMB_RADIUS, BOMB_DAMAGE)
			Net.all(_net_burst, [p, BOMB_RADIUS, EMBER])
			_burns.append({"pos": p, "next": now() + 1.0, "left": BURN_TICKS})
			return true
		2:
			_ignite_until = now() + IGNITE_TIME
			set_aura(true)
			GameData.play_ui("Jingles & Stingers/Level Up.wav", -10.0)
			return true
	return false


func physics_tick(delta: float) -> void:
	super.physics_tick(delta)
	var t := now()
	for b in _burns.duplicate():
		if t >= b.next:
			damage_area(b.pos, BOMB_RADIUS, BURN_DAMAGE)
			FX.flash(player.world, b.pos + Vector3(0, 0.4, 0), EMBER, 2.0)
			b.left -= 1
			b.next = t + 1.0
			if b.left <= 0:
				_burns.erase(b)
	if _ignite_until > 0.0 and t >= _ignite_until:
		_ignite_until = 0.0
		set_aura(false)
