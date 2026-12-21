@icon("res://addons/at-icons/node3d/atom.svg")
class_name Instance
extends Node
## The Sunk Reactor: a five-player run inside an old Veil pump station that sank into the
## permafrost. Light the heater and hold it, break the three siphons bleeding it dry, then
## hold the extraction pad until the lift comes. Runs as a "reactor" world event, so the
## event framework handles heater health, siege targeting, the HUD tracker and rewards;
## this node builds the arena and drives the phases (host), and sends everyone home.
##
## Node path must stay /root/World/Instance (remote calls are resolved by path).

const PARTY_MAX := 5
const LOBBY_TIME := 20.0
const LOBBY_TIME_SOLO := 4.0
const HEATER_HOLD := 75.0
const SIPHON_DRAIN := 3.0          # heater HP per second per living siphon
const EXTRACT_HOLD := 20.0
const PAD_RADIUS := 4.5
const RUN_LIMIT := 1200.0
const RETURN_DELAY := 30.0
const HEATER_HP := 1400.0
const ARENA_R := 36.0
const GATE_ANGLES := [0.0, TAU / 3.0, 2.0 * TAU / 3.0]
const GOALS := {
	"lobby": "Gather by the heater. The run starts shortly",
	"heater": "Light the heater and keep it running while the station wakes up",
	"siphons": "Break the three siphons draining the heater",
	"extract": "Take down the Warden and hold the lift pad until it rises",
	"done": "Run complete. The lift takes you home shortly",
	"failed": "The heater went cold. The lift takes you home shortly",
}

var world: Node
var center := Vector3.ZERO
var heater_pos := Vector3.ZERO
var pad := Vector3.ZERO
var spawn := Vector3.ZERO
var siphon_spots: Array[Vector3] = []
var gate_spots: Array[Vector3] = []
var phase := "lobby"
var ev_id := 0
var level := 8
var _lobby_at := -1.0
var _phase_t := 0.0
var _hold := 0.0
var _next_wave := 0.0
var _warden := 0
var _had_players := false
var _empty_since := -1.0
var _born := 0.0
var _ended_at := -1.0
var _going_home := false
## Speeds the phase timers up (scripted tests only).
var speed := 1.0


func _ready() -> void:
	name = "Instance"
	world = get_parent()
	_born = _now()
	Net.expose([_rpc_phase, _rpc_go_home])
	_find_center()
	_build_arena()
	print("[INSTANCE] reactor at %s, heater %s, pad %s" % [center, heater_pos, pad])


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Started (players can't join any more).
func locked() -> bool:
	return phase != "lobby"


func goal_text() -> String:
	return GOALS.get(phase, "")


# ---------------------------------------------------------------- arena
func _find_center() -> void:
	var b: TerrainBuilder = world.builder
	var rng := RandomNumberGenerator.new()
	rng.seed = Net.world_seed + 4400
	for i in 400:
		var a := rng.randf() * TAU
		var d := rng.randf_range(60.0, 420.0)
		var c := Vector3(cos(a) * d, 0, sin(a) * d)
		var lo := INF
		var hi := -INF
		for k in 12:
			for r in [0.0, 18.0, ARENA_R]:
				var aa := TAU * k / 12.0
				var h := b.ground(c.x + cos(aa) * r, c.z + sin(aa) * r)
				lo = minf(lo, h)
				hi = maxf(hi, h)
		if lo < TerrainBuilder.WATER_LEVEL + 2.0 or hi - lo > 4.0:
			continue
		center = Vector3(c.x, b.ground(c.x, c.z), c.z)
		break
	heater_pos = _on_ground(center + Vector3(0, 0, 7.0))
	pad = _on_ground(center + Vector3(0, 0, -27.0))
	spawn = _on_ground(center + Vector3(4.0, 0, -24.0))
	for k in 3:
		var a: float = GATE_ANGLES[k] + TAU / 6.0
		siphon_spots.append(_on_ground(center + Vector3(cos(a), 0, sin(a)) * 21.0))
		var g: float = GATE_ANGLES[k] + PI * 0.5
		gate_spots.append(_on_ground(center + Vector3(cos(g), 0, sin(g)) * (ARENA_R + 10.0)))


func _on_ground(p: Vector3) -> Vector3:
	p.y = world.builder.ground(p.x, p.z)
	return p


func _build_arena() -> void:
	var root := Node3D.new()
	root.name = "Reactor"
	world.add_child(root)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.3, 0.33, 0.37)
	steel.metallic = 0.5
	var rust := StandardMaterial3D.new()
	rust.albedo_color = Color(0.42, 0.3, 0.22)
	var frost := StandardMaterial3D.new()
	frost.albedo_color = Color(0.8, 0.9, 1.0, 0.8)
	frost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.55, 0.25)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.5, 0.2)
	glow.emission_energy_multiplier = 2.0
	var b: TerrainBuilder = world.builder
	# Perimeter wall with three gates (where the attackers come in).
	var segs := 30
	for i in segs:
		var a := TAU * (i + 0.5) / segs
		var gate := false
		for g in GATE_ANGLES:
			if absf(angle_difference(a, g + PI * 0.5)) < 0.16:
				gate = true
		if gate:
			continue
		var p := center + Vector3(cos(a), 0, sin(a)) * ARENA_R
		p.y = b.ground(p.x, p.z) + 3.2
		world._static_box(root, p, Vector3(7.8, 7.0, 1.2), steel if i % 3 else rust, -a + PI * 0.5)
	# The sunken reactor column in the middle, rimed with ice.
	var core_base := Vector3(center.x, center.y, center.z)
	world._static_box(root, core_base + Vector3(0, 6.0, 0), Vector3(6.0, 12.0, 6.0), steel, 0.0)
	for k in 3:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 3.9
		tm.outer_radius = 4.5
		ring.mesh = tm
		ring.material_override = glow if k == 1 else frost
		root.add_child(ring)
		ring.global_position = core_base + Vector3(0, 2.5 + k * 3.5, 0)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.6, 0.3)
	lamp.light_energy = 3.0
	lamp.omni_range = 30.0
	root.add_child(lamp)
	lamp.global_position = core_base + Vector3(0, 13.0, 0)
	# Lift pad.
	var pm := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = PAD_RADIUS
	cm.bottom_radius = PAD_RADIUS
	cm.height = 0.3
	pm.mesh = cm
	var pad_mat := StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.35, 0.8, 1.0, 0.5)
	pad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pad_mat.emission_enabled = true
	pad_mat.emission = Color(0.35, 0.8, 1.0)
	pm.material_override = pad_mat
	root.add_child(pm)
	pm.global_position = pad + Vector3(0, 0.15, 0)
	var pl := Label3D.new()
	pl.text = "Lift pad"
	pl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pl.font_size = 34
	pl.outline_size = 8
	pl.pixel_size = 0.005
	pl.modulate = Color(0.5, 0.85, 1.0)
	root.add_child(pl)
	pl.global_position = pad + Vector3(0, 3.0, 0)


