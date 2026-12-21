extends Node
## Debug builds only (`-- --autoplay=solo --traveltest`): checks the shuttle route, glider
## pads, gliding (dive and stall), vehicles, placed pads and deep water. Prints [TT] lines,
## saves screenshots and quits.

var world: Node
var tn: Transit
var p: Player
var _keep_alive := true
var _fails := 0


func _ready() -> void:
	world = get_parent()
	_run()


func _process(_d: float) -> void:
	if _keep_alive and p and not p.dead:
		p.health = p.max_health
		p.shield = p.max_shield


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(n: String) -> void:
	var path := "user://traveltest_%s.png" % n
	get_viewport().get_texture().get_image().save_png(path)
	print("[TT] screenshot %s" % ProjectSettings.globalize_path(path))


func _check(ok: bool, what: String) -> void:
	print("[TT] %s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _put(pos: Vector3) -> void:
	pos.y = world.builder.ground(pos.x, pos.z) + 0.5
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.cam_yaw.global_position = pos + Vector3(0, 1.55, 0)


func _run() -> void:
	await _wait(3.0)
	p = world.local_player
	tn = world.transit
	if tn == null:
		_check(false, "transit exists")
		get_tree().quit()
		return
	# 1. Route
	var names := []
	for s in tn.stops:
		names.append("%s@(%d,%d)" % [s.name, int(s.pos.x), int(s.pos.z)])
	print("[TT] stops=%s period=%.0f vehicles=%d pads=%d" % [names, tn.period, tn.vehicles.size(), tn.pads.size()])
	_check(tn.stops.size() >= 3 and tn.period > 0.0, "at least 3 stops and a shuttle loop")
	# Visual check: stand on the landing ring and face the stop board (x-8) and shelter (x-12, z-5).
	var st = tn.stops[0]
	_put(st.pos + Vector3(4, 0, 3))
	p.cam_yaw.rotation.y = atan2(14.0, 6.0)
	await _wait(0.5)
	_shot("stop")
	var max_step := 0.0
	var docked := {}
	var prev: Vector3 = tn.shuttle_at(0.0)[0]
	var t := 0.1
	while t < tn.period:
		var s := tn.shuttle_at(t)
		max_step = maxf(max_step, (s[0] as Vector3).distance_to(prev))
		prev = s[0]
		if s[2] >= 0:
			docked[s[2]] = true
		t += 0.1
	print("[TT] shuttle max step per 0.1 s = %.2f m, docks at %s" % [max_step, docked.keys()])
	_check(max_step < 4.0 and docked.size() == tn.stops.size(), "shuttle path is continuous and docks at every stop")

	# 2. Ride the shuttle mid-flight (moving platform).
	for k in 60:
		if tn.shuttle_at(Transit.now_unix())[2] < 0:
			break
		await _wait(0.5)
	await _wait(Transit.CLIMB_TIME + 1.0)
	p.global_position = tn.shuttle.global_transform * Vector3(0, 0.6, 1.5)
	p.velocity = Vector3.ZERO
	await _wait(0.3)
	var start := tn.shuttle.global_position
	for k in 8:
		await _wait(0.5)
		print("[TT]   shuttle %s player %s floor=%s" % [tn.shuttle.global_position, p.global_position, p.is_on_floor()])
	var local := tn.shuttle.global_transform.affine_inverse() * p.global_position
	print("[TT] shuttle moved %.1f m, player local=%s on=%s" % [tn.shuttle.global_position.distance_to(start), local, tn.on_shuttle(p)])
	_check(absf(local.x) < 3.0 and absf(local.z) < 5.0 and local.y > -0.5 and local.y < 2.0, "player stays on the shuttle deck")
	_shot("shuttle")

	# 3. Stop glider pad -> launch -> glide.
	var pad_pos: Vector3 = tn.pads[1].pos
	_put(pad_pos + Vector3(3, 0, 0))
	await _wait(0.6)
	p.global_position = pad_pos + Vector3(0, 0.3, 0)
	p.velocity = Vector3.ZERO
	var top := p.global_position.y
	var opened := false
	for i in 45:
		await _wait(0.1)
		top = maxf(top, p.global_position.y)
		opened = opened or p.glider.gliding
	print("[TT] pad launch rose %.1f m, gliding=%s" % [top - pad_pos.y, opened])
	_check(top - pad_pos.y > 15.0 and opened, "glider pad launches and opens the wings")
	_shot("glide")
	# Dive: nose down picks up speed.
	p.cam_pitch.rotation.x = -0.6
	var s0 := p.glider.speed
	for i in 15:
		await _wait(0.1)
		p.cam_pitch.rotation.x = -0.6
	print("[TT] dive speed %.1f -> %.1f" % [s0, p.glider.speed])
	_check(p.glider.speed > s0 + 5.0, "diving gains speed")
	# Climb hard until the wings stall.
	p.cam_pitch.rotation.x = 0.9
	var stalled := false
	for i in 80:
		await _wait(0.1)
		p.cam_pitch.rotation.x = 0.9   # stray mouse motion on the test window must not steer
		if not p.glider.gliding:
			stalled = true
			break
	print("[TT] stalled=%s speed=%.1f" % [stalled, p.glider.speed])
	_check(stalled, "nose-up stall folds the wings")
	p.cam_pitch.rotation.x = -0.2
	await _wait(4.0)

	# 4. Vehicle: get in, drive, get out.
	var bike: Vehicle = tn.vehicles[0]
	_put(bike.global_position + bike.global_basis.z * 2.2)
	await _wait(0.6)
	bike = tn.vehicle_near(p)
	var home := bike.global_position
	world.try_interact(p)
	await _wait(0.5)
	_check(p.vehicle == bike and p.seat == 0, "E gets the player into the bike as driver")
	p.cam_yaw.rotation.y = bike.rotation.y
	Input.action_press("move_forward")
	await _wait(3.0)
	Input.action_release("move_forward")
	await _wait(1.5)
	var moved := bike.global_position.distance_to(home)
	print("[TT] bike moved %.1f m (speed now %.1f), player at seat=%.2f m" % [moved, bike.speed, p.global_position.distance_to(bike.seat_position(0))])
	_check(moved > 15.0, "the bike drives")
	_shot("bike")
	world.try_interact(p)
	await _wait(0.5)
	_check(p.vehicle == null and bike.driver_id() == 0, "E gets the player out")
	var crawler: Vehicle = null
	for v in tn.vehicles:
		if v.kind == "crawler":
			crawler = v
			break
	_put(crawler.global_position + crawler.global_basis.x * 2.5)
	await _wait(0.5)
	world.try_interact(p)
	await _wait(0.5)
	_check(p.vehicle == crawler and p.seat == 0, "crawler seat 0")

	world.try_interact(p)
	await _wait(0.5)

	# 5. Placed glider pad.
	var kits := int(p.inventory.pads)
	_put(Compass.OUTPOST + Vector3(-30, 0, 30))
	await _wait(1.0)
	var before := tn.pads.size()
	tn.request_pad(p)
	await _wait(0.5)
	print("[TT] pads %d -> %d, kits %d -> %d" % [before, tn.pads.size(), kits, int(p.inventory.pads)])
	_check(tn.pads.size() == before + 1 and int(p.inventory.pads) == kits - 1, "L places a pad and uses a kit")
	await _wait(2.5)
	tn.request_pad(p)
	await _wait(0.5)
	_check(tn.pads.size() == before + 1, "a second pad replaces the first")
	p.inventory.pads = kits
	p.inventory.save()

	# 6. Deep water drains you.
	var wet := Vector3.INF
	for r in range(40, 900, 20):
		for k in 24:
			var a := TAU * k / 24.0
			var x := cos(a) * r
			var z := sin(a) * r
			if world.builder.ground(x, z) < TerrainBuilder.WATER_LEVEL - 1.8:
				wet = Vector3(x, 0, z)
				break
		if wet != Vector3.INF:
			break
	if wet == Vector3.INF:
		print("[TT] no deep water found; skipping water check")
	else:
		_keep_alive = false
		_put(wet)
		var hp0 := p.health + p.shield
		await _wait(4.0)
		var hp1 := p.health + p.shield
		print("[TT] water at %s depth %.1f: hp+shield %.0f -> %.0f" % [wet, TerrainBuilder.WATER_LEVEL - p.global_position.y, hp0, hp1])
		_check(hp1 < hp0 - 20.0, "deep water drains shield and health")
		_shot("water")
		_keep_alive = true
		_put(Compass.OUTPOST + Vector3(-30, 0, 30))
	print("[TT] done, %d failures" % _fails)
	get_tree().quit()
