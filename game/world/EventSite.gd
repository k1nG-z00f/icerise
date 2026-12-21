@icon("res://addons/at-icons/node3d/flag_triangular.svg")
class_name EventSite
extends Node3D
## Visuals for an active world event: a tall light beam visible from far away, a
## waypoint label with the distance, and a set piece (cargo pod, relay mast, or nothing).

var kind := ""
var title := ""
var tint := Color.WHITE
var relay_radius := 10.0
var ev_id := 0
var director: EventDirector

var _beam_mat: StandardMaterial3D
var _label: Label3D
var _ring: MeshInstance3D
var _done := false
var _bit: Node3D            # drill: spinning bit
var _hit_mat: StandardMaterial3D   # drill/heater: flashes when hit
var _hit_flash := 0.0
var _heater_hit_overlay := false
var _heater_hit_materials: Array[StandardMaterial3D] = []
var _snow: GPUParticles3D


func _ready() -> void:
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_mat.albedo_color = Color(tint, 0.35)
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.9
	cm.bottom_radius = 0.5
	cm.height = 260.0
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	beam.material_override = _beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position.y = 130.0
	add_child(beam)

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0011
	_label.font_size = 40
	_label.outline_size = 10
	_label.modulate = tint
	_label.position.y = 6.0
	add_child(_label)

	var light := OmniLight3D.new()
	light.light_color = tint
	light.light_energy = 2.0
	light.omni_range = 14.0
	light.position.y = 3.0
	add_child(light)

	match kind:
		"supply_drop":
			_build_pod()
		"relay":
			_build_relay()
		"drill":
			_build_drill()
		"sled":
			_build_sled()
			_build_ring(Color(0.85, 0.95, 1.0), 0.12)
		"siege", "reactor":
			_build_heater()
		"anomaly":
			_build_ring(tint, 0.2, 20.0)
			_build_snow()
		"boss":
			_label.position.y = 24.0
			_build_snow()


func _mat(c: Color, glow := 0.0, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


## Cargo pod: drops from the sky, solid so players can use it as cover.
func _build_pod() -> void:
	var pod: StaticBody3D = Models.solid(self, "props", "cargo_pod", Vector3.ZERO, 0.0, 0.0, tint)
	if pod == null:
		pod = _build_pod_primitive()
	pod.position.y = 70.0
	var t := pod.create_tween()
	t.tween_property(pod, "position:y", 0.0, 2.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_callback(func():
		FX.flash(get_parent(), global_position + Vector3(0, 1, 0), tint, 6.0)
		GameData.play_3d("Hollywood/Deathpunch.wav", global_position, 0.0, 0.7))


func _build_pod_primitive() -> StaticBody3D:
	var pod := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.8, 2.2, 1.8)
	cs.shape = shape
	cs.position.y = 1.1
	pod.add_child(cs)
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.8, 2.2, 1.8)
	body.mesh = bm
	body.material_override = _mat(Color(0.32, 0.34, 0.38))
	body.position.y = 1.1
	pod.add_child(body)
	for y in [0.4, 1.8]:
		var band := MeshInstance3D.new()
		var b2 := BoxMesh.new()
		b2.size = Vector3(1.86, 0.18, 1.86)
		band.mesh = b2
		band.material_override = _mat(tint, 1.5)
		band.position.y = y
		pod.add_child(band)
	add_child(pod)
	return pod


## Relay mast with a ground ring showing the charge radius.
func _build_relay() -> void:
	if not Models.solid(self, "props", "relay_mast", Vector3.ZERO, 0.0, 0.0, tint):
		_build_mast_primitive()
	_ring = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = relay_radius
	rm.bottom_radius = relay_radius
	rm.height = 0.4
	rm.cap_top = false
	rm.cap_bottom = false
	_ring.mesh = rm
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mat.albedo_color = Color(tint, 0.35)
	_ring.material_override = ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.2
	add_child(_ring)


func _build_mast_primitive() -> void:
	var mast := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.35
	shape.height = 7.0
	cs.shape = shape
	cs.position.y = 3.5
	mast.add_child(cs)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.12
	pm.bottom_radius = 0.35
	pm.height = 7.0
	pole.mesh = pm
	pole.material_override = _mat(Color(0.4, 0.4, 0.42))
	pole.position.y = 3.5
	mast.add_child(pole)
	var dish := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	dish.mesh = sm
	dish.material_override = _mat(tint, 2.0)
	dish.position.y = 7.2
	mast.add_child(dish)
	add_child(mast)


## Solid box helper: collision + mesh, parented to `parent`.
func _solid(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, yaw := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)
	parent.add_child(body)
	body.position = pos
	body.rotation.y = yaw
	return body