func spawn_point() -> Vector3:
	return spawn + Vector3(randf_range(-3.0, 3.0), 1.0, randf_range(-3.0, 3.0))


# ---------------------------------------------------------------- host
func _process(delta: float) -> void:
	if not world.world_ready or not Net.is_host():
		return
	var players := get_tree().get_nodes_in_group("players")
	if not players.is_empty():
		_had_players = true
		_empty_since = -1.0
	elif _had_players and _empty_since < 0.0:
		_empty_since = _now()
	if Net.is_server:
		var quit := _now() - _born > 1500.0
		quit = quit or (_empty_since > 0.0 and _now() - _empty_since > 180.0)
		quit = quit or (_ended_at > 0.0 and _now() - _ended_at > RETURN_DELAY + 12.0)
		if quit:
			print("[INSTANCE] shutting down (run over or empty)")
			get_tree().quit()
			set_process(false)
			return
	if phase == "lobby":
		if players.is_empty():
			return
		if _lobby_at < 0.0:
			_lobby_at = _now() + (LOBBY_TIME_SOLO if Net.mode == Net.Mode.OFFLINE else LOBBY_TIME)
			Net.all(world._rpc_feed, ["The run starts in %d seconds. Gather at the heater." % int(_lobby_at - _now())])
		if _now() >= _lobby_at:
			_start_run(players.size())


func _start_run(n: int) -> void:
	var dir: EventDirector = world.events
	ev_id = dir._next_id
	level = 6 + 2 * n
	var hp := HEATER_HP * (1.0 + 0.25 * (n - 1))
	print("[INSTANCE] run start, %d players, level %d" % [n, level])
	Net.all(dir._rpc_start, [ev_id, "reactor", heater_pos, level, RUN_LIMIT, 0.0, {"hp": hp, "max_hp": hp}])
	_set_phase("heater")


func _set_phase(p: String) -> void:
	phase = p
	_phase_t = 0.0
	_hold = 0.0
	_next_wave = _now() + 5.0
	Net.all(_rpc_phase, [p])


