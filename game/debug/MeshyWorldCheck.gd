extends Node3D
## Debug: `godot --path . res://game/debug/MeshyWorldCheck.tscn -- --shot=<png> [--side]`
## Default is the original eight-model view, with its original collision/reference boxes.
## Use `--group=loot` or `--group=world` for the 13 newer models at legible scales;
## `--group=legacy` explicitly selects the default. New-group red boxes are not colliders:
## constrained axes show fit limits, while unconstrained axes use actual fitted-model bounds.
## These hybrid boxes are not full fit envelopes. Loot is shown at its static 0.45 m bob
## centre, with a representative frost shard tint; world ice_shard is at its nominal y offset
## and cargo_sled has its site yaw. The legacy boxes are the old
## collision/reference volumes, not necessarily the actual fit envelopes. Blue is -Z forward;
## --side looks from +X, so forward points right. `-- --compile` only loads the scripts that
## use these models and reports whether each compiles.

const USERS := ["res://game/visuals/Models.gd", "res://game/vehicles/Vehicle.gd",
	"res://game/world/Transit.gd", "res://game/world/HeatVent.gd", "res://game/world/EventSite.gd",
	"res://game/enemies/StructureModel.gd", "res://game/player/Glider.gd", "res://game/loot/LootDrop.gd"]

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
	var group := "legacy"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
		elif a == "--side":
			side = true
		elif a.begins_with("--group="):
			group = a.trim_prefix("--group=").to_lower()
		elif a == "--compile":
			for path in USERS:
				var s := load(path) as GDScript
				print("[MWC] %s %s" % ["ok  " if s and s.can_instantiate() else "FAIL", path])
			get_tree().quit()
			return
	if group not in ["legacy", "loot", "world"]:
		push_error("[MWC] unknown group '%s'; choose legacy, loot or world" % group)
		get_tree().quit(1)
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
	if group != "legacy":
		_build_new_group(group, side)
		for f in 30:
			await get_tree().process_frame
		var err := get_viewport().get_texture().get_image().save_png(shot)
		if err != OK:
			push_error("[MWC] could not save %s (error %d)" % [shot, err])
			get_tree().quit(1)
			return
		print("[MWC] %s boxes: fit limits / actual bounds on unconstrained axes (not colliders), shot %s" % [group, ProjectSettings.globalize_path(shot)])
		get_tree().quit()
		return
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


## [name, fit limits in metres, model base offset, post-fit yaw, optional pre-fit yaw].
## These match the no-reference calls in LootDrop, StructureModel, EventSite and Transit,
## not their fallback colliders. World ice_shard's -0.4 model offset plus nominal _spin
## y=0.3 gives -0.1 here; the siphon's X/Z body-axis offset is applied below.
func _new_specs(group: String) -> Array:
	if group == "loot":
		return [
			["ammo", Vector3.ONE * 0.36, 0.0, 0.0],
			["cash", Vector3.ONE * 0.32, 0.0, 0.0],
			["health", Vector3.ONE * 0.3, 0.0, 0.0],
			["heatcore", Vector3.ONE * 0.36, 0.0, 0.0],
			["parts", Vector3.ONE * 0.3, 0.0, 0.0],
			["shard", Vector3.ONE * 0.42, 0.0, 0.0],
		]
	return [
		["ice_shard", Vector3(0.84, 2.0, 0.84), -0.1, 0.0],
		["siphon", Vector3(0.0, 3.45, 0.0), 0.0, 0.0],
		["cargo_sled", Vector3(2.6, 2.3, 4.8), 0.0, 0.6],
		["camp_heater", Vector3(2.0, 4.0, 2.0), 0.0, 0.0],
		["stop_board", Vector3(0.0, 4.0, 0.0), 0.0, 0.0, PI * 0.5],
		["stop_shelter", Vector3(4.0, 3.0, 2.5), 0.0, 0.0, PI],
		["glider_pad", Vector3(3.0, 0.0, 3.0), 0.0, 0.0],
	]


