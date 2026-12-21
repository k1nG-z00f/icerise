@icon("res://addons/at-icons/node3d/dog.svg")
class_name WolfModel
extends Node3D
## Procedural ice-wolf built from primitives, animated in code. Mirrors the parts of
## CharacterModel that Enemy uses (state, play, one_shot, is_busy, tint, set_gun,
## muzzle_position), so Enemy can drive either model.
##
## States: idle, walk, jog, sprint, aim (crouched, ready to pounce); one-shots:
## shoot (bite), hit (flinch); death (rolls onto its side).

const ONE_SHOTS := ["shoot", "hit"]
const GAIT := {"idle": 0.0, "aim": 0.0, "walk": 5.0, "jog": 9.0, "sprint": 13.0}

var state := ""
var _one_shot_until := 0.0
var _one_shot_len := 0.3
var _phase := 0.0
var _death_t := -1.0

var _root: Node3D           # everything except the shadow; tilted on death
var _body: Node3D
var _head: Node3D
var _jaw: Node3D
var _bite_point: Node3D
var _tail: Node3D
var _legs: Array[Node3D] = []   # FL, FR, BL, BR hip pivots
var _fur: StandardMaterial3D
var _dark: StandardMaterial3D
var _eye: StandardMaterial3D


func _ready() -> void:
	_fur = StandardMaterial3D.new()
	_fur.albedo_color = Color(0.78, 0.82, 0.86)
	_fur.roughness = 0.9
	_dark = StandardMaterial3D.new()
	_dark.albedo_color = Color(0.16, 0.21, 0.27)
	_dark.roughness = 0.86
	var guard_hair := StandardMaterial3D.new()
	guard_hair.albedo_color = Color(0.42, 0.53, 0.63)
	guard_hair.roughness = 0.95
	_eye = StandardMaterial3D.new()
	_eye.albedo_color = Color(0.5, 0.85, 1.0)
	_eye.emission_enabled = true
	_eye.emission = Color(0.45, 0.85, 1.0)
	_eye.emission_energy_multiplier = 2.5
	_root = Node3D.new()
	add_child(_root)
	# Body (forward is -Z)
	_body = Node3D.new()
	_body.position.y = 0.78
	_root.add_child(_body)
	_form(_body, Vector3(0.49, 0.47, 1.25), _fur, Vector3.ZERO)
	_form(_body, Vector3(0.57, 0.57, 0.64), _fur, Vector3(0, 0.04, -0.33))
	_form(_body, Vector3(0.40, 0.40, 0.46), _fur, Vector3(0, 0, 0.38))
	_form(_body, Vector3(0.46, 0.17, 0.98), guard_hair, Vector3(0, 0.20, -0.02))
	var neck := _form(_body, Vector3(0.44, 0.41, 0.63), guard_hair, Vector3(0, 0.15, -0.52))
	neck.rotation.x = 0.38
	# Head
	_head = Node3D.new()
	_head.position = Vector3(0, 1.0, -0.72)
	_root.add_child(_head)
	_form(_head, Vector3(0.36, 0.32, 0.43), _fur, Vector3(0, 0, -0.12))
	_form(_head, Vector3(0.23, 0.15, 0.37), _fur, Vector3(0, -0.06, -0.36))
	_form(_head, Vector3(0.12, 0.08, 0.09), _dark, Vector3(0, -0.045, -0.53))
	_jaw = Node3D.new()
	_jaw.position = Vector3(0, -0.11, -0.21)
	_head.add_child(_jaw)
	_form(_jaw, Vector3(0.19, 0.074, 0.31), guard_hair, Vector3(0, -0.025, -0.15))
	_bite_point = Node3D.new()
	_bite_point.position = Vector3(0, -0.05, -0.15)
	_jaw.add_child(_bite_point)
	for sx in [-1.0, 1.0]:
		var ear := MeshInstance3D.new()
		var ear_mesh := CylinderMesh.new()
		ear_mesh.top_radius = 0.004
		ear_mesh.bottom_radius = 0.078
		ear_mesh.height = 0.21
		ear_mesh.radial_segments = 4
		ear_mesh.rings = 0
		ear.mesh = ear_mesh
		ear.material_override = guard_hair
		ear.position = Vector3(0.12 * sx, 0.20, -0.05)
		ear.scale.z = 0.65
		ear.rotation.z = -0.30 * sx
		_head.add_child(ear)
		_form(_head, Vector3(0.10, 0.075, 0.12), _dark, Vector3(0.132 * sx, 0.045, -0.254))
		_form(_head, Vector3(0.061, 0.027, 0.043), _eye, Vector3(0.144 * sx, 0.043, -0.302))
	# Tail
	_tail = Node3D.new()
	_tail.position = Vector3(0, 0.92, 0.55)
	_root.add_child(_tail)
	_form(_tail, Vector3(0.19, 0.18, 0.55), _fur, Vector3(0, -0.035, 0.20))
	var tip := _form(_tail, Vector3(0.12, 0.13, 0.32), guard_hair, Vector3(0, -0.075, 0.41))
	tip.rotation.x = 0.20
	# Legs: hip pivot + upper leg + paw
	for p in [Vector3(-0.16, 0.62, -0.42), Vector3(0.16, 0.62, -0.42), Vector3(-0.16, 0.62, 0.4), Vector3(0.16, 0.62, 0.4)]:
		var hip := Node3D.new()
		hip.position = p
		_root.add_child(hip)
		var hind: bool = p.z > 0.0
		var thigh := _form(hip, Vector3(0.20, 0.43, 0.24), _fur, Vector3(0, -0.115, -0.025 if hind else 0.0))
		thigh.rotation.x = 0.38 if hind else -0.12
		var shin := _form(hip, Vector3(0.123, 0.39, 0.143), guard_hair, Vector3(0, -0.411, 0.014 if hind else 0.0))
		shin.rotation.x = -0.18 if hind else 0.08
		_form(hip, Vector3(0.15, 0.095, 0.22), _dark, Vector3(0, -0.576, -0.035))
		_legs.append(hip)
	_use_meshy_skin()
	play("idle")