## From EventDirector._host_update for the "reactor" event. Returns false if it ended.
func host_update(ev: Dictionary, dt: float, near: int) -> bool:
	var dir: EventDirector = world.events
	if phase == "extract":
		var t := dir._closest_player(pad)
		for e in dir._attackers(ev):
			if e.siege_event != 0:
				e.siege_event = 0
				if t:
					e.alert(t)
	else:
		dir._assign_siege(ev)
	if float(ev.hp) <= 0.0:
		Net.all(dir._rpc_fx, [ev.id, "boom", ev.pos])
		dir._host_end(ev, false)
		return false
	_phase_t += dt * speed
	var alive := _alive_players()
	match phase:
		"heater":
			ev.progress = 0.33 * minf(1.0, _phase_t / HEATER_HOLD)
			_waves(ev, alive, 13.0, 0)
			if _phase_t >= HEATER_HOLD:
				for s in siphon_spots:
					world.host_spawn_enemy(EventDirector.CAMP_BASE + ev.id, level, s, s, false, "siphon")
				_set_phase("siphons")
		"siphons":
			var left := _siphons(ev)
			ev.hp = maxf(0.0, float(ev.hp) - SIPHON_DRAIN * left * dt)
			ev.progress = 0.33 + 0.33 * (1.0 - left / 3.0)
			_waves(ev, alive, 16.0, 0)
			if left == 0 and _phase_t > 2.0:
				var w: Enemy = world.host_spawn_enemy(EventDirector.CAMP_BASE + ev.id, level + 3, pad, gate_spots[0], true)
				if w:
					_warden = w.enemy_id
					var t := dir._closest_player(pad)
					if t:
						w.alert(t)
				Net.all(world._rpc_feed, ["The siphons are down. The Warden is coming for the lift!"])
				_set_phase("extract")
		"extract":
			var on_pad := 0
			for p in get_tree().get_nodes_in_group("players"):
				if not p.dead and Vector2(p.global_position.x - pad.x, p.global_position.z - pad.z).length() < PAD_RADIUS:
					on_pad += 1
			if on_pad > 0:
				_hold = minf(EXTRACT_HOLD, _hold + dt * speed)
			var warden_up := dir._enemy(_warden) != null
			ev.progress = 0.66 + 0.34 * (_hold / EXTRACT_HOLD) * (0.5 if warden_up else 1.0)
			_waves(ev, alive, 12.0, 1)
			if _hold >= EXTRACT_HOLD and not warden_up:
				dir._host_end(ev, true)
				return false
	return true


func _alive_players() -> int:
	var n := 0
	for p in get_tree().get_nodes_in_group("players"):
		if not p.dead:
			n += 1
	return n


func _siphons(ev: Dictionary) -> int:
	var n := 0
	for e in world.events._event_enemies(ev):
		if e.kind == "siphon":
			n += 1
	return n


## Host: raiders and wolves pour in through a gate and go for the heater (or the pad).
func _waves(ev: Dictionary, players: int, interval: float, extra: int) -> void:
	if _now() < _next_wave:
		return
	_next_wave = _now() + interval
	var dir: EventDirector = world.events
	var n := mini(2 + players + extra, EventDirector.RAIDER_CAP + 2 - dir._attackers(ev).size())
	var g: Vector3 = gate_spots[randi() % gate_spots.size()]
	var wolves := randf() < 0.4
	for i in n:
		var p := g + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
		p.y = world.builder.ground(p.x, p.z) + 0.3
		var e: Enemy = world.host_spawn_enemy(EventDirector.CAMP_BASE + ev.id, level, ev.pos, p, false, "wolf" if wolves else "raider")
		if e == null:
			continue
		if phase == "extract":
			var t := dir._closest_player(pad)
			if t:
				e.alert(t)
		else:
			e.siege_event = ev.id
			e.siege_pos = ev.pos


## Host, from EventDirector._host_end: the lift rose. One share per player.
func rewards(ev: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var count := clampi(ev.participants.size(), 1, PARTY_MAX)
	for i in count:
		world._host_spawn_loot(pad, {"kind": "weapon", "weapon": GameData.roll_weapon(rng, level + 2, 4 if rng.randf() < 0.15 else 3)})
		world._host_spawn_loot(pad, {"kind": "gear", "item": Gear.roll_gear(rng, level + 2, 3)})
		world._host_spawn_loot(pad, {"kind": "heatcore", "amount": 4})
		world._host_spawn_loot(pad, {"kind": "shard", "key": Shards.roll(rng, 2 + level / 5)})
		world._host_spawn_loot(pad, {"kind": "parts", "amount": 30 + 4 * level})
	world.events._grant_xp(ev, 500 + 60 * level, 40 * level)


## Host, from EventDirector._host_end.
func on_end(success: bool) -> void:
	_ended_at = _now()
	_set_phase("done" if success else "failed")
	print("[INSTANCE] run %s" % ("complete" if success else "failed"))


# ---------------------------------------------------------------- all clients
func _rpc_phase(p: String) -> void:
	phase = p
	if world.hud:
		world.hud.message("THE SUNK REACTOR: %s." % GOALS.get(p, p), Color(1.0, 0.65, 0.3))
	print("[INSTANCE] phase %s" % p)
	if p == "done" and world.local_player:
		world.local_player.contract_progress("instance")
	if p in ["done", "failed"] and not Net.is_server:
		get_tree().create_timer(RETURN_DELAY).timeout.connect(go_home)


## Host -> everyone (or a client by itself): back to the open world.
func _rpc_go_home() -> void:
	go_home()


func go_home() -> void:
	if _going_home or not is_inside_tree():
		return
	_going_home = true
	var lp: Player = world.local_player
	if lp:
		lp.inventory.save()
		await CloudSave.flush()
	print("[INSTANCE] going home")
	if Net.mode == Net.Mode.DEDICATED:
		var addr := Net.home_address if Net.home_address != "" else Net.server_address
		var port := Net.home_port if Net.home_port > 0 else Net.DEFAULT_PORT
		Net.travel(addr, port)
	else:
		Net.travel_solo("")
