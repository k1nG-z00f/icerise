@icon("res://addons/at-icons/node3d/shield.svg")
class_name Barrier
extends Node3D
## Temporary energy shield spawned by abilities on every client. It has no collision:
## each client checks incoming damage against all barriers (Barrier.blocks), so raider
## shots are stopped for anyone behind or inside one, while players can shoot out.

enum Kind { WALL, DOME }

var kind := Kind.WALL
var size := Vector3(3.2, 2.2, 0.3)   # wall: width, height, depth
var radius := 5.0                     # dome
var lifetime := 4.0
var color := Color(0.35, 0.7, 1.0)

var _mesh: MeshInstance3D
var _mat: StandardMaterial3D


static func spawn_wall(parent: Node, pos: Vector3, yaw: float, duration: float, tint: Color) -> Barrier:
	var b := Barrier.new()
	b.kind = Kind.WALL
	b.lifetime = duration
	b.color = tint
	parent.add_child(b)
	b.global_position = pos
	b.rotation.y = yaw
	return b


static func spawn_dome(parent: Node, pos: Vector3, r: float, duration: float, tint: Color) -> Barrier:
	var b := Barrier.new()
	b.kind = Kind.DOME
	b.radius = r
	b.lifetime = duration
	b.color = tint
	parent.add_child(b)
	b.global_position = pos
	return b


## True if a shot travelling from `from` to `to` passes through any live barrier.
static func blocks(tree: SceneTree, from: Vector3, to: Vector3) -> bool:
	for b in tree.get_nodes_in_group("barriers"):
		if b._blocks(from, to):
			return true
	return false


func _ready() -> void:
	add_to_group("barriers")
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.albedo_color = Color(color, 0.22)
	_mat.emission_enabled = true
	_mat.emission = color
	_mat.emission_energy_multiplier = 1.5
	_mesh = MeshInstance3D.new()
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.material_override = _mat
	if kind == Kind.WALL:
		var bm := BoxMesh.new()
		bm.size = size
		_mesh.mesh = bm
		_mesh.position.y = size.y * 0.5
	else:
		var sm := SphereMesh.new()
		sm.radius = radius
		sm.height = radius * 2.0
		_mesh.mesh = sm
	add_child(_mesh)
	# Emitter on the ground at the wall's foot / dome's centre (absent model: no emitter).
	var emitter := Models.instance("props", "barrier_emitter", color)
	if emitter:
		add_child(emitter)
	scale = Vector3(0.05, 0.05, 0.05)
	var t := create_tween()
	t.tween_property(self, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_interval(maxf(0.0, lifetime - 0.5))
	t.tween_property(_mat, "albedo_color:a", 0.0, 0.3)
	t.tween_callback(queue_free)
	GameData.play_3d("Sci-Fi/Pulse Sniper.wav", global_position, -14.0, 0.5)


func _process(_delta: float) -> void:
	_mat.emission_energy_multiplier = 1.2 + 0.4 * sin(Time.get_ticks_msec() / 120.0)


func _blocks(from: Vector3, to: Vector3) -> bool:
	if is_queued_for_deletion():
		return false
	if kind == Kind.DOME:
		var c := global_position
		var from_in := from.distance_to(c) < radius
		var to_in := to.distance_to(c) < radius
		return from_in != to_in   # crossing the shell either way
	# Wall: intersect the segment with the wall's plane, then test the rectangle.
	var local_from := to_local(from)
	var local_to := to_local(to)
	if signf(local_from.z) == signf(local_to.z):
		return false
	var t := local_from.z / (local_from.z - local_to.z)
	var p := local_from.lerp(local_to, t)
	return absf(p.x) <= size.x * 0.5 and p.y >= -0.2 and p.y <= size.y
