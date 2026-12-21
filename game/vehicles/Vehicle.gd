@icon("res://addons/at-icons/node3d/car.svg")
class_name Vehicle
extends AnimatableBody3D
## Snow bike (1 seat) or crawler (driver + 3 riders). Vehicles are placed from the world
## seed, so every client and the server has the same ones (no spawn messages). The host
## hands out seats; whoever sits in seat 0 simulates the vehicle and broadcasts its
## position, like a player does. Riders are pinned to their seats and can shoot (not the driver).

const KINDS := {
	"bike": {"title": "Snow bike", "seats": 1, "speed": 24.0, "reverse": 7.0, "accel": 11.0, "turn": 1.9},
	"crawler": {"title": "Crawler", "seats": 4, "speed": 15.0, "reverse": 5.0, "accel": 6.0, "turn": 1.15},
}
const SEATS := {
	"bike": [Vector3(0, 0.55, 0.25)],
	"crawler": [Vector3(-0.55, 0.95, -0.7), Vector3(0.55, 0.95, -0.7), Vector3(-0.55, 0.95, 1.0), Vector3(0.55, 0.95, 1.0)],
}
const NET_RATE := 1.0 / 15.0
const ENTER_RANGE := 3.5
const DEEP_WATER := 0.6        # can't drive where the ground is this far under the water line

var vid := 0
var kind := "bike"
var home := Vector3.ZERO
var home_yaw := 0.0
## Peer id per seat (0 = empty); seat 0 drives.
var seats: Array = []
var speed := 0.0
var last_used := 0.0           # host: for returning abandoned vehicles home
var world: Node

var _body: Node3D              # visual, tilted to the slope
var _label: Label3D
var _net_pos := Vector3.ZERO
var _net_yaw := 0.0
var _net_timer := 0.0
var _lamp: OmniLight3D


func setup(p_id: int, p_kind: String, pos: Vector3, yaw: float) -> void:
	vid = p_id
	kind = p_kind
	home = pos
	home_yaw = yaw
	name = "V_%d" % p_id
	seats = []
	for i in int(KINDS[kind].seats):
		seats.append(0)


func spec() -> Dictionary:
	return KINDS[kind]


func title() -> String:
	return KINDS[kind].title


func _ready() -> void:
	world = get_tree().current_scene
	add_to_group("vehicles")
	sync_to_physics = false
	collision_layer = 1
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.9, 0.9, 2.4) if kind == "bike" else Vector3(2.4, 1.4, 4.0)
	cs.shape = box
	cs.position.y = box.size.y * 0.5 + 0.1
	add_child(cs)
	_body = Node3D.new()
	add_child(_body)
	if kind == "bike":
		_build_bike()
	else:
		_build_crawler()
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 28
	_label.outline_size = 8
	_label.pixel_size = 0.004
	_label.position.y = 1.9 if kind == "bike" else 2.6
	_label.visibility_range_end = 30.0
	add_child(_label)
	global_position = home
	rotation.y = home_yaw
	_net_pos = home
	_net_yaw = home_yaw
	Net.expose([_net_state])
	_refresh_label()


