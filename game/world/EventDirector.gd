@icon("res://addons/at-icons/node/signal_wave.svg")
class_name EventDirector
extends Node
## Dynamic world events and player-placed drill rigs. The host picks a spot near a
## player, runs the event and broadcasts its state; every client keeps a copy for the HUD
## tracker and the beacon, so a new host can carry an event on if the old one leaves.
##
## Node path must stay /root/World/Events (remote calls are resolved by path).

const CAMP_BASE := 1000              # event enemies use camp_id = CAMP_BASE + event id
const FIRST_DELAY := 75.0
const GAP_MIN := 150.0
const GAP_MAX := 240.0
const MAX_ACTIVE := 1                # random world events at once (drill rigs don't count)
const PARTICIPATE_RANGE := 70.0      # anyone this close at any point shares the reward
const NEAR_RANGE := 45.0             # "someone is at the event" for timers and waves
const RAIDER_CAP := 8                # living attackers per event

const KINDS := {
	"supply_drop": {
		"title": "Supply Drop", "color": Color(0.35, 0.8, 1.0), "duration": 300.0,
		"goal": "Defend the Kettle's heatcore pod while its cold-lock thaws",
	},
	"bounty": {
		"title": "Bounty: Raider Captain", "color": Color(1.0, 0.6, 0.2), "duration": 300.0,
		"goal": "Take down the captain",
	},
	"relay": {
		"title": "Hold the Relay", "color": Color(0.55, 1.0, 0.45), "duration": 240.0,
		"goal": "Stand by the old Veil relay mast to charge it",
	},
	"sled": {
		"title": "Downed Sled", "color": Color(0.55, 0.85, 1.0), "duration": 180.0,
		"goal": "Recover the 5 crates scattered in the deep snow before it buries them",
	},
	"raider_drop": {
		"title": "Raider Drop", "color": Color(1.0, 0.35, 0.3), "duration": 240.0,
		"goal": "Destroy the drop beacon before more raiders land",
	},
	"siege": {
		"title": "Camp Siege", "color": Color(1.0, 0.8, 0.35), "duration": 300.0,
		"goal": "Keep the settlers' heater running through the attack",
	},
	"anomaly": {
		"title": "Whiteout Anomaly", "color": Color(0.72, 0.9, 1.0), "duration": 300.0,
		"goal": "Break the orbiting ice shards, then shatter the core. Brace for gusts",
	},
	"boss": {
		"title": "The Rimewyrm", "color": Color(0.45, 0.85, 1.0), "duration": 600.0,
		"goal": "Bring it down before it slips back under. Step out of the frost rings; jump its tail slams",
	},
	"reactor": {
		"title": "The Sunk Reactor", "color": Color(1.0, 0.6, 0.3), "duration": 1200.0,
		"goal": "Keep the heater running",
	},
	"drill": {
		"title": "Drill Rig", "color": Color(1.0, 0.62, 0.25), "duration": 450.0,
		"goal": "Stay close and keep raiders and wolves off the drill until it fills",
	},
}
## Kinds the director starts on its own.
const RANDOM_KINDS := ["supply_drop", "bounty", "relay", "sled", "raider_drop", "siege", "anomaly"]
const UNLOCK_TIME := 75.0            # supply drop: seconds with a player nearby
const RELAY_RADIUS := 10.0
const RELAY_TIME := 70.0             # relay: seconds for one player to charge it fully
const SLED_CRATES := 5
const SLED_RADIUS := 40.0            # deep snow around the sled
const SLED_SLOW := 0.7
const SIEGE_HOLD := 150.0            # siege: seconds with defenders near
const SIEGE_HP := 900.0
const BEACON_SPAWN := 11.0           # raider drop: seconds between landings
const SHARD_COUNT := 5
const GUST_EVERY := 9.0
const GUST_RADIUS := 20.0
const GUST_FORCE := 13.0
## Drill rigs: fill time (s with someone near), hit points, seconds between waves, extra
## attackers per wave, heatcore per share, and the yield multiplier for cash/parts.
const DRILL := {
	"small": {"fill": 150.0, "hp": 600.0, "wave": 22.0, "extra": 0, "heatcore": 2, "mult": 1.0},
	"large": {"fill": 180.0, "hp": 1100.0, "wave": 15.0, "extra": 2, "heatcore": 4, "mult": 2.0},
}
const DRILL_MAX := 4                 # drill rigs in the world at once
const DRILL_SPACING := 40.0          # from other drills and events
const DRILL_TIME_MULT := 3.0         # time limit = fill * this
## World boss: the Rimewyrm surfaces in the deepest lake on a schedule.
const BOSS_FIRST := 900.0            # seconds after the host starts
const BOSS_EVERY := 2700.0           # then every 45 minutes
const BOSS_WARN := 90.0
const BOSS_RANGE := 110.0            # participation / attack range
const BOSS_SHARE := 0.4              # each extra fighter adds 40% effective health
const BREATH_EVERY := 7.0
const BREATH_RADIUS := 6.0
const BREATH_DELAY := 1.4
const SLAM_EVERY := 16.0
const SLAM_RADIUS := 30.0
const SLAM_DELAY := 1.8
const DIVE_TIME := 22.0

## id -> {id, kind, pos, level, ends_at, progress, site, [hp, max_hp, owner, size]}.
## The host adds runtime fields.
var events := {}
## Speeds events up (scripted tests only).
var time_scale := 1.0

var world: Node
var _next_id := 1
var _next_event_at := 0.0
var _tick := 0.0
var _drill_pending := 0.0
var _forced: Array[String] = []
var _rng := RandomNumberGenerator.new()
var _next_boss_at := 0.0
var _boss_warned := false
var _lake := {}                      # host: cached {pos, shore} for the boss


