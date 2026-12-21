@icon("res://addons/at-icons/node3d/train.svg")
class_name Transit
extends Node
## Getting around the Greenmelt: shuttle stops, the outpost shuttle, glider pads and the
## vehicle pool. Stops, the shuttle route and vehicles all come from the world seed, so
## every client and the server builds the same ones. The shuttle runs on the shared clock
## (no messages); the host hands out vehicle seats and placed glider pads.
##
## Node path must stay /root/World/Transit (remote calls are resolved by path).

const STOP_NAMES := ["Kettle Outpost", "Thornridge Stop", "Saltmere Stop", "Hollow Pine Stop"]
const SHUTTLE_SPEED := 26.0
const DOCK_TIME := 16.0
const CLIMB_TIME := 8.0
const DESCEND_TIME := 8.0
const CRUISE_CLEARANCE := 38.0
const DECK := Vector3(5.0, 0.3, 9.0)
## How far the Meshy shuttle sits below the deck's collision floor, so its painted deck
## (measured at 1.92 m above the fitted model's base) lines up with the 0.3 m floor players
## stand on. Its thruster pods hang about 1.6 m below the deck.
const SHUTTLE_MODEL_DROP := -1.63
## With the Meshy shuttle, docking sits this much higher so the pods don't vanish into the
## ground; the deck top is then ~1.2 m up, still within a plain jump (~1.38 m).
const SHUTTLE_DOCK_LIFT := 0.8
const PAD_RANGE := 1.5
const PAD_LAUNCH := 27.0
const PAD_LIFETIME := 600.0       # placed pads last ten minutes
const PAD_COOLDOWN := 1.2
const RESET_IDLE := 300.0         # empty vehicles away from home go back after this

## {name, pos (landing centre on the ground), dock_y (deck bottom when docked)}
var stops: Array[Dictionary] = []
## Legs of the shuttle loop: {from, to, t0, move, cruise_y, yaw}
var _legs: Array[Dictionary] = []
var period := 0.0
var shuttle: AnimatableBody3D
var _shuttle_label: Label3D
var vehicles: Array[Vehicle] = []
## Glider pads: id -> {pos, owner, expires (unix s, 0 = permanent), node}
var pads := {}
var world: Node
var _next_pad_id := 1000
var _pad_cd := 0.0
var _pad_pending := 0.0
var _host_tick := 0.0
var _stop_labels: Array[Label3D] = []
var _label_tick := 0.0


func _ready() -> void:
	name = "Transit"
	world = get_parent()
	Net.expose([_rpc_request_seat, _rpc_request_leave, _rpc_seats, _rpc_request_pad, _rpc_pad,
		_rpc_request_snapshot, _rpc_snapshot, _rpc_reset, _rpc_notice])
	Net.peer_left.connect(_on_peer_left)
	_build_stops()
	_build_route()
	_build_shuttle()
	_build_vehicles()
	if not Net.is_host():
		Net.to_host(_rpc_request_snapshot, [Net.my_id()])
	print("[TRANSIT] %d stops, shuttle loop %.0f s, %d vehicles, %d pads" % [stops.size(), period, vehicles.size(), pads.size()])


static func now_unix() -> float:
	return Time.get_unix_time_from_system()