func _mat(c: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


func _box(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	_body.add_child(mi)
	return mi


## Meshy body for this vehicle, fitted to its collision box. Meshy vehicles come front-left
## (-X) in their side view; ours drive along -Z. False when the model is missing.
func _meshy_body(model: String, fit: Vector3) -> bool:
	var m := Models.meshy_fit("vehicles", model, fit, Basis(Vector3.UP, -PI * 0.5))
	if m == null:
		return false
	_body.add_child(m)
	return true


func _build_bike() -> void:
	if _meshy_body("snow_bike", Vector3(0.9, 1.1, 2.4)):
		_add_lamp(Vector3(0, 0.6, -1.1), 9.0)
		return
	var paint := _mat(Color(0.85, 0.4, 0.15))
	var dark := _mat(Color(0.18, 0.18, 0.2))
	_box(Vector3(0.6, 0.35, 1.7), Vector3(0, 0.45, 0.1), paint)          # body
	_box(Vector3(0.5, 0.18, 0.7), Vector3(0, 0.7, 0.35), dark)           # seat
	_box(Vector3(0.7, 0.25, 1.4), Vector3(0, 0.2, 0.45), dark)           # rear track
	_box(Vector3(0.12, 0.06, 1.1), Vector3(-0.3, 0.06, -0.75), dark, Vector3(0.15, 0, 0))   # skis
	_box(Vector3(0.12, 0.06, 1.1), Vector3(0.3, 0.06, -0.75), dark, Vector3(0.15, 0, 0))
	_box(Vector3(0.7, 0.06, 0.06), Vector3(0, 0.95, -0.45), dark)        # handlebar
	_box(Vector3(0.35, 0.25, 0.1), Vector3(0, 0.8, -0.55), _mat(Color(0.7, 0.85, 1.0), 0.3))  # screen
	_add_lamp(Vector3(0, 0.6, -1.1), 9.0)


func _add_lamp(pos: Vector3, reach: float) -> void:
	_lamp = OmniLight3D.new()
	_lamp.light_color = Color(1.0, 0.9, 0.7)
	_lamp.omni_range = reach
	_lamp.position = pos
	_body.add_child(_lamp)


func _build_crawler() -> void:
	if _meshy_body("crawler", Vector3(2.4, 2.2, 4.0)):
		_add_lamp(Vector3(0, 1.0, -2.2), 12.0)
		return
	var paint := _mat(Color(0.3, 0.45, 0.55))
	var dark := _mat(Color(0.16, 0.16, 0.18))
	for x in [-1.05, 1.05]:
		_box(Vector3(0.45, 0.6, 4.0), Vector3(x, 0.3, 0), dark)          # tracks
	_box(Vector3(1.8, 0.5, 3.8), Vector3(0, 0.7, 0), paint)               # hull
	_box(Vector3(1.9, 1.0, 1.1), Vector3(0, 1.3, -1.45), paint)           # cab
	_box(Vector3(1.7, 0.5, 0.06), Vector3(0, 1.45, -2.0), _mat(Color(0.7, 0.85, 1.0), 0.3))  # windscreen
	for x in [-0.92, 0.92]:
		_box(Vector3(0.06, 0.4, 2.4), Vector3(x, 1.15, 0.6), dark)       # rails
	_box(Vector3(1.6, 0.15, 0.5), Vector3(0, 1.0, 1.0), dark)             # rear bench
	_add_lamp(Vector3(0, 1.0, -2.2), 12.0)


# ---------------------------------------------------------------- seats
func driver_id() -> int:
	return int(seats[0])


func seat_of(peer: int) -> int:
	return seats.find(peer)


func free_seat() -> int:
	return seats.find(0)


func occupied() -> bool:
	for s in seats:
		if int(s) != 0:
			return true
	return false


func seat_position(i: int) -> Vector3:
	return global_transform * SEATS[kind][clampi(i, 0, SEATS[kind].size() - 1)]


func _refresh_label() -> void:
	var used := 0
	for s in seats:
		if int(s) != 0:
			used += 1
	var verb := "drive" if driver_id() == 0 else ("ride" if used < seats.size() else "full")
	_label.text = "%s  %d/%d\n[E] %s" % [title(), used, seats.size(), verb]


## All clients: the host's seat list (and where the vehicle is, so everyone agrees).
func apply_seats(list: Array, pos: Vector3, yaw: float) -> void:
	var was_mine := driver_id() == Net.my_id()
	seats = list.duplicate()
	if not (was_mine and driver_id() == Net.my_id()):
		_net_pos = pos
		_net_yaw = yaw
		if global_position.distance_to(pos) > 4.0:
			global_position = pos
			rotation.y = yaw
	if driver_id() == 0:
		speed = 0.0
	_refresh_label()


# ---------------------------------------------------------------- driving
func _physics_process(delta: float) -> void:
	if driver_id() != 0 and driver_id() == Net.my_id():
		return   # the local driver's Player calls drive()
	# Everyone else follows the broadcast state.
	if global_position.distance_to(_net_pos) > 12.0:
		global_position = _net_pos
	else:
		global_position = global_position.lerp(_net_pos, clampf(10.0 * delta, 0, 1))
	rotation.y = lerp_angle(rotation.y, _net_yaw, clampf(10.0 * delta, 0, 1))
	_tilt(delta)


## Local driver, from Player._physics_process. `input` is the move vector (y < 0 = forward).
func drive(delta: float, input: Vector2) -> void:
	var s := spec()
	var throttle := -input.y
	var target: float = float(s.speed) * throttle if throttle >= 0.0 else float(s.reverse) * throttle
	var rate: float = float(s.accel)
	if is_zero_approx(throttle):
		rate *= 0.6
	elif signf(target) != signf(speed) and absf(speed) > 0.5:
		rate *= 2.0
	speed = move_toward(speed, target, rate * delta)
	var turn := -input.x * float(s.turn) * clampf(absf(speed) / 6.0, 0.0, 1.0) * (1.0 if speed >= 0.0 else -1.0)
	rotation.y += turn * delta
	var fwd := -global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var step := fwd * speed * delta
	# Obstacles (rocks, trees, buildings, steep slopes): a short ray at knee height.
	if absf(speed) > 0.1:
		var dir := fwd * signf(speed)
		var from := global_position + Vector3(0, 0.8, 0)
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * (absf(speed) * delta + (1.4 if kind == "bike" else 2.3)))
		q.collision_mask = 1
		q.exclude = [get_rid()]
		var space := get_world_3d().direct_space_state
		if space and space.intersect_ray(q):
			speed = -speed * 0.25
			step = Vector3.ZERO
	var b: TerrainBuilder = world.builder
	var next := global_position + step
	if b.ground(next.x, next.z) < TerrainBuilder.WATER_LEVEL - DEEP_WATER:
		speed = 0.0
		next = global_position
	next.y = b.ground(next.x, next.z)
	global_position = next
	_net_pos = next
	_net_yaw = rotation.y
	_tilt(delta)
	_net_timer += delta
	if _net_timer >= NET_RATE:
		_net_timer = 0.0
		Net.others(_net_state, [global_position, rotation.y], false)


## Visual pitch/roll to the slope (the collision box stays upright).
func _tilt(delta: float) -> void:
	var b: TerrainBuilder = world.builder if world else null
	if b == null:
		return
	var p := global_position
	var f := -global_basis.z * 1.2
	var r := global_basis.x * 0.8
	var pitch := atan2(b.ground(p.x + f.x, p.z + f.z) - b.ground(p.x - f.x, p.z - f.z), 2.4)
	var roll := atan2(b.ground(p.x + r.x, p.z + r.z) - b.ground(p.x - r.x, p.z - r.z), 1.6)
	_body.rotation.x = lerp_angle(_body.rotation.x, pitch, clampf(8.0 * delta, 0, 1))
	_body.rotation.z = lerp_angle(_body.rotation.z, -roll, clampf(8.0 * delta, 0, 1))
	if _lamp:
		_lamp.visible = driver_id() != 0


func _net_state(pos: Vector3, yaw: float) -> void:
	_net_pos = pos
	_net_yaw = yaw
	last_used = Time.get_ticks_msec() / 1000.0