func _ready() -> void:
	world = get_parent()
	_rng.randomize()
	_next_event_at = _now() + FIRST_DELAY
	_next_boss_at = _now() + BOSS_FIRST
	# Testing: `--server-events=anomaly,siege` runs these kinds first, one after another,
	# 25 s after start and 15 s apart (host only; ignored if a kind is unknown).
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--server-events="):
			for k in a.trim_prefix("--server-events=").split(",", false):
				if k in RANDOM_KINDS or k == "boss":
					_forced.append(k)
	if not _forced.is_empty():
		_next_event_at = _now() + 25.0
		print("[EVENT] forced kinds: %s" % [_forced])
	Net.expose([_rpc_start, _rpc_progress, _rpc_end, _rpc_fx, _rpc_notice, _rpc_request_drill])


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


# ---------------------------------------------------------------- queries (all clients)
## The event the local player should see in the tracker (closest active one).
func tracked() -> Dictionary:
	var lp: Player = world.local_player
	var best: Dictionary = {}
	var best_d := INF
	for ev in events.values():
		var d: float = lp.global_position.distance_to(ev.pos) if lp else 0.0
		if d < best_d:
			best_d = d
			best = ev
	return best


func remaining(ev: Dictionary) -> float:
	return maxf(0.0, float(ev.ends_at) - _now())


func info(ev: Dictionary) -> Dictionary:
	return KINDS[ev.kind]


## Objective line for the tracker (the instance's goal changes with its phase).
func goal_of(ev: Dictionary) -> String:
	if ev.kind == "reactor" and world.instance:
		return world.instance.goal_text()
	return KINDS[ev.kind].goal


## Title shown in the tracker and on the site ("Drill Rig (Ana's, large)").
func title_of(ev: Dictionary) -> String:
	var t: String = KINDS[ev.kind].title
	if ev.kind == "drill":
		var who := "Your" if int(ev.get("owner", 0)) == Net.my_id() else _owner_name(ev) + "'s"
		t = "%s %s (%s)" % [who, t, ev.get("size", "small")]
	return t


func _owner_name(ev: Dictionary) -> String:
	var p := world.players_root.get_node_or_null("P_%d" % int(ev.get("owner", 0))) as Player
	return p.display_name if p else "someone"


## Extra status for the tracker: structure health, crates found.
func status_text(ev: Dictionary) -> String:
	var out := ""
	if ev.has("max_hp"):
		out += "HP %d%%   " % int(100.0 * float(ev.hp) / maxf(1.0, float(ev.max_hp)))
	if ev.kind == "sled":
		out += "%d/%d crates   " % [roundi(float(ev.progress) * SLED_CRATES), SLED_CRATES]
	return out


func boss_count() -> int:
	var n := 0
	for ev in events.values():
		if ev.kind == "boss":
			n += 1
	return n


func drill_count() -> int:
	var n := 0
	for ev in events.values():
		if ev.kind == "drill":
			n += 1
	return n


# ---------------------------------------------------------------- client side
func _process(delta: float) -> void:
	if not world.world_ready:
		return
	_update_local_env()
	if not Net.is_host():
		return
	_tick += delta
	if _tick < 1.0:
		return
	var dt := _tick
	_tick = 0.0
	if Net.instance != "":
		# Inside an instance: only its own run (and players' drills).
		for ev in events.values().duplicate():
			_host_update(ev, dt)
		return
	_boss_schedule()
	if events.size() - drill_count() - boss_count() < MAX_ACTIVE and _now() >= _next_event_at:
		if _forced.is_empty():
			start_random()
		elif start_random(_forced[0], Vector3.INF, 50.0, 80.0):
			_forced.pop_front()
	for ev in events.values().duplicate():
		_host_update(ev, dt)


## Deep snow around a downed sled slows the local player.
func _update_local_env() -> void:
	var lp: Player = world.local_player
	if lp == null:
		return
	var mult := 1.0
	for ev in events.values():
		if ev.kind == "sled" and lp.global_position.distance_to(ev.pos) < SLED_RADIUS:
			mult = SLED_SLOW
	lp.env_speed_mult = mult


## Local player pressed J (small) or Shift+J (large): ask the host to start a drill rig
## 3 m in front of the camera. The kit is only used once the host accepts.
func request_drill(p: Player, size: String) -> void:
	if _now() < _drill_pending or p.dead:
		return
	var hud = world.hud
	if int(p.inventory.drills.get(size, 0)) <= 0:
		if hud:
			hud.message("No %s drill rig kit (you have %d small, %d large). Ilse sells them; events drop them." % [size, int(p.inventory.drills.small), int(p.inventory.drills.large)], Color(1, 0.7, 0.4))
		GameData.play_ui("empty", -8.0)
		return
	var fwd: Vector3 = -p.cam_yaw.global_basis.z if p.cam_yaw else -p.global_basis.z
	fwd.y = 0.0
	var pos := p.global_position + fwd.normalized() * 3.0
	pos.y = world.builder.ground(pos.x, pos.z)
	var heat: float = world.heat_at(pos)
	if heat < world.DRILL_HEAT:
		if hud:
			hud.message("Too cold to drill here (heat %d%%). Drill rigs need hot ground within ~30 m of a heat vent." % int(heat * 100.0), Color(0.6, 0.8, 1.0))
		GameData.play_ui("empty", -8.0)
		return
	for ev in events.values():
		if ev.kind == "drill" and int(ev.get("owner", 0)) == Net.my_id():
			if hud:
				hud.message("You already have a drill rig running.", Color(1, 0.7, 0.4))
			return
	_drill_pending = _now() + 3.0
	Net.to_host(_rpc_request_drill, [Net.my_id(), pos, size])


# ---------------------------------------------------------------- host loop
## Host: start an event. kind "" picks one at random; `near` overrides the location search.
func start_random(kind := "", near := Vector3.INF, dist_min := 120.0, dist_max := 320.0) -> bool:
	if kind == "boss":
		return start_boss()
	if kind == "":
		kind = RANDOM_KINDS[_rng.randi() % RANDOM_KINDS.size()]
	var anchor := near
	if anchor == Vector3.INF:
		var ps := []
		for p in get_tree().get_nodes_in_group("players"):
			if not p.dead:
				ps.append(p)
		if ps.is_empty():
			_next_event_at = _now() + 20.0
			return false
		anchor = ps[_rng.randi() % ps.size()].global_position
	var pos := _find_spot(anchor, dist_min, dist_max)
	if pos == Vector3.INF:
		_next_event_at = _now() + 20.0
		return false
	var level := _level_at(pos)
	var extra := {}
	if kind == "siege":
		var hp := SIEGE_HP * (1.0 + 0.08 * level)
		extra = {"hp": hp, "max_hp": hp}
	Net.all(_rpc_start, [_next_id, kind, pos, level, float(KINDS[kind].duration), 0.0, extra])
	return true


