extends Node3D
## Debug: `godot --path . res://game/debug/MeshyCompare.tscn -- --shot=<png>` shows every
## Blender model (left) beside its fitted Meshy replacement (right), each pair scaled to the
## same display size, with markers as red dots and the -Z "forward" as a blue stick.

const LIST := {
	"weapons": ["pistol", "smg", "rifle", "shotgun"],
	"gear": ["core", "module", "plating", "thrusters"],
	"props": ["barricade", "barrier_emitter", "campfire", "cargo_pod", "crate", "lamp_post",
		"mend_beacon", "relay_mast", "supply_crate", "tent", "turret", "workbench"],
}


func _ready() -> void:
	var shot := "user://meshy_compare.png"
	var side := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
		elif a == "--weapons":
			side = true
	if side:
		await _weapons_side(shot)
		return
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.82, 0.86, 0.9)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.82)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.5, 0)
	add_child(sun)
	var i := 0
	for cat in LIST:
		for n in LIST[cat]:
			var cell := Vector3((i % 5) * 4.0, 0, (i / 5) * 3.2)
			Models.use_meshy = false
			var a := Models.instance(cat, n)
			Models.use_meshy = true
			var b := Models.instance(cat, n)
			var s := 1.4 / maxf(0.001, _big(Models.bounds(a)))
			for pair in [[a, -0.9], [b, 0.9]]:
				var holder := Node3D.new()
				holder.position = cell + Vector3(pair[1], 0, 0)
				holder.scale = Vector3.ONE * s
				add_child(holder)
				holder.add_child(pair[0])
				for mk in pair[0].find_children("*", "Marker3D", true, false) + pair[0].find_children("Muzzle", "Node3D", true, false):
					_dot(holder, Models.local_xform(pair[0], mk).origin, 0.05 / s)
				var fwd := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.02, 0.02, 0.5)
				fwd.mesh = bm
				fwd.position = cell + Vector3(pair[1], 0.01, -0.25)
				fwd.material_override = _mat(Color(0.1, 0.3, 1.0))
				add_child(fwd)
			var l := Label3D.new()
			l.text = n
			l.font_size = 64
			l.position = cell + Vector3(0, 1.7, 0)
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.modulate = Color.BLACK
			add_child(l)
			i += 1
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 15.5
	cam.position = Vector3(8.0, 9.0, 14.5)
	add_child(cam)
	cam.look_at(Vector3(8.0, 0.4, 4.2))
	get_viewport().size = Vector2i(1600, 1000)
	for f in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(shot)
	print("[CMP] shot %s" % ProjectSettings.globalize_path(shot))
	get_tree().quit()


## Guns seen from +X (barrel should point left = -Z): Blender row on top, Meshy below.
func _weapons_side(shot: String) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.5, 1.2, 0)
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.82, 0.86, 0.9)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.72, 0.75)
	add_child(env)
	var i := 0
	for n in LIST.weapons:
		Models.use_meshy = false
		var a := WeaponMeshBuilder.build({"type": n, "rarity": 3})
		Models.use_meshy = true
		var b := WeaponMeshBuilder.build({"type": n, "rarity": 3})
		var s := 1.6 / maxf(0.001, _big(Models.bounds(a)))
		for pair in [[a, 1.0], [b, -0.2]]:
			var holder := Node3D.new()
			holder.position = Vector3(0, pair[1], i * 2.2)
			holder.scale = Vector3.ONE * s
			add_child(holder)
			holder.add_child(pair[0])
			_dot(holder, (pair[0].get_node("Muzzle") as Node3D).position, 0.06 / s)
		i += 1
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 5.0
	cam.position = Vector3(10, 0.4, 3.3)
	add_child(cam)
	cam.look_at(Vector3(0, 0.4, 3.3))
	for f in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(shot)
	print("[CMP] shot %s" % ProjectSettings.globalize_path(shot))
	get_tree().quit()


func _big(b: AABB) -> float:
	return maxf(b.size.x, maxf(b.size.y, b.size.z))


func _dot(parent: Node3D, p: Vector3, r: float) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	mi.mesh = sm
	mi.material_override = _mat(Color.RED)
	mi.position = p
	parent.add_child(mi)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	return m
