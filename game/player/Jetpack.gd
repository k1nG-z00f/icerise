@icon("res://addons/at-icons/node3d/rocketship.svg")
class_name Jetpack
extends Node3D
## Back-mounted jetpack. Owner: hold Jump in the air to thrust, press Sprint in the air
## to air-dash. Fuel refills on the ground. Remote copies only show the flames.

const THRUST := 19.0           # upward acceleration while thrusting (gravity is ~9.8)
const MAX_RISE := 7.5          # cap on upward speed from thrust
const DRAIN := 30.0            # fuel per second while thrusting
const REGEN := 26.0            # fuel per second on the ground
const REGEN_DELAY := 0.6
const DASH_COST := 25.0
const DASH_SPEED := 15.0
const DASH_COOLDOWN := 0.8
const MIN_TO_START := 8.0      # fuel needed to (re)ignite

var player: Player
var max_fuel := 100.0
var fuel := 100.0
var thrusting := false

var _last_use := -10.0
var _next_dash := 0.0
var _flames: Array[MeshInstance3D] = []
var _light: OmniLight3D


func _ready() -> void:
	name = "Jetpack"
	player = get_parent() as Player
	_build_visuals()
	Net.expose([_net_thrust])


func _build_visuals() -> void:
	# Pack body: two small tanks on the back (the character faces -Z, so +Z is behind).
	var tank_mat := StandardMaterial3D.new()
	tank_mat.albedo_color = Color(0.25, 0.27, 0.3)
	tank_mat.metallic = 0.6
	tank_mat.roughness = 0.4
	var flame_mat := StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.albedo_color = Color(0.5, 0.8, 1.0, 0.85)
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(0.4, 0.75, 1.0)
	flame_mat.emission_energy_multiplier = 4.0
	for side in [-1.0, 1.0]:
		var tank := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = 0.07
		cm.height = 0.42
		tank.mesh = cm
		tank.material_override = tank_mat
		tank.position = Vector3(0.11 * side, 1.25, 0.2)
		add_child(tank)
		var flame := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.top_radius = 0.06
		fm.bottom_radius = 0.0
		fm.height = 0.45
		flame.mesh = fm
		flame.material_override = flame_mat
		flame.position = Vector3(0.11 * side, 0.82, 0.22)
		flame.visible = false
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(flame)
		_flames.append(flame)
	_light = OmniLight3D.new()
	_light.light_color = Color(0.45, 0.75, 1.0)
	_light.light_energy = 1.6
	_light.omni_range = 4.0
	_light.position = Vector3(0, 0.7, 0.3)
	_light.visible = false
	add_child(_light)


## Owner only, called from Player._physics_process after gravity and before move_and_slide.
## `move_dir` is the camera-relative input direction (y = 0).
func physics_step(delta: float, move_dir: Vector3, can_act: bool) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var on_floor := player.is_on_floor()
	var want := can_act and not on_floor and Input.is_action_pressed("jump")
	var was := thrusting
	if want and (thrusting or fuel >= MIN_TO_START) and fuel > 0.0:
		thrusting = true
		fuel = maxf(0.0, fuel - DRAIN * delta)
		_last_use = now
		if player.velocity.y < MAX_RISE:
			player.velocity.y = minf(MAX_RISE, player.velocity.y + THRUST * delta)
		# A little extra air control while thrusting.
		player.velocity.x += move_dir.x * 4.0 * delta
		player.velocity.z += move_dir.z * 4.0 * delta
	else:
		thrusting = false
	if can_act and not on_floor and Input.is_action_just_pressed("sprint") and now >= _next_dash and fuel >= DASH_COST:
		var d := move_dir if move_dir.length() > 0.1 else -player.cam_yaw.global_basis.z
		d.y = 0
		d = d.normalized()
		player.velocity.x = d.x * DASH_SPEED
		player.velocity.z = d.z * DASH_SPEED
		player.velocity.y = maxf(player.velocity.y, 1.5)
		fuel -= DASH_COST
		_last_use = now
		_next_dash = now + DASH_COOLDOWN
		_burst()
	if on_floor and now - _last_use > REGEN_DELAY:
		fuel = minf(max_fuel, fuel + REGEN * delta)
	if thrusting != was:
		_show_flames(thrusting)
		Net.others(_net_thrust, [thrusting])


## Keeps fuel within a new maximum (rig changes).
func set_max_fuel(v: float) -> void:
	max_fuel = v
	fuel = minf(fuel, max_fuel)


func refill() -> void:
	fuel = max_fuel


func _process(_delta: float) -> void:
	if thrusting:
		for f in _flames:
			f.scale = Vector3(1, randf_range(0.75, 1.25), 1)
		_light.light_energy = randf_range(1.2, 2.0)


func _show_flames(on: bool) -> void:
	for f in _flames:
		f.visible = on
	_light.visible = on


func _burst() -> void:
	FX.flash(player.world, global_position + Vector3(0, 1.0, 0) + global_basis.z * 0.3, Color(0.5, 0.8, 1.0), 2.5)
	GameData.play_3d("Sci-Fi/Turret Reload.wav", global_position, -12.0, 1.6)


func _net_thrust(on: bool) -> void:
	thrusting = on
	_show_flames(on)