func _level_at(pos: Vector3) -> int:
	return Zones.level_at(pos)


func _find_spot(anchor: Vector3, dmin: float, dmax: float) -> Vector3:
	var b: TerrainBuilder = world.builder
	for i in 80:
		var a := _rng.randf() * TAU
		var d := _rng.randf_range(dmin, dmax)
		var p := anchor + Vector3(cos(a), 0, sin(a)) * d
		if Vector2(p.x, p.z).length() > Zones.PLAY_RADIUS or not world.builder.site_at(p.x, p.z, 40.0).is_empty():
			continue
		var h := b.ground(p.x, p.z)
		if h < TerrainBuilder.WATER_LEVEL + 2.0 or b.slope_at(p.x, p.z) > 0.3:
			continue
		var clear := true
		for c in world.camps:
			if Vector2(c.pos.x - p.x, c.pos.z - p.z).length() < 55.0:
				clear = false
				break
		for ev in events.values():
			if Vector2(ev.pos.x - p.x, ev.pos.z - p.z).length() < 60.0:
				clear = false
				break
		if clear:
			return Vector3(p.x, h, p.z)
	return Vector3.INF


## Host: a player asks to start a drill rig.
func _rpc_request_drill(peer: int, pos: Vector3, size: String) -> void:
	if not Net.is_host() or not DRILL.has(size):
		return
	var p := world.players_root.get_node_or_null("P_%d" % peer) as Player
	pos.y = world.builder.ground(pos.x, pos.z)
	var why := ""
	if p == null or p.dead or p.global_position.distance_to(pos) > 8.0:
		why = "You need to be next to the spot to set up a drill."
	elif world.heat_at(pos) < world.DRILL_HEAT:
		why = "The ground is too cold for a drill here."
	elif pos.distance_to(Compass.OUTPOST) < 50.0 or Vector2(pos.x, pos.z).length() < 40.0:
		why = "No drilling at Kettle Outpost or the drop zone."
	elif pos.y < TerrainBuilder.WATER_LEVEL + 0.5:
		why = "Not in the water."
	elif drill_count() >= DRILL_MAX:
		why = "Too many drill rigs running in this world right now (%d). Help with one of them." % DRILL_MAX
	else:
		for ev in events.values():
			if ev.kind == "drill" and int(ev.get("owner", 0)) == peer:
				why = "You already have a drill rig running."
			elif ev.pos.distance_to(pos) < DRILL_SPACING:
				why = "Too close to another drill or event."
	if why != "":
		Net.to(peer, _rpc_notice, [why])
		return
	var d: Dictionary = DRILL[size]
	var level := _level_at(pos)
	var hp: float = float(d.hp) * (1.0 + 0.08 * level)
	Net.all(_rpc_start, [_next_id, "drill", pos, level, float(d.fill) * DRILL_TIME_MULT * time_scale, 0.0,
		{"owner": peer, "size": size, "hp": hp, "max_hp": hp}])


func _host_update(ev: Dictionary, dt: float) -> void:
	_ensure_host_fields(ev)
	var near := 0
	var in_relay := 0
	var engaged := 0
	var pr := BOSS_RANGE if ev.kind == "boss" else PARTICIPATE_RANGE
	if ev.kind == "reactor":
		pr = 400.0   # everyone in the instance shares the run
	for p in get_tree().get_nodes_in_group("players"):
		if p.dead:
			continue
		var d: float = p.global_position.distance_to(ev.pos)
		if d < pr:
			ev.participants[p.peer_id] = true
			engaged += 1
		if d < NEAR_RANGE:
			near += 1
		if d < RELAY_RADIUS:
			in_relay += 1
	match ev.kind:
		"supply_drop":
			if near > 0:
				ev.progress = minf(1.0, ev.progress + dt / (UNLOCK_TIME * time_scale))
				_maybe_wave(ev, near, 15.0)
			if ev.progress >= 1.0:
				_host_end(ev, true)
				return
		"relay":
			if in_relay > 0:
				var rate := (0.6 + 0.4 * minf(in_relay, 4)) / (RELAY_TIME * time_scale)
				ev.progress = minf(1.0, ev.progress + dt * rate)
			else:
				ev.progress = maxf(0.0, ev.progress - dt / (200.0 * time_scale))
			if near > 0:
				_maybe_wave(ev, near, 18.0)
			if ev.progress >= 1.0:
				_host_end(ev, true)
				return
		"bounty":
			var cap := _enemy(ev.captain)
			if cap == null:
				_host_end(ev, true)
				return
			ev.progress = 1.0 - cap.health / cap.max_health
		"drill", "siege":
			_assign_siege(ev)
			if ev.hp <= 0.0:
				Net.all(_rpc_fx, [ev.id, "boom", ev.pos])
				_host_end(ev, false)
				return
			var hold: float = float(DRILL[ev.size].fill) if ev.kind == "drill" else SIEGE_HOLD
			if near > 0:
				ev.progress = minf(1.0, ev.progress + dt / (hold * time_scale))
				if ev.kind == "drill":
					_maybe_wave(ev, near, float(DRILL[ev.size].wave), true, int(DRILL[ev.size].extra))
				else:
					_maybe_wave(ev, near, 14.0, ev.progress > 0.3, 1)
			if ev.progress >= 1.0:
				_host_end(ev, true)
				return
		"sled":
			ev.progress = 1.0 - float(_crates(ev).size()) / SLED_CRATES
			if near > 0:
				_maybe_wave(ev, near, 22.0, true)
			if ev.progress >= 1.0:
				_host_end(ev, true)
				return
		"raider_drop":
			var beacon := _enemy(ev.captain)
			if beacon == null:
				_host_end(ev, true)
				return
			ev.progress = 1.0 - beacon.health / beacon.max_health
			if engaged > 0 and _now() >= ev.next_wave:
				ev.next_wave = _now() + BEACON_SPAWN * time_scale
				_beacon_landing(ev, beacon)
		"anomaly":
			var core := _enemy(ev.captain)
			if core == null:
				_host_end(ev, true)
				return
			var shards_left := core.guarding_shards()
			ev.progress = 0.5 * (1.0 - float(shards_left) / SHARD_COUNT) + 0.5 * (1.0 - core.health / core.max_health)
			if engaged > 0 and _now() >= ev.next_gust:
				ev.next_gust = _now() + GUST_EVERY * time_scale
				Net.all(_rpc_fx, [ev.id, "gust", ev.pos])
			if near > 0:
				_maybe_wave(ev, near, 30.0, true, -1, true)
		"boss":
			if not _boss_update(ev, engaged):
				return
		"reactor":
			if world.instance == null or not world.instance.host_update(ev, dt, near):
				return
	if remaining(ev) <= 0.0:
		_host_end(ev, false)
		return
	Net.others(_rpc_progress, [ev.id, ev.progress, remaining(ev), float(ev.get("hp", -1.0))])


