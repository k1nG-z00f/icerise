class_name NetBot
extends Node
## Debug builds only (`-- --bot [--bot-time=60]`): drives the local player for headless
## multiplayer tests. Teleports to the nearest raider camp, hits raiders through the
## normal World.hit_enemy path (so damage goes to the host), picks up loot nearby and
## logs what this client sees. Quits after --bot-time seconds.

var world: Node
var _t := 0.0
var _shot := 0.0
var _log := 0.0
var _teleported := false
var _end_at := 60.0


func _ready() -> void:
	world = get_parent()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bot-time="):
			_end_at = float(a.trim_prefix("--bot-time="))
		elif a == "--bot-wolves":
			_wolves = true
		elif a.begins_with("--bot-rig="):
			_rig = a.trim_prefix("--bot-rig=")
		elif a == "--bot-drill":
			_drill = true
		elif a == "--bot-events":
			_events = true
		elif a == "--bot-travel":
			_travel = true
		elif a == "--bot-instance":
			_instance = true


var _events := false    # --bot-events: stay at whatever world event is running
const EVENT_LEASH := 20.0


## --bot-instance: all bots meet at the Reactor Gate; the lowest peer id asks for a run and
## the host sends the party to an instance server. Inside, the bots fight through the run
## (heater, siphons, Warden + pad) and ride home. --bot-time counts across the reloads.
var _instance := false
var _inst_asked := false
var _inst_log := ""


func _instance_tick(p: Player) -> void:
	var inst: Instance = world.instance
	if inst == null:
		# Open world: before the run (meet at the gate) or after it (home again).
		if Engine.has_meta("bot_instance_done"):
			return
		var gate: Vector3 = world.reactor_gate_pos
		if p.global_position.distance_to(gate) > 6.0:
			p.global_position = gate + Vector3(2.0 + float(Net.my_id() % 3), 1.0, float(Net.my_id() % 4) - 1.5)
			p.velocity = Vector3.ZERO
			print("[BOT] instance: at the gate %s" % p.global_position)
			return
		if _t < 14.0 or _inst_asked or Net.traveling():
			return
		var lowest := Net.my_id()
		for pl in get_tree().get_nodes_in_group("players"):
			if pl.global_position.distance_to(gate) < 10.0:
				lowest = mini(lowest, pl.peer_id)
		if lowest == Net.my_id():
			_inst_asked = true
			print("[BOT] instance: asking for a run as party leader")
			world.enter_reactor()
		return
	# Inside the reactor.
	var spot := inst.heater_pos + Vector3(4.0, 1.0, 4.0 + float(Net.my_id() % 4))
	match inst.phase:
		"siphons":
			var s := _nearest_kind(p.global_position, "siphon")
			if s:
				spot = s.global_position + Vector3(5.0, 1.0, 0)
		"extract", "done", "failed":
			spot = inst.pad + Vector3(float(Net.my_id() % 3) - 1.0, 1.0, 0)
	if inst.phase in ["done", "failed"]:
		Engine.set_meta("bot_instance_done", true)
	if not p.dead and p.global_position.distance_to(spot) > 6.0:
		p.global_position = spot
		p.velocity = Vector3.ZERO
	var line := "[BOT] instance phase=%s goal=%s" % [inst.phase, inst.goal_text()]
	if line != _inst_log:
		_inst_log = line
		print(line)


## A standing spot 8-12 m from an event, on the ground and as level with the event as
## possible (sites on hilltops have steep drops a fixed offset can land on). Cached per event.
var _event_spots := {}


func _event_spot(ev: Dictionary) -> Vector3:
	if _event_spots.has(ev.id):
		return _event_spots[ev.id]
	var b: TerrainBuilder = world.builder
	var best := Vector3.INF
	var best_cost := INF
	var turn := float(Net.my_id() % 7) * 0.4   # bots spread out a little
	for r in [8.0, 10.0, 12.0]:
		for k in 12:
			var a: float = turn + TAU * k / 12.0
			var x: float = ev.pos.x + cos(a) * r
			var z: float = ev.pos.z + sin(a) * r
			var h := b.ground(x, z)
			if h < TerrainBuilder.WATER_LEVEL + 1.0:
				continue
			var cost := absf(h - float(ev.pos.y)) + 6.0 * b.slope_at(x, z)
			if cost < best_cost:
				best_cost = cost
				best = Vector3(x, h + 1.0, z)
	if best == Vector3.INF:
		best = ev.pos + Vector3(0, 2.0, 0)
	_event_spots[ev.id] = best
	return best


