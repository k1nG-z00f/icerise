@icon("res://addons/at-icons/node3d/cube.svg")
class_name StructureModel
extends Node3D
## Visual for event structures that use the Enemy pipeline (health, damage, sync) but
## don't walk: a raider drop beacon, a whiteout anomaly's ice shard or its core.
## Exposes the same small API as CharacterModel / WolfModel so Enemy can drive it.

const ONE_SHOTS := ["hit"]

var kind := "beacon"
var state := "idle"
var _spin: Node3D
var _glow: StandardMaterial3D
var _light: OmniLight3D
var _busy_until := 0.0
var _siphon_hit_glow := 0.0
var _siphon_meshy := false
var _shard_hit_materials: Array[StandardMaterial3D] = []


func _init(p_kind := "beacon") -> void:
	kind = p_kind


func _ready() -> void:
	_spin = Node3D.new()
	add_child(_spin)
	match kind:
		"beacon":
			_build_beacon()
		"ice_shard":
			_build_shard()
		"anomaly_core":
			_build_core()
		"rimewyrm":
			_build_wyrm()
		"siphon":
			_build_siphon()


## Siphon: a squat pump on splayed legs with a pulsing amber bulb, drawing heat off the
## reactor through a hose that trails toward the middle.
func _build_siphon() -> void:
	# Fit height only: the hose extends far beyond the pump in X.
	var model := Models.meshy_fit("world", "siphon", Vector3(0, 3.45, 0))
	if model:
		_siphon_meshy = true
		var h := Models.bounds(model).size.y
		# In the delivered GLB the lamp/body axis is offset from the overall AABB
		# centre by (-0.191, +0.0435) / 0.770 of its height in X/Z.
		model.position = Vector3(0.191 / 0.770 * h, 0, -0.0435 / 0.770 * h)
		add_child(model)
	else:
		var metal := _mat(Color(0.28, 0.27, 0.26))
		var body := CylinderMesh.new()
		body.top_radius = 0.7
		body.bottom_radius = 0.85
		body.height = 2.0
		_add(self, body, metal, Vector3(0, 1.4, 0))
		for a in [0.0, 2.1, 4.2]:
			var leg := BoxMesh.new()
			leg.size = Vector3(0.18, 1.0, 0.18)
			var l := _add(self, leg, metal, Vector3(cos(a) * 0.85, 0.45, sin(a) * 0.85))
			l.rotation = Vector3(sin(a) * 0.4, 0, -cos(a) * 0.4)
		var hose := CylinderMesh.new()
		hose.top_radius = 0.14
		hose.bottom_radius = 0.14
		hose.height = 3.0
		_add(self, hose, _mat(Color(0.15, 0.15, 0.15)), Vector3(0, 0.6, 1.6)).rotation.x = PI * 0.5 - 0.25
	_glow = _mat(Color(1.0, 0.6, 0.2), 3.0, 0.9)
	var bulb := SphereMesh.new()
	bulb.radius = 0.55
	bulb.height = 1.1
	var bulb_visual := _add(_spin, bulb, _glow, Vector3(0, 2.9, 0))
	if model:
		# The original glow mesh sits inside the textured caged lamp, not above it.
		bulb_visual.scale = Vector3.ONE * 0.45
		bulb_visual.position.y = Models.bounds(model).size.y * 0.86
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.6, 0.25)
	_light.light_energy = 2.0
	_light.omni_range = 9.0
	_light.position.y = bulb_visual.position.y if model else 3.0
	add_child(_light)


