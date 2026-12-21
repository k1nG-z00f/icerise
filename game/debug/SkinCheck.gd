extends Node3D
## Debug: `godot --path . res://game/debug/SkinCheck.tscn -- --shot=<dir>` lines up the plain
## mannequin, the player skin and the raider skin, plays a few animation states and saves a
## screenshot of each into <dir>. Checks the Meshy skins load and follow the driver.

const STATES := ["idle", "jog", "aim", "crouch_idle", "reload", "death"]


func _ready() -> void:
	var out := "user://skincheck"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			out = a.trim_prefix("--shot=")
	DirAccess.make_dir_recursive_absolute(out)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.62, 0.7)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.75, 0.8)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6, 0)
	add_child(sun)
	var models := []
	var x := -1.6
	for s in ["", "player", "raider"]:
		var m := CharacterModel.new()
		m.skin = s
		m.position = Vector3(x, 0, 0)
		m.rotation.y = PI   # face the camera (game forward is -Z)
		add_child(m)
		m.set_gun(GameData.starter_weapon())
		print("[SKIN] %s skin_root=%s" % [s if s != "" else "mannequin", m.skin_root != null])
		models.append(m)
		x += 1.6
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.2, 4.6)
	add_child(cam)
	cam.look_at(Vector3(0, 0.95, 0))
	for st in STATES:
		for m in models:
			m.play(st, true)
		for i in 50:
			await get_tree().process_frame
		await _dump(st, models[1])
		var path := "%s/%s.png" % [out, st]
		get_viewport().get_texture().get_image().save_png(path)
		print("[SKIN] shot %s" % ProjectSettings.globalize_path(path))
	get_tree().quit()


## Per-bone: how far the driver bone has turned from rest vs how far the skin bone has.
func _dump(st: String, m: CharacterModel) -> void:
	var src := m.skeleton
	var tgt: Skeleton3D = m.skin_root.find_children("*", "Skeleton3D", true, false).front()
	var rt: SkinRetarget = tgt.get_node("Retarget")
	if not rt.debug_angles:
		rt.debug_angles = true
		await get_tree().process_frame
		await get_tree().process_frame
	var line := "[SKIN] %s:" % st
	for pr in [["Hips", "DEF-hips"], ["LeftUpLeg", "DEF-thigh.L"], ["LeftLeg", "DEF-shin.L"], ["LeftArm", "DEF-upper_arm.L"]]:
		var ti := tgt.find_bone(pr[0])
		var si := src.find_bone(pr[1])
		var sa := rad_to_deg(src.get_bone_global_pose(si).basis.get_rotation_quaternion().angle_to(src.get_bone_global_rest(si).basis.get_rotation_quaternion()))
		var ta: float = rt.debug.get(pr[0], -1.0)
		line += " %s src=%.0f tgt=%.0f" % [pr[0], sa, ta]
	var hs := src.get_bone_global_pose(src.find_bone("DEF-hips")).origin - src.get_bone_global_rest(src.find_bone("DEF-hips")).origin
	line += " hipsΔsrc=%s parent(LeftUpLeg)=%s root=%s" % [hs, tgt.get_bone_name(tgt.get_bone_parent(tgt.find_bone("LeftUpLeg"))), src.get_bone_name(src.get_bone_parent(src.find_bone("DEF-hips")))]
	print(line)