## Host-only state, created lazily so a new host can pick up a running event.
func _ensure_host_fields(ev: Dictionary) -> void:
	if ev.has("participants"):
		return
	ev.participants = {}
	ev.next_wave = _now() + 4.0 * time_scale
	ev.next_gust = _now() + 6.0 * time_scale
	ev.wave_n = 0
	ev.captain = 0
	# Existing boss/structure (host migration) or spawn fresh ones.
	ev.next_breath = _now() + 5.0
	ev.next_slam = _now() + 12.0
	ev.dives = int(ev.get("dives", 0))
	ev.submerged = false
	var boss_kind: String = {"bounty": "raider", "raider_drop": "beacon", "anomaly": "anomaly_core", "boss": "rimewyrm"}.get(ev.kind, "")
	if boss_kind == "":
		if ev.kind == "sled" and float(ev.progress) <= 0.0 and _crates(ev).is_empty():
			for i in SLED_CRATES:
				world._host_spawn_loot(_around(ev.pos, 8.0, 28.0), {"kind": "crate", "event": ev.id})
		return
	for e in _event_enemies(ev):
		if e.kind == boss_kind and (e.elite or boss_kind != "raider"):
			ev.captain = e.enemy_id
	if ev.captain != 0:
		return
	match ev.kind:
		"bounty":
			var cap: Enemy = world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level + 2, ev.pos, _around(ev.pos, 2.0, 4.0), true)
			if cap:
				ev.captain = cap.enemy_id
			for i in 3:
				world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level, ev.pos, _around(ev.pos, 4.0, 9.0))
		"raider_drop":
			var b: Enemy = world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level, ev.pos, ev.pos, false, "beacon")
			if b:
				ev.captain = b.enemy_id
			for i in 2:
				world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level, ev.pos, _around(ev.pos, 5.0, 10.0))
		"anomaly":
			var core_pos: Vector3 = ev.pos + Vector3(0, 0.6, 0)
			var c: Enemy = world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level + 1, core_pos, core_pos, false, "anomaly_core")
			if c:
				ev.captain = c.enemy_id
			for i in SHARD_COUNT:
				world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level, core_pos, core_pos + Vector3(0, 3, 0), false, "ice_shard")
		"boss":
			var w: Enemy = world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level, ev.pos, ev.pos, false, "rimewyrm")
			if w:
				ev.captain = w.enemy_id


## All living enemies and structures that belong to an event.
func _event_enemies(ev: Dictionary) -> Array:
	var out := []
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.camp_id == CAMP_BASE + ev.id and not e.dead:
			out.append(e)
	return out


## Living raiders and wolves of an event (not its structures).
func _attackers(ev: Dictionary) -> Array:
	return _event_enemies(ev).filter(func(e): return not e.is_structure())


func _enemy(id: int) -> Enemy:
	if id == 0:
		return null
	var e := world.enemies_root.get_node_or_null("E_%d" % id) as Enemy
	return e if e and not e.dead else null


func _crates(ev: Dictionary) -> Array:
	var out := []
	for l in get_tree().get_nodes_in_group("loot"):
		if l.data.get("kind", "") == "crate" and int(l.data.get("event", 0)) == int(ev.id):
			out.append(l)
	return out


## Host: attackers of a drill or siege go for the structure (re-applied every update, so
## a new host picks it up).
func _assign_siege(ev: Dictionary) -> void:
	for e in _attackers(ev):
		e.siege_event = ev.id
		e.siege_pos = ev.pos


func _around(center: Vector3, rmin: float, rmax: float) -> Vector3:
	var a := _rng.randf() * TAU
	var p := center + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(rmin, rmax)
	p.y = world.builder.ground(p.x, p.z) + 0.3
	return p


## Host: attackers arrive from one side in waves while players are at the event.
## `mixed`: every other wave is ice-wolves. `extra` adds attackers per wave;
## `wolves_only` (whiteout) sends only wolves.
func _maybe_wave(ev: Dictionary, near_players: int, interval: float, mixed := false, extra := 0, wolves_only := false) -> void:
	if _now() < ev.next_wave:
		return
	ev.next_wave = _now() + interval * time_scale
	ev.wave_n = int(ev.get("wave_n", 0)) + 1
	var n := mini(2 + near_players + extra, RAIDER_CAP - _attackers(ev).size())
	if n <= 0:
		return
	var kind := "wolf" if wolves_only or (mixed and ev.wave_n % 2 == 0) else "raider"
	var side := _rng.randf() * TAU
	var siege: bool = ev.kind in ["drill", "siege"]
	for i in n:
		var a := side + _rng.randf_range(-0.5, 0.5)
		var p: Vector3 = ev.pos + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(30.0, 40.0)
		p.y = world.builder.ground(p.x, p.z) + 0.3
		var e: Enemy = world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level, ev.pos, p, false, kind)
		if e == null:
			continue
		if siege:
			e.siege_event = ev.id
			e.siege_pos = ev.pos
		else:
			var target := _closest_player(ev.pos)
			if target:
				e.alert(target)


