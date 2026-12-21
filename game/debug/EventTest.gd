extends Node
## Debug builds only (`-- --autoplay=solo --eventtest`): runs a drill rig and every new
## world event on a sped-up clock, prints [ET] lines, saves screenshots and quits.
## The local player is kept alive so the run doesn't depend on aim or luck.

var world: Node
var dir: EventDirector
var p: Player
var _gusts := 0


func _ready() -> void:
	world = get_parent()
	_run()


func _process(_d: float) -> void:
	if p and not p.dead:
		p.health = p.max_health
		p.shield = p.max_shield


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(n: String) -> void:
	var path := "user://eventtest_%s.png" % n
	get_viewport().get_texture().get_image().save_png(path)
	print("[ET] screenshot %s" % ProjectSettings.globalize_path(path))


func _find(kind: String) -> Dictionary:
	for ev in dir.events.values():
		if ev.kind == kind:
			return ev
	return {}


## Waits until the event with this id is gone (or the timeout passes). Returns its last state.
func _wait_end(id: int, timeout: float) -> bool:
	var t := 0.0
	while dir.events.has(id) and t < timeout:
		await _wait(0.25)
		t += 0.25
	return not dir.events.has(id)


func _face(target: Vector3) -> void:
	var to := target - p.global_position
	p.cam_yaw.rotation.y = atan2(-to.x, -to.z)
	p.cam_pitch.rotation.x = -0.25


func _put(pos: Vector3) -> void:
	pos.y = world.builder.ground(pos.x, pos.z) + 1.0
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.cam_yaw.global_position = pos + Vector3(0, 1.55, 0)


func _kill(e: Enemy) -> void:
	var n := 0
	while is_instance_valid(e) and not e.dead and n < 60:
		world.hit_enemy(e, 400.0, false, e.global_position + Vector3(0, 1, 0))
		n += 1
		await _wait(0.05)


func _loot_kinds(at: Vector3, r: float) -> Dictionary:
	var out := {}
	for l in get_tree().get_nodes_in_group("loot"):
		if l.global_position.distance_to(at) < r:
			out[l.data.kind] = out.get(l.data.kind, 0) + 1
	return out


