extends Node
## Debug builds only (`-- --autoplay=solo --bosstest`): raises the Rimewyrm at once, stands
## the local player on its shore, checks the telegraphed attacks, both dives (adds + rise),
## the kill, the shared loot and the weekly boss bounty. Prints [BT] lines and quits.

var world: Node
var dir: EventDirector
var p: Player
var _fails := 0
var _hits := 0


func _ready() -> void:
	world = get_parent()
	_run()


func _process(_d: float) -> void:
	if p and not p.dead:
		if p.health < p.max_health * 0.98 or p.shield < p.max_shield * 0.98:
			_hits += 1
		p.health = p.max_health
		p.shield = p.max_shield


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _check(ok: bool, what: String) -> void:
	print("[BT] %s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _shot(n: String) -> void:
	var path := "user://bosstest_%s.png" % n
	get_viewport().get_texture().get_image().save_png(path)
	print("[BT] screenshot %s" % ProjectSettings.globalize_path(path))


func _boss_ev() -> Dictionary:
	for ev in dir.events.values():
		if ev.kind == "boss":
			return ev
	return {}


func _run() -> void:
	await _wait(3.0)
	p = world.local_player
	dir = world.events
	dir.time_scale = 0.35
	p.inventory.refresh_bounties()
	var weekly_before := 0
	for b in p.inventory.bounties.weekly:
		if b.kind == "boss":
			weekly_before = int(b.progress)
	var lake := dir._boss_lake()
	print("[BT] lake %s" % [lake])
	_check(not lake.is_empty(), "found a lake for the boss")
	if lake.is_empty():
		get_tree().quit()
		return
	_check(dir.start_boss(), "boss event starts")
	await _wait(1.5)
	var ev := _boss_ev()
	var wyrm: Enemy = dir._enemy(ev.get("captain", 0))
	_check(wyrm != null, "Rimewyrm spawned (hp %d)" % [int(wyrm.max_health) if wyrm else 0])
	var shore: Vector3 = ev.shore
	p.global_position = shore + Vector3(0, 0.5, 0)
	p.velocity = Vector3.ZERO
	var to := wyrm.global_position - shore
	p.cam_yaw.rotation.y = atan2(-to.x, -to.z)
	p.cam_pitch.rotation.x = 0.25
	p.cam_yaw.global_position = p.global_position + Vector3(0, 1.55, 0)
	await _wait(9.0)
	_shot("wyrm")
	print("[BT] hits taken so far: %d" % _hits)
	_check(_hits > 0, "breath/slam reach the player on the shore")
	print("[BT] damage mult solo = %.2f" % dir.boss_damage_mult(wyrm))
	# Phase 1 -> first dive.
	var dives_seen := 0
	var rises_seen := 0
	var adds_max := 0
	var t := 0.0
	while dir.events.has(ev.id) and t < 240.0:
		if wyrm and not wyrm.dead and not wyrm.submerged:
			world.hit_enemy(wyrm, 140.0, false, wyrm.global_position + Vector3(0, 6, 0))
		if ev.get("submerged", false):
			adds_max = maxi(adds_max, dir._attackers(ev).size())
			# Clear the pack so it rises sooner.
			for e in dir._attackers(ev):
				world.hit_enemy(e, 400.0, false, e.global_position + Vector3(0, 1, 0))
		if int(ev.get("dives", 0)) > dives_seen:
			dives_seen = int(ev.dives)
			print("[BT] dive %d at hp %.0f%%, submerged=%s" % [dives_seen, 100.0 * wyrm.health / wyrm.max_health, wyrm.submerged])
			await _wait(0.6)
			_shot("dive%d" % dives_seen)
		if wyrm and not wyrm.submerged and dives_seen > rises_seen and not ev.get("submerged", false):
			rises_seen = dives_seen
			print("[BT] rose again (%d)" % rises_seen)
		await _wait(0.4)
		t += 0.4
	print("[BT] ended after %.0f s, dives=%d rises=%d adds_max=%d" % [t, dives_seen, rises_seen, adds_max])
	_check(dives_seen == 2 and rises_seen >= 2, "two dives, each followed by a rise")
	_check(adds_max >= 3, "dives bring adds to the shore")
	_check(not dir.events.has(ev.id), "boss event finished")
	await _wait(1.0)
	var loot := 0
	for l in get_tree().get_nodes_in_group("loot"):
		if l.global_position.distance_to(shore) < 6.0:
			loot += 1
	print("[BT] loot at the shore: %d" % loot)
	_check(loot >= 2, "shared loot dropped on the shore")
	var weekly_after := 0
	for b in p.inventory.bounties.weekly:
		if b.kind == "boss":
			weekly_after = int(b.progress)
	print("[BT] weekly boss bounty %d -> %d" % [weekly_before, weekly_after])
	_check(weekly_after == mini(weekly_before + 1, 1), "weekly boss bounty advanced")
	_shot("loot")
	print("[BT] done, %d failures" % _fails)
	get_tree().quit()