func _mat(c: Color, glow := 0.0, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	m.roughness = 0.35
	return m


func _add(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## Raider drop beacon: a dropped cargo spike with a blinking red lamp and antenna.
func _build_beacon() -> void:
	var model := Models.meshy_fit("world", "drop_beacon", Vector3(2.0, 4.8, 2.0))
	if model:
		# Meshy spike; the blinking lamp (which also flashes on hits) sits on its red light,
		# about four-fifths of the way up, and the spinning stripe circles the waist.
		add_child(model)
		var top := Models.bounds(model).size.y
		_glow = _mat(Color(1.0, 0.2, 0.15), 3.0)
		var bulb := SphereMesh.new()
		bulb.radius = 0.2
		bulb.height = 0.4
		_add(_spin, bulb, _glow, Vector3(0, top * 0.8, 0))
		var band := BoxMesh.new()
		band.size = Vector3(1.0, 0.1, 0.16)
		_add(_spin, band, _glow, Vector3(0, top * 0.35, 0))
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.25, 0.2)
		_light.light_energy = 2.5
		_light.omni_range = 10.0
		_light.position.y = top * 0.8
		add_child(_light)
		return
	var metal := _mat(Color(0.3, 0.3, 0.32))
	var base := CylinderMesh.new()
	base.top_radius = 0.55
	base.bottom_radius = 0.9
	base.height = 1.2
	_add(self, base, metal, Vector3(0, 0.6, 0))
	var mast := CylinderMesh.new()
	mast.top_radius = 0.12
	mast.bottom_radius = 0.3
	mast.height = 3.2
	_add(self, mast, metal, Vector3(0, 2.6, 0))
	for a in [0.0, 2.1, 4.2]:
		var fin := BoxMesh.new()
		fin.size = Vector3(0.12, 1.0, 0.9)
		var f := _add(self, fin, metal, Vector3(cos(a) * 0.7, 0.7, sin(a) * 0.7))
		f.rotation.y = -a
	_glow = _mat(Color(1.0, 0.2, 0.15), 3.0)
	var lamp := SphereMesh.new()
	lamp.radius = 0.28
	lamp.height = 0.56
	_add(_spin, lamp, _glow, Vector3(0, 4.35, 0))
	var stripe := BoxMesh.new()
	stripe.size = Vector3(1.0, 0.14, 0.2)
	_add(_spin, stripe, _glow, Vector3(0, 1.25, 0))
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.25, 0.2)
	_light.light_energy = 2.5
	_light.omni_range = 10.0
	_light.position.y = 4.3
	add_child(_light)


## Orbiting ice shard: a tall pale crystal.
func _build_shard() -> void:
	var model := Models.meshy_fit("world", "ice_shard", Vector3(0.84, 2.0, 0.84))
	if model:
		# The old shard is centred about y = 0.6 in _spin's local space.
		model.position.y = -0.4
		_spin.add_child(model)
		# Flash duplicated original materials, retaining their textures and surface detail.
		# No primitive crystals are placed over the opaque imported shard.
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if mesh.mesh == null:
				continue
			for i in mesh.mesh.get_surface_count():
				var original := mesh.get_active_material(i) as StandardMaterial3D
				if original == null:
					continue
				var flash := original.duplicate() as StandardMaterial3D
				flash.emission_enabled = true
				flash.emission = Color(0.65, 0.9, 1.0)
				flash.emission_texture = original.albedo_texture
				flash.emission_energy_multiplier = 0.0
				mesh.set_surface_override_material(i, flash)
				_shard_hit_materials.append(flash)
		if not _shard_hit_materials.is_empty():
			_glow = _shard_hit_materials[0]
		else:
			# An unsupported material can still give a brief light on hit.
			_glow = _mat(Color(0.65, 0.9, 1.0), 1.4, 0.85)
			_light = OmniLight3D.new()
			_light.light_color = Color(0.65, 0.9, 1.0)
			_light.light_energy = 0.0
			_light.omni_range = 5.0
			_light.position.y = 0.6
			_spin.add_child(_light)
		_spin.position.y = 0.3
		return
	_glow = _mat(Color(0.65, 0.9, 1.0), 1.4, 0.85)
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = 0.42
	c.height = 1.3
	c.radial_segments = 5
	_add(_spin, c, _glow, Vector3(0, 0.95, 0))
	var c2 := CylinderMesh.new()
	c2.top_radius = 0.42
	c2.bottom_radius = 0.0
	c2.height = 0.7
	c2.radial_segments = 5
	_add(_spin, c2, _glow, Vector3(0, -0.05, 0))
	_spin.position.y = 0.3