## Host: the drop beacon calls down two more raiders.
func _beacon_landing(ev: Dictionary, beacon: Enemy) -> void:
	var room := RAIDER_CAP - _attackers(ev).size()
	for i in mini(2, room):
		var p := _around(beacon.global_position, 5.0, 11.0)
		Net.all(_rpc_fx, [ev.id, "drop", p])
		var e: Enemy = world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level, ev.pos, p)
		var target := _closest_player(ev.pos)
		if e and target:
			e.alert(target)


func _closest_player(pos: Vector3) -> Player:
	var best: Player = null
	var bd := INF
	for p in get_tree().get_nodes_in_group("players"):
		var d: float = p.global_position.distance_to(pos)
		if not p.dead and d < bd:
			bd = d
			best = p
	return best


## Host, from Enemy._hit_structure: a raider or wolf damaged a drill rig or heater.
func host_structure_hit(ev_id: int, dmg: float) -> void:
	var ev: Dictionary = events.get(ev_id, {})
	if ev.is_empty() or not ev.has("hp"):
		return
	ev.hp = maxf(0.0, float(ev.hp) - dmg)


## Host, from World._rpc_request_pickup: someone picked up a sled crate.
func host_crate_found(ev_id: int, peer: int) -> void:
	var ev: Dictionary = events.get(ev_id, {})
	if ev.is_empty():
		return
	_ensure_host_fields(ev)
	ev.participants[peer] = true


## Host, from World.on_enemy_killed for enemies that belong to an event.
func host_on_enemy_killed(enemy: Enemy, _attacker: Player) -> void:
	var ev: Dictionary = events.get(enemy.camp_id - CAMP_BASE, {})
	if ev.is_empty():
		return
	_ensure_host_fields(ev)
	if enemy.enemy_id == ev.captain and ev.kind in ["bounty", "raider_drop", "anomaly", "boss"]:
		_host_end(ev, true)
	elif enemy.kind == "siphon":
		var left := 0
		for e in _event_enemies(ev):
			if e.kind == "siphon" and e != enemy:
				left += 1
		Net.all(world._rpc_feed, ["A siphon breaks. %s" % ("%d left." % left if left > 0 else "The heater is safe!")])
	elif enemy.kind == "ice_shard":
		var core := _enemy(ev.captain)
		var left := core.guarding_shards() if core else 0
		Net.all(world._rpc_feed, ["An ice shard shatters. %s" % ("%d left." % left if left > 0 else "The core is exposed!")])


func _host_end(ev: Dictionary, success: bool) -> void:
	if not events.has(ev.id):
		return
	_ensure_host_fields(ev)
	if success:
		var lvl: int = ev.level
		var drop_at: Vector3 = ev.pos + Vector3(0, 0, 2.0)
		var boss := world.enemies_root.get_node_or_null("E_%d" % ev.captain) as Enemy
		if boss and ev.kind == "bounty":
			drop_at = boss.global_position
		if ev.kind == "boss":
			drop_at = ev.get("shore", drop_at)
		if ev.kind == "drill":
			_drill_yield(ev, drop_at)
		elif ev.kind == "reactor":
			if world.instance:
				world.instance.rewards(ev)
		else:
			_event_rewards(ev, drop_at)
	Net.all(_rpc_end, [ev.id, success])
	# Leftover enemies retreat (vanish) a little later; sled crates are buried at once.
	var leftovers := _event_enemies(ev)
	for c in _crates(ev):
		Net.all(world._rpc_loot_taken, [String(c.name), -1])
	get_tree().create_timer(20.0).timeout.connect(func():
		for e in leftovers:
			if is_instance_valid(e) and not e.dead:
				Net.all(e._net_die, []))
	if ev.kind == "boss":
		_next_boss_at = _now() + BOSS_EVERY
		_boss_warned = false
	elif ev.kind == "reactor":
		if world.instance:
			world.instance.on_end(success)
	elif ev.kind != "drill":
		_next_event_at = _now() + (15.0 if not _forced.is_empty() else _rng.randf_range(GAP_MIN, GAP_MAX) * time_scale)


## Host: shared loot for a finished world event (one share per participant, min 2).
func _event_rewards(ev: Dictionary, drop_at: Vector3) -> void:
	var lvl: int = ev.level
	if ev.kind == "boss":
		_boss_rewards(ev, drop_at)
		return
	var count := clampi(ev.participants.size(), 2, 5)
	for i in count:
		var min_r := 3 if (ev.kind in ["bounty", "anomaly"] and i == 0) else 2
		world._host_spawn_loot(drop_at, {"kind": "weapon", "weapon": GameData.roll_weapon(_rng, lvl + 1, min_r)})
	for i in maxi(1, count - 1):
		world._host_spawn_loot(drop_at, {"kind": "gear", "item": Gear.roll_gear(_rng, lvl + 1, 2)})
	world._host_spawn_loot(drop_at, {"kind": "cash", "amount": 30 * lvl})
	world._host_spawn_loot(drop_at, {"kind": "health", "amount": 60})
	for i in count:   # one heatcore cache per participant
		world._host_spawn_loot(drop_at, {"kind": "heatcore", "amount": 2 if ev.kind == "supply_drop" else 1})
	match ev.kind:
		"sled":
			for i in count:
				world._host_spawn_loot(drop_at, {"kind": "parts", "amount": 10 + 5 * lvl})
			world._host_spawn_loot(drop_at, {"kind": "drill", "size": "small"})
		"anomaly":
			for i in count:
				world._host_spawn_loot(drop_at, {"kind": "shard", "key": Shards.roll(_rng, 1 + lvl / 5)})
		"siege", "supply_drop":
			world._host_spawn_loot(drop_at, {"kind": "drill", "size": "large" if _rng.randf() < 0.25 else "small"})
	_grant_xp(ev, 120 + 35 * lvl, 25 * lvl)


