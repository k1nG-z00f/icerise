extends "res://game/rigs/Marksman.gd"
## Marksman specialization: charged shock shots that chain between raiders. Keeps Mark.

const SHOCK := Color(0.55, 0.75, 1.0)
const ARC_SHOTS := 3
const ARC_TARGETS := 3
const ARC_RADIUS := 9.0
const ARC_FRACTION := 0.5
const STORM_RANGE := 120.0
const STORM_RADIUS := 18.0
const STORM_TARGETS := 6
const STORM_DAMAGE := 70.0

var _arc_left := 0


func _init() -> void:
	id = "stormline"
	title = "Stormline"
	tagline = "Marksman specialization. Rounds carry a shock charge that jumps from raider to raider."
	color = SHOCK
	max_health = 90.0
	max_shield = 60.0
	speed_mult = 1.0
	max_fuel = 100.0
	weapon_bonus_type = "rifle"
	dtype = "shock"
	abilities = [
		{"name": "Mark", "desc": "Tag the raider in your sights. It takes +20% damage from everyone for 8 s.", "cooldown": 10.0},
		{"name": "Arc Rounds", "desc": "Your next 3 hits arc to up to 3 raiders within 9 m for 50% damage.", "cooldown": 9.0},
		{"name": "Storm Call", "desc": "Lightning strikes up to 6 raiders within 18 m of your aim point for 70 damage each.", "cooldown": 0.0},
	]


func crit_mult() -> float:
	return 2.2


func on_hit(e: Enemy, dmg: float, _crit: bool) -> void:
	if _arc_left <= 0:
		return
	_arc_left -= 1
	chain_from(e, ARC_TARGETS, ARC_RADIUS, dmg * ARC_FRACTION, SHOCK)
	if _arc_left == 0:
		set_aura(false)


func _activate(slot: int) -> bool:
	match slot:
		0:
			return super._activate(0)
		1:
			_arc_left = ARC_SHOTS
			set_aura(true)
			GameData.play_ui("Sci-Fi/Turret Reload.wav", -8.0)
			return true
		2:
			var p := aim_point(STORM_RANGE)
			var n := 0
			for e in get_tree().get_nodes_in_group("enemies"):
				if n >= STORM_TARGETS:
					break
				if e.dead or e.global_position.distance_to(p) > STORM_RADIUS:
					continue
				var at: Vector3 = e.global_position + Vector3(0, 1.2, 0)
				Net.all(_net_line, [at + Vector3(randf_range(-3, 3), 30, randf_range(-3, 3)), at, SHOCK])
				player.world.hit_enemy(e, STORM_DAMAGE * ability_power(), false, at, dtype)
				add_charge(STORM_DAMAGE * 0.25)
				n += 1
			if n == 0:
				if player.world.hud:
					player.world.hud.message("Storm Call: no raiders near your aim point.", Color(1, 0.7, 0.4))
				return false
			Net.all(_net_burst, [p, STORM_RADIUS, SHOCK])
			return true
	return false