# ---------------------------------------------------------------- stops
func _build_stops() -> void:
	var b: TerrainBuilder = world.builder
	var rng := RandomNumberGenerator.new()
	rng.seed = Net.world_seed + 1300
	# Kettle stop: a flat spot 35-60 m from the outpost.
	var kettle := _flat_spot(rng, Compass.OUTPOST, 35.0, 60.0)
	if kettle != Vector3.INF:
		stops.append({"name": STOP_NAMES[0], "pos": kettle})
	for i in 3:
		var p := Vector3.INF
		for tries in 60:
			var a := TAU * i / 3.0 + rng.randf_range(-0.45, 0.45)
			var d := rng.randf_range(380.0, 640.0)
			p = _flat_spot(rng, Vector3(cos(a) * d, 0, sin(a) * d), 0.0, 40.0)
			if p == Vector3.INF:
				continue
			var ok := true
			for camp in world.camps:
				if Vector2(camp.pos.x - p.x, camp.pos.z - p.z).length() < 70.0:
					ok = false
			if ok:
				break
			p = Vector3.INF
		if p != Vector3.INF:
			stops.append({"name": STOP_NAMES[i + 1], "pos": p})
	for i in stops.size():
		var s: Dictionary = stops[i]
		var top := -INF
		for dx in [-3.0, 0.0, 3.0]:
			for dz in [-5.0, 0.0, 5.0]:
				top = maxf(top, b.ground(s.pos.x + dx, s.pos.z + dz))
		s.dock_y = top + 0.1 + (SHUTTLE_DOCK_LIFT if _meshy_shuttle() else 0.0)
		_build_stop_props(s)
		# Every stop has a permanent glider pad.
		var pad_pos: Vector3 = s.pos + Vector3(9.0, 0, 0)
		pad_pos.y = b.ground(pad_pos.x, pad_pos.z)
		_add_pad(i + 1, pad_pos, 0, 0.0)


## Same answer on every client and the server (same build), so dock heights stay in sync.
func _meshy_shuttle() -> bool:
	return Models.use_meshy and ResourceLoader.exists(Models.MESHY_PATH % ["vehicles", "shuttle"])


func _flat_spot(rng: RandomNumberGenerator, center: Vector3, rmin: float, rmax: float) -> Vector3:
	var b: TerrainBuilder = world.builder
	for i in 120:
		var a := rng.randf() * TAU
		var d := rng.randf_range(rmin, rmax)
		var x := center.x + cos(a) * d
		var z := center.z + sin(a) * d
		var h := b.ground(x, z)
		if h < TerrainBuilder.WATER_LEVEL + 3.0 or b.slope_at(x, z) > 0.22 or Vector2(x, z).length() > Zones.PLAY_RADIUS - 100.0 or not b.site_at(x, z, 30.0).is_empty():
			continue
		if Vector2(x - Compass.OUTPOST.x, z - Compass.OUTPOST.z).length() < 28.0:
			continue
		return Vector3(x, h, z)
	return Vector3.INF


func _build_stop_props(s: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Stop_%s" % str(s.name).replace(" ", "")
	world.add_child(root)
	root.global_position = s.pos
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.45, 0.85, 1.0, 0.25)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 6.5
	rm.bottom_radius = 6.5
	rm.height = 0.3
	rm.cap_top = false
	rm.cap_bottom = false
	ring.mesh = rm
	ring.material_override = m
	ring.position.y = 0.2
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	# The board's lamp-side screen faces +Z in the GLB. Turn it toward the landing
	# ring (+X), and fit by height so its width and depth retain their proportions.
	var board := Models.meshy_fit("world", "stop_board", Vector3(0.0, 4.0, 0.0),
		Basis(Vector3.UP, PI * 0.5))
	if board:
		board.position = Vector3(-8.0, world.builder.ground(s.pos.x - 8.0, s.pos.z) - s.pos.y, 0)
		root.add_child(board)
	else:
		var post_mat := StandardMaterial3D.new()
		post_mat.albedo_color = Color(0.35, 0.3, 0.25)
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.2, 4.0, 0.2)
		post.mesh = pm
		post.material_override = post_mat
		post.position = Vector3(-7.0, 2.0, 0)
		root.add_child(post)
	# The open bench side faces -X in the GLB; turn it toward the landing area.
	# This remains an additional visual, with no replacement collision.
	var shelter := Models.meshy_fit("world", "stop_shelter", Vector3(4.0, 3.0, 2.5),
		Basis(Vector3.UP, PI))
	if shelter:
		shelter.position = Vector3(-12.0, world.builder.ground(s.pos.x - 12.0, s.pos.z - 5.0) - s.pos.y, -5.0)
		root.add_child(shelter)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(0.5, 0.85, 1.0)
	lamp.light_energy = 1.5
	lamp.omni_range = 10.0
	lamp.position = Vector3(-7.0, 4.2, 0)
	root.add_child(lamp)
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 34
	l.outline_size = 8
	l.pixel_size = 0.005
	l.modulate = Color(0.6, 0.9, 1.0)
	l.position = Vector3(-7.0, 5.0, 0)
	if board:
		# On the fitted 4 m board the screen is centred 2.70 m above its base;
		# its front plane is about 0.128 m along +X. Float text just in front.
		l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		l.position = board.position + Vector3(0.15, 2.70, 0.0)
		l.rotation.y = PI * 0.5
		l.pixel_size = 0.0026
		l.outline_size = 4
	l.visibility_range_end = 90.0
	root.add_child(l)
	_stop_labels.append(l)