## Meshy ice-wolf: a skinned copy of the Meshy mesh whose bones follow the pivots above, so
## the same code animation drives it. The primitives stay as (hidden) pivots.
var _skel: Skeleton3D
var _bone_nodes: Array[Node3D] = []


func _use_meshy_skin() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var nodes: Array[Node3D] = [_body, _head, _tail, _legs[0], _legs[1], _legs[2], _legs[3]]
	var rest := {}
	for i in WolfSkin.BONES.size():
		rest[WolfSkin.BONES[i]] = nodes[i].transform
	if not WolfSkin.ensure(rest, Models.bounds(_root)):
		return
	for mi in _root.find_children("*", "MeshInstance3D", true, false):
		mi.visible = false
	_skel = WolfSkin.attach(_root)
	_bone_nodes = nodes


func _sync_bones() -> void:
	if _skel:
		for i in _bone_nodes.size():
			_skel.set_bone_pose(i, _bone_nodes[i].transform)
		var jr := _skel.get_bone_rest(WolfSkin.JAW)
		_skel.set_bone_pose(WolfSkin.JAW, Transform3D(jr.basis * _jaw.basis, jr.origin))


func _form(parent: Node3D, size: Vector3, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 8
	mesh.rings = 4
	mi.mesh = mesh
	mi.scale = size
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func play(s: String, force := false) -> void:
	if s == "death":
		state = "death"
		if _death_t < 0.0:
			_death_t = 0.0
		return
	if state == "death":
		return
	if not force and is_busy():
		return
	state = s


func one_shot(s: String, speed := 1.0) -> void:
	if state == "death":
		return
	state = s
	_one_shot_len = (0.35 if s == "shoot" else 0.3) / maxf(speed, 0.1)
	_one_shot_until = Time.get_ticks_msec() / 1000.0 + _one_shot_len


func is_busy() -> bool:
	return Time.get_ticks_msec() / 1000.0 < _one_shot_until


func tint(c: Color) -> void:
	_fur.albedo_color = c
	if _skel:
		Models.tint_whole(_skel, c, 0.35)


## Pack alphas glow a little meaner.
func set_alpha(on: bool) -> void:
	if on:
		_eye.emission = Color(1.0, 0.55, 0.2)
		_eye.albedo_color = Color(1.0, 0.6, 0.2)


func set_gun(_weapon: Dictionary) -> void:
	pass


## Where bite effects come from.
func muzzle_position() -> Vector3:
	return _bite_point.global_position


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if state == "death":
		_death_t += delta
		var k := clampf(_death_t / 0.6, 0.0, 1.0)
		_root.rotation.z = lerpf(0.0, PI * 0.5, k)
		_root.position.y = lerpf(0.0, -0.35, k)
		for i in _legs.size():
			_legs[i].rotation.x = lerpf(_legs[i].rotation.x, 0.6 if i < 2 else -0.6, k)
		_sync_bones()
		return
	var busy := is_busy()
	var gait: float = GAIT.get(state, 0.0)
	_phase += delta * gait
	# Legs: diagonal pairs swing together.
	var amp := 0.0 if gait == 0.0 else clampf(gait / 13.0, 0.3, 1.0) * 0.75
	for i in _legs.size():
		var off := 0.0 if (i == 0 or i == 3) else PI
		_legs[i].rotation.x = sin(_phase + off) * amp
	_body.position.y = 0.78 + absf(sin(_phase)) * 0.05 * amp
	# Head and tail
	var crouch := 1.0 if state == "aim" else 0.0
	_root.position.y = lerpf(_root.position.y, -0.12 * crouch, clampf(10.0 * delta, 0.0, 1.0))
	var head_x := -0.25 * crouch
	var jaw_x := 0.0
	var head_z := -0.72
	if busy and state == "shoot":
		var p := 1.0 - (_one_shot_until - now) / _one_shot_len
		var lunge := sin(clampf(p, 0.0, 1.0) * PI)
		head_z -= 0.25 * lunge
		jaw_x = -0.55 * lunge
		head_x -= 0.15 * lunge
	elif busy and state == "hit":
		head_x = 0.35
	_head.position.z = head_z
	_head.rotation.x = lerpf(_head.rotation.x, head_x, clampf(14.0 * delta, 0.0, 1.0))
	_jaw.rotation.x = jaw_x
	_tail.rotation.x = -0.35 + (0.25 if gait > 8.0 else 0.0)
	_tail.rotation.y = sin(now * (9.0 if gait > 0.0 else 3.0)) * 0.3
	_sync_bones()