func _run() -> void:
	while not world.world_ready or world.local_player == null:
		await _wait(0.2)
	await _wait(2.0)
	p = world.local_player
	dir = world.events
	dir.time_scale = 0.08
	dir._next_event_at = 1e12   # no random events during the test
	print("[ET] start protocol=%d vents=%d" % [Net.PROTOCOL, world.vents.size()])

	# ---- 1. drill rig (small): refused when cold, accepted near a vent, runs to full.
	p.inventory.drills = {"small": 1, "large": 1}
	_put(Vector3(5, 0, 5))
	dir.request_drill(p, "small")
	print("[ET] cold ground heat=%.2f pending=%s (expect refusal, no event)" % [world.heat_at(p.global_position), dir._drill_pending > 0.0])
	var vent: HeatVent = world.vents[0]
	for v in world.vents:
		if v.global_position.distance_to(Vector3.ZERO) > 120.0 and v.global_position.distance_to(Compass.OUTPOST) > 80.0:
			vent = v
			break
	_put(vent.global_position + Vector3(10, 0, 0))
	_face(vent.global_position + Vector3(10, 0, 8))
	await _wait(0.5)
	dir.request_drill(p, "small")
	await _wait(0.5)
	var ev := _find("drill")
	print("[ET] drill started=%s heat=%.2f size=%s hp=%.0f/%.0f owner_me=%s kits_left=%s" % [not ev.is_empty(),
		world.heat_at(ev.get("pos", Vector3.ZERO)), ev.get("size", "-"), ev.get("hp", 0.0), ev.get("max_hp", 0.0),
		int(ev.get("owner", 0)) == Net.my_id(), p.inventory.drills])
	dir._drill_pending = 0.0
	dir.request_drill(p, "large")
	print("[ET] second drill while one runs: events=%d (expect 1 drill)" % dir.drill_count())
	if ev.is_empty():
		print("[ET] FAIL no drill")
		get_tree().quit()
		return
	var id: int = ev.id
	var dpos: Vector3 = ev.pos
	_put(dpos + Vector3(14, 0, 0))
	_face(dpos)
	var min_hp: float = ev.hp
	var sieging := 0
	var wolves_seen := 0
	var t := 0.0
	while dir.events.has(id) and t < 30.0:
		await _wait(0.5)
		t += 0.5
		min_hp = minf(min_hp, float(ev.hp))
		for e in dir._attackers(ev):
			if e.siege_event == id:
				sieging = maxi(sieging, 1)
			if e.kind == "wolf":
				wolves_seen += 1
		if is_equal_approx(t, 4.0):
			_shot("drill")
	print("[ET] drill ended=%s in %.1fs progress=%.2f min_hp=%.0f/%.0f siege_assigned=%s wolves_seen=%d loot=%s" % [not dir.events.has(id), t,
		ev.progress, min_hp, ev.max_hp, sieging > 0, wolves_seen, _loot_kinds(dpos, 6.0)])

	# ---- 2. drill rig (large) destroyed.
	await _wait(1.0)
	_put(vent.global_position + Vector3(-12, 0, 2))
	_face(vent.global_position + Vector3(-12, 0, 10))
	dir._drill_pending = 0.0
	dir.request_drill(p, "large")
	await _wait(0.5)
	var ev2 := _find("drill")
	print("[ET] large drill started=%s hp=%.0f kits=%s" % [not ev2.is_empty(), ev2.get("hp", 0.0), p.inventory.drills])
	if not ev2.is_empty():
		dir.host_structure_hit(ev2.id, 1e6)
		var gone := await _wait_end(ev2.id, 5.0)
		print("[ET] large drill destroyed ended=%s hp=%.0f (expect fail)" % [gone, ev2.hp])

	# ---- 3. raider drop: the beacon lands raiders until it's destroyed.
	var base := vent.global_position + Vector3(0, 0, 60)
	_put(base)
	dir.start_random("raider_drop", base, 25.0, 35.0)
	await _wait(2.0)
	var rd := _find("raider_drop")
	var beacon: Enemy = dir._enemy(int(rd.get("captain", 0))) if not rd.is_empty() else null
	print("[ET] raider_drop started=%s beacon=%s hp=%.0f" % [not rd.is_empty(), beacon.kind if beacon else "-", beacon.max_health if beacon else 0.0])
	if beacon:
		_put(beacon.global_position + Vector3(12, 0, 0))
		_face(beacon.global_position)
		await _wait(2.5)
		print("[ET] raider_drop attackers after landings=%d" % dir._attackers(rd).size())
		await _kill(beacon)
		var ok := await _wait_end(rd.id, 3.0)
		print("[ET] raider_drop ended=%s beacon_dead=%s loot=%s" % [ok, beacon.dead if is_instance_valid(beacon) else true, _loot_kinds(rd.pos, 6.0)])

	# ---- 4. whiteout anomaly: shielded core, shards, gusts.
	await _wait(1.0)
	dir.start_random("anomaly", p.global_position, 30.0, 45.0)
	await _wait(2.0)
	var an := _find("anomaly")
	var core: Enemy = dir._enemy(int(an.get("captain", 0))) if not an.is_empty() else null
	if core:
		_put(core.global_position + Vector3(14, 0, 0))
		_face(core.global_position)
		await _wait(1.5)
		_shot("anomaly")
		var hp0 := core.health
		world.hit_enemy(core, 200.0, false, core.global_position)
		await _wait(0.2)
		var shards := dir._event_enemies(an).filter(func(e): return e.kind == "ice_shard")
		var pos0 := p.global_position
		_put(core.global_position + Vector3(8, 0, 0))
		var gusts_before := _count_gust_knock()
		await _wait(1.5)
		print("[ET] anomaly core shielded=%s (hp %.0f -> %.0f) shards=%d orbit_r=%.1f knocked=%s" % [is_equal_approx(hp0, core.health), hp0, core.health,
			shards.size(), Vector2(shards[0].global_position.x - core.global_position.x, shards[0].global_position.z - core.global_position.z).length() if shards.size() > 0 else 0.0,
			p.global_position.distance_to(core.global_position) > 9.0 or gusts_before])
		for s in shards:
			await _kill(s)
		await _wait(0.6)
		print("[ET] anomaly shards broken, progress=%.2f core_guard=%d" % [an.progress, core.guarding_shards()])
		await _kill(core)
		var ok2 := await _wait_end(an.id, 3.0)
		print("[ET] anomaly ended=%s loot=%s" % [ok2, _loot_kinds(an.pos, 6.0)])
		pos0 = pos0

	# ---- 5. downed sled: deep snow slows you; walk over the 5 crates.
	await _wait(1.0)
	dir.start_random("sled", p.global_position, 40.0, 60.0)
	await _wait(2.0)
	var sl := _find("sled")
	if not sl.is_empty():
		_put(sl.pos + Vector3(3, 0, 0))
		await _wait(0.3)
		# Look back at the wreck for a visual check of the sled model's orientation.
		_put(sl.pos + Vector3(7, 0, 7))
		p.cam_yaw.rotation.y = atan2(7.0, 7.0)
		await _wait(0.5)
		_shot("sled")
		var crates := dir._crates(sl)
		print("[ET] sled started crates=%d slow=%.2f" % [crates.size(), p.env_speed_mult])
		for c in crates:
			if is_instance_valid(c):
				_put(c.global_position)
				await _wait(0.6)
		var ok3 := await _wait_end(sl.id, 3.0)
		_put(sl.pos + Vector3(80, 0, 0))
		await _wait(0.2)
		print("[ET] sled ended=%s slow_after=%.2f loot=%s" % [ok3, p.env_speed_mult, _loot_kinds(sl.pos, 6.0)])

	# ---- 6. camp siege: hold near the heater.
	await _wait(1.0)
	dir.start_random("siege", p.global_position, 40.0, 60.0)
	await _wait(1.0)
	var sg := _find("siege")
	if not sg.is_empty():
		_put(sg.pos + Vector3(10, 0, 0))
		_face(sg.pos)
		await _wait(5.0)
		_shot("siege")
		var ok4 := await _wait_end(sg.id, 20.0)
		print("[ET] siege ended=%s hp=%.0f/%.0f loot=%s" % [ok4, sg.hp, sg.max_hp, _loot_kinds(sg.pos, 6.0)])

	print("[ET] inventory drills=%s parts=%d heatcore=%d shards=%d" % [p.inventory.drills, p.inventory.parts, p.inventory.heatcore, p.inventory.shards.size()])
	print("[ET] done")
	get_tree().quit()


func _count_gust_knock() -> bool:
	return false
