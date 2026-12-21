extends Node3D
## Debug: `godot --path . res://game/debug/MeshyWorldCheck.tscn -- --shot=<png> [--side]`
## shows the Meshy models that have no Blender reference (vehicles, shuttle, world machines,
## glider), fitted with the same calls the game uses, inside a translucent box for their
## collision / fit volume, with the -Z "forward" as a blue stick. --side looks from +X, so
## forward points right. `-- --compile` only loads the scripts that use these models and
## reports whether each compiles.

const USERS := ["res://game/visuals/Models.gd", "res://game/vehicles/Vehicle.gd",
	"res://game/world/Transit.gd", "res://game/world/HeatVent.gd", "res://game/world/EventSite.gd",
	"res://game/enemies/StructureModel.gd", "res://game/player/Glider.gd"]

const SHUTTLE_DECK := Vector3(5.0, 0.3, 9.0)


func _items() -> Array:
	var q := Basis(Vector3.UP, -PI * 0.5)
	return [
		["snow_bike", Models.meshy_fit("vehicles", "snow_bike", Vector3(0.9, 1.1, 2.4), q), Vector3(0.9, 0.9, 2.4), 0.0],
		["crawler", Models.meshy_fit("vehicles", "crawler", Vector3(2.4, 2.2, 4.0), q), Vector3(2.4, 1.4, 4.0), 0.0],
		["shuttle", Models.meshy_fit("vehicles", "shuttle", Vector3(SHUTTLE_DECK.x + 1.8, 0.0, SHUTTLE_DECK.z + 0.4),
			Basis(Vector3.UP, PI * 0.5)), SHUTTLE_DECK, Transit.SHUTTLE_MODEL_DROP],
		["heat_vent", Models.meshy_fit("world", "heat_vent", Vector3(2.7, 1.9, 2.7)), Vector3(2.5, 1.3, 2.5), 0.0],
		["drill_rig", Models.meshy_fit("world", "drill_rig", Vector3(3.4, 6.2, 3.4)), Vector3(3.0, 0.5, 3.0), 0.45],
		["drop_beacon", Models.meshy_fit("world", "drop_beacon", Vector3(2.0, 4.8, 2.0)), Vector3(1.8, 4.6, 1.8), 0.0],
		["anomaly_core", Models.meshy_fit("world", "anomaly_core", Vector3(3.2, 3.2, 3.2)), Vector3(3.2, 3.2, 3.2), 0.0],
		["glider", Models.meshy_fit("gear", "glider", Vector3(3.4, 0.0, 0.0), Basis(Vector3.RIGHT, -PI * 0.5)),
			Vector3(3.2, 0.05, 0.9), 0.0],
	]


func _ready() -> void:
	var shot := "user://meshy_world_check.png"
	var side := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
		elif a == "--side":
			side = true
		elif a == "--compile":
			for path in USERS:
				var s := load(path) as GDScript
				print("[MWC] %s %s" % ["ok  " if s and s.can_instantiate() else "FAIL", path])
			get_tree().quit()
			return
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.82, 0.86, 0.9)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.82)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.9, 0)
	add_child(sun)
	var i := 0
	for it in _items():
		var cell := Vector3(0, 0, i * 11.0) if side else Vector3((i % 4) * 11.0, 0, (i / 4) * 12.0)
		var m: Node3D = it[1]
		if m == null:
			push_error("[MWC] missing model %s" % it[0])
		else:
			m.position += cell + Vector3(0, it[3], 0)
			add_child(m)
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = it[2]
		box.mesh = bm
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(1.0, 0.3, 0.2, 0.18)
		bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		box.material_override = bmat
		box.position = cell + Vector3(0, it[2].y * 0.5, 0)
		add_child(box)
		var fwd := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.08, 0.08, 2.5)
		fwd.mesh = fm
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.1, 0.3, 1.0)
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fwd.material_override = fmat
		fwd.position = cell + Vector3(0, 0.02, -1.25)
		add_child(fwd)
		var l := Label3D.new()
		l.text = it[0]
		l.font_size = 96
		l.position = cell + Vector3(0, 7.0, 0)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.modulate = Color.BLACK
		add_child(l)
		i += 1
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(cam)
	if side:
		cam.size = 34.0
		cam.position = Vector3(40, 3.0, 38.5)
		cam.look_at(Vector3(0, 3.0, 38.5))
		get_viewport().size = Vector2i(2000, 800)
	else:
		cam.size = 30.0
		cam.position = Vector3(16.5 + 20.0, 22.0, 6.0 + 26.0)
		cam.look_at(Vector3(16.5, 1.5, 6.0))
		get_viewport().size = Vector2i(1800, 1100)
	for f in 30:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(shot)
	print("[MWC] shot %s" % ProjectSettings.globalize_path(shot))
	get_tree().quit()