## Anomaly core: a slowly turning knot of ice around a white-blue heart.
func _build_core() -> void:
	_glow = _mat(Color(0.55, 0.8, 1.0), 4.0)
	var heart := SphereMesh.new()
	heart.radius = 0.7
	heart.height = 1.4
	var heart_mi := _add(_spin, heart, _glow, Vector3(0, 1.6, 0))
	var model := Models.meshy_fit("world", "anomaly_core", Vector3(3.2, 3.2, 3.2))
	if model:
		# The Meshy ice knot turns with _spin around the glowing heart (shrunk to fit inside).
		model.position.y += 1.6 - Models.bounds(model).size.y * 0.5
		_spin.add_child(model)
		heart_mi.scale = Vector3.ONE * 0.6
		var cl := OmniLight3D.new()
		_light = cl
		cl.light_color = Color(0.6, 0.85, 1.0)
		cl.light_energy = 3.0
		cl.omni_range = 16.0
		cl.position.y = 1.8
		add_child(cl)
		return
	var ice := _mat(Color(0.8, 0.92, 1.0), 0.4, 0.55)
	for i in 6:
		var b := BoxMesh.new()
		b.size = Vector3(0.35, 2.4, 0.35)
		var m := _add(_spin, b, ice, Vector3(0, 1.6, 0))
		m.rotation = Vector3(i * 0.9, i * 1.3, i * 0.5)
	_light = OmniLight3D.new()
	_light.light_color = Color(0.6, 0.85, 1.0)
	_light.light_energy = 3.0
	_light.omni_range = 16.0
	_light.position.y = 1.8
	add_child(_light)


## Rimewyrm: a long armoured neck rising out of the lake, a wedge head with glowing eyes,
## and frost plates along its back. Sways on its own; sinks below the water between phases.
var _neck: Array[Node3D] = []
var _head: Node3D
var _sink := 0.0          # 0 = surfaced, 1 = fully under
var _sink_target := 0.0


var _wyrm_body: Node3D          # the skinned Meshy wyrm (WyrmSkin), when used
var _wyrm_spine: Skeleton3D
var _flinch := 0.0


func _build_wyrm() -> void:
	_glow = _mat(Color(0.45, 0.85, 1.0), 5.0)
	# Same footprint as the primitive wyrm: ~12 m from the waterline to the head.
	if DisplayServer.get_name() != "headless" and WyrmSkin.ensure():
		_wyrm_body = Node3D.new()
		_spin.add_child(_wyrm_body)
		_wyrm_spine = WyrmSkin.attach(_wyrm_body)
		_add_wyrm_light()
		return
	var hide := _mat(Color(0.32, 0.42, 0.5))
	var belly := _mat(Color(0.62, 0.72, 0.78))
	var ice := _mat(Color(0.75, 0.92, 1.0), 1.2, 0.85)
	for i in 7:
		var seg := Node3D.new()
		_spin.add_child(seg)
		seg.position = Vector3(0, -1.0 + i * 1.45, 0.25 * i)
		var s := SphereMesh.new()
		var r := 1.9 - i * 0.13
		s.radius = r
		s.height = r * 2.0
		_add(seg, s, hide, Vector3.ZERO)
		var b := SphereMesh.new()
		b.radius = r * 0.8
		b.height = r * 1.4
		_add(seg, b, belly, Vector3(0, 0, -r * 0.35))
		var plate := CylinderMesh.new()
		plate.top_radius = 0.0
		plate.bottom_radius = 0.45
		plate.height = 1.3
		plate.radial_segments = 4
		_add(seg, plate, ice, Vector3(0, r * 0.75, r * 0.6)).rotation.x = 0.6
		_neck.append(seg)
	_head = Node3D.new()
	_spin.add_child(_head)
	_head.position = Vector3(0, 9.4, 1.2)
	var skull := BoxMesh.new()
	skull.size = Vector3(2.6, 1.6, 3.6)
	_add(_head, skull, hide, Vector3(0, 0, -0.6))
	var jaw := BoxMesh.new()
	jaw.size = Vector3(2.2, 0.6, 3.2)
	_add(_head, jaw, belly, Vector3(0, -1.0, -0.9))
	for x in [-0.75, 0.75]:
		var eye := SphereMesh.new()
		eye.radius = 0.28
		eye.height = 0.56
		_add(_head, eye, _glow, Vector3(x, 0.35, -2.3))
		var horn := CylinderMesh.new()
		horn.top_radius = 0.0
		horn.bottom_radius = 0.35
		horn.height = 2.2
		_add(_head, horn, ice, Vector3(x * 1.3, 1.1, 0.6)).rotation = Vector3(0.9, 0, -0.5 * signf(x))
	_add_wyrm_light()