func _nearest_kind(pos: Vector3, k: String) -> Enemy:
	var best: Enemy = null
	var bd := INF
	for e in get_tree().get_nodes_in_group("enemies"):
		var d: float = e.global_position.distance_to(pos)
		if e.kind == k and not e.dead and d < bd:
			bd = d
			best = e
	return best


## --bot-travel: get into a Kettle vehicle (host-assigned seat), drive it, get out, set a pad.
var _travel := false
var _travel_step := 0
var _travel_at := 0.0
var _travel_tries := 0


func _kettle_crawler(tn: Transit) -> Vehicle:
	for v in tn.vehicles:
		if v.kind == "crawler" and v.home.distance_to(tn.stops[0].pos) < 20.0:
			return v
	return null


func _travel_tick(p: Player) -> void:
	var tn: Transit = world.transit
	if tn == null or _t < _travel_at:
		return
	match _travel_step:
		0, 1:
			# Every bot boards Kettle's crawler (wherever it is now): the first gets the
			# driver's seat, the rest ride. Re-teleport beside it right before asking.
			var cr := _kettle_crawler(tn)
			if cr == null:
				return
			if p.global_position.distance_to(cr.global_position) > Vehicle.ENTER_RANGE - 0.5:
				var side := cr.global_basis.x * (1.6 + 0.4 * float(Net.my_id() % 3))
				p.global_position = cr.global_position + side + Vector3(0, 0.5, 0)
				p.velocity = Vector3.ZERO
				_travel_at = _t + 0.5
				_travel_step = 1
				return
			if _travel_step == 1:
				tn.try_interact(p)
				_travel_step = 2
				_travel_at = _t + 2.0
		2:
			print("[BOT] travel seat: vehicle=%s seat=%d" % [p.vehicle.name if p.vehicle else "none", p.seat])
			if p.vehicle == null and _travel_tries < 3:
				_travel_tries += 1
				_travel_step = 1
				_travel_at = _t + 1.0
				return
			_travel_step = 6
			_travel_at = _t + 6.0   # give the riders time to board
		6:
			if p.vehicle and p.seat == 0:
				Input.action_press("move_forward")
			_travel_step = 7
			_travel_at = _t + 4.0
		7:
			if p.vehicle:
				print("[BOT] travel mid-drive: %s seats=%s seat=%d offset from seat %.2f m" % [p.vehicle.name, p.vehicle.seats, p.seat, p.global_position.distance_to(p.vehicle.seat_position(p.seat))])
			_travel_step = 3
			_travel_at = _t + 4.0
		3:
			Input.action_release("move_forward")
			if p.vehicle:
				print("[BOT] travel drove %s to %s (%.0f m from home)" % [p.vehicle.name, p.vehicle.global_position, p.vehicle.global_position.distance_to(p.vehicle.home)])
				tn.try_interact(p)
			_travel_step = 4
			_travel_at = _t + 2.0
		4:
			print("[BOT] travel out: vehicle=%s at %s" % [p.vehicle.name if p.vehicle else "none", p.global_position])
			tn.request_pad(p)
			_travel_step = 5
			_travel_at = _t + 2.0
		5:
			var seats := []
			for v in tn.vehicles:
				seats.append("%s%s@%d,%d" % [v.name, v.seats, int(v.global_position.x), int(v.global_position.z)])
			var mine := 0
			for id in tn.pads:
				if int(tn.pads[id].owner) == Net.my_id():
					mine += 1
			print("[BOT] travel vehicles=%s pads=%d mine=%d kits=%d shuttle=%s" % [seats, tn.pads.size(), mine, int(p.inventory.pads), tn.shuttle.global_position])
			_travel_at = _t + 10.0


var _drill := false     # --bot-drill: set up a small drill rig by a heat vent and guard it
var _drill_pos := Vector3.INF
var _drill_tries := 0


var _rig := ""          # --bot-rig=<id>: switch to this rig (specs get unlocked) and use its abilities
var _ability := 0.0


var _wolves := false   # --bot-wolves: go to the nearest wolf den instead of a raider camp
var _shot_at := 0.0


