@icon("res://addons/at-icons/node3d/airplane.svg")
class_name Glider
extends Node3D
## Fold-out wings on the jet rig. Owner: in the air, press X (or Jump once the jet tank is
## dry or you're falling fast) to open them; glider pads open them for you at the top of
## the launch. Look down to dive and gain speed, look up to trade speed for lift; too slow
## with the nose up and the wings stall and fold. X or crouch folds them; landing folds them.
## Remote copies only show the wings.

const MIN_ALT := 6.0          # metres above ground needed to open
const FAST_FALL := -11.0      # falling faster than this lets Jump open the wings even with jet fuel
const MAX_SPEED := 34.0
const MIN_SPEED := 9.0        # below this with the nose up: stall
const TURN_RATE := 2.2        # rad/s the heading follows the camera
const OPEN_SPEED := 13.0

var player: Player
var gliding := false
var armed := false            # set by glider pads: open at the top of the launch
var speed := 0.0
var _heading := Vector3.FORWARD
var _wings: Node3D


func _ready() -> void:
	name = "Glider"
	player = get_parent() as Player
	_build()
	Net.expose([_net_glide])


func _build() -> void:
	_wings = Node3D.new()
	_wings.visible = false
	add_child(_wings)
	# Meshy wings are modelled upright, facing the camera (span on X, chord on Y): tip them
	# flat so the mounting bracket leads (-Z), then sit them on the jet rig.
	var model := Models.meshy_fit("gear", "glider", Vector3(3.4, 0.0, 0.0), Basis(Vector3.RIGHT, -PI * 0.5))
	if model:
		model.position = Vector3(0, 1.25, 0.1)
		_wings.add_child(model)
		return
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.85, 0.88, 0.92)
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(1.0, 0.55, 0.2)
	trim.emission_enabled = true
	trim.emission = Color(1.0, 0.5, 0.2)
	trim.emission_energy_multiplier = 1.2
	for side in [-1.0, 1.0]:
		var w := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(1.6, 0.05, 0.9)
		pm.left_to_right = 0.0 if side < 0 else 1.0
		w.mesh = pm
		w.material_override = cloth
		w.position = Vector3(0.85 * side, 1.35, 0.25)
		w.rotation.z = 0.08 * side
		_wings.add_child(w)
		var edge := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.6, 0.06, 0.06)
		edge.mesh = bm
		edge.material_override = trim
		edge.position = Vector3(0.85 * side, 1.37, -0.2)
		_wings.add_child(edge)


func height_above_ground() -> float:
	var w: Node = player.world
	if w == null or w.builder == null:
		return 0.0
	return player.global_position.y - w.builder.ground(player.global_position.x, player.global_position.z)


## Owner: X pressed. Opens or folds the wings.
func toggle() -> void:
	if gliding:
		fold()
	elif not player.is_on_floor() and height_above_ground() >= MIN_ALT:
		_open()


## Owner: Jump pressed in the air. Opens the wings when the jet tank is dry or the fall is
## fast; returns true if it did (the jetpack then sits this frame out).
func try_open() -> bool:
	if gliding or player.is_on_floor() or height_above_ground() < MIN_ALT:
		return false
	var dry := player.jetpack.fuel < Jetpack.MIN_TO_START
	if not (dry or player.velocity.y < FAST_FALL or armed):
		return false
	_open()
	return true


func _open() -> void:
	gliding = true
	armed = false
	var h := Vector3(player.velocity.x, 0, player.velocity.z)
	speed = maxf(h.length(), OPEN_SPEED)
	_heading = h.normalized() if h.length() > 1.0 else _cam_fwd()
	_show(true)
	Net.others(_net_glide, [true])
	GameData.play_3d("Sci-Fi/Turret Reload.wav", global_position, -10.0, 0.6)


func fold(reason := "") -> void:
	if not gliding:
		return
	gliding = false
	_show(false)
	Net.others(_net_glide, [false])
	if reason != "" and player.world.hud:
		player.world.hud.message(reason, Color(0.8, 0.9, 1.0))


func _cam_fwd() -> Vector3:
	var f: Vector3 = -player.cam_yaw.global_basis.z if player.cam_yaw else -player.global_basis.z
	f.y = 0.0
	return f.normalized()


## Owner only, after gravity and ground movement. Returns true while gliding (the player
## then skips the jetpack).
func physics_step(delta: float, can_act: bool) -> bool:
	if not gliding:
		if armed and player.velocity.y < 0.5 and height_above_ground() > 4.0:
			_open()
		elif armed and player.is_on_floor() and player.velocity.y <= 0.0:
			armed = false
		if not gliding:
			return false
	if player.is_on_floor() or height_above_ground() < 0.8:
		fold()
		return false
	if can_act and Input.is_action_just_pressed("crouch"):
		player.crouching = false
		fold()
		return false
	# Nose angle from the camera: looking down dives, looking up climbs.
	var pitch: float = player.cam_pitch.rotation.x if player.cam_pitch else 0.0
	var dive := clampf(-pitch, -0.7, 1.0)
	speed = clampf(speed + (dive * 16.0 - 1.2) * delta, 0.0, MAX_SPEED)
	if dive < -0.2 and speed < MIN_SPEED:
		fold("Stalled! The wings folded.")
		return false
	var sink := 2.0 + maxf(dive, 0.0) * 11.0
	var lift := maxf(-dive, 0.0) * speed * 0.22
	_heading = _heading.slerp(_cam_fwd(), clampf(TURN_RATE * delta, 0.0, 1.0)).normalized()
	player.velocity = Vector3(_heading.x * speed, lift - sink, _heading.z * speed)
	player.rotation.y = lerp_angle(player.rotation.y, atan2(-_heading.x, -_heading.z), clampf(8.0 * delta, 0, 1))
	_wings.rotation.x = lerpf(_wings.rotation.x, clampf(dive, -0.4, 0.5) * 0.5, clampf(6.0 * delta, 0, 1))
	return true


func _show(on: bool) -> void:
	_wings.visible = on


func _net_glide(on: bool) -> void:
	gliding = on
	_show(on)
