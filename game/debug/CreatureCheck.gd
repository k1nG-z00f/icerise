extends Node3D
## Debug: `godot --path . res://game/debug/CreatureCheck.tscn -- --shot=<dir>` renders the
## Warden skin, the skinned Meshy ice-wolf (walk, jog, bite, death) and the Rimewyrm, plus
## jaw_closed/jaw_open close-ups of the wolf's skinned jaw.


func _ready() -> void:
	var out := "user://creaturecheck"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			out = a.trim_prefix("--shot=")
	DirAccess.make_dir_recursive_absolute(out)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.6, 0.66, 0.72)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.74, 0.8)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.7, 0)
	add_child(sun)
	var warden := CharacterModel.new()
	warden.skin = "warden"
	warden.position = Vector3(-2.2, 0, 0)
	warden.rotation.y = PI
	warden.scale = Vector3.ONE * 1.25
	add_child(warden)
	warden.tint(Color(0.85, 0.65, 0.15))
	warden.set_gun(GameData.starter_weapon())
	warden.play("aim", true)
	print("[CRE] warden skin=%s" % (warden.skin_root != null))
	var wolves := []
	for i in 2:
		var w := WolfModel.new()
		w.position = Vector3(0.4 + i * 1.8, 0, 0.6)
		w.rotation.y = PI * 0.5   # side-on to the camera
		add_child(w)
		w.tint(Color(0.82, 0.86, 0.9))
		wolves.append(w)
	print("[CRE] wolf skinned=%s" % (wolves[0]._skel != null))
	var wyrm := StructureModel.new("rimewyrm")
	wyrm.position = Vector3(1.0, 0, -16)
	add_child(wyrm)
	var cam := Camera3D.new()
	cam.position = Vector3(0.4, 2.2, 6.5)
	add_child(cam)
	cam.look_at(Vector3(0.4, 1.6, -2))
	var steps := [["walk", "jog"], ["jog", "walk"], ["shoot", "aim"], ["death", "idle"]]
	for st in steps:
		for i in 2:
			if st[i] == "shoot":
				wolves[i].one_shot("shoot")
			else:
				wolves[i].play(st[i], true)
		for f in 9 if st[0] == "shoot" else 40:
			await get_tree().process_frame
		var path := "%s/%s.png" % [out, st[0]]
		get_viewport().get_texture().get_image().save_png(path)
		print("[CRE] shot %s" % ProjectSettings.globalize_path(path))
		if st[0] == "shoot" and wolves[0]._skel:
			# Close-up of the biting wolf's head: the skinned jaw should hang open.
			# Frozen at the full bite angle (-0.55 rad) so the shot doesn't depend on frame timing.
			var w: WolfModel = wolves[0]
			w.set_process(false)
			w._head.position = Vector3(0, 1.0, -0.72)   # rest pose, out of the lunge
			w._head.rotation = Vector3.ZERO
			wyrm.visible = false
			var saved := cam.global_transform
			var fov := cam.fov
			cam.fov = 30.0
			for open in [0.0, -0.55]:
				w._jaw.rotation.x = open
				w._sync_bones()
				var hinge: Vector3 = w._skel.global_transform * w._skel.get_bone_global_pose(WolfSkin.JAW).origin
				cam.global_position = hinge + Vector3(-0.2, 0.05, 1.6)
				cam.look_at(hinge + Vector3(-0.25, -0.05, 0))
				await get_tree().process_frame
				await get_tree().process_frame
				path = "%s/jaw_%s.png" % [out, "open" if open else "closed"]
				get_viewport().get_texture().get_image().save_png(path)
				print("[CRE] shot %s hinge=%s" % [ProjectSettings.globalize_path(path), hinge])
			cam.global_transform = saved
			cam.fov = fov
			wyrm.visible = true
			w.set_process(true)
	get_tree().quit()
