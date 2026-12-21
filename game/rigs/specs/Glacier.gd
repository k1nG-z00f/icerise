extends "res://game/rigs/Bulwark.gd"
## Bulwark specialization: the biggest health pool in the Greenmelt and heavy damage soak.
## Keeps Brace.

const FROST := Color(0.7, 0.9, 1.0)
const SHELL_TIME := 5.0
const SHELL_RESIST := 0.5
const PULSE_RADIUS := 10.0
const PULSE_DAMAGE := 40.0
const PULSE_BLIND := 4.0
const PULSE_TIME := 6.0
const PULSE_RESIST := 0.6

var _resist := 0.0
var _resist_until := 0.0


func _init() -> void:
	id = "glacier"
	title = "Glacier"
	tagline = "Bulwark specialization. A walking ice shelf: soaks everything and staggers the pack."
	color = FROST
	max_health = 190.0
	max_shield = 90.0
	speed_mult = 0.85
	max_fuel = 80.0
	weapon_bonus_type = "shotgun"
	dtype = "frost"
	abilities = [
		{"name": "Brace", "desc": "Raise a barrier in front of you for 4 s. Blocks raider fire.", "cooldown": 12.0},
		{"name": "Rime Shell", "desc": "Refill your shield and take 50% less damage for 5 s.", "cooldown": 16.0},
		{"name": "Glacial Pulse", "desc": "40 damage within 10 m, raiders hit mostly miss for 4 s, and you take 60% less damage for 6 s.", "cooldown": 0.0},
	]


func damage_taken_mult() -> float:
	return 1.0 - _resist if now() < _resist_until else 1.0


func _set_resist(amount: float, dur: float) -> void:
	_resist = maxf(amount, _resist if now() < _resist_until else 0.0)
	_resist_until = maxf(_resist_until, now() + dur)
	set_aura(true)


func _activate(slot: int) -> bool:
	match slot:
		0:
			return super._activate(0)
		1:
			player.shield = player.max_shield
			_set_resist(SHELL_RESIST, SHELL_TIME)
			Net.all(_net_burst, [player.global_position, 2.5, FROST])
			return true
		2:
			damage_area(player.global_position, PULSE_RADIUS, PULSE_DAMAGE)
			player.world.blind_enemies(player.global_position, PULSE_RADIUS, PULSE_BLIND)
			Net.all(_net_burst, [player.global_position, PULSE_RADIUS, FROST])
			_set_resist(PULSE_RESIST, PULSE_TIME)
			return true
	return false


func physics_tick(delta: float) -> void:
	super.physics_tick(delta)
	if _resist_until > 0.0 and now() >= _resist_until:
		_resist_until = 0.0
		_resist = 0.0
		set_aura(false)