# ---------------------------------------------------------------- shuttle
func _build_route() -> void:
	var b: TerrainBuilder = world.builder
	var t := 0.0
	var n := stops.size()
	if n < 2:
		return
	for i in n:
		var a: Dictionary = stops[i]
		var c: Dictionary = stops[(i + 1) % n]
		var flat := Vector2(c.pos.x - a.pos.x, c.pos.z - a.pos.z)
		var dist := flat.length()
		var top: float = maxf(a.dock_y, c.dock_y)
		var steps := int(dist / 15.0) + 1
		for k in steps + 1:
			var f := float(k) / steps
			top = maxf(top, b.ground(lerpf(a.pos.x, c.pos.x, f), lerpf(a.pos.z, c.pos.z, f)))
		var move := CLIMB_TIME + dist / SHUTTLE_SPEED + DESCEND_TIME
		_legs.append({"from": i, "to": (i + 1) % n, "t0": t, "move": move, "cruise_y": top + CRUISE_CLEARANCE,
			"yaw": atan2(-flat.x, -flat.y)})
		t += DOCK_TIME + move
	period = t


func _leg_index(t: float) -> int:
	var idx := 0
	for i in _legs.size():
		if t >= _legs[i].t0:
			idx = i
	return idx


## Shuttle at route time `t` (seconds, wraps): [deck-bottom centre, yaw, docked stop index or -1].
func shuttle_at(t: float) -> Array:
	if _legs.is_empty():
		return [Vector3.ZERO, 0.0, -1]
	t = fposmod(t, period)
	var li := _leg_index(t)
	var leg: Dictionary = _legs[li]
	var prev: Dictionary = _legs[(li - 1 + _legs.size()) % _legs.size()]
	var a: Dictionary = stops[leg.from]
	var c: Dictionary = stops[leg.to]
	var lt: float = t - leg.t0
	if lt < DOCK_TIME:
		return [Vector3(a.pos.x, a.dock_y, a.pos.z), prev.yaw, leg.from]
	var tm: float = lt - DOCK_TIME
	var mv: float = leg.move
	var u := smoothstep(0.0, 1.0, tm / mv)
	var pos := Vector3(lerpf(a.pos.x, c.pos.x, u), leg.cruise_y, lerpf(a.pos.z, c.pos.z, u))
	if tm < CLIMB_TIME:
		pos.y = lerpf(a.dock_y, leg.cruise_y, smoothstep(0.0, 1.0, tm / CLIMB_TIME))
	elif tm > mv - DESCEND_TIME:
		pos.y = lerpf(leg.cruise_y, c.dock_y, smoothstep(0.0, 1.0, (tm - (mv - DESCEND_TIME)) / DESCEND_TIME))
	return [pos, lerp_angle(prev.yaw, leg.yaw, smoothstep(0.0, 4.0, tm)), -1]


## Seconds until the shuttle next docks at stop `i` (0 while it is there).
func next_arrival(i: int) -> float:
	var t := fposmod(now_unix(), period)
	for l in _legs:
		if l.from == i:
			if t >= l.t0 and t < l.t0 + DOCK_TIME:
				return 0.0
			return fposmod(l.t0 - t, period)
	return INF


## Name of the stop the shuttle is heading for (or docked at).
func shuttle_bound_for() -> String:
	if _legs.is_empty():
		return ""
	var leg: Dictionary = _legs[_leg_index(fposmod(now_unix(), period))]
	return stops[leg.to].name


