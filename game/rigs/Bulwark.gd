extends Rig
## Heavy rig: soaks damage and shields the squad. Bonus with shotguns.

const WALL_TIME := 4.0
const STEP_SPEED := 22.0
const STEP_TIME := 0.22
const STEP_RADIUS := 4.5
const STEP_DAMAGE := 35.0
const DOME_RADIUS := 5.0
const DOME_TIME := 6.0

var _step_until := 0.0
var _step_dir := Vector3.ZERO


func _init() -> void:
	id = "bulwark"
	title = "Bulwark"
	tagline = "Heavy armor. Holds the line and shields the squad."
	color = Color(0.35, 0.65, 1.0)
	max_health = 150.0
	max_shield = 75.0
	speed_mult = 0.9
	max_fuel = 80.0
	weapon_bonus_type = "shotgun"
	abilities = [
		{"name": "Brace", "desc": "Raise a barrier in front of you for 4 s. Blocks raider fire.", "cooldown": 14.0},
		{"name": "Shockstep", "desc": "Charge forward and slam, hitting raiders around you.", "cooldown": 9.0},
		{"name": "Bastion", "desc": "Project a dome that blocks fire from outside for 6 s.", "cooldown": 0.0},
	]


func _activate(slot: int) -> bool:
	match slot:
		0:
			var fwd := cam_forward_flat()
			var pos := player.global_position + fwd * 2.0
			pos.y = player.world.builder.ground(pos.x, pos.z) if player.world.builder else player.global_position.y
			Net.all(_net_wall, [pos, atan2(-fwd.x, -fwd.z), WALL_TIME, color])
			return true
		1:
			_step_dir = cam_forward_flat()
			_step_until = now() + STEP_TIME
			player.velocity.y = maxf(player.velocity.y, 2.0)
			return true
		2:
			Net.all(_net_dome, [player.global_position, DOME_RADIUS, DOME_TIME, Color(0.4, 0.75, 1.0)])
			return true
	return false


func physics_tick(_delta: float) -> void:
	if _step_until <= 0.0:
		return
	if now() < _step_until:
		player.velocity.x = _step_dir.x * STEP_SPEED
		player.velocity.z = _step_dir.z * STEP_SPEED
	else:
		_step_until = 0.0
		player.velocity.x *= 0.2
		player.velocity.z *= 0.2
		var hits := damage_area(player.global_position, STEP_RADIUS, STEP_DAMAGE)
		Net.all(_net_burst, [player.global_position, STEP_RADIUS, color])
		if hits > 0 and player.world.hud:
			player.world.hud.hit_marker(false)
