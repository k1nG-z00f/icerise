extends Rig
## Support rig: deploys a turret, heals the squad, and restocks shields and ammo.
## Bonus with pistols. Its ultimate also charges slowly over time.

const TURRET_TIME := 20.0
const BEACON_TIME := 6.0
const BEACON_RADIUS := 6.0
const OVERHAUL_RADIUS := 15.0
const PASSIVE_CHARGE := 1.5      # ultimate % per second

var _turret_seq := 0


func _init() -> void:
	id = "fieldwright"
	title = "Fieldwright"
	tagline = "Support engineer. Builds a turret, heals the squad, restocks everyone."
	color = Color(0.95, 0.85, 0.3)
	max_health = 100.0
	max_shield = 60.0
	speed_mult = 1.0
	max_fuel = 100.0
	weapon_bonus_type = "pistol"
	abilities = [
		{"name": "Turret", "desc": "Deploy an auto-turret for 20 s that shoots nearby raiders.", "cooldown": 24.0},
		{"name": "Mend", "desc": "Drop a beacon that heals players within 6 m for 6 s.", "cooldown": 16.0},
		{"name": "Overhaul", "desc": "Refill shields and top up ammo for everyone within 15 m.", "cooldown": 0.0},
	]


func _activate(slot: int) -> bool:
	match slot:
		0:
			var p := player.global_position + cam_forward_flat() * 2.0
			if player.world.builder:
				p.y = player.world.builder.ground(p.x, p.z)
			_turret_seq += 1
			Net.all(_net_turret, [p, "%d_%d" % [player.peer_id, _turret_seq], player.peer_id, TURRET_TIME])
			return true
		1:
			var p := player.global_position
			if player.world.builder:
				p.y = player.world.builder.ground(p.x, p.z)
			Net.all(_net_beacon, [p, BEACON_RADIUS, BEACON_TIME])
			return true
		2:
			Net.all(_net_overhaul, [player.global_position, OVERHAUL_RADIUS])
			return true
	return false


func physics_tick(delta: float) -> void:
	if not player.dead:
		ult_charge = minf(ULT_MAX, ult_charge + PASSIVE_CHARGE * delta)
