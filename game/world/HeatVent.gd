@icon("res://addons/at-icons/node3d/fire.svg")
class_name HeatVent
extends Node3D
## A wrecked Veil heat-pump with an exposed heatcore. Hold E next to it to extract
## heatcore. Vents are placed from the world seed (same on every client) and each
## player taps their own copy: the cooldown lives in that player's save, so vents
## need no networking.

const RANGE := 3.0
const EXTRACT_TIME := 3.0
const COOLDOWN := 600.0     # seconds until the same player can tap this vent again

var vent_id := 0
var amount := 1             # heatcore per extraction (more further from the outpost)
var world: Node

var _core: MeshInstance3D
var _core_mat: StandardMaterial3D
var _light: OmniLight3D
var _label: Label3D
var _extracting := false
var _progress := 0.0
var _audio_tick := 0.0


func _ready() -> void:
	add_to_group("vents")
	world = get_tree().current_scene
	var rust := StandardMaterial3D.new()
	rust.albedo_color = Color(0.38, 0.28, 0.22)
	rust.metallic = 0.5
	rust.roughness = 0.8
	# Housing: the Meshy wrecked heat-pump, or a squat cylinder split open with fins.
	var model := Models.meshy_fit("world", "heat_vent", Vector3(2.7, 1.9, 2.7))
	if model:
		model.rotation.y = float(vent_id) * 2.39   # vary the facing from vent to vent
		add_child(model)
	else:
		_mesh(_cyl(1.1, 1.3, 1.2), rust, Vector3(0, 0.55, 0))
		_mesh(_cyl(0.9, 1.1, 0.12), rust, Vector3(0, 1.2, 0))
		for a in [0.4, 2.3, 4.1]:
			var fin := _mesh(_box(Vector3(0.15, 1.6, 0.9)), rust, Vector3(cos(a) * 1.25, 0.8, sin(a) * 1.25))
			fin.rotation.y = -a
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 1.25
	shape.height = 1.3
	cs.shape = shape
	cs.position.y = 0.6
	body.add_child(cs)
	add_child(body)
	# The exposed core.
	_core_mat = StandardMaterial3D.new()
	_core_mat.albedo_color = Color(1.0, 0.45, 0.12)
	_core_mat.emission_enabled = true
	_core_mat.emission = Color(1.0, 0.42, 0.1)
	_core_mat.emission_energy_multiplier = 3.0
	var sphere := SphereMesh.new()
	sphere.radius = 0.42
	sphere.height = 0.84
	# Over the Meshy housing it floats just above the roof as the "tappable" marker.
	_core = _mesh(sphere, _core_mat, Vector3(0, 2.35 if model else 1.65, 0))
	if model:
		_core.scale = Vector3.ONE * 0.6
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.5, 0.2)
	_light.light_energy = 2.0
	_light.omni_range = 7.0
	_light.position.y = 1.8
	add_child(_light)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position.y = 2.6
	_label.font_size = 28
	_label.outline_size = 8
	_label.pixel_size = 0.004
	_label.visibility_range_end = 45.0
	add_child(_label)
	_refresh()


func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	return m


func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func _mesh(mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _key() -> String:
	return str(vent_id)


## Seconds until the local player can tap this vent (0 = ready).
func cooldown_left() -> float:
	var p: Player = world.local_player if world else null
	if p == null:
		return 0.0
	return maxf(0.0, float(p.inventory.vent_ready.get(_key(), 0.0)) - Time.get_unix_time_from_system())


func is_ready() -> bool:
	return cooldown_left() <= 0.0


func in_range(p: Player) -> bool:
	return p.global_position.distance_to(global_position) <= RANGE


func is_extracting() -> bool:
	return _extracting


func progress() -> float:
	return _progress / EXTRACT_TIME


## Called when the local player presses E nearby. Extraction continues while E is held.
func start_extract(p: Player) -> void:
	if _extracting or not is_ready() or not in_range(p):
		return
	_extracting = true
	_progress = 0.0
	GameData.play_3d("Sci-Fi/Turret Reload.wav", global_position, -6.0, 0.7)


func _process(delta: float) -> void:
	_core.rotate_y(delta * (4.0 if _extracting else 0.8))
	var t := Time.get_ticks_msec() / 1000.0
	if is_ready():
		_light.light_energy = 2.0 + sin(t * 2.0 + vent_id) * 0.4
	if not _extracting:
		# Cooldown label ticks down once per second at most.
		_audio_tick -= delta
		if _audio_tick <= 0.0:
			_audio_tick = 1.0
			_refresh()
		return
	var p: Player = world.local_player
	if p == null or p.dead or not in_range(p) or not Input.is_action_pressed("interact"):
		_extracting = false
		_progress = 0.0
		return
	_progress += delta
	_light.light_energy = 2.0 + _progress * 2.5
	if _progress >= EXTRACT_TIME:
		_finish(p)


func _finish(p: Player) -> void:
	_extracting = false
	_progress = 0.0
	p.inventory.vent_ready[_key()] = Time.get_unix_time_from_system() + COOLDOWN
	p.inventory.add_heatcore(amount)
	p.contract_progress("vent")
	SteamService.unlock("FIRST_HEATCORE")
	FX.flash(world, global_position + Vector3(0, 1.7, 0), Color(1.0, 0.5, 0.2), 4.0)
	GameData.play_ui("legendary", -6.0)
	if world.hud:
		world.hud.message("Extracted %d heatcore (%d total). The vent needs %d minutes to recover." % [amount, p.inventory.heatcore, int(COOLDOWN / 60.0)], Color(1.0, 0.6, 0.25))
	_refresh()


func _refresh() -> void:
	var left := cooldown_left()
	var tappable := left <= 0.0
	_core.visible = tappable
	_light.visible = tappable
	if tappable:
		_label.text = "Heat vent (%d heatcore)\n[hold E] extract" % amount
		_label.modulate = Color(1.0, 0.65, 0.3)
	else:
		_label.text = "Heat vent - recovering %d:%02d" % [int(left) / 60, int(left) % 60]
		_label.modulate = Color(0.6, 0.6, 0.6)