func _build_shuttle() -> void:
	if _legs.is_empty():
		return
	shuttle = AnimatableBody3D.new()
	shuttle.name = "Shuttle"
	shuttle.sync_to_physics = false
	shuttle.collision_layer = 1
	shuttle.collision_mask = 0
	world.add_child(shuttle)
	var hull := StandardMaterial3D.new()
	hull.albedo_color = Color(0.32, 0.36, 0.42)
	hull.metallic = 0.4
	var deck_mat := StandardMaterial3D.new()
	deck_mat.albedo_color = Color(0.45, 0.42, 0.36)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.5, 0.85, 1.0)
	glow.emission_enabled = true
	glow.emission = Color(0.45, 0.8, 1.0)
	glow.emission_energy_multiplier = 3.0
	# Meshy barge (cab at +X in its side view, so a quarter turn puts it at -Z). The boxes
	# below still give the deck, rails and cab their collision; with the model they're hidden.
	var model := Models.meshy_fit("vehicles", "shuttle", Vector3(DECK.x + 1.8, 0.0, DECK.z + 0.4),
		Basis(Vector3.UP, PI * 0.5))
	if model:
		model.position.y = SHUTTLE_MODEL_DROP
		shuttle.add_child(model)
	var show := model == null
	_shuttle_part(DECK, Vector3(0, DECK.y * 0.5, 0), deck_mat, true, show)
	# Low rails on the sides (jump over them to bail out), a cab at the front.
	for x in [-DECK.x * 0.5 + 0.08, DECK.x * 0.5 - 0.08]:
		_shuttle_part(Vector3(0.12, 0.6, DECK.z - 2.4), Vector3(x, 0.6, 1.0), hull, true, show)
	_shuttle_part(Vector3(DECK.x, 2.0, 1.8), Vector3(0, 1.3, -DECK.z * 0.5 + 0.9), hull, true, show)
	if show:
		_shuttle_part(Vector3(DECK.x - 0.6, 0.6, 0.05), Vector3(0, 1.7, -DECK.z * 0.5 - 0.02), glow, false)
		for x in [-DECK.x * 0.5 - 0.5, DECK.x * 0.5 + 0.5]:
			for z in [-3.0, 3.0]:
				_shuttle_part(Vector3(0.8, 0.6, 1.4), Vector3(x, 0.1, z), hull, false)
				_shuttle_part(Vector3(0.6, 0.12, 1.0), Vector3(x, -0.25, z), glow, false)
	var light := OmniLight3D.new()
	light.light_color = Color(0.5, 0.85, 1.0)
	light.light_energy = 2.0
	light.omni_range = 14.0
	light.position.y = 3.0
	shuttle.add_child(light)
	_shuttle_label = Label3D.new()
	_shuttle_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_shuttle_label.font_size = 36
	_shuttle_label.outline_size = 8
	_shuttle_label.pixel_size = 0.005
	_shuttle_label.modulate = Color(0.6, 0.9, 1.0)
	_shuttle_label.position.y = 3.4
	_shuttle_label.visibility_range_end = 160.0
	shuttle.add_child(_shuttle_label)
	var s := shuttle_at(now_unix())
	shuttle.global_position = s[0]
	shuttle.rotation.y = s[1]


func _shuttle_part(size: Vector3, pos: Vector3, mat: Material, solid: bool, show := true) -> void:
	if show:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
		mi.position = pos
		shuttle.add_child(mi)
	if solid:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		cs.shape = box
		cs.position = pos
		shuttle.add_child(cs)


## Is the local player standing on the shuttle deck?
func on_shuttle(p: Player) -> bool:
	if shuttle == null or not p.is_on_floor():
		return false
	var local := shuttle.global_transform.affine_inverse() * p.global_position
	return absf(local.x) < DECK.x * 0.5 + 0.2 and absf(local.z) < DECK.z * 0.5 + 0.2 and local.y > -0.3 and local.y < 1.2


