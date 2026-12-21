extends Rig
## Long-range rig: marks targets for the squad and repositions to high ground.
## Bonus with rifles, and crits hit harder.

const MARK_RANGE := 160.0
const MARK_TIME := 8.0
const GRAPPLE_RANGE := 38.0
const GRAPPLE_SPEED := 24.0
const GRAPPLE_MAX_TIME := 1.2
const DEADEYE_SHOTS := 3

var _grapple_to := Vector3.ZERO
var _grapple_until := 0.0
var _deadeye_left := 0


func _init() -> void:
	id = "marksman"
	title = "Marksman"
	tagline = "Long range. Marks targets for the squad and takes the high ground."
	color = Color(0.45, 0.95, 0.55)
	max_health = 90.0
	max_shield = 50.0
	speed_mult = 1.0
	max_fuel = 100.0
	weapon_bonus_type = "rifle"
	abilities = [
		{"name": "Mark", "desc": "Tag the raider in your sights. It takes +20% damage from everyone for 8 s.", "cooldown": 10.0},
		{"name": "Grapple", "desc": "Fire a line at your aim point (38 m) and reel yourself in.", "cooldown": 8.0},
		{"name": "Deadeye", "desc": "Your next 3 shots are guaranteed critical hits.", "cooldown": 0.0},
	]


func crit_mult() -> float:
	return 2.5


func consume_forced_crit() -> bool:
	if _deadeye_left <= 0:
		return false
	_deadeye_left -= 1
	if _deadeye_left == 0:
		Net.all(_net_aura, [false, color])
	return true


func _activate(slot: int) -> bool:
	match slot:
		0:
			var e := aimed_enemy(MARK_RANGE)
			if e == null:
				if player.world.hud:
					player.world.hud.message("Mark: no raider in your sights.", Color(1, 0.7, 0.4))
				return false
			player.world.mark_enemy(e, MARK_TIME)
			GameData.play_ui("Sci-Fi/Turret Reload.wav", -6.0)
			return true
		1:
			var p := aim_point(GRAPPLE_RANGE)
			if p.distance_to(player.global_position) < 4.0:
				return false
			_grapple_to = p + Vector3(0, 1.0, 0)
			_grapple_until = now() + GRAPPLE_MAX_TIME
			Net.all(_net_line, [player.global_position + Vector3(0, 1.3, 0), p, color])
			return true
		2:
			_deadeye_left = DEADEYE_SHOTS
			Net.all(_net_aura, [true, color])
			GameData.play_ui("Jingles & Stingers/Level Up.wav", -10.0)
			return true
	return false


func physics_tick(_delta: float) -> void:
	if _grapple_until <= 0.0:
		return
	var to := _grapple_to - player.global_position
	if now() > _grapple_until or to.length() < 1.6:
		_grapple_until = 0.0
		player.velocity *= 0.3
		return
	player.velocity = to.normalized() * GRAPPLE_SPEED
