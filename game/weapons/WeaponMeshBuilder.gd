class_name WeaponMeshBuilder
extends RefCounted
## Builds a gun for a weapon dictionary. Barrel points along -Z, origin at the grip.
## Uses the Blender model (assets/models/weapons/<type>.glb) with its "Accent" parts
## tinted by rarity; falls back to blocky primitives if the model is missing.
## Either way the gun has a direct child "Muzzle" marker at the barrel tip.

const BODY := Color(0.13, 0.13, 0.15)
const GRIP := Color(0.22, 0.17, 0.12)


static func build(w: Dictionary) -> Node3D:
	var model := Models.instance("weapons", str(w.get("type", "pistol")),
		GameData.rarity_color(int(w.get("rarity", 0))))
	if model:
		model.name = "Gun"
		if Models.hoist_marker(model, "Muzzle") == null:
			var mk := Marker3D.new()
			mk.name = "Muzzle"
			mk.position = Vector3(0, 0.04, -0.3)
			model.add_child(mk)
		return model
	return build_primitive(w)


static func build_primitive(w: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Gun"
	var accent := GameData.rarity_color(int(w.get("rarity", 0)))
	var body := _mat(BODY, false)
	var grip := _mat(GRIP, false)
	var glow := _mat(accent, true)
	var muzzle_z := -0.3
	match w.get("type", "pistol"):
		"pistol":
			_box(root, Vector3(0.05, 0.08, 0.24), Vector3(0, 0.03, -0.06), body)
			_box(root, Vector3(0.045, 0.12, 0.06), Vector3(0, -0.05, 0.02), grip)
			_box(root, Vector3(0.055, 0.02, 0.18), Vector3(0, 0.08, -0.06), glow)
			muzzle_z = -0.2
		"smg":
			_box(root, Vector3(0.06, 0.1, 0.34), Vector3(0, 0.03, -0.1), body)
			_box(root, Vector3(0.045, 0.12, 0.06), Vector3(0, -0.06, 0.02), grip)
			_box(root, Vector3(0.04, 0.16, 0.05), Vector3(0, -0.08, -0.12), glow)
			_cyl(root, 0.018, 0.12, Vector3(0, 0.04, -0.33), body)
			muzzle_z = -0.4
		"rifle":
			_box(root, Vector3(0.06, 0.1, 0.55), Vector3(0, 0.03, -0.18), body)
			_box(root, Vector3(0.05, 0.13, 0.06), Vector3(0, -0.06, 0.02), grip)
			_box(root, Vector3(0.05, 0.1, 0.18), Vector3(0, 0.0, 0.17), grip)
			_box(root, Vector3(0.04, 0.14, 0.05), Vector3(0, -0.07, -0.12), glow)
			_cyl(root, 0.022, 0.2, Vector3(0, 0.1, -0.12), glow)
			_cyl(root, 0.016, 0.22, Vector3(0, 0.04, -0.55), body)
			muzzle_z = -0.66
		"shotgun":
			_box(root, Vector3(0.07, 0.1, 0.5), Vector3(0, 0.03, -0.15), body)
			_box(root, Vector3(0.05, 0.13, 0.06), Vector3(0, -0.06, 0.02), grip)
			_box(root, Vector3(0.06, 0.08, 0.2), Vector3(0, -0.02, -0.3), glow)
			_cyl(root, 0.03, 0.2, Vector3(0, 0.05, -0.48), body)
			muzzle_z = -0.58
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, 0.04, muzzle_z)
	root.add_child(muzzle)
	return root


static func _mat(c: Color, emissive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.45
	m.metallic = 0.4
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 1.4
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


static func _cyl(parent: Node3D, radius: float, length: float, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 10
	mi.mesh = cm
	mi.material_override = mat
	mi.rotation.x = PI * 0.5
	mi.position = pos
	parent.add_child(mi)