# ---------------------------------------------------------------- glider pads
func _add_pad(id: int, pos: Vector3, owner: int, expires: float) -> void:
	if pads.has(id):
		return
	var root := Node3D.new()
	root.name = "Pad_%d" % id
	world.add_child(root)
	root.global_position = pos
	# Match the old 3 m footprint, without squashing the model's height. The
	# original base and marker height remain the missing-model fallback.
	var model := Models.meshy_fit("world", "glider_pad", Vector3(3.0, 0.0, 3.0))
	if model:
		root.add_child(model)
	else:
		var base := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 1.3
		cm.bottom_radius = 1.5
		cm.height = 0.25
		base.mesh = cm
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.3, 0.3, 0.33)
		base.material_override = bm
		base.position.y = 0.12
		root.add_child(base)
	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 1.0
	rm.bottom_radius = 1.0
	rm.height = 0.05
	ring.mesh = rm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(1.0, 0.6, 0.25)
	gm.emission_enabled = true
	gm.emission = Color(1.0, 0.55, 0.2)
	gm.emission_energy_multiplier = 2.5
	ring.material_override = gm
	ring.position.y = 0.27
	if model:
		# Keep the bottom of the 0.05 m marker slightly above the fitted model.
		var model_bounds := Models.bounds(model)
		ring.position.y = model_bounds.end.y + rm.height * 0.5 + 0.01
	root.add_child(ring)
	var l := Label3D.new()
	l.text = "Glider pad\n(step on)"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 26
	l.outline_size = 8
	l.pixel_size = 0.004
	l.modulate = Color(1.0, 0.7, 0.35)
	l.position.y = 1.6
	l.visibility_range_end = 35.0
	root.add_child(l)
	pads[id] = {"pos": pos, "owner": owner, "expires": expires, "node": root}


func _remove_pad(id: int) -> void:
	var pd: Dictionary = pads.get(id, {})
	if pd.is_empty():
		return
	if is_instance_valid(pd.node):
		pd.node.queue_free()
	pads.erase(id)


## Local player pressed L: ask the host to set down a glider pad where they stand.
func request_pad(p: Player) -> void:
	if p.dead or p.vehicle or now_unix() < _pad_pending:
		return
	if int(p.inventory.pads) <= 0:
		if world.hud:
			world.hud.message("No glider pad kits. Ilse sells them.", Color(1, 0.7, 0.4))
		GameData.play_ui("empty", -8.0)
		return
	if not p.is_on_floor():
		return
	_pad_pending = now_unix() + 2.0
	Net.to_host(_rpc_request_pad, [Net.my_id(), p.global_position])


func _rpc_request_pad(peer: int, pos: Vector3) -> void:
	if not Net.is_host():
		return
	var p := world.players_root.get_node_or_null("P_%d" % peer) as Player
	if p == null or p.global_position.distance_to(pos) > 4.0:
		return
	pos.y = world.builder.ground(pos.x, pos.z)
	if pos.y < TerrainBuilder.WATER_LEVEL:
		Net.to(peer, _rpc_notice, ["Not in the water."])
		return
	for id in pads:
		if pads[id].pos.distance_to(pos) < 4.0 and int(pads[id].owner) != peer:
			Net.to(peer, _rpc_notice, ["There's already a pad here."])
			return
	# One placed pad per player: the old one folds up.
	for id in pads.keys():
		if int(pads[id].owner) == peer:
			Net.all(_rpc_pad, [id, Vector3.ZERO, peer, -1.0, false])
	Net.all(_rpc_pad, [_next_pad_id, pos, peer, now_unix() + PAD_LIFETIME, false])


## All clients. expires < 0 removes the pad.
func _rpc_pad(id: int, pos: Vector3, owner: int, expires: float, snap := false) -> void:
	_next_pad_id = maxi(_next_pad_id, id + 1)
	if expires < 0.0:
		_remove_pad(id)
		return
	_add_pad(id, pos, owner, expires)
	var lp: Player = world.local_player
	if lp and owner == Net.my_id() and not snap:
		lp.inventory.pads = maxi(0, int(lp.inventory.pads) - 1)
		lp.inventory.changed.emit()
		lp.inventory.save()
		_pad_pending = 0.0
		if world.hud:
			world.hud.message("Glider pad set down (10 minutes). Step on it to launch, then glide.", Color(1.0, 0.7, 0.35))


