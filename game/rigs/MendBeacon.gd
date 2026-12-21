@icon("res://addons/at-icons/node3d/heart.svg")
class_name MendBeacon
extends Node3D
## Healing beacon. Spawned on every client; each client heals only its own player,
## so healing stays owner-authoritative like the rest of player health.

const HEAL_PER_SEC := 9.0

var radius := 6.0
var lifetime := 6.0
var _ring: MeshInstance3D


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.4, 1.0, 0.5, 0.25)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.15
	cm.cap_top = false
	cm.cap_bottom = false
	_ring.mesh = cm
	_ring.material_override = mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.1
	add_child(_ring)
	var model := Models.instance("props", "mend_beacon", Color(0.3, 1.0, 0.45))
	if model:
		add_child(model)
	else:
		_build_pole()
	var light := OmniLight3D.new()
	light.light_color = Color(0.4, 1.0, 0.5)
	light.light_energy = 1.5
	light.omni_range = radius
	light.position.y = 1.4
	add_child(light)
	var t := create_tween()
	t.tween_interval(lifetime)
	t.tween_callback(queue_free)
	GameData.play_3d("pickup_health", global_position, -4.0)


func _build_pole() -> void:
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.06
	pm.bottom_radius = 0.1
	pm.height = 1.2
	pole.mesh = pm
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.3, 1.0, 0.45)
	pmat.emission_enabled = true
	pmat.emission = Color(0.3, 1.0, 0.45)
	pmat.emission_energy_multiplier = 2.0
	pole.material_override = pmat
	pole.position.y = 0.6
	add_child(pole)


func _physics_process(delta: float) -> void:
	_ring.rotation.y += delta
	var lp: Player = get_tree().current_scene.local_player
	if lp and not lp.dead and lp.global_position.distance_to(global_position) <= radius:
		lp.heal(HEAL_PER_SEC * delta)
