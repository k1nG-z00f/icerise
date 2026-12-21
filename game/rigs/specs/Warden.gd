extends "res://game/rigs/Fieldwright.gd"
## Fieldwright specialization: fortifications. Keeps Turret; adds walls and a second turret.

const RAMPART_TIME := 10.0
const TWIN_TIME := 30.0


func _init() -> void:
	id = "warden"
	title = "Warden"
	tagline = "Fieldwright specialization. Turns any patch of snow into a fortified position."
	color = Color(1.0, 0.75, 0.3)
	max_health = 115.0
	max_shield = 70.0
	speed_mult = 0.95
	max_fuel = 100.0
	weapon_bonus_type = "pistol"
	abilities = [
		{"name": "Turret", "desc": "Deploy an auto-turret for 20 s that shoots nearby raiders.", "cooldown": 20.0},
		{"name": "Rampart", "desc": "Raise a barrier wall in front of you for 10 s.", "cooldown": 15.0},
		{"name": "Twin Watch", "desc": "Deploy two turrets on your flanks for 30 s.", "cooldown": 0.0},
	]


func _activate(slot: int) -> bool:
	match slot:
		0:
			return super._activate(0)
		1:
			var fwd := cam_forward_flat()
			var pos := player.global_position + fwd * 2.5
			pos.y = player.world.builder.ground(pos.x, pos.z) if player.world.builder else player.global_position.y
			Net.all(_net_wall, [pos, atan2(-fwd.x, -fwd.z), RAMPART_TIME, color])
			return true
		2:
			var side := cam_forward_flat().cross(Vector3.UP)
			for s in [-1.0, 1.0]:
				var p: Vector3 = player.global_position + side * 2.5 * s
				if player.world.builder:
					p.y = player.world.builder.ground(p.x, p.z)
				_turret_seq += 1
				Net.all(_net_turret, [p, "%d_%d" % [player.peer_id, _turret_seq], player.peer_id, TWIN_TIME])
			return true
	return false