func _launch_check(delta: float) -> void:
	var lp: Player = world.local_player
	_pad_cd -= delta
	if lp == null or lp.dead or lp.vehicle or _pad_cd > 0.0 or not lp.is_on_floor():
		return
	for id in pads:
		var pd: Dictionary = pads[id]
		var d := Vector2(pd.pos.x - lp.global_position.x, pd.pos.z - lp.global_position.z).length()
		if d < PAD_RANGE and absf(lp.global_position.y - pd.pos.y) < 1.2:
			_pad_cd = PAD_COOLDOWN
			lp.velocity.y = PAD_LAUNCH
			lp.glider.armed = true
			FX.flash(world, pd.pos + Vector3(0, 0.5, 0), Color(1.0, 0.6, 0.25), 4.0)
			GameData.play_3d("Hollywood/Deathpunch.wav", pd.pos, -6.0, 1.4)
			print("[TRANSIT] pad %d launched the local player" % id)
			return


# ---------------------------------------------------------------- vehicles
func _build_vehicles() -> void:
	var b: TerrainBuilder = world.builder
	var plan := []   # [kind, stop index, offset]
	if not stops.is_empty():
		plan.append(["bike", 0, Vector3(-6, 0, 8)])
		plan.append(["bike", 0, Vector3(-3, 0, 8)])
		plan.append(["crawler", 0, Vector3(3, 0, 9)])
	for i in range(1, stops.size()):
		plan.append(["bike", i, Vector3(-5, 0, 8)])
		if i == 1:
			plan.append(["crawler", i, Vector3(2, 0, 9)])
	for e in plan:
		var s: Dictionary = stops[e[1]]
		var pos: Vector3 = s.pos + e[2]
		pos.y = b.ground(pos.x, pos.z)
		var v := Vehicle.new()
		v.setup(vehicles.size(), e[0], pos, 0.0)
		world.add_child(v)
		vehicles.append(v)


func vehicle_near(p: Player) -> Vehicle:
	var best: Vehicle = null
	var bd := Vehicle.ENTER_RANGE
	for v in vehicles:
		var d := v.global_position.distance_to(p.global_position)
		if d < bd:
			bd = d
			best = v
	return best


## World.try_interact: E gets in or out of a vehicle. Returns true if it handled the key.
func try_interact(p: Player) -> bool:
	if p.vehicle:
		# The driver sends where the vehicle really stopped (the host's copy lags a little).
		Net.to_host(_rpc_request_leave, [Net.my_id(), p.vehicle.vid, p.vehicle.global_position, p.vehicle.rotation.y])
		return true
	var v := vehicle_near(p)
	if v == null:
		return false
	if v.free_seat() < 0:
		if world.hud:
			world.hud.message("The %s is full." % v.title(), Color(1, 0.7, 0.4))
		return true
	Net.to_host(_rpc_request_seat, [Net.my_id(), v.vid])
	return true


func _rpc_request_seat(peer: int, vid: int) -> void:
	if not Net.is_host() or vid < 0 or vid >= vehicles.size():
		return
	var v := vehicles[vid]
	var p := world.players_root.get_node_or_null("P_%d" % peer) as Player
	if p == null or p.dead or p.global_position.distance_to(v.global_position) > Vehicle.ENTER_RANGE + 2.0:
		return
	for o in vehicles:
		if o.seat_of(peer) >= 0:
			return
	var seat := v.free_seat()
	if seat < 0:
		return
	var list := v.seats.duplicate()
	list[seat] = peer
	v.last_used = Time.get_ticks_msec() / 1000.0
	Net.all(_rpc_seats, [vid, list, v.global_position, v.rotation.y])


func _rpc_request_leave(peer: int, vid: int, pos := Vector3.INF, yaw := 0.0) -> void:
	if not Net.is_host() or vid < 0 or vid >= vehicles.size():
		return
	var v := vehicles[vid]
	var i := v.seat_of(peer)
	if i < 0:
		return
	if i == 0 and pos != Vector3.INF and pos.distance_to(v.global_position) < 30.0:
		v.global_position = pos
		v.rotation.y = yaw
		v._net_state(pos, yaw)
	var list := v.seats.duplicate()
	list[i] = 0
	v.last_used = Time.get_ticks_msec() / 1000.0
	Net.all(_rpc_seats, [vid, list, v.global_position, v.rotation.y])