## Host: a full drill rig pays everyone who helped: heatcore, cash, parts and shards.
func _drill_yield(ev: Dictionary, drop_at: Vector3) -> void:
	var lvl: int = ev.level
	var d: Dictionary = DRILL[ev.size]
	var m: float = d.mult
	var count := clampi(ev.participants.size(), 1, 5)
	for i in count:
		world._host_spawn_loot(drop_at, {"kind": "heatcore", "amount": int(d.heatcore)})
		world._host_spawn_loot(drop_at, {"kind": "cash", "amount": int(20 * lvl * m)})
		world._host_spawn_loot(drop_at, {"kind": "parts", "amount": int((8 + 3 * lvl) * m)})
		if ev.size == "large" or _rng.randf() < 0.4:
			world._host_spawn_loot(drop_at, {"kind": "shard", "key": Shards.roll(_rng, 1 + lvl / 6 + (1 if ev.size == "large" else 0))})
	if ev.size == "large":
		world._host_spawn_loot(drop_at, {"kind": "gear", "item": Gear.roll_gear(_rng, lvl + 1, 2)})
	_grant_xp(ev, int((60 + 20 * lvl) * (1.6 if ev.size == "large" else 1.0)), 0)


func _grant_xp(ev: Dictionary, xp: int, cash: int) -> void:
	for peer in ev.participants:
		var p := world.players_root.get_node_or_null("P_%d" % peer) as Player
		if p:
			Net.to(peer, p.grant_xp, [xp, cash, false])


# ---------------------------------------------------------------- world boss (host)
## Host: warn a minute and a half ahead, then raise the Rimewyrm.
func _boss_schedule() -> void:
	if boss_count() > 0:
		return
	var left := _next_boss_at - _now()
	if left <= BOSS_WARN and not _boss_warned:
		_boss_warned = true
		var lake := _boss_lake()
		if not lake.is_empty():
			Net.all(_rpc_notice, ["The lake ice is groaning near (%d, %d). Something big is waking up..." % [int(lake.pos.x), int(lake.pos.z)]])
	if left <= 0.0:
		if not start_boss():
			_next_boss_at = _now() + 120.0


func start_boss() -> bool:
	var lake := _boss_lake()
	if lake.is_empty():
		print("[BOSS] no lake deep enough; skipped")
		return false
	var pos: Vector3 = lake.pos
	var level := _level_at(pos) + 3
	print("[BOSS] rising at %s level %d shore %s" % [pos, level, lake.shore])
	Net.all(_rpc_start, [_next_id, "boss", pos, level, float(KINDS.boss.duration) * time_scale, 0.0, {"shore": lake.shore}])
	return true


## The deepest water 150-760 m out that has dry land 12-30 m away (for the fight's shore).
func _boss_lake() -> Dictionary:
	if not _lake.is_empty():
		return _lake
	var b: TerrainBuilder = world.builder
	var best_depth := 0.0
	for r in range(150, 761, 14):
		var steps := int(TAU * r / 14.0)
		for k in steps:
			var a := TAU * k / steps
			var x := cos(a) * r
			var z := sin(a) * r
			var depth := TerrainBuilder.WATER_LEVEL - b.ground(x, z)
			if depth < 2.0 or depth <= best_depth:
				continue
			if Vector2(x - Compass.OUTPOST.x, z - Compass.OUTPOST.z).length() < 120.0:
				continue
			var shore := _shore_near(x, z)
			if shore == Vector3.INF:
				continue
			best_depth = depth
			_lake = {"pos": Vector3(x, TerrainBuilder.WATER_LEVEL - 1.0, z), "shore": shore}
	return _lake


func _shore_near(x: float, z: float) -> Vector3:
	var b: TerrainBuilder = world.builder
	for d in range(12, 31, 3):
		for k in 16:
			var a := TAU * k / 16.0
			var sx := x + cos(a) * d
			var sz := z + sin(a) * d
			var h := b.ground(sx, sz)
			if h > TerrainBuilder.WATER_LEVEL + 0.6 and b.slope_at(sx, sz) < 0.35:
				return Vector3(sx, h, sz)
	return Vector3.INF


## Host: each extra fighter near the boss adds BOSS_SHARE of effective health.
func boss_damage_mult(boss: Enemy) -> float:
	var n := 0
	for p in get_tree().get_nodes_in_group("players"):
		if not p.dead and p.global_position.distance_to(boss.global_position) < BOSS_RANGE:
			n += 1
	return 1.0 / (1.0 + BOSS_SHARE * maxi(0, n - 1))


## Host, per tick. Returns false if the event ended.
func _boss_update(ev: Dictionary, engaged: int) -> bool:
	var wyrm := _enemy(ev.captain)
	if wyrm == null:
		_host_end(ev, true)
		return false
	ev.progress = 1.0 - wyrm.health / wyrm.max_health
	var now := _now()
	if ev.submerged:
		# Back up once its adds are dealt with (after a short minimum) or when the time runs out.
		if now >= ev.rise_at or (_attackers(ev).is_empty() and now >= ev.rise_at - DIVE_TIME * 0.6):
			ev.submerged = false
			ev.next_breath = now + 3.0
			ev.next_slam = now + 8.0
			Net.all(_rpc_fx, [ev.id, "rise", ev.pos])
		return true
	var frac := wyrm.health / wyrm.max_health
	if (ev.dives == 0 and frac < 0.66) or (ev.dives == 1 and frac < 0.33):
		ev.dives += 1
		ev.submerged = true
		ev.rise_at = now + DIVE_TIME * time_scale
		Net.all(_rpc_fx, [ev.id, "dive", ev.pos])
		_boss_adds(ev, engaged)
		return true
	if engaged <= 0:
		return true
	if now >= ev.next_breath:
		ev.next_breath = now + BREATH_EVERY * time_scale
		var targets := []
		for p in get_tree().get_nodes_in_group("players"):
			if not p.dead and p.global_position.distance_to(ev.pos) < BOSS_RANGE:
				targets.append(p)
		if not targets.is_empty():
			var t: Player = targets[_rng.randi() % targets.size()]
			Net.all(_rpc_fx, [ev.id, "breath", t.global_position])
	if now >= ev.next_slam:
		ev.next_slam = now + SLAM_EVERY * time_scale
		Net.all(_rpc_fx, [ev.id, "slam", ev.pos])
	return true