func _add_wyrm_light() -> void:
	_light = OmniLight3D.new()
	_light.light_color = Color(0.5, 0.85, 1.0)
	_light.light_energy = 4.0
	_light.omni_range = 26.0
	_light.position = Vector3(0, 9.0, -2.0)
	add_child(_light)


func set_submerged(on: bool) -> void:
	_sink_target = 1.0 if on else 0.0


func _process(delta: float) -> void:
	if state == "death":
		return
	var t := Time.get_ticks_msec() / 1000.0
	if kind == "rimewyrm":
		_sink = move_toward(_sink, _sink_target, delta / 2.5)
		_spin.position.y = -13.0 * _sink
		if _wyrm_body:
			_wyrm_body.rotation.y = sin(t * 0.5) * 0.12
			_flinch = move_toward(_flinch, 0.0, delta * 3.0)
			WyrmSkin.pose(_wyrm_spine, t, _flinch)
			return
		for i in _neck.size():
			_neck[i].position.x = sin(t * 0.9 - i * 0.45) * 0.25 * i
		_head.position.x = sin(t * 0.9 - 3.2) * 1.8
		_head.rotation.x = sin(t * 0.7) * 0.12
		return
	match kind:
		"beacon":
			_glow.emission_energy_multiplier = 1.0 + 3.0 * absf(sin(t * 3.0))
		"ice_shard":
			_spin.rotate_y(delta * 2.0)
			_spin.position.y = 0.3 + sin(t * 2.0 + get_instance_id()) * 0.25
		"anomaly_core":
			_spin.rotate_y(delta * 0.6)
			_spin.rotate_x(delta * 0.2)
		"siphon":
			_siphon_hit_glow = move_toward(_siphon_hit_glow, 0.0, delta * (4.0 / 0.15))
			_glow.emission_energy_multiplier = 1.5 + 2.5 * absf(sin(t * 1.7)) + _siphon_hit_glow
			if _siphon_meshy:
				# The caged lamp is opaque; let its light carry the pulse and hit flash.
				_light.light_energy = _glow.emission_energy_multiplier


# ---------------------------------------------------------------- Enemy model API
func play(s: String, _force := false) -> void:
	if state == "death":
		return
	state = s
	if s == "death":
		if _light:
			_light.visible = false
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector3(1.3, 0.05, 1.3), 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)


func one_shot(_name: String, _speed := 1.0) -> void:
	_busy_until = Time.get_ticks_msec() / 1000.0 + 0.15
	if _wyrm_body and _light:
		# The Meshy wyrm has no separate glow parts: flash its light and rear the neck instead.
		_light.light_energy = 9.0
		_flinch = 1.0
		create_tween().tween_property(_light, "light_energy", 4.0, 0.15)
	if kind == "siphon":
		_siphon_hit_glow = 4.0
	if kind == "ice_shard" and not _shard_hit_materials.is_empty():
		for material in _shard_hit_materials:
			material.emission_energy_multiplier = 4.0
			create_tween().tween_property(material, "emission_energy_multiplier", 0.0, 0.15)
		return
	if kind == "ice_shard" and _light:
		_light.light_energy = 4.0
		create_tween().tween_property(_light, "light_energy", 0.0, 0.15)
	if _glow:
		var base := _glow.emission_energy_multiplier
		_glow.emission_energy_multiplier = base + 4.0
		create_tween().tween_property(_glow, "emission_energy_multiplier", base, 0.15)


func is_busy() -> bool:
	return Time.get_ticks_msec() / 1000.0 < _busy_until


func muzzle_position() -> Vector3:
	return global_position + Vector3(0, 2.0, 0)


func tint(_c: Color) -> void:
	pass