func _rpc_seats(vid: int, list: Array, pos: Vector3, yaw: float) -> void:
	if vid < 0 or vid >= vehicles.size():
		return
	var v := vehicles[vid]
	v.apply_seats(list, pos, yaw)
	var lp: Player = world.local_player
	if lp == null:
		return
	var i := v.seat_of(Net.my_id())
	if i >= 0 and (lp.vehicle != v or lp.seat != i):
		lp.enter_vehicle(v, i)
	elif i < 0 and lp.vehicle == v:
		lp.exit_vehicle()


func _on_peer_left(id: int) -> void:
	if not Net.is_host():
		return
	for v in vehicles:
		if v.seat_of(id) >= 0:
			_rpc_request_leave(id, v.vid)


func _rpc_reset(vid: int) -> void:
	if vid < 0 or vid >= vehicles.size():
		return
	var v := vehicles[vid]
	var empty := []
	for s in v.seats:
		empty.append(0)
	v.apply_seats(empty, v.home, v.home_yaw)
	v.global_position = v.home
	v.rotation.y = v.home_yaw


func _rpc_notice(text: String) -> void:
	_pad_pending = 0.0
	if world.hud:
		world.hud.message(text, Color(1, 0.7, 0.4))


# ---------------------------------------------------------------- per frame
func _physics_process(delta: float) -> void:
	if shuttle:
		var s := shuttle_at(now_unix())
		shuttle.global_position = s[0]
		shuttle.rotation.y = s[1]
	_launch_check(delta)


func _process(delta: float) -> void:
	_label_tick -= delta
	if _label_tick <= 0.0:
		_label_tick = 1.0
		_update_labels()
	if not Net.is_host():
		return
	_host_tick += delta
	if _host_tick < 5.0:
		return
	_host_tick = 0.0
	var now := Time.get_ticks_msec() / 1000.0
	for v in vehicles:
		if not v.occupied() and v.global_position.distance_to(v.home) > 30.0 and now - v.last_used > RESET_IDLE \
				and not world._player_near(v.global_position, 60.0):
			Net.all(_rpc_reset, [v.vid])
	for id in pads.keys():
		var e: float = pads[id].expires
		if e > 0.0 and now_unix() > e:
			Net.all(_rpc_pad, [id, Vector3.ZERO, 0, -1.0, false])


func _update_labels() -> void:
	if period <= 0.0:
		return
	for i in mini(stops.size(), _stop_labels.size()):
		var w := next_arrival(i)
		var nxt: String = stops[(i + 1) % stops.size()].name
		_stop_labels[i].text = "%s\nShuttle to %s: %s" % [stops[i].name, nxt, "BOARDING" if w <= 0.0 else "%d:%02d" % [int(w) / 60, int(w) % 60]]
	if _shuttle_label:
		var s := shuttle_at(now_unix())
		_shuttle_label.text = "Shuttle to %s%s" % [shuttle_bound_for() if s[2] < 0 else stops[(int(s[2]) + 1) % stops.size()].name, "  (boarding)" if s[2] >= 0 else ""]


# ---------------------------------------------------------------- late join
func _rpc_request_snapshot(peer: int) -> void:
	if not Net.is_host():
		return
	var vs := []
	for v in vehicles:
		vs.append([v.vid, v.seats, v.global_position, v.rotation.y])
	var ps := []
	for id in pads:
		if int(pads[id].owner) != 0:
			ps.append([id, pads[id].pos, pads[id].owner, pads[id].expires])
	Net.to(peer, _rpc_snapshot, [vs, ps])


func _rpc_snapshot(vs: Array, ps: Array) -> void:
	for e in vs:
		var vid: int = e[0]
		if vid >= 0 and vid < vehicles.size():
			vehicles[vid].apply_seats(e[1], e[2], e[3])
	for e in ps:
		_rpc_pad(e[0], e[1], e[2], e[3], true)
