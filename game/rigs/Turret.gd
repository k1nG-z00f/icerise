@icon("res://addons/at-icons/node3d/gun.svg")
class_name Turret
extends Node3D
## Fieldwright auto-turret. Spawned on every client; only the host's copy deals damage
## (credited to the owning player). Other clients pick targets themselves for tracers.

const RANGE := 26.0
const FIRE_DELAY := 0.45
const DAMAGE := 7.0

var owner_peer := 0
var lifetime := 20.0
var _head: Node3D
var _muzzle_local := Vector3(0, 0.02, -0.75)   # in _head space
var _next_shot := 0.0
var _target: Enemy


func _ready() -> void:
	# Blender model: the whole turret turns to aim (it's one mesh, and the base is round).
	var model := Models.instance("props", "turret", Color(0.95, 0.85, 0.3))
	if model:
		_head = model
		add_child(model)
		_muzzle_local = Models.marker_pos(model, "Muzzle", Vector3(0, 0.86, -0.64))
		_appear()
		return
	_build_primitive()
	_appear()


func _build_primitive() -> void:
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.3, 0.3, 0.32)
	base_mat.metallic = 0.5
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.95, 0.85, 0.3)
	trim.emission_enabled = true
	trim.emission = Color(0.95, 0.8, 0.2)
	trim.emission_energy_multiplier = 0.8
	var base := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.25
	cm.bottom_radius = 0.4
	cm.height = 0.7
	base.mesh = cm
	base.material_override = base_mat
	base.position.y = 0.35
	add_child(base)
	_head = Node3D.new()
	_head.position.y = 0.85
	add_child(_head)
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.45, 0.3, 0.5)
	box.mesh = bm
	box.material_override = trim
	_head.add_child(box)
	var barrel := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	bc.top_radius = 0.05
	bc.bottom_radius = 0.05
	bc.height = 0.6
	barrel.mesh = bc
	barrel.material_override = base_mat
	barrel.rotation.x = deg_to_rad(90)
	barrel.position = Vector3(0, 0.02, -0.45)
	_head.add_child(barrel)


func _appear() -> void:
	scale = Vector3.ONE * 0.1
	var t := create_tween()
	t.tween_property(self, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_interval(maxf(0.0, lifetime - 0.6))
	t.tween_property(self, "scale", Vector3.ONE * 0.05, 0.3)
	t.tween_callback(queue_free)
	GameData.play_3d("Sci-Fi/Turret Reload.wav", global_position, -4.0)


func _physics_process(_delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _target == null or not is_instance_valid(_target) or _target.dead or _target.global_position.distance_to(global_position) > RANGE:
		_target = _find_target()
	if _target == null:
		_head.rotation.y += 0.02
		return
	var to := _target.global_position - global_position
	_head.rotation.y = lerp_angle(_head.rotation.y, atan2(-to.x, -to.z), 0.25)
	if now < _next_shot:
		return
	_next_shot = now + FIRE_DELAY
	var muzzle := _head.global_transform * _muzzle_local
	var chest := _target.global_position + Vector3(0, 1.2, 0)
	var q := PhysicsRayQueryParameters3D.create(muzzle, chest)
	q.collision_mask = 1
	if get_world_3d().direct_space_state.intersect_ray(q):
		_target = null
		return
	var world := get_tree().current_scene
	FX.tracer(world, muzzle, chest, Color(1.0, 0.85, 0.3))
	FX.flash(world, muzzle, Color(1.0, 0.85, 0.3), 1.2)
	GameData.play_3d("Steampunk/Steampunk Gun.wav", muzzle, -14.0, 1.4)
	if Net.is_host():
		var owner_player := world.players_root.get_node_or_null("P_%d" % owner_peer) as Player
		_target.apply_damage(DAMAGE, owner_player)


func _find_target() -> Enemy:
	var best: Enemy = null
	var bd := RANGE
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var d: float = e.global_position.distance_to(global_position)
		if d < bd:
			bd = d
			best = e
	return best