func _build_new_group(group: String, side: bool) -> void:
	var loot := group == "loot"
	var specs := _new_specs(group)
	var i := 0
	for spec in specs:
		var model_name: String = spec[0]
		var fit: Vector3 = spec[1]
		var base_y: float = spec[2]
		var yaw: float = spec[3]
		var fit_yaw: float = spec[4] if spec.size() > 4 else 0.0
		var cell: Vector3
		if side:
			cell = Vector3(0, 0, i * (0.95 if loot else 7.0))
		elif loot:
			cell = Vector3((i % 3) * 0.95, 0, (i / 3) * 0.95)
		else:
			cell = Vector3((i % 4) * 8.0, 0, (i / 4) * 9.5)

		var chosen_name := model_name
		if loot and model_name == "shard":
			chosen_name = "shard-v2"
		var model := Models.meshy_fit(group, chosen_name, fit, Basis(Vector3.UP, fit_yaw))
		if model == null and loot and model_name == "shard":
			chosen_name = "shard"
			model = Models.meshy_fit(group, chosen_name, fit, Basis(Vector3.UP, fit_yaw))
		var fitted_bounds := AABB()
		var world_offset := Vector3(0, base_y, 0)
		if model:
			fitted_bounds = Models.bounds(model)
			if loot:
				# Match the centered visual in LootDrop, at its rest/bob centre.
				if model_name == "heatcore":
					Models.tint_whole(model, Color(1.0, 0.5, 0.15), 0.65)
				elif model_name == "shard":
					Models.tint_whole(model, Shards.tint("frost|1"), 0.65)
				model.position = cell + Vector3(0, 0.45, 0) - fitted_bounds.get_center()
			else:
				if model_name == "siphon":
					var h := fitted_bounds.size.y
					world_offset += Vector3(0.191 / 0.770 * h, 0, -0.0435 / 0.770 * h)
				model.position = cell + world_offset
				model.rotation.y = yaw
			add_child(model)
		else:
			push_error("[MWC] missing model %s/%s" % [group, model_name])

		# Fit limits are measured after fit_yaw, before the separate site yaw. On a zero
		# axis there is no limit; use the fitted AABB size only for that axis. If the
		# model is absent (or degenerate), there is no meaningful box for that axis.
		var box_size := fit
		var has_unconstrained_axis := false
		for axis in 3:
			if fit[axis] <= 0.0:
				has_unconstrained_axis = true
				box_size[axis] = fitted_bounds.size[axis]
		var has_box := box_size.x > 0.0001 and box_size.y > 0.0001 and box_size.z > 0.0001
		if has_box:
			var box := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = box_size
			box.mesh = bm
			var bmat := StandardMaterial3D.new()
			bmat.albedo_color = Color(1.0, 0.3, 0.2, 0.18)
			bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			box.material_override = bmat
			box.position = cell + (Vector3(0, 0.45, 0) if loot else world_offset + Vector3(0, box_size.y * 0.5, 0))
			box.rotation.y = yaw
			add_child(box)

		var fwd := MeshInstance3D.new()
		var fm := BoxMesh.new()
		var forward_length := 0.3 if loot else 2.5
		var forward_width := 0.01 if loot else 0.08
		fm.size = Vector3(forward_width, forward_width, forward_length)
		fwd.mesh = fm
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.1, 0.3, 1.0)
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fwd.material_override = fmat
		fwd.position = cell + Vector3(0, 0.02, -forward_length * 0.5)
		add_child(fwd)

		var label := Label3D.new()
		var display_name := chosen_name if model else model_name
		var box_label := "FIT / BOUNDS" if has_unconstrained_axis else "FIT"
		label.text = display_name + ("\n" + box_label if model else "\nMISSING / " + (box_label if has_box else "NO BOX"))
		label.font_size = 64 if loot else 80
		label.pixel_size = 0.0015 if loot else 0.005
		label.position = cell + Vector3(0, 0.85 if loot else 5.0, 0)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color.BLACK
		add_child(label)
		i += 1

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(cam)
	if side:
		get_viewport().size = Vector2i(2000, 800)
		var center_z := float(specs.size() - 1) * (0.95 if loot else 7.0) * 0.5
		var center := Vector3(0, 0.45 if loot else 2.0, center_z)
		cam.size = 2.55 if loot else 21.5
		cam.position = center + Vector3(4.0 if loot else 40.0, 0, 0)
		cam.look_at(center)
	else:
		get_viewport().size = Vector2i(1800, 1100)
		var center := Vector3(0.95, 0.45, 0.475) if loot else Vector3(12.0, 1.7, 4.75)
		cam.size = 2.65 if loot else 25.0
		cam.position = center + (Vector3(2.4, 2.5, 3.1) if loot else Vector3(18, 18, 23.4))
		cam.look_at(center)