## Host: while it's under, wolves (and later raiders) come at the shore.
func _boss_adds(ev: Dictionary, engaged: int) -> void:
	var shore: Vector3 = ev.get("shore", ev.pos)
	var n := mini(3 + engaged, RAIDER_CAP + 4)
	for i in n:
		var p := Vector3.INF
		for tries in 12:
			var c := _around(shore, 8.0, 22.0)
			if c.y > TerrainBuilder.WATER_LEVEL + 0.8:
				p = c
				break
		if p == Vector3.INF:
			continue
		var kind := "wolf" if ev.dives == 1 or i % 2 == 0 else "raider"
		var e: Enemy = world.host_spawn_enemy(CAMP_BASE + ev.id, ev.level - 1, shore, p, i == 0, kind)
		var target := _closest_player(shore)
		if e and target:
			e.alert(target)
	Net.all(world._rpc_feed, ["The Rimewyrm dives! Its pack comes up the shore."])


## Host: a share for everyone who fought (max 20): a Rare+ weapon and gear piece each,
## heatcore and shards, a catalyst and the odd Legendary.
func _boss_rewards(ev: Dictionary, drop_at: Vector3) -> void:
	var lvl: int = ev.level
	var count := clampi(ev.participants.size(), 1, 20)
	for i in count:
		var min_r := 4 if _rng.randf() < 0.2 else 3
		world._host_spawn_loot(drop_at, {"kind": "weapon", "weapon": GameData.roll_weapon(_rng, lvl + 2, min_r)})
		world._host_spawn_loot(drop_at, {"kind": "gear", "item": Gear.roll_gear(_rng, lvl + 2, 3)})
		world._host_spawn_loot(drop_at, {"kind": "heatcore", "amount": 3})
		world._host_spawn_loot(drop_at, {"kind": "shard", "key": Shards.roll(_rng, 2 + lvl / 5)})
		world._host_spawn_loot(drop_at, {"kind": "cash", "amount": 60 * lvl})
	world._host_spawn_loot(drop_at, {"kind": "drill", "size": "large"})
	_grant_xp(ev, 400 + 80 * lvl, 50 * lvl)


# ---------------------------------------------------------------- network (all clients)
func _rpc_start(id: int, kind: String, pos: Vector3, level: int, time_left: float, progress: float, extra: Dictionary = {}) -> void:
	if events.has(id) or not KINDS.has(kind):
		return
	_next_id = maxi(_next_id, id + 1)
	var ev := {"id": id, "kind": kind, "pos": pos, "level": level,
		"ends_at": _now() + time_left, "progress": progress}
	for k in ["hp", "max_hp"]:
		if extra.has(k):
			ev[k] = float(extra[k])
	if extra.has("shore"):
		ev.shore = extra.shore
	if extra.has("owner"):
		ev.owner = int(extra.owner)
		ev.size = str(extra.get("size", "small"))
	var site := EventSite.new()
	site.name = "EventSite_%d" % id
	site.kind = kind
	site.ev_id = id
	site.director = self
	site.title = KINDS[kind].title
	site.tint = KINDS[kind].color
	site.relay_radius = SLED_RADIUS if kind == "sled" else RELAY_RADIUS
	world.add_child(site)
	site.global_position = pos
	ev.site = site
	events[id] = ev
	print("[EVENT] start id=%d kind=%s level=%d pos=%s%s" % [id, kind, level, pos, " owner=%d size=%s" % [ev.owner, ev.size] if kind == "drill" else ""])
	var lp: Player = world.local_player
	# The owner's kit is used up when the drill actually starts (not on a late-join replay).
	if kind == "drill" and lp and ev.owner == Net.my_id() and not extra.get("snap", false):
		lp.inventory.take_drill(ev.size)
		lp.inventory.save()
		_drill_pending = 0.0
	if world.hud:
		var d: float = lp.global_position.distance_to(pos) if lp else 0.0
		if kind == "drill":
			if ev.owner == Net.my_id():
				world.hud.message("Drill rig set up (Lv %d). Stay within %d m and keep raiders and wolves off it until it fills." % [level, int(NEAR_RANGE)], KINDS[kind].color)
			elif d < 400.0:
				world.hud.message("%s started a drill rig %d m away. Help guard it for a share of the yield." % [_owner_name(ev), int(d)], KINDS[kind].color)
		else:
			world.hud.message("EVENT: %s (Lv %d) %d m away. %s." % [KINDS[kind].title, level, int(d), KINDS[kind].goal], KINDS[kind].color)
	GameData.play_ui("Jingles & Stingers/Level Up.wav", -14.0)


func _rpc_progress(id: int, progress: float, time_left: float, hp := -1.0) -> void:
	var ev: Dictionary = events.get(id, {})
	if ev.is_empty():
		return
	ev.progress = progress
	ev.ends_at = _now() + time_left
	if hp >= 0.0 and ev.has("hp"):
		if hp < float(ev.hp) and is_instance_valid(ev.site):
			ev.site.took_hit()
		ev.hp = hp


func _rpc_end(id: int, success: bool) -> void:
	var ev: Dictionary = events.get(id, {})
	if ev.is_empty():
		return
	events.erase(id)
	print("[EVENT] end id=%d kind=%s success=%s" % [id, ev.kind, success])
	if is_instance_valid(ev.site):
		ev.site.finish(success)
	var lp: Player = world.local_player
	var here: bool = lp != null and lp.global_position.distance_to(ev.pos) < (BOSS_RANGE if ev.kind == "boss" else PARTICIPATE_RANGE)
	if ev.kind == "reactor":
		return   # Instance._rpc_phase tells the party and counts the bounty
	if world.hud and (ev.kind != "drill" or here or int(ev.get("owner", 0)) == Net.my_id()):
		var t := title_of(ev)
		if success and here:
			SteamService.unlock("RIMEWYRM" if ev.kind == "boss" else "FIRST_EVENT")
		if success:
			world.hud.message("%s: %s. Rewards dropped at the site." % ["DRILL FULL" if ev.kind == "drill" else "EVENT COMPLETE", t], Color(0.5, 1.0, 0.5))
		elif ev.kind in ["drill", "siege"] and float(ev.get("hp", 1.0)) <= 0.0:
			world.hud.message("%s was destroyed." % t, Color(1.0, 0.5, 0.4))
		else:
			world.hud.message("Event failed: %s." % t, Color(1.0, 0.5, 0.4))
	if success and here:
		GameData.play_ui("Jingles & Stingers/Level Up.wav", -4.0)
		lp.contract_progress({"drill": "drill", "boss": "boss"}.get(ev.kind, "event"))


