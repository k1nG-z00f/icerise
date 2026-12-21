@icon("res://addons/at-icons/node3d/chest.svg")
class_name LootDrop
extends Node3D
## A pickup lying in the world. data.kind is "weapon", "gear", "ammo", "cash", "health"
## or "heatcore".

var loot_id := 0
var data := {}
var spawned_at := 0.0
var _visual: Node3D
var _base_y := 0.0


func setup(p_id: int, p_data: Dictionary) -> void:
	loot_id = p_id
	data = p_data
	name = "L_%d" % p_id


func _ready() -> void:
	spawned_at = Time.get_ticks_msec() / 1000.0
	add_to_group("loot")
	_visual = Node3D.new()
	add_child(_visual)
	var c := color()
	match data.get("kind", ""):
		"weapon":
			var gun := WeaponMeshBuilder.build(data.weapon)
			gun.scale = Vector3.ONE * 1.8
			_visual.add_child(gun)
			_add_beam(c, 2.0 + int(data.weapon.rarity) * 1.2)
			var l := Label3D.new()
			l.text = data.weapon.name
			l.modulate = c
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.position.y = 0.9
			l.font_size = 28
			l.outline_size = 8
			l.pixel_size = 0.004
			l.visibility_range_end = 40.0
			add_child(l)
			if int(data.weapon.rarity) >= 2:
				var light := OmniLight3D.new()
				light.light_color = c
				light.light_energy = 1.5
				light.omni_range = 3.0
				light.position.y = 0.6
				add_child(light)
		"gear":
			_build_gear_visual(c)
			_add_beam(c, 2.0 + int(data.item.rarity) * 1.2)
			var gl := Label3D.new()
			gl.text = data.item.name
			gl.modulate = c
			gl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			gl.position.y = 0.9
			gl.font_size = 28
			gl.outline_size = 8
			gl.pixel_size = 0.004
			gl.visibility_range_end = 40.0
			add_child(gl)
		"ammo":
			if not _meshy_loot("ammo", 0.36):
				_box(Vector3(0.35, 0.22, 0.25), Color(0.35, 0.4, 0.22))
				_box(Vector3(0.36, 0.05, 0.26), c, Vector3(0, 0.08, 0))
		"cash":
			if not _meshy_loot("cash", 0.32):
				var mi := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.16
				cm.bottom_radius = 0.16
				cm.height = 0.05
				mi.mesh = cm
				mi.material_override = _mat(c, true)
				mi.rotation.x = PI * 0.5
				_visual.add_child(mi)
		"health":
			if not _meshy_loot("health", 0.3):
				_box(Vector3(0.3, 0.3, 0.12), Color(0.9, 0.9, 0.9))
				_box(Vector3(0.22, 0.06, 0.13), c)
				_box(Vector3(0.06, 0.22, 0.13), c)
		"heatcore":
			if not _meshy_loot("heatcore", 0.36, c):
				var core := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = 0.18
				sm.height = 0.36
				core.mesh = sm
				core.material_override = _mat(c, true)
				_visual.add_child(core)
			_add_beam(c, 2.5)
			var hl := OmniLight3D.new()
			hl.light_color = c
			hl.light_energy = 1.4
			hl.omni_range = 3.0
			hl.position.y = 0.5
			add_child(hl)
		"parts":
			if not _meshy_loot("parts", 0.3):
				_box(Vector3(0.3, 0.12, 0.3), Color(0.45, 0.45, 0.42))
				_box(Vector3(0.12, 0.2, 0.12), c, Vector3(0.05, 0.12, -0.04))
				_box(Vector3(0.22, 0.05, 0.08), c, Vector3(-0.04, 0.09, 0.08))
		"shard":
			# Prefer the neutral texture so frost, ember and gale can all tint it.
			if not _meshy_loot("shard-v2", 0.42, c) and not _meshy_loot("shard", 0.42, c):
				var sh := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.0
				cm.bottom_radius = 0.12
				cm.height = 0.42
				cm.radial_segments = 5
				sh.mesh = cm
				sh.material_override = _mat(c, true)
				_visual.add_child(sh)
			_add_beam(c, 2.0)
		"drill":
			if not _model("props", "crate", c, 0.5):
				_box(Vector3(0.5, 0.3, 0.35), Color(0.35, 0.3, 0.25))
				_box(Vector3(0.52, 0.06, 0.37), c, Vector3(0, 0.1, 0))
			_add_beam(c, 3.0)
			_add_label("%s drill kit" % str(data.size).capitalize(), c)
		"crate":
			if not _model("props", "supply_crate", c, 0.62):
				_box(Vector3(0.6, 0.45, 0.45), Color(0.45, 0.32, 0.2))
				_box(Vector3(0.62, 0.08, 0.47), c, Vector3(0, 0.12, 0))
			_add_beam(c, 6.0)
			_add_label("Sled crate", c)
	_base_y = 0.45
	_visual.position.y = _base_y


