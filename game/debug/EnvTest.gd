extends Node
## Debug builds only (`-- --autoplay=solo --envtest`): visits a forest, a lake shore, the
## snow line and the frozen world border, saves a screenshot of each (user://envtest_*.png),
## prints [ENV] lines with the frame rate, and quits.

var world: Node
var p: Player


func _ready() -> void:
	world = get_parent()
	_run()


func _process(_d: float) -> void:
	if p and not p.dead:
		p.health = p.max_health
		p.shield = p.max_shield


func _ui_shot(n: String) -> void:
	var path := "user://envtest_%s.png" % n
	get_viewport().get_texture().get_image().save_png(path)
	print("[ENV] ui %s -> %s" % [n, ProjectSettings.globalize_path(path)])


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


## Searches outward from the spawn for the first point that passes `test`.
func _find(test: Callable) -> Vector3:
	var b: TerrainBuilder = world.builder
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 20000:
		var r := 80.0 + i * 0.045
		var a := rng.randf() * TAU
		var x := cos(a) * r
		var z := sin(a) * r
		if test.call(b, x, z):
			return Vector3(x, b.ground(x, z), z)
	return Vector3.INF


func _visit(n: String, pos: Vector3, look: Vector3) -> void:
	if pos == Vector3.INF:
		print("[ENV] %s: no spot found" % n)
		return
	pos.y = world.builder.ground(pos.x, pos.z) + 0.5
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.cam_yaw.global_position = pos + Vector3(0, 1.55, 0)
	var d := look - pos
	p.cam_yaw.rotation.y = atan2(-d.x, -d.z)
	await _wait(2.0)
	var fps := Engine.get_frames_per_second()
	var path := "user://envtest_%s.png" % n
	get_viewport().get_texture().get_image().save_png(path)
	print("[ENV] %s at (%d, %d, %d) snow=%.2f fps=%d -> %s" % [n, int(pos.x), int(pos.y), int(pos.z),
		world.builder.snow_amount(pos.x, pos.z), fps, ProjectSettings.globalize_path(path)])
	print("[ENV]   process %.1f ms, physics %.1f ms, draws %d, prims %dk, nodes %d, bodies %d" % [
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)])


func _run() -> void:
	await _wait(4.0)
	p = world.local_player
	var W := TerrainBuilder.WATER_LEVEL
	var forest := _find(func(b, x, z): return b.forest_density(x, z) > 0.35 and b.height_at(x, z) > W + 8.0 \
		and b.height_at(x, z) < 70.0 and b.slope_at(x, z) < 0.25)
	await _visit("forest", forest, forest + Vector3(30, 0, 10))
	var shore := _find(func(b, x, z): return b.height_at(x, z) > W + 0.8 and b.height_at(x, z) < W + 2.0 \
		and b.height_at(x + 25, z) < W - 1.0)
	await _visit("shore", shore, shore + Vector3(30, 0, 0))
	var snowline := _find(func(b, x, z): var s: float = b.snow_amount(x, z); return s > 0.3 and s < 0.6 \
		and b.slope_at(x, z) < 0.35)
	await _visit("snowline", snowline, snowline * 1.3)
	var edge := Vector3(TerrainBuilder.EDGE_START - 120.0, 0, 120.0)
	await _visit("border", edge, Vector3(TerrainBuilder.WORLD_SIZE * 0.5, 0, 160.0))
	await _visit("spawn", Vector3(12, 0, 12), Vector3(200, 0, 260))
	var b: TerrainBuilder = world.builder
	var counts := {}
	for st in b.sites:
		counts[st.kind] = int(counts.get(st.kind, 0)) + 1
		print("[ENV] site %s %s in %s at (%d, %d, %d)" % [st.kind, st.name, Zones.LIST[st.zone].name, int(st.pos.x), int(st.pos.y), int(st.pos.z)])
	print("[ENV] sites %s" % counts)
	for kind in ["capital", "city", "town", "village"]:
		for st in b.sites:
			if st.kind == kind:
				var off := Vector3(float(st.radius) + 25.0, 0, 18.0)
				await _visit(kind, st.pos + off, st.pos)
				break
	var lv := []
	for c in world.camps:
		lv.append(int(c.level))
	lv.sort()
	print("[ENV] camps %d levels %s, dens %d" % [world.camps.size(), lv, world.dens.size()])
	# UI screens
	var hud: HUD = world.hud
	hud.toggle_pause()
	await _wait(0.8)
	_ui_shot("pause")
	hud._pause_settings()
	await _wait(0.8)
	_ui_shot("pause_settings")
	hud.toggle_pause()
	hud._map.toggle()
	await _wait(0.8)
	_ui_shot("map")
	hud._map.toggle()
	print("[ENV] done")
	get_tree().quit()