func _cyl_mesh(parent: Node3D, top: float, bottom: float, h: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = h
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## Drill rig: a four-legged derrick over a glowing bore with a turning bit.
func _build_drill() -> void:
	var steel := _mat(Color(0.42, 0.38, 0.33))
	_hit_mat = _mat(Color(0.5, 0.45, 0.38))
	_solid(self, Vector3(3.0, 0.5, 3.0), Vector3(0, 0.25, 0), _hit_mat)
	var model := Models.meshy_fit("world", "drill_rig", Vector3(3.4, 6.2, 3.4))
	if model:
		# The Meshy rig has its own derrick, bit, engine and tank; the base slab keeps the
		# collision and the hit flash, the hot bore keeps glowing, and _bit stays (empty) so
		# the spin code has a node to turn.
		model.position.y = 0.45
		add_child(model)
		_bit = Node3D.new()
		add_child(_bit)
		_cyl_mesh(self, 0.8, 0.9, 0.08, Vector3(0, 0.52, 0), _mat(Color(1.0, 0.45, 0.12), 2.5))  # hot bore
		_ring = null
		return
	for i in 4:
		var a := PI * 0.25 + i * PI * 0.5
		var leg := _cyl_mesh(self, 0.08, 0.14, 5.6, Vector3(cos(a) * 0.9, 3.0, sin(a) * 0.9), steel)
		leg.rotation = Vector3(sin(a) * 0.17, 0, -cos(a) * 0.17)
	_solid(self, Vector3(0.9, 0.6, 0.9), Vector3(0, 5.7, 0), steel)
	_solid(self, Vector3(1.2, 1.0, 0.8), Vector3(1.6, 1.0, 0), _mat(Color(0.65, 0.45, 0.2)))  # engine box
	_bit = Node3D.new()
	add_child(_bit)
	_cyl_mesh(_bit, 0.12, 0.12, 5.0, Vector3(0, 3.0, 0), steel)
	for y in [1.2, 2.4, 3.6]:
		var fl := _cyl_mesh(_bit, 0.3, 0.3, 0.12, Vector3(0, y, 0), _mat(tint, 1.2))
		fl.scale = Vector3(1, 1, 0.4)
	_cyl_mesh(self, 0.8, 0.9, 0.08, Vector3(0, 0.52, 0), _mat(Color(1.0, 0.45, 0.12), 2.5))  # hot bore
	var tank_mat := _mat(Color(1.0, 0.5, 0.15), 1.6, 0.7)
	_cyl_mesh(self, 0.35, 0.35, 1.4, Vector3(-1.4, 1.2, 0.6), tank_mat)
	_ring = null


## Downed sled: a tipped-over cargo sled half in a snow drift.
func _build_sled() -> void:
	var wood := _mat(Color(0.42, 0.3, 0.2))
	var metal := _mat(Color(0.35, 0.36, 0.4))
	var model := Models.meshy_fit("world", "cargo_sled", Vector3(2.6, 2.3, 4.8))
	if model:
		# The generated sled is already tipped; only apply the site's yaw.
		model.rotation.y = 0.6
		add_child(model)
	var root := Node3D.new()
	add_child(root)
	root.rotation = Vector3(0.0, 0.6, 0.35)
	_solid(root, Vector3(1.8, 0.3, 4.2), Vector3(0, 0.5, 0), wood)
	for x in [-0.8, 0.8]:
		_solid(root, Vector3(0.12, 0.12, 4.8), Vector3(x, 0.2, 0.2), metal)
	_solid(root, Vector3(1.6, 1.2, 1.4), Vector3(0, 1.2, -1.2), wood)
	if model:
		# Keep the original separate colliders, but not their primitive visuals.
		for part in root.get_children():
			for mesh in part.get_children():
				if mesh is MeshInstance3D:
					mesh.visible = false
	var snow := _mat(Color(0.93, 0.95, 1.0))
	var drift := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 2.6
	sm.height = 2.2
	drift.mesh = sm
	drift.material_override = snow
	drift.position = Vector3(1.8, -0.2, 1.2)
	drift.scale = Vector3(1.4, 0.7, 1.0)
	add_child(drift)


## Camp siege: a settlers' heater (the structure raiders go for) with tents around it.
func _build_heater() -> void:
	var model := Models.meshy_fit("world", "camp_heater", Vector3(2.0, 4.0, 2.0))
	_heater_hit_overlay = model != null
	_hit_mat = _mat(Color(0.45, 0.4, 0.35), 0.0, 0.0 if model else 1.0)
	var body := _solid(self, Vector3(1.6, 1.8, 1.6), Vector3(0, 0.9, 0), _hit_mat)
	body.name = "Heater"
	if model:
		add_child(model)
		# Flash the actual textured heater instead of a box surrounding its narrow body.
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if mesh.mesh == null:
				continue
			for i in mesh.mesh.get_surface_count():
				var original := mesh.get_active_material(i) as StandardMaterial3D
				if original == null:
					continue
				var flash := original.duplicate() as StandardMaterial3D
				flash.emission_enabled = false
				flash.emission = Color(1.0, 0.25, 0.1)
				flash.emission_texture = original.albedo_texture
				flash.emission_energy_multiplier = 3.0
				mesh.set_surface_override_material(i, flash)
				_heater_hit_materials.append(flash)
		for child in body.get_children():
			if child is MeshInstance3D:
				if not _heater_hit_materials.is_empty():
					child.visible = false
					_heater_hit_overlay = false
				else:
					# Fallback for unsupported materials, with the collider still unchanged.
					child.scale = Vector3(1.3, 1.0, 1.3)
	else:
		_cyl_mesh(self, 0.25, 0.3, 2.2, Vector3(0, 2.9, 0), _mat(Color(0.3, 0.3, 0.3)))
		_cyl_mesh(self, 0.6, 0.6, 0.3, Vector3(0, 1.4, 0.82), _mat(Color(1.0, 0.55, 0.2), 3.0)).rotation.x = PI * 0.5
	var canvas := _mat(Color(0.55, 0.5, 0.4))
	for i in 3:
		var a := i * TAU / 3.0 + 0.5
		var tent_model := Models.instance("props", "tent")
		if tent_model:
			Models.fit_height(tent_model, 1.8)
			tent_model.position = Vector3(cos(a) * 7.0, 0, sin(a) * 7.0)
			tent_model.rotation.y = -a
			add_child(tent_model)
		else:
			var tent := MeshInstance3D.new()
			var pm := PrismMesh.new()
			pm.size = Vector3(2.4, 1.8, 3.0)
			tent.mesh = pm
			tent.material_override = canvas
			tent.position = Vector3(cos(a) * 7.0, 0.9, sin(a) * 7.0)
			tent.rotation.y = -a
			add_child(tent)
	var hl := OmniLight3D.new()
	hl.light_color = Color(1.0, 0.6, 0.3)
	hl.light_energy = 2.5
	hl.omni_range = 12.0
	hl.position.y = 2.0
	add_child(hl)


## Flat translucent ring on the ground (sled snow field, anomaly edge).
func _build_ring(c: Color, alpha: float, radius := -1.0) -> void:
	var r := relay_radius if radius < 0.0 else radius
	_ring = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = r
	rm.bottom_radius = r
	rm.height = 0.6
	rm.cap_top = false
	rm.cap_bottom = false
	_ring.mesh = rm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(c, alpha)
	_ring.material_override = m
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.3
	add_child(_ring)


## Whiteout: driving snow inside the anomaly.
func _build_snow() -> void:
	_snow = GPUParticles3D.new()
	_snow.amount = 400
	_snow.lifetime = 3.0
	_snow.visibility_aabb = AABB(Vector3(-25, -2, -25), Vector3(50, 16, 50))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(20, 5, 20)
	pm.direction = Vector3(1, -0.3, 0.4)
	pm.spread = 20.0
	pm.initial_velocity_min = 8.0
	pm.initial_velocity_max = 14.0
	pm.gravity = Vector3(0, -1, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	_snow.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.albedo_color = Color(0.95, 0.97, 1.0, 0.9)
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = qm
	_snow.draw_pass_1 = q
	_snow.position.y = 5.0
	add_child(_snow)


## A drill rig or heater took damage (client side, from the progress broadcast).
func took_hit() -> void:
	_hit_flash = 0.25


func _process(delta: float) -> void:
	if _done:
		return
	_beam_mat.albedo_color.a = 0.28 + 0.08 * sin(Time.get_ticks_msec() / 300.0)
	if _ring:
		_ring.rotation.y += delta * 0.5
	var ev: Dictionary = director.events.get(ev_id, {}) if director else {}
	if _bit and not ev.is_empty():
		_bit.rotate_y(delta * (2.0 + 10.0 * float(ev.progress)))
	if _hit_mat:
		_hit_flash = maxf(0.0, _hit_flash - delta)
		_hit_mat.emission_enabled = _hit_flash > 0.0
		_hit_mat.emission = Color(1.0, 0.25, 0.1)
		_hit_mat.emission_energy_multiplier = 3.0
		if _heater_hit_overlay:
			_hit_mat.albedo_color.a = 0.65 if _hit_flash > 0.0 else 0.0
		for material in _heater_hit_materials:
			material.emission_enabled = _hit_flash > 0.0
	var lp: Player = get_tree().current_scene.local_player
	if lp:
		var t := title
		if not ev.is_empty():
			t = director.title_of(ev)
			if ev.has("max_hp"):
				t += "\n%d%%   HP %d / %d" % [int(float(ev.progress) * 100.0), int(ev.hp), int(ev.max_hp)]
		_label.text = "%s\n%d m" % [t, int(lp.global_position.distance_to(global_position))]


## Event over: flash, fade the beam and remove.
func finish(success: bool) -> void:
	_done = true
	_label.text = title + ("\nCOMPLETE" if success else "\nFAILED")
	_label.modulate = Color(0.5, 1, 0.5) if success else Color(1, 0.4, 0.3)
	if success:
		FX.flash(get_parent(), global_position + Vector3(0, 2, 0), tint, 8.0)
	var t := create_tween()
	t.tween_interval(4.0)
	t.tween_property(_beam_mat, "albedo_color:a", 0.0, 2.0)
	t.tween_callback(queue_free)