func color() -> Color:
	match data.get("kind", ""):
		"weapon":
			return GameData.rarity_color(int(data.weapon.rarity))
		"gear":
			return GameData.rarity_color(int(data.item.rarity))
		"ammo":
			return Color(0.9, 0.8, 0.3)
		"cash":
			return Color(1.0, 0.82, 0.2)
		"health":
			return Color(0.25, 0.9, 0.35)
		"heatcore":
			return Color(1.0, 0.5, 0.15)
		"parts":
			return Color(0.85, 0.75, 0.5)
		"shard":
			return Shards.tint(str(data.get("key", "frost|1")))
		"drill":
			return Color(1.0, 0.65, 0.3)
		"crate":
			return Color(0.55, 0.85, 1.0)
	return Color.WHITE


func label_text() -> String:
	match data.get("kind", ""):
		"weapon":
			return data.weapon.name
		"gear":
			return data.item.name
		"ammo":
			return "%d %s ammo" % [data.amount, data.ammo_type]
		"cash":
			return "$%d" % data.amount
		"health":
			return "Health pack"
		"heatcore":
			return "%d heatcore" % data.amount
		"parts":
			return "%d parts" % data.amount
		"shard":
			return Shards.name_of(str(data.key))
		"drill":
			return "%s drill kit" % data.size
		"crate":
			return "Sled crate"
	return "?"


func _add_label(text: String, c: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.modulate = c
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = 1.0
	l.font_size = 28
	l.outline_size = 8
	l.pixel_size = 0.004
	l.visibility_range_end = 50.0
	add_child(l)


func _process(delta: float) -> void:
	_visual.rotate_y(delta * 1.4)
	_visual.position.y = _base_y + sin(Time.get_ticks_msec() / 400.0 + loot_id) * 0.08


func _add_beam(c: Color, height: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.02
	cm.bottom_radius = 0.08
	cm.height = height
	cm.radial_segments = 8
	cm.cap_top = false
	cm.cap_bottom = false
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(c.r, c.g, c.b, 0.45)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = height * 0.5
	add_child(mi)


## The gear model for the item's slot (Accent tinted by rarity), or a primitive fallback.
func _build_gear_visual(c: Color) -> void:
	if _model("gear", str(data.item.slot), c, 0.42):
		return
	var dark := Color(0.28, 0.3, 0.33)
	match data.item.slot:
		"core":
			var mi := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.16
			sm.height = 0.32
			mi.mesh = sm
			mi.material_override = _mat(c, true)
			_visual.add_child(mi)
			_box(Vector3(0.4, 0.06, 0.06), dark)
			_box(Vector3(0.06, 0.06, 0.4), dark)
		"plating":
			_box(Vector3(0.42, 0.32, 0.06), dark)
			_box(Vector3(0.44, 0.05, 0.07), c, Vector3(0, 0.1, 0))
		"thrusters":
			for x in [-0.1, 0.1]:
				var mi := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.07
				cm.bottom_radius = 0.1
				cm.height = 0.34
				mi.mesh = cm
				mi.material_override = _mat(dark, false)
				mi.position.x = x
				_visual.add_child(mi)
			_box(Vector3(0.36, 0.05, 0.14), c, Vector3(0, -0.12, 0))
		_:
			_box(Vector3(0.3, 0.2, 0.3), dark)
			_box(Vector3(0.18, 0.06, 0.31), c, Vector3(0, 0.05, 0))


## Fit a Meshy-only loot model to the old pickup's approximate largest dimension.
## meshy_fit stands models on y = 0; recenter them for the bobbing visual instead.
func _meshy_loot(model: String, size: float, tint: Variant = null) -> bool:
	var n := Models.meshy_fit("loot", model, Vector3.ONE * size)
	if n == null:
		return false
	if tint is Color:
		Models.tint_whole(n, tint, 0.65)
	n.position = -Models.bounds(n).get_center()
	_visual.add_child(n)
	return true


## Add a model to the bobbing visual, centred on it, `size` across its largest side.
## False if the model is missing.
func _model(category: String, model: String, accent: Color, size: float) -> bool:
	var n := Models.instance(category, model, accent)
	if n == null:
		return false
	Models.fit_size(n, size)
	n.position = -Models.bounds(n).get_center() * n.scale
	_visual.add_child(n)
	return true


func _box(size: Vector3, c: Color, pos := Vector3.ZERO) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c, false)
	mi.position = pos
	_visual.add_child(mi)


func _mat(c: Color, emissive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.5 if emissive else 0.1
	m.roughness = 0.4
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 0.6
	return m
