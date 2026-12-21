extends "res://game/rigs/Bulwark.gd"
## Bulwark specialization: charges in and finishes raiders at close range. Keeps Brace.

const CHARGE_SPEED := 27.0
const CHARGE_TIME := 0.42
const CHARGE_RADIUS := 5.0
const CHARGE_DAMAGE := 70.0
const CLOSE_RANGE := 6.0
const CLOSE_BONUS := 0.25
const BREAKER_TIME := 8.0
const BREAKER_HP := 0.4
const BREAKER_MULT := 2.5

var _charge_until := 0.0
var _charge_dir := Vector3.ZERO
var _breaker_until := 0.0


func _init() -> void:
	id = "ram"
	title = "Ram"
	tagline = "Bulwark specialization. Hits the line at full speed and finishes what's left up close."
	color = Color(0.45, 0.55, 1.0)
	max_health = 160.0
	max_shield = 70.0
	speed_mult = 0.95
	max_fuel = 90.0
	weapon_bonus_type = "shotgun"
	abilities = [
		{"name": "Brace", "desc": "Raise a barrier in front of you for 4 s. Blocks raider fire.", "cooldown": 14.0},
		{"name": "Battering Charge", "desc": "Long charge that ends in a 70-damage slam within 5 m.", "cooldown": 8.0},
		{"name": "Breaker", "desc": "8 s: hits on raiders below 40% health deal 2.5x damage.", "cooldown": 0.0},
	]


## Passive: +25% damage within 6 m.
func target_mult(e: Enemy) -> float:
	var m := 1.0
	if e.global_position.distance_to(player.global_position) <= CLOSE_RANGE:
		m += CLOSE_BONUS
	if now() < _breaker_until and e.health <= e.max_health * BREAKER_HP:
		m *= BREAKER_MULT
	return m


func _activate(slot: int) -> bool:
	match slot:
		0:
			return super._activate(0)
		1:
			_charge_dir = cam_forward_flat()
			_charge_until = now() + CHARGE_TIME
			player.velocity.y = maxf(player.velocity.y, 2.0)
			GameData.play_3d("Sci-Fi/Turret Reload.wav", player.global_position, -6.0, 0.8)
			return true
		2:
			_breaker_until = now() + BREAKER_TIME
			set_aura(true)
			GameData.play_ui("Jingles & Stingers/Level Up.wav", -10.0)
			return true
	return false


func physics_tick(delta: float) -> void:
	super.physics_tick(delta)
	if _charge_until > 0.0:
		if now() < _charge_until:
			player.velocity.x = _charge_dir.x * CHARGE_SPEED
			player.velocity.z = _charge_dir.z * CHARGE_SPEED
		else:
			_charge_until = 0.0
			player.velocity.x *= 0.2
			player.velocity.z *= 0.2
			var hits := damage_area(player.global_position, CHARGE_RADIUS, CHARGE_DAMAGE)
			Net.all(_net_burst, [player.global_position, CHARGE_RADIUS, color])
			if hits > 0 and player.world.hud:
				player.world.hud.hit_marker(false)
	if _breaker_until > 0.0 and now() >= _breaker_until:
		_breaker_until = 0.0
		set_aura(false)