func _process(delta: float) -> void:
	if not world.world_ready or world.local_player == null:
		return
	_t += delta
	var p: Player = world.local_player
	var over := _t > _end_at
	if _instance:
		over = Time.get_ticks_msec() / 1000.0 > _end_at   # counts across World reloads
	if over:
		_report(p)
		print("[BOT] done")
		get_tree().quit()
		set_process(false)
		return
	if not _teleported and _t > 6.0:
		_teleported = true
		if _travel or _instance:
			pass
		elif _drill:
			_go_drill(p)
		elif _wolves:
			world.debug_teleport_to_den()
		else:
			world.debug_teleport_to_camp()
		print("[BOT] teleported to %s" % p.global_position)
		if _rig != "" and Rig.RIGS.has(_rig):
			var parent := Rig.parent_of(_rig)
			if parent != "":
				p.inventory.rig_xp[parent] = [Rig.BASE_CAP, 0]
			else:
				p.inventory.rig_xp[_rig] = [Rig.SLOT_LEVEL[2], 0]
			p.set_rig(_rig, false)
			print("[BOT] rig=%s lvl=%d" % [p.rig.id, p.rig.level])
		if "--bot-shots" in OS.get_cmdline_user_args():
			_shot_at = _t + 6.0
		if _wolves:
			# Replace any wolf contract left in the save by an earlier run, so progress is from this run.
			p.inventory.contracts = p.inventory.contracts.filter(func(c): return c.kind != "wolf")
			p.inventory.contracts.append({"kind": "wolf", "title": "Cull the ice-wolves", "goal": 3, "progress": 0,
				"text": "Defeat 3 ice-wolves", "reward_cash": 10, "reward_parts": 3, "reward_xp": 10})
	if _shot_at > 0.0 and _t >= _shot_at:
		_shot_at = 0.0
		var path := "user://bot_%s.png" % Net.player_name
		get_viewport().get_texture().get_image().save_png(path)
		print("[BOT] screenshot %s" % ProjectSettings.globalize_path(path))
	# Drill mode: retry the request until the host accepts, then stay by the rig.
	if _drill and _teleported:
		var mine := _my_drill()
		if mine.is_empty() and _drill_pos == Vector3.INF and _t > 8.0 and _drill_tries < 4 and fmod(_t, 4.0) < delta:
			_drill_tries += 1
			world.events._drill_pending = 0.0
			world.events.request_drill(p, "small")
		elif not mine.is_empty():
			_drill_pos = mine.pos
		if _drill_pos != Vector3.INF and p.global_position.distance_to(_drill_pos) > 30.0 and not p.dead:
			p.global_position = _drill_pos + Vector3(8, 1, 0)
			p.velocity = Vector3.ZERO
	if _instance and _teleported:
		_instance_tick(p)
	if _travel and _teleported:
		_travel_tick(p)
		_log += delta
		if _log > 5.0:
			_log = 0.0
			_report(p)
		return
	var leash := Vector3.INF   # --bot-events: loot is only taken within EVENT_LEASH of the event
	if _events and _teleported and not p.dead:
		for ev in world.events.events.values():
			if ev.kind != "drill":
				leash = ev.pos
			var flat := Vector2(p.global_position.x - ev.pos.x, p.global_position.z - ev.pos.z).length()
			if ev.kind != "drill" and flat > 20.0:
				p.global_position = _event_spot(ev)
				p.velocity = Vector3.ZERO
				print("[BOT] moved to event %s#%d at %s" % [ev.kind, ev.id, p.global_position])
				break
	_shot += delta
	# Hold fire for a few seconds after arriving so the raiders get to shoot back.
	if _teleported and _t > 14.0 and _shot > 0.4 and not p.dead:
		_shot = 0.0
		var e := _nearest_enemy(p.global_position, 90.0)
		if e:
			# Face the target so screenshots show it.
			var to := e.global_position - p.global_position
			p.cam_yaw.rotation.y = atan2(-to.x, -to.z)
			p.cam_pitch.rotation.x = atan2(to.y - 0.4, Vector2(to.x, to.z).length())
			world.hit_enemy(e, 30.0, false, e.global_position + Vector3(0, 1.0, 0))
			# With --bot-rig, cycle the rig's abilities (ultimate pre-charged) every 4 s.
			if _rig != "" and _t - _ability > 4.0:
				_ability = _t
				p.rig.ult_charge = Rig.ULT_MAX
				for s in 3:
					p.rig._pending.append(s)
		# Nearest loot worth walking to (health packs are skipped: they stay put at full HP).
		var l: LootDrop = null
		var ld := 120.0
		for cand in get_tree().get_nodes_in_group("loot"):
			var cd: float = cand.global_position.distance_to(p.global_position)
			# At an event, only loot inside the leash: hopping farther gets the bot pulled
			# straight back next frame, and it ping-pongs every shot tick (siege, Dec 2026).
			if leash != Vector3.INF and cand.global_position.distance_to(leash) > EVENT_LEASH - 2.0:
				continue
			if cand.data.kind != "health" and cd < ld:
				ld = cd
				l = cand
		if l and e == null:
			p.global_position = l.global_position + Vector3(0, 0.5, 0)
			p.velocity = Vector3.ZERO
			if l.data.kind in ["weapon", "gear"]:
				world._request_pickup(l)
	_log += delta
	if _log > 5.0:
		_log = 0.0
		_report(p)


