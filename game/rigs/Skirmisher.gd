extends Rig
## Light rig: fast, slippery, bursts of damage. Bonus with SMGs.

const DASH_SPEED := 24.0
const DASH_TIME := 0.33          # ~8 m
const FLASH_RANGE := 28.0
const FLASH_RADIUS := 7.0
const FLASH_BLIND := 4.0
const OVERCLOCK_TIME := 8.0
const OVERCLOCK_MULT := 1.5

var _dash_until := 0.0
var _dash_dir := Vector3.ZERO
var _overclock_until := 0.0


func _init() -> void:
	id = "skirmisher"
	title = "Skirmisher"
	tagline = "Light and fast. Dashes in, burns down targets, gets out."
	color = Color(1.0, 0.65, 0.25)
	max_health = 80.0
	max_shield = 50.0
	speed_mult = 1.2
	max_fuel = 120.0
	weapon_bonus_type = "smg"
	abilities = [
		{"name": "Dash", "desc": "Burst 8 m in your move direction. Resets on a kill.", "cooldown": 6.0},
		{"name": "Flashbang", "desc": "Throw a flash at your aim point. Blinded raiders mostly miss for 4 s.", "cooldown": 12.0},
		{"name": "Overclock", "desc": "+50% fire rate for 8 s.", "cooldown": 0.0},
	]


func fire_rate_mult() -> float:
	return OVERCLOCK_MULT if now() < _overclock_until else 1.0


func _activate(slot: int) -> bool:
	match slot:
		0:
			var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
			var d := Basis(Vector3.UP, player.cam_yaw.rotation.y) * Vector3(input.x, 0, input.y)
			_dash_dir = d.normalized() if d.length() > 0.1 else cam_forward_flat()
			_dash_until = now() + DASH_TIME
			FX.flash(player.world, player.global_position + Vector3(0, 1, 0), color, 2.0)
			GameData.play_3d("Sci-Fi/Turret Reload.wav", player.global_position, -8.0, 1.8)
			return true
		1:
			var p := aim_point(FLASH_RANGE)
			Net.all(_net_flashbang, [p, FLASH_RADIUS])
			if player.world.has_method("blind_enemies"):
				player.world.blind_enemies(p, FLASH_RADIUS, FLASH_BLIND)
			return true
		2:
			_overclock_until = now() + OVERCLOCK_TIME
			Net.all(_net_aura, [true, color])
			GameData.play_ui("Jingles & Stingers/Level Up.wav", -10.0)
			return true
	return false


func on_kill() -> void:
	reset_cooldown(0)


func physics_tick(_delta: float) -> void:
	if _dash_until > 0.0:
		if now() < _dash_until:
			player.velocity.x = _dash_dir.x * DASH_SPEED
			player.velocity.z = _dash_dir.z * DASH_SPEED
			player.velocity.y = maxf(player.velocity.y, 0.0)
		else:
			_dash_until = 0.0
			player.velocity.x *= 0.35
			player.velocity.z *= 0.35
	if _overclock_until > 0.0 and now() >= _overclock_until:
		_overclock_until = 0.0
		Net.all(_net_aura, [false, color])
