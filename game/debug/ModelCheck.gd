extends Node
## Headless check that the Blender models load through the game code:
##   godot --headless --path . res://game/debug/ModelCheck.tscn
## Prints one [models] line per asset and quits with code 1 on any failure.

func _ready() -> void:
	var fails := 0
	for t in GameData.WEAPON_TYPES:
		var gun := WeaponMeshBuilder.build({"type": t, "rarity": 3})
		var m := gun.get_node_or_null("Muzzle") as Node3D
		# A Meshy gun is a wrapper around the imported scene; a Blender gun is the scene itself.
		var meshy := Models.use_meshy and ResourceLoader.exists(Models.MESHY_PATH % ["weapons", t])
		var glb := gun.scene_file_path != "" or (meshy and gun.get_child(0).scene_file_path != "")
		var tinted := _tinted(gun, meshy)
		print("[models] weapon %s: %s glb=%s muzzle=%s rarity_tinted=%s" % [t, "meshy" if meshy else "blender", glb, m.position if m else null, tinted])
		if m == null or not glb or not tinted:
			fails += 1
		gun.free()
	var sets := {
		"gear": ["core", "plating", "thrusters", "module"],
		"props": ["crate", "supply_crate", "workbench", "campfire", "tent", "barricade", "cargo_pod",
			"relay_mast", "turret", "mend_beacon", "barrier_emitter", "lamp_post"],
	}
	for cat in sets:
		for n in sets[cat]:
			var node := Models.instance(cat, n, Color.RED)
			if node == null:
				print("[models] MISSING %s/%s" % [cat, n])
				fails += 1
				continue
			print("[models] %s/%s size=%s" % [cat, n, Models.bounds(node).size])
			node.free()
	var body := Models.solid(self, "props", "crate", Vector3.ZERO, 0.0, 1.2)
	var shape := (body.get_child(1) as CollisionShape3D).shape as BoxShape3D
	print("[models] crate solid fitted to 1.2 m: collider %s" % shape.size)
	body.free()
	var tur := Models.instance("props", "turret")
	print("[models] turret Muzzle at %s" % Models.marker_pos(tur, "Muzzle", Vector3.INF))
	tur.free()
	print("[models] RESULT %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	var shot := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
	if shot != "" and DisplayServer.get_name() != "headless":
		await _showcase(shot)
	get_tree().quit(1 if fails else 0)


## Lay out guns (one per rarity), loot drops and props, and save a screenshot.
func _showcase(path: String) -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.62, 0.7)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.65, 0.7)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	add_child(sun)
	var x := -4.0
	for t in GameData.WEAPON_TYPES:
		var gun := WeaponMeshBuilder.build({"type": t, "rarity": 4})
		gun.scale = Vector3.ONE * 3.0
		gun.rotation.y = -PI * 0.5   # barrel to screen-right
		gun.position = Vector3(x, 2.6, 0)
		add_child(gun)
		x += 2.6
	x = -5.0
	var loot := [
		{"kind": "gear", "item": {"slot": "core", "rarity": 2, "name": "core"}},
		{"kind": "gear", "item": {"slot": "plating", "rarity": 3, "name": "plating"}},
		{"kind": "gear", "item": {"slot": "thrusters", "rarity": 1, "name": "thrusters"}},
		{"kind": "gear", "item": {"slot": "module", "rarity": 4, "name": "module"}},
		{"kind": "drill", "size": "small"},
		{"kind": "crate"},
	]
	for i in loot.size():
		var l := LootDrop.new()
		l.setup(i, loot[i])
		l.position = Vector3(x, 0.6, 0)
		l.set_process(false)
		add_child(l)
		x += 2.0
	x = -7.0
	for n in ["crate", "supply_crate", "workbench", "campfire", "tent", "barricade", "cargo_pod", "turret", "mend_beacon"]:
		var m := Models.instance("props", n, Color(0.95, 0.85, 0.3))
		m.position = Vector3(x, -1.8, -1.0)
		Models.fit_size(m, 1.5)
		add_child(m)
		x += 1.8
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.4, 9.5)
	cam.fov = 70
	add_child(cam)
	cam.make_current()
	for i in 8:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[models] showcase saved to %s" % path)


## Blender guns: the "Accent" parts take the rarity colour. Meshy guns: the whole texture
## leans MESHY_TINT of the way towards it.
func _tinted(root: Node, meshy := false) -> bool:
	var want := GameData.rarity_color(3)
	if meshy:
		want = Color.WHITE.lerp(want, Models.MESHY_TINT)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var o := mi.get_surface_override_material(i) as BaseMaterial3D
			if o and (meshy or o.resource_name == "Accent") and o.albedo_color.is_equal_approx(want):
				return true
	return false