## Teleport 10 m from the nearest heat vent (outside the outpost) and face away from it.
func _go_drill(p: Player) -> void:
	var best: HeatVent = null
	for v in world.vents:
		if v.global_position.distance_to(Compass.OUTPOST) < 80.0 or Vector2(v.global_position.x, v.global_position.z).length() < 80.0:
			continue
		if best == null or v.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position):
			best = v
	if best == null:
		return
	if int(p.inventory.drills.get("small", 0)) <= 0:
		p.inventory.add_drill("small")
	var pos := best.global_position + Vector3(10, 0, float(Net.my_id() % 7) * 6.0 - 18.0)
	pos.y = world.builder.ground(pos.x, pos.z) + 1.0
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.cam_yaw.rotation.y = atan2(-1.0, 0.0)
	print("[BOT] drill spot %s heat=%.2f kits=%s" % [pos, world.heat_at(pos + Vector3(3, 0, 0)), p.inventory.drills])


## Any drill rig this bot can see that it owns (or, failing that, any drill to help with).
func _my_drill() -> Dictionary:
	var any: Dictionary = {}
	for ev in world.events.events.values():
		if ev.kind == "drill":
			if int(ev.get("owner", 0)) == Net.my_id():
				return ev
			any = ev
	return any


func _nearest_enemy(pos: Vector3, r: float) -> Enemy:
	var best: Enemy = null
	var bd := r
	for e in get_tree().get_nodes_in_group("enemies"):
		var d: float = e.global_position.distance_to(pos)
		if not e.dead and d < bd:
			bd = d
			best = e
	return best


func _report(p: Player) -> void:
	var names := []
	for pl in get_tree().get_nodes_in_group("players"):
		names.append("%s(%s)" % [pl.display_name, pl.name])
	var kinds := []
	for l in get_tree().get_nodes_in_group("loot"):
		kinds.append("%s@%dm" % [l.data.kind, int(l.global_position.distance_to(p.global_position))])
	print("[BOT] loot kinds: %s" % [kinds])
	var enemy_ids := []
	var wolves := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		enemy_ids.append(e.enemy_id)
		if e.kind == "wolf":
			wolves += 1
	var contracts := []
	for c in p.inventory.contracts:
		contracts.append("%s %d/%d" % [c.kind, int(c.progress), int(c.goal)])
	print("[BOT] wolves=%d contracts=%s" % [wolves, contracts])
	var evs := []
	for ev in world.events.events.values():
		evs.append("%s#%d %d%%%s" % [ev.kind, ev.id, int(ev.progress * 100.0), " hp=%d/%d owner=%d" % [int(ev.hp), int(ev.max_hp), int(ev.get("owner", 0))] if ev.has("max_hp") else ""])
	print("[BOT] events=%s drills=%s parts=%d shards=%d" % [evs, p.inventory.drills, p.inventory.parts, p.inventory.shards.size()])
	var rigs := []
	for pl in get_tree().get_nodes_in_group("players"):
		if pl.rig:
			rigs.append("%s=%s" % [pl.display_name, pl.rig.id])
	print("[BOT] rig=%s lvl=%d xp=%d cd=[%.1f,%.1f] seen_rigs=%s" % [p.rig.id, p.rig.level, p.inventory.rig_progress(p.rig.id),
		p.rig.cooldown_left(0), p.rig.cooldown_left(1), rigs])
	enemy_ids.sort()
	print("[BOT] id=%d host=%s players=%s enemies=%d first=%s loot=%d hp=%d sh=%d cash=%d xp=%d lvl=%d backpack=%d heatcore=%d vents=%d" % [
		Net.my_id(), Net.is_host(), names, enemy_ids.size(), enemy_ids.slice(0, 6),
		get_tree().get_nodes_in_group("loot").size(), int(p.health), int(p.shield), p.inventory.cash,
		p.inventory.xp, p.inventory.level, p.inventory.backpack.size(), p.inventory.heatcore, world.vents.size()])
