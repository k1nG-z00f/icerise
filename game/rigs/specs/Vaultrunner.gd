extends "res://game/rigs/Skirmisher.gd"
## Skirmisher specialization: mobility and ramping single-target damage.
## Keeps Dash. Consecutive hits on the same raider stack damage (Momentum ramps it faster).

const VAULT_UP := 11.0
const VAULT_TIME := 0.28
const VAULT_BONUS := 0.6
const VAULT_BONUS_TIME := 4.0
const RAMP_MAX := 10
const RAMP_STEP := 0.03          # per stack, always on
const RAMP_STEP_ULT := 0.10      # per stack during Momentum
const MOMENTUM_TIME := 10.0

var _vault_bonus_until := 0.0
var _momentum_until := 0.0
var _ramp_target := 0
var _ramp_stacks := 0


func _init() -> void:
	id = "vaultrunner"
	title = "Vaultrunner"
	tagline = "Skirmisher specialization. Never stops moving; every hit on the same target hits harder."
	color = Color(1.0, 0.85, 0.35)
	max_health = 85.0
	max_shield = 55.0
	speed_mult = 1.25
	max_fuel = 130.0
	weapon_bonus_type = "smg"
	abilities = [
		{"name": "Dash", "desc": "Burst 8 m in your move direction. Resets on a kill.", "cooldown": 5.0},
		{"name": "Vault", "desc": "Spring up and forward. Your next shot within 4 s deals +60% damage.", "cooldown": 7.0},
		{"name": "Momentum", "desc": "10 s: hits on the same raider stack +10% damage each (up to +100%).", "cooldown": 0.0},
	]


func target_mult(e: Enemy) -> float:
	var m := 1.0
	if e.get_instance_id() == _ramp_target:
		m += _ramp_stacks * (RAMP_STEP_ULT if now() < _momentum_until else RAMP_STEP)
	if _vault_bonus_until > 0.0 and now() < _vault_bonus_until:
		m += VAULT_BONUS
	return m


func on_hit(e: Enemy, _dmg: float, _crit: bool) -> void:
	_vault_bonus_until = 0.0
	if e.get_instance_id() != _ramp_target:
		_ramp_target = e.get_instance_id()
		_ramp_stacks = 0
	_ramp_stacks = mini(RAMP_MAX, _ramp_stacks + 1)


func _activate(slot: int) -> bool:
	match slot:
		0:
			return super._activate(0)
		1:
			_dash_dir = cam_forward_flat()
			_dash_until = now() + VAULT_TIME
			player.velocity.y = VAULT_UP
			_vault_bonus_until = now() + VAULT_BONUS_TIME
			FX.flash(player.world, player.global_position + Vector3(0, 1, 0), color, 2.5)
			GameData.play_3d("Sci-Fi/Turret Reload.wav", player.global_position, -8.0, 2.1)
			return true
		2:
			_momentum_until = now() + MOMENTUM_TIME
			set_aura(true)
			GameData.play_ui("Jingles & Stingers/Level Up.wav", -10.0)
			return true
	return false


func physics_tick(delta: float) -> void:
	# Keep the upward launch of Vault: the base dash flattens negative vertical speed only.
	super.physics_tick(delta)
	if _momentum_until > 0.0 and now() >= _momentum_until:
		_momentum_until = 0.0
		set_aura(false)
