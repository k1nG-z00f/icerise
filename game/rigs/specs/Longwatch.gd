extends "res://game/rigs/Marksman.gd"
## Marksman specialization: crit sniper. Keeps Mark.

const BREATH_TIME := 6.0
const BREATH_BONUS := 0.5
const OVERWATCH_RANGE := 160.0
const OVERWATCH_RADIUS := 25.0
const OVERWATCH_TIME := 10.0

var _breath_until := 0.0


func _init() -> void:
	id = "longwatch"
	title = "Longwatch"
	tagline = "Marksman specialization. Patient, precise, and lethal on a critical hit."
	color = Color(0.3, 1.0, 0.75)
	max_health = 90.0
	max_shield = 55.0
	speed_mult = 1.0
	max_fuel = 100.0
	weapon_bonus_type = "rifle"
	weapon_bonus = 0.15
	abilities = [
		{"name": "Mark", "desc": "Tag the raider in your sights. It takes +20% damage from everyone for 8 s.", "cooldown": 9.0},
		{"name": "Hold Breath", "desc": "6 s: +50% weapon damage.", "cooldown": 14.0},
		{"name": "Overwatch", "desc": "Mark every raider within 25 m of your aim point (160 m) for 10 s.", "cooldown": 0.0},
	]


func crit_mult() -> float:
	return 3.0


func damage_mult(weapon_type: String) -> float:
	return super.damage_mult(weapon_type) + (BREATH_BONUS if now() < _breath_until else 0.0)


func _activate(slot: int) -> bool:
	match slot:
		0:
			return super._activate(0)
		1:
			_breath_until = now() + BREATH_TIME
			set_aura(true)
			GameData.play_ui("Sci-Fi/Turret Reload.wav", -8.0)
			return true
		2:
			var p := aim_point(OVERWATCH_RANGE)
			var n := 0
			for e in get_tree().get_nodes_in_group("enemies"):
				if not e.dead and e.global_position.distance_to(p) <= OVERWATCH_RADIUS:
					player.world.mark_enemy(e, OVERWATCH_TIME)
					n += 1
			if n == 0:
				if player.world.hud:
					player.world.hud.message("Overwatch: no raiders near your aim point.", Color(1, 0.7, 0.4))
				return false
			Net.all(_net_burst, [p, OVERWATCH_RADIUS, color])
			return true
	return false


func physics_tick(delta: float) -> void:
	super.physics_tick(delta)
	if _breath_until > 0.0 and now() >= _breath_until:
		_breath_until = 0.0
		set_aura(false)
