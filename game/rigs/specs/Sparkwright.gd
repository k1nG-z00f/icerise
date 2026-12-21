extends "res://game/rigs/Fieldwright.gd"
## Fieldwright specialization: direct shock damage and squad shields. Keeps Turret.

const SHOCK := Color(0.55, 0.8, 1.0)
const LANCE_RANGE := 60.0
const LANCE_DAMAGE := 55.0
const LANCE_CHAIN := 2
const LANCE_CHAIN_RADIUS := 7.0
const LANCE_CHAIN_DAMAGE := 30.0
const SURGE_RADIUS := 15.0
const SURGE_DAMAGE := 35.0
const SURGE_HIT_RADIUS := 8.0


func _init() -> void:
	id = "sparkwright"
	title = "Sparkwright"
	tagline = "Fieldwright specialization. Wires the squad into a shared shield grid and shocks what comes close."
	color = SHOCK
	max_health = 100.0
	max_shield = 75.0
	speed_mult = 1.0
	max_fuel = 110.0
	weapon_bonus_type = "pistol"
	dtype = "shock"
	abilities = [
		{"name": "Turret", "desc": "Deploy an auto-turret for 20 s that shoots nearby raiders.", "cooldown": 24.0},
		{"name": "Shock Lance", "desc": "55 damage to the raider in your sights, arcing to 2 more for 30.", "cooldown": 7.0},
		{"name": "Surge Field", "desc": "Refill shields and heal 25 for everyone within 15 m; shocks raiders within 8 m.", "cooldown": 0.0},
	]


func _activate(slot: int) -> bool:
	match slot:
		0:
			return super._activate(0)
		1:
			var e := aimed_enemy(LANCE_RANGE)
			if e == null:
				if player.world.hud:
					player.world.hud.message("Shock Lance: no raider in your sights.", Color(1, 0.7, 0.4))
				return false
			var at := e.global_position + Vector3(0, 1.2, 0)
			Net.all(_net_line, [player.global_position + Vector3(0, 1.4, 0), at, SHOCK])
			player.world.hit_enemy(e, LANCE_DAMAGE * ability_power(), false, at, dtype)
			add_charge(LANCE_DAMAGE)
			chain_from(e, LANCE_CHAIN, LANCE_CHAIN_RADIUS, LANCE_CHAIN_DAMAGE, SHOCK)
			return true
		2:
			Net.all(_net_surge, [player.global_position, SURGE_RADIUS])
			damage_area(player.global_position, SURGE_HIT_RADIUS, SURGE_DAMAGE)
			return true
	return false