## All clients: one-off effects. "gust": whiteout blast (knocks back and chills the local
## player if close); "drop": a raider lands; "boom": a structure blows apart.
func _rpc_fx(id: int, what: String, pos: Vector3) -> void:
	var ev: Dictionary = events.get(id, {})
	match what:
		"gust":
			FX.flash(world, pos + Vector3(0, 2, 0), Color(0.8, 0.92, 1.0), 10.0)
			GameData.play_3d("Hollywood/Deathpunch.wav", pos, -2.0, 0.5)
			var lp: Player = world.local_player
			if lp and not lp.dead and lp.global_position.distance_to(pos) < GUST_RADIUS:
				lp.knockback(pos, GUST_FORCE)
				print("[EVENT] gust hit the local player")
				lp.take_damage(4.0 + 1.5 * int(ev.get("level", 1)), pos, "frost")
				if world.hud:
					world.hud.flash_white(0.35)
		"drop":
			FX.flash(world, pos + Vector3(0, 1, 0), Color(1.0, 0.4, 0.3), 5.0)
			GameData.play_3d("Hollywood/Deathpunch.wav", pos, -6.0, 0.9)
		"boom":
			FX.flash(world, pos + Vector3(0, 2, 0), Color(1.0, 0.5, 0.2), 12.0)
			GameData.play_3d("Hollywood/Deathpunch.wav", pos, 2.0, 0.6)
		"breath", "slam":
			_boss_attack(ev, what, pos)
		"dive", "rise":
			for e in get_tree().get_nodes_in_group("enemies"):
				if e.kind == "rimewyrm" and e.camp_id == CAMP_BASE + id:
					e.set_submerged(what == "dive")
			FX.flash(world, pos + Vector3(0, 3, 0), Color(0.6, 0.85, 1.0), 8.0)
			GameData.play_3d("Hollywood/Deathpunch.wav", pos, 4.0, 0.35)
			print("[BOSS] %s" % what)
			if world.hud and world.local_player and world.local_player.global_position.distance_to(pos) < BOSS_RANGE:
				world.hud.message("The Rimewyrm %s" % ("dives under the ice! Hold the shore." if what == "dive" else "breaks the surface again!"), KINDS.boss.color)


## All clients: a telegraphed boss attack. A ring marks where it lands; only the local
## player's own hit is checked here (like gusts), so nothing extra is sent.
func _boss_attack(ev: Dictionary, what: String, pos: Vector3) -> void:
	var lvl := int(ev.get("level", 5))
	var lp: Player = world.local_player
	var breath := what == "breath"
	var radius := BREATH_RADIUS if breath else SLAM_RADIUS
	var delay := BREATH_DELAY if breath else SLAM_DELAY
	var ground := pos
	ground.y = maxf(world.builder.ground(pos.x, pos.z), TerrainBuilder.WATER_LEVEL) + 0.15 if world.builder else pos.y
	var ring := _ring(ground, radius, Color(0.55, 0.85, 1.0, 0.45) if breath else Color(1.0, 0.55, 0.3, 0.35))
	if not breath and lp and lp.global_position.distance_to(pos) < radius + 10.0 and world.hud:
		world.hud.message("The Rimewyrm rears back: JUMP!", Color(1.0, 0.7, 0.4))
	await get_tree().create_timer(delay).timeout
	if is_instance_valid(ring):
		ring.queue_free()
	FX.flash(world, ground + Vector3(0, 1, 0), Color(0.7, 0.9, 1.0) if breath else Color(1.0, 0.75, 0.5), 10.0)
	GameData.play_3d("Hollywood/Deathpunch.wav", ground, 0.0, 0.45 if breath else 0.3)
	if lp == null or lp.dead:
		return
	var flat := Vector2(lp.global_position.x - pos.x, lp.global_position.z - pos.z).length()
	if flat > radius:
		return
	if breath:
		print("[BOSS] breath hit the local player")
		lp.take_damage(16.0 + 3.0 * lvl, pos + Vector3(0, 6, 0), "frost")
	elif lp.is_on_floor() and lp.vehicle == null:
		print("[BOSS] slam hit the local player")
		lp.knockback(pos, 15.0)
		lp.take_damage(22.0 + 4.0 * lvl, pos, "kinetic")
		if world.hud:
			world.hud.flash_white(0.3)
	else:
		print("[BOSS] slam dodged in the air")


func _ring(pos: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.08
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = color
	m.no_depth_test = false
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)
	mi.global_position = pos
	return mi


## Host -> one client: why a drill request was refused.
func _rpc_notice(text: String) -> void:
	_drill_pending = 0.0
	if world.hud:
		world.hud.message(text, Color(1, 0.7, 0.4))
	print("[EVENT] notice: %s" % text)


# ---------------------------------------------------------------- late join
func snapshot() -> Array:
	var out := []
	for ev in events.values():
		var extra := {"snap": true}
		for k in ["hp", "max_hp", "owner", "size", "shore"]:
			if ev.has(k):
				extra[k] = ev[k]
		out.append([ev.id, ev.kind, ev.pos, ev.level, remaining(ev), ev.progress, extra])
	return out


func load_snapshot(list: Array) -> void:
	for e in list:
		_rpc_start(e[0], e[1], e[2], e[3], e[4], e[5], e[6] if e.size() > 6 else {})
