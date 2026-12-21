extends Node3D
## Root of the game world (scene node must be named "World" so node paths match on
## every client). Generates terrain and camps from the shared seed, spawns players,
## and holds every host/client network entry point.
##
## Authority: the host (GD-Sync lobby host, or this client when offline) owns enemies,
## damage to enemies, loot rolls and loot claims. Each client owns its own player.

const CAMP_COUNT := 34
const CAMP_RESPAWN := 90.0
const LOOT_LIFETIME := 300.0
const PICKUP_RANGE := 2.6
const AUTO_PICKUP_RANGE := 1.8

var builder: TerrainBuilder
var settlements: Settlements
var hud: HUD
var players_root: Node3D
var enemies_root: Node3D
var loot_root: Node3D
var local_player: Player
var events: EventDirector
var transit: Transit
var instance: Instance
var camps: Array[Dictionary] = []
var world_ready := false

var _next_enemy_id := 1
var _next_loot_id := 1
var _loot_rng := RandomNumberGenerator.new()
var _pending_pickups := {}
var _host_timer := 0.0
var _loading: CanvasLayer
var _loading_label: Label
var _loading_bar: ProgressBar


func _ready() -> void:
	name = "World"
	_loot_rng.randomize()
	_show_loading("Generating world...")
	_setup_environment()
	players_root = _container("Players")
	enemies_root = _container("Enemies")
	loot_root = _container("Loot")
	Net.expose([_rpc_hello, _rpc_hello_reply, _rpc_request_snapshot, _rpc_snapshot,
		_rpc_spawn_enemy, _rpc_damage_enemy, _rpc_spawn_loot, _rpc_request_pickup,
		_rpc_loot_taken, _rpc_drop_weapon, _rpc_feed, _rpc_blind, _rpc_mark,
		_rpc_request_instance, _rpc_go_instance, _rpc_instance_failed])
	Net.peer_left.connect(_on_peer_left)
	Net.peer_joined.connect(_on_peer_joined)
	Net.session_failed.connect(_on_session_failed)
	Net.host_changed.connect(_on_host_changed)
	# Temporary camera so Terrain3D has a LOD target while the world loads.
	var loading_cam := Camera3D.new()
	loading_cam.position = Vector3(0, 120, 60)
	loading_cam.rotation.x = deg_to_rad(-35)
	add_child(loading_cam)
	loading_cam.make_current()
	await get_tree().process_frame
	builder = TerrainBuilder.new(Net.world_seed)
	await builder.build(self)
	if Net.instance == "":
		loading_step("Raising villages and cities", 0.82)
		await get_tree().process_frame
		settlements = Settlements.new()
		add_child(settlements)
		settlements.build(self, builder.sites, Net.world_seed)
	loading_step("Setting up raider camps", 0.92)
	await get_tree().process_frame
	if Net.instance == "":
		_build_camps()
		_build_dens()
	_build_outpost()
	if Net.instance != "":
		instance = Instance.new()
		add_child(instance)
	else:
		_build_reactor_gate()
	if Net.is_server:
		# Dedicated server: no local player, HUD or audio. The loading camera stays as
		# Terrain3D's LOD target (collision is FULL_GAME, so it covers the whole world).
		_build_vents()   # the server only needs their positions (drill rigs need heat)
		events = EventDirector.new()
		events.name = "Events"
		add_child(events)
		transit = Transit.new()
		add_child(transit)
		world_ready = true
		_loading.queue_free()
		_host_populate_all()
		print("[Server] world ready: %d camps, %d enemies" % [camps.size(), get_tree().get_nodes_in_group("enemies").size()])
		Net.server_listen()
		if instance:
			print("[INSTANCE] kind=%s port=%d ready" % [Net.instance, Net.server_port])
		return
	_build_vents()   # client-side only: each player taps their own copy
	_spawn_local_player()
	loading_cam.queue_free()
	hud = HUD.new()
	add_child(hud)
	hud.bind(local_player, self)
	events = EventDirector.new()
	events.name = "Events"
	add_child(events)
	transit = Transit.new()
	add_child(transit)
	_start_ambient()
	world_ready = true
	SteamService.set_presence({Net.Mode.OFFLINE: "Playing solo in the Greenmelt",
		Net.Mode.LOCAL: "Playing co-op in the Greenmelt"}.get(Net.mode, "Exploring the Greenmelt online"))
	_loading.queue_free()
	if OS.is_debug_build() and "--bot" in OS.get_cmdline_user_args():
		add_child(NetBot.new())
	if OS.is_debug_build() and "--featuretest" in OS.get_cmdline_user_args():
		add_child(FeatureTest.new())
	if OS.is_debug_build() and "--rigtest" in OS.get_cmdline_user_args():
		add_child(load("res://game/debug/RigTest.gd").new())
	if OS.is_debug_build() and "--perktest" in OS.get_cmdline_user_args():
		add_child(load("res://game/debug/PerkTest.gd").new())
	if OS.is_debug_build() and "--geartest" in OS.get_cmdline_user_args():
		add_child(load("res://game/debug/GearTest.gd").new())
	if OS.is_debug_build() and "--eventtest" in OS.get_cmdline_user_args():
		add_child(load("res://game/debug/EventTest.gd").new())
	if OS.is_debug_build() and "--bosstest" in OS.get_cmdline_user_args():
		add_child(load("res://game/debug/BossTest.gd").new())
	if OS.is_debug_build() and "--instancetest" in OS.get_cmdline_user_args():
		add_child(load("res://game/debug/InstanceTest.gd").new())
	if OS.is_debug_build() and "--traveltest" in OS.get_cmdline_user_args():
		add_child(load("res://game/debug/TravelTest.gd").new())
	if OS.is_debug_build() and "--envtest" in OS.get_cmdline_user_args():
		add_child(load("res://game/debug/EnvTest.gd").new())
	if Net.is_host():
		_host_populate_all()
	else:
		Net.to_host(_rpc_request_snapshot, [Net.my_id()])
	Net.others(_rpc_hello, [Net.my_id(), Net.player_name, local_player.global_position])
	if Engine.has_meta("instance_failed_port") and instance == null:
		Net.to_host(_rpc_instance_failed, [int(Engine.get_meta("instance_failed_port"))])
		Engine.remove_meta("instance_failed_port")
	if instance:
		hud.message("THE SUNK REACTOR. Light the heater, break the siphons, hold the lift. Gather by the heater.", Color(1.0, 0.7, 0.4))
		return
	hud.message("Welcome to the Greenmelt%s, %s. Raider camps are marked by campfires; Kettle Outpost is just north-east of you." % ["" if not Net.is_online() else " (%s)" % Net.world_name(), Net.player_name], Color(0.7, 0.9, 1.0))


func _container(n: String) -> Node3D:
	var c := Node3D.new()
	c.name = n
	add_child(c)
	return c


const TIPS := [
	"Each zone has a recommended level: the map (M) shows them all.",
	"Cities and capitals are safe ground: raiders keep well away from their walls.",
	"The north is colder: the snow line sits lower beyond Frostfang Reach.",
	"Tap heat vents for heatcore, then spend it on rig upgrades at the outpost.",
	"Hold Space in the air to fire the jetpack; Shift in the air dashes.",
	"Change rigs (B) at the outpost, your spawn or a cleared camp.",
	"Shuttle stops connect the far reaches: watch for the boards along the roads.",
	"Kettlehold is the capital of the Greenmelt Basin. Rimegate guards the far wastes.",
]


func _show_loading(text: String) -> void:
	_loading = CanvasLayer.new()
	_loading.layer = 50
	var bg := ColorRect.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://game/ui/menu_bg.gdshader")
	bg.material = sm
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.custom_minimum_size = Vector2(620, 0)
	box.position.y -= 90
	box.add_theme_constant_override("separation", 10)
	_loading.add_child(box)
	var title := Label.new()
	title.text = "ICERISE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(0.82, 0.95, 1.0))
	box.add_child(title)
	_loading_label = Label.new()
	_loading_label.text = text
	_loading_label.add_theme_font_size_override("font_size", 20)
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_loading_label)
	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(0, 8)
	_loading_bar.show_percentage = false
	_loading_bar.max_value = 1.0
	_loading_bar.value = 0.02
	box.add_child(_loading_bar)
	var tip := UITheme.dim("Tip: " + TIPS[randi() % TIPS.size()], 15)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tip)
	add_child(_loading)


## Called by TerrainBuilder and the build steps below.
func loading_step(text: String, frac: float) -> void:
	if _loading_label and is_instance_valid(_loading_label):
		_loading_label.text = text + "..."
		var t := _loading_bar.create_tween()
		t.tween_property(_loading_bar, "value", frac, 0.25)


func _setup_environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.5, 0.78)
	sky_mat.sky_horizon_color = Color(0.72, 0.78, 0.82)
	sky_mat.ground_horizon_color = Color(0.6, 0.64, 0.66)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.74, 0.8)
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.3
	env.ssao_enabled = true
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation = Vector3(deg_to_rad(-48), deg_to_rad(35), 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 140.0
	add_child(sun)


func _start_ambient() -> void:
	var s := GameData.stream("ambient")
	if s == null:
		return
	if s is AudioStreamWAV:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_end = int(s.get_length() * s.mix_rate)
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = -18.0
	add_child(p)
	p.play()


func spawn_point() -> Vector3:
	if instance:
		return instance.spawn_point()
	var x := randf_range(-8.0, 8.0)
	var z := randf_range(-8.0, 8.0)
	return Vector3(x, builder.ground(x, z) + 1.0, z)


# ---------------------------------------------------------------- players
func _spawn_local_player() -> void:
	local_player = Player.new()
	local_player.setup(Net.my_id(), Net.player_name, true)
	players_root.add_child(local_player)
	local_player.global_position = spawn_point()
	builder.terrain.set_camera(local_player.camera)


func _spawn_remote_player(id: int, p_name: String, pos: Vector3) -> void:
	if id == Net.my_id() or players_root.has_node("P_%d" % id):
		return
	var p := Player.new()
	p.setup(id, p_name, false)
	players_root.add_child(p)
	p.global_position = pos
	p._net_pos = pos
	if hud:
		hud.message("%s joined the world" % p_name, Color(0.6, 0.9, 1.0))


func _rpc_hello(id: int, p_name: String, pos: Vector3) -> void:
	_spawn_remote_player(id, p_name, pos)
	if world_ready and local_player:
		var w := local_player.inventory.active_weapon()
		Net.to(id, _rpc_hello_reply, [Net.my_id(), Net.player_name, local_player.global_position])
		Net.to(id, local_player._net_gun, [w.get("type", ""), int(w.get("rarity", 0))])


func _rpc_hello_reply(id: int, p_name: String, pos: Vector3) -> void:
	_spawn_remote_player(id, p_name, pos)


func _on_peer_joined(_id: int) -> void:
	pass  # the newcomer says hello once its world is built


func _on_peer_left(id: int) -> void:
	var p := players_root.get_node_or_null("P_%d" % id)
	if p:
		if hud:
			hud.message("%s left the world" % p.display_name, Color(0.7, 0.7, 0.7))
		p.queue_free()


func _on_host_changed(me: bool) -> void:
	if me and hud:
		hud.message("You are now hosting this world.", Color(0.7, 0.9, 1.0))
	# Became host with nothing simulated (e.g. host elected late): populate camps.
	if me and world_ready and get_tree().get_nodes_in_group("enemies").is_empty():
		_host_populate_all()


func _on_session_failed(msg: String) -> void:
	if hud:
		hud.message(msg, Color(1, 0.4, 0.4))
	if Net.is_server or Net.mode != Net.Mode.DEDICATED:
		return
	var home := Net.home_port > 0 and Net.server_port == Net.home_port and Net.server_address == Net.home_address
	if Net.traveling() and not home and Net.home_port > 0:
		# Couldn't get into the reactor: back to the open world (and tell the host that port
		# is down, so it stops reserving it).
		Engine.set_meta("instance_failed_port", Net.server_port)
		await get_tree().create_timer(2.0).timeout
		Net.travel(Net.home_address, Net.home_port)
	elif instance and not Net.traveling():
		# Lost the instance server mid-run: head back to the open world.
		instance.go_home()


# ---------------------------------------------------------------- reactor gate (instance entry)
const GATE_RANGE := 3.0
const INSTANCE_PORTS := [7778, 7779, 7780, 7781]
const INSTANCE_BUSY := 26.0 * 60.0
const PARTY_RANGE := 12.0
var reactor_gate_pos := Vector3.INF
var _port_busy := {}         # host: port -> unix time it frees up
var _gate_cooldown := 0.0


## Kettle Outpost: a hatch down to the Sunk Reactor (party instance).
func _build_reactor_gate() -> void:
	var gx := 10.0 + 8.5
	var gz := -10.0 + 5.5
	var gy := builder.ground(gx, gz)
	reactor_gate_pos = Vector3(gx, gy, gz)
	var root := Node3D.new()
	root.name = "ReactorGate"
	add_child(root)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.3, 0.33, 0.37)
	steel.metallic = 0.5
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.55, 0.25)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.5, 0.2)
	glow.emission_energy_multiplier = 1.8
	_static_box(root, Vector3(gx, gy + 0.2, gz), Vector3(2.6, 0.4, 2.6), steel, 0.0)
	for dx in [-1.2, 1.2]:
		_static_box(root, Vector3(gx + dx, gy + 1.5, gz), Vector3(0.25, 3.0, 0.25), steel, 0.0)
	_static_box(root, Vector3(gx, gy + 3.0, gz), Vector3(2.7, 0.3, 0.3), glow, 0.0)
	var l := Label3D.new()
	l.text = "The Sunk Reactor\n[E] descend (party of up to %d)" % Instance.PARTY_MAX
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 30
	l.outline_size = 8
	l.pixel_size = 0.004
	l.modulate = Color(1.0, 0.7, 0.4)
	l.position = Vector3(gx, gy + 3.8, gz)
	l.visibility_range_end = 40.0
	root.add_child(l)


## Local player used the gate.
func enter_reactor() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _gate_cooldown:
		return
	_gate_cooldown = now + 3.0
	match Net.mode:
		Net.Mode.OFFLINE:
			hud.message("Descending into the Sunk Reactor...", Color(1.0, 0.7, 0.4))
			local_player.inventory.save()
			await CloudSave.flush()
			Net.travel_solo("reactor")
		Net.Mode.DEDICATED:
			hud.message("Asking the station for a free reactor run...", Color(1.0, 0.7, 0.4))
			Net.to_host(_rpc_request_instance, [Net.my_id()])
		_:
			hud.message("The Sunk Reactor needs the dedicated server (or Solo).", Color(1.0, 0.6, 0.3))


## Host: a party leader asks for a run. Party = players within PARTY_RANGE of the leader.
func _rpc_request_instance(leader: int) -> void:
	if not Net.is_host():
		return
	var lp := players_root.get_node_or_null("P_%d" % leader) as Player
	if lp == null:
		return
	var now := Time.get_unix_time_from_system()
	var port := 0
	for pt in INSTANCE_PORTS:
		if float(_port_busy.get(pt, 0.0)) <= now:
			port = pt
			break
	if port == 0:
		Net.to(leader, _rpc_feed, ["Every reactor run is taken. Try again in a few minutes."])
		return
	_port_busy[port] = now + INSTANCE_BUSY
	var party: Array[int] = [leader]
	for p in players_root.get_children():
		if party.size() >= Instance.PARTY_MAX:
			break
		if p is Player and p.peer_id != leader and p.global_position.distance_to(lp.global_position) < PARTY_RANGE:
			party.append(p.peer_id)
	print("[GATE] reactor run on port %d for %s" % [port, party])
	for id in party:
		Net.to(id, _rpc_go_instance, [port])


## Client -> host: couldn't get into the instance on `port` (it crashed / is restarting).
## Free its reservation after a short boot grace so the next party gets a working port.
func _rpc_instance_failed(port: int) -> void:
	if not Net.is_host() or not port in INSTANCE_PORTS:
		return
	_port_busy[port] = Time.get_unix_time_from_system() + 60.0
	print("[GATE] port %d reported down; free again in 60 s" % port)


## Host -> party member: go to the instance server on `port`.
func _rpc_go_instance(port: int) -> void:
	if local_player == null:
		return
	if hud:
		hud.message("Descending into the Sunk Reactor...", Color(1.0, 0.7, 0.4))
	local_player.inventory.save()
	await CloudSave.flush()
	Net.travel(Net.server_address, port)


func quit_to_menu() -> void:
	if local_player:
		local_player.inventory.save()
		await CloudSave.flush()
	Net.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://game/ui/MainMenu.tscn")


# ---------------------------------------------------------------- camps
func _build_camps() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = Net.world_seed + 500
	var tries := 0
	while camps.size() < CAMP_COUNT and tries < 4000:
		tries += 1
		var a := rng.randf() * TAU
		var d := rng.randf_range(90.0, Zones.PLAY_RADIUS - 40.0)
		var pos := Vector3(cos(a) * d, 0, sin(a) * d)
		var h := builder.ground(pos.x, pos.z)
		if h < TerrainBuilder.WATER_LEVEL + 2.0 or builder.slope_at(pos.x, pos.z) > 0.35:
			continue
		if not builder.site_at(pos.x, pos.z, 70.0).is_empty():
			continue
		var ok := true
		for c in camps:
			if c.pos.distance_to(Vector3(pos.x, h, pos.z)) < 130.0:
				ok = false
				break
		if not ok:
			continue
		pos.y = h
		var camp := {"id": camps.size(), "pos": pos, "level": Zones.level_at(pos), "size": 3 + rng.randi() % 3, "alive": [], "respawn_at": 0.0, "cleared": false}
		camps.append(camp)
		_build_camp_props(camp, rng)


func _build_camp_props(camp: Dictionary, rng: RandomNumberGenerator) -> void:
	var root := Node3D.new()
	root.name = "Camp_%d" % camp.id
	add_child(root)
	var center: Vector3 = camp.pos
	# Campfire with light
	var fire := OmniLight3D.new()
	fire.light_color = Color(1.0, 0.55, 0.2)
	fire.light_energy = 2.5
	fire.omni_range = 9.0
	fire.position = center + Vector3(0, 0.8, 0)
	root.add_child(fire)
	var campfire := Models.instance("props", "campfire")
	if campfire:
		root.add_child(campfire)
		campfire.position = center
		fire.position = center + Models.marker_pos(campfire, "FirePoint", Vector3(0, 0.4, 0)) + Vector3(0, 0.4, 0)
	else:
		_build_embers(root, center)
	_build_camp_cover(root, center, rng)


func _build_embers(root: Node3D, center: Vector3) -> void:
	var embers := MeshInstance3D.new()
	var em := CylinderMesh.new()
	em.top_radius = 0.5
	em.bottom_radius = 0.6
	em.height = 0.25
	embers.mesh = em
	var emat := StandardMaterial3D.new()
	emat.albedo_color = Color(0.3, 0.1, 0.05)
	emat.emission_enabled = true
	emat.emission = Color(1.0, 0.4, 0.1)
	emat.emission_energy_multiplier = 2.0
	embers.material_override = emat
	embers.position = center + Vector3(0, 0.1, 0)
	root.add_child(embers)


## Crates, barricades and a tent around the fire. Same rng draws as before, so every
## client (and the server) still lays the camp out identically.
func _build_camp_cover(root: Node3D, center: Vector3, rng: RandomNumberGenerator) -> void:
	var crate_mat := StandardMaterial3D.new()
	crate_mat.albedo_color = Color(0.45, 0.33, 0.2)
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.42, 0.42, 0.4)
	for i in 7:
		var a := rng.randf() * TAU
		var d := rng.randf_range(5.0, 14.0)
		var p := center + Vector3(cos(a) * d, 0, sin(a) * d)
		p.y = builder.ground(p.x, p.z)
		var wall := i % 3 == 0
		var size := Vector3(rng.randf_range(3.0, 5.0), 1.6, 0.4) if wall else Vector3.ONE * rng.randf_range(0.9, 1.4)
		var yaw := rng.randf() * TAU
		if not Models.solid(root, "props", "barricade" if wall else "crate", p + Vector3(0, -0.1, 0), yaw, size.y):
			_static_box(root, p + Vector3(0, size.y * 0.5 - 0.1, 0), size, wall_mat if wall else crate_mat, yaw)
	# Tent
	var tp := center + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
	tp.y = builder.ground(tp.x, tp.z)
	var tent_yaw := rng.randf() * TAU
	var tent_model := Models.instance("props", "tent")
	if tent_model:
		root.add_child(tent_model)
		tent_model.position = tp
		tent_model.rotation.y = tent_yaw
		return
	var tent := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(4.0, 2.4, 3.0)
	tent.mesh = pm
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.5, 0.42, 0.3)
	tent.material_override = tmat
	tent.position = tp + Vector3(0, 1.2, 0)
	tent.rotation.y = tent_yaw
	root.add_child(tent)


## Spawn hub: a canopy over a workbench, supply crates, lights and the Quartermaster.
## Same on every client (no randomness), so it needs no networking.
func _build_outpost() -> void:
	var root := Node3D.new()
	root.name = "Outpost"
	add_child(root)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.36, 0.38, 0.4)
	metal.metallic = 0.4
	var canvas := StandardMaterial3D.new()
	canvas.albedo_color = Color(0.55, 0.47, 0.32)
	var crate := StandardMaterial3D.new()
	crate.albedo_color = Color(0.45, 0.33, 0.2)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.4, 0.8, 1.0)
	glow.emission_enabled = true
	glow.emission = Color(0.4, 0.8, 1.0)
	glow.emission_energy_multiplier = 1.5
	var c := Vector3(10.0, 0.0, -10.0)   # canopy centre
	var g := func(x: float, z: float) -> float: return builder.ground(x, z)
	for dx in [-3.0, 3.0]:
		for dz in [-2.5, 2.5]:
			var px: float = c.x + dx
			var pz: float = c.z + dz
			_static_box(root, Vector3(px, g.call(px, pz) + 1.6, pz), Vector3(0.25, 3.2, 0.25), metal, 0.0)
	var roof_y: float = g.call(c.x, c.z) + 3.25
	_static_box(root, Vector3(c.x, roof_y, c.z), Vector3(7.0, 0.15, 6.0), canvas, 0.0)
	# Workbench with a glowing screen
	var bench_pos := Vector3(c.x - 1.2, g.call(c.x - 1.2, c.z - 1.6), c.z - 1.6)
	if not Models.solid(root, "props", "workbench", bench_pos, 0.0):
		_static_box(root, bench_pos + Vector3(0, 0.5, 0), Vector3(2.4, 1.0, 0.9), metal, 0.0)
		_static_box(root, Vector3(c.x - 1.2, bench_pos.y + 1.35, c.z - 1.95), Vector3(1.2, 0.7, 0.08), glow, 0.0)
	for i in 5:
		var p := Vector3(c.x + 4.5 + (i % 2) * 1.1, 0.0, c.z - 2.0 + i * 0.9)
		var s := 0.9 + (i % 3) * 0.15
		p.y = g.call(p.x, p.z) - 0.05
		if not Models.solid(root, "props", "supply_crate", p, 0.3 * i, s):
			_static_box(root, p + Vector3(0, s * 0.5, 0), Vector3.ONE * s, crate, 0.3 * i)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.85, 0.6)
	lamp.light_energy = 2.2
	lamp.omni_range = 11.0
	lamp.position = Vector3(c.x, roof_y - 0.4, c.z)
	root.add_child(lamp)
	var qm := Quartermaster.new()
	qm.name = "Quartermaster"
	root.add_child(qm)
	qm.global_position = Vector3(c.x + 1.0, g.call(c.x + 1.0, c.z), c.z - 0.5)
	# Bounty board just outside the canopy.
	var bx: float = c.x - 4.6
	var bz: float = c.z + 2.0
	var by: float = g.call(bx, bz)
	bounty_board_pos = Vector3(bx, by, bz)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.4, 0.3, 0.2)
	var paper := StandardMaterial3D.new()
	paper.albedo_color = Color(0.9, 0.85, 0.7)
	for dz in [-0.9, 0.9]:
		_static_box(root, Vector3(bx, by + 1.1, bz + dz), Vector3(0.15, 2.2, 0.15), wood, 0.0)
	_static_box(root, Vector3(bx, by + 1.5, bz), Vector3(0.1, 1.1, 2.0), wood, 0.0)
	for i in 5:
		_static_box(root, Vector3(bx + 0.07, by + 1.25 + (i % 2) * 0.45, bz - 0.7 + i * 0.35), Vector3(0.02, 0.32, 0.26), paper, 0.0)
	var bl := Label3D.new()
	bl.text = "Bounty Board\n[E] read"
	bl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bl.font_size = 30
	bl.outline_size = 8
	bl.pixel_size = 0.004
	bl.modulate = Color(0.95, 0.85, 0.5)
	bl.position = Vector3(bx, by + 2.5, bz)
	bl.visibility_range_end = 30.0
	root.add_child(bl)


var bounty_board_pos := Vector3.INF
const BOARD_RANGE := 2.8


## Heat vents: wrecked Veil pumps with heatcore, placed from the seed away from camps.
const VENT_COUNT := 48
var vents: Array[HeatVent] = []


func _build_vents() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = Net.world_seed + 900
	var tries := 0
	while vents.size() < VENT_COUNT and tries < 4000:
		tries += 1
		var a := rng.randf() * TAU
		var d := rng.randf_range(70.0, Zones.PLAY_RADIUS)
		var x := cos(a) * d
		var z := sin(a) * d
		var h := builder.ground(x, z)
		if h < TerrainBuilder.WATER_LEVEL + 1.5 or builder.slope_at(x, z) > 0.4 or not builder.site_at(x, z, 25.0).is_empty():
			continue
		var pos := Vector3(x, h, z)
		var ok := true
		for c in camps:
			if c.pos.distance_to(pos) < 45.0:
				ok = false
				break
		for v in vents:
			if v.global_position.distance_to(pos) < 80.0:
				ok = false
				break
		if not ok:
			continue
		var v := HeatVent.new()
		v.name = "Vent_%d" % vents.size()
		v.vent_id = vents.size()
		v.amount = 1 + int(d / 350.0)
		add_child(v)
		v.global_position = pos
		v.rotation.y = rng.randf() * TAU
		vents.append(v)


## Ground heat 0..1 at `pos`: strongest right by a heat vent, gone ~45 m out. Drill rigs
## need DRILL_HEAT or more. Same answer on every client and the server (vents come from the seed).
const DRILL_HEAT := 0.35


func heat_at(pos: Vector3) -> float:
	var best := INF
	for v in vents:
		best = minf(best, Vector2(v.global_position.x - pos.x, v.global_position.z - pos.z).length())
	if best < 4.0:
		return 0.0   # on top of the vent housing
	return clampf(1.0 - (best - 4.0) / 42.0, 0.0, 1.0)


func vent_near(p: Player) -> HeatVent:
	for v in vents:
		if v.in_range(p):
			return v
	return null


func npc_near(p: Player) -> Quartermaster:
	for n in get_tree().get_nodes_in_group("npcs"):
		if n.in_range(p):
			return n
	return null


func _static_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material, yaw: float) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)
	parent.add_child(body)
	body.global_position = pos
	body.rotation.y = yaw


# ---------------------------------------------------------------- wolf dens
## Ice-wolf packs rest at dens. Their enemies use camp_id = WOLF_BASE + den id (event
## raiders use EventDirector.CAMP_BASE + event id, far below this).
const WOLF_BASE := 100000
const DEN_COUNT := 18
const DEN_RESPAWN := 120.0
var dens: Array[Dictionary] = []


func _build_dens() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = Net.world_seed + 700
	var tries := 0
	while dens.size() < DEN_COUNT and tries < 4000:
		tries += 1
		var a := rng.randf() * TAU
		var d := rng.randf_range(150.0, Zones.PLAY_RADIUS - 30.0)
		var x := cos(a) * d
		var z := sin(a) * d
		var h := builder.ground(x, z)
		if h < TerrainBuilder.WATER_LEVEL + 2.0 or builder.slope_at(x, z) > 0.35 or not builder.site_at(x, z, 80.0).is_empty():
			continue
		var pos := Vector3(x, h, z)
		var ok := true
		for c in camps:
			if c.pos.distance_to(pos) < 110.0:
				ok = false
				break
		for o in dens:
			if o.pos.distance_to(pos) < 150.0:
				ok = false
				break
		if not ok:
			continue
		var den := {"id": dens.size(), "pos": pos, "level": Zones.level_at(pos), "size": 3 + rng.randi() % 2,
			"alpha": rng.randf() < 0.5, "alive": [], "respawn_at": 0.0, "cleared": false, "wolves": true}
		dens.append(den)
		_build_den_props(den, rng)


func _build_den_props(den: Dictionary, rng: RandomNumberGenerator) -> void:
	var root := Node3D.new()
	root.name = "Den_%d" % den.id
	add_child(root)
	var rock := StandardMaterial3D.new()
	rock.albedo_color = Color(0.5, 0.55, 0.6)
	rock.roughness = 0.95
	var bone := StandardMaterial3D.new()
	bone.albedo_color = Color(0.9, 0.88, 0.8)
	for i in 6:
		var a := TAU * i / 6.0 + rng.randf_range(-0.3, 0.3)
		var r := rng.randf_range(4.0, 6.5)
		var p: Vector3 = den.pos + Vector3(cos(a) * r, 0, sin(a) * r)
		var s := Vector3(rng.randf_range(1.4, 2.6), rng.randf_range(1.0, 2.2), rng.randf_range(1.2, 2.2))
		p.y = builder.ground(p.x, p.z) + s.y * 0.4
		_static_box(root, p, s, rock, rng.randf() * TAU)
	for i in 5:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 0.08, rng.randf_range(0.4, 0.8))
		mi.mesh = bm
		mi.material_override = bone
		var p: Vector3 = den.pos + Vector3(rng.randf_range(-2.5, 2.5), 0, rng.randf_range(-2.5, 2.5))
		p.y = builder.ground(p.x, p.z) + 0.05
		root.add_child(mi)
		mi.global_position = p
		mi.rotation.y = rng.randf() * TAU


func _host_populate_den(den: Dictionary) -> void:
	den.alive = []
	den.cleared = false
	var n: int = int(den.size) + (1 if den.alpha else 0)
	for i in n:
		var a := TAU * i / float(n) + randf() * 0.4
		var p: Vector3 = den.pos + Vector3(cos(a), 0, sin(a)) * randf_range(1.5, 4.0)
		p.y = builder.ground(p.x, p.z) + 0.3
		var alpha: bool = den.alpha and i == 0
		var id := _next_enemy_id
		_next_enemy_id += 1
		den.alive.append(id)
		Net.all(_rpc_spawn_enemy, [id, WOLF_BASE + int(den.id), int(den.level) + (1 if alpha else 0), den.pos, p, 1.0, alpha, "wolf"])


func _host_populate_all() -> void:
	for c in camps:
		_host_populate_camp(c)
	for d in dens:
		_host_populate_den(d)


## The camp or den an enemy belongs to ({} for event raiders).
func _group_for(camp_id: int) -> Dictionary:
	if camp_id >= WOLF_BASE:
		return dens[camp_id - WOLF_BASE] if camp_id - WOLF_BASE < dens.size() else {}
	if camp_id < camps.size():
		return camps[camp_id]
	return {}


## Debug: teleport next to the closest den that has wolves.
func debug_teleport_to_den() -> void:
	var best: Dictionary = {}
	var best_d := INF
	for d in dens:
		var dist: float = d.pos.distance_to(local_player.global_position)
		if not d.alive.is_empty() and dist < best_d:
			best_d = dist
			best = d
	if best.is_empty():
		return
	var p: Vector3 = best.pos + Vector3(20.0, 0, 0)
	p.y = builder.ground(p.x, p.z) + 1.0
	local_player.global_position = p
	local_player.velocity = Vector3.ZERO
	local_player.cam_yaw.rotation.y = atan2(20.0, 0.0)
	if hud:
		hud.message("[debug] Teleported to wolf den %d (Lv %d)" % [best.id, best.level], Color(0.6, 0.6, 1.0))


func _host_populate_camp(camp: Dictionary) -> void:
	camp.alive = []
	camp.cleared = false
	for i in int(camp.size):
		var a := TAU * i / float(camp.size) + randf() * 0.5
		var p: Vector3 = camp.pos + Vector3(cos(a), 0, sin(a)) * randf_range(3.0, 8.0)
		p.y = builder.ground(p.x, p.z) + 0.3
		var lvl: int = int(camp.level) + (1 if randf() < 0.2 else 0)
		var id := _next_enemy_id
		_next_enemy_id += 1
		camp.alive.append(id)
		Net.all(_rpc_spawn_enemy, [id, int(camp.id), lvl, camp.pos, p, 1.0])


## Host only. Camp raiders use the camp's id; event raiders use EventDirector.CAMP_BASE + event id.
func host_spawn_enemy(camp_id: int, lvl: int, home: Vector3, pos: Vector3, elite := false, kind := "raider") -> Enemy:
	var id := _next_enemy_id
	_next_enemy_id += 1
	Net.all(_rpc_spawn_enemy, [id, camp_id, lvl, home, pos, 1.0, elite, kind])
	return enemies_root.get_node_or_null("E_%d" % id) as Enemy


func _rpc_spawn_enemy(id: int, camp_id: int, lvl: int, home: Vector3, pos: Vector3, hp_frac: float, elite := false, kind := "raider") -> void:
	if enemies_root.has_node("E_%d" % id):
		return
	var e := Enemy.new()
	e.setup(id, camp_id, lvl, home, elite, kind)
	enemies_root.add_child(e)
	e.global_position = pos
	e._net_pos = pos
	e.health = e.max_health * hp_frac
	_next_enemy_id = maxi(_next_enemy_id, id + 1)
	# Every client tracks camp/den membership so a new host can take over cleanly.
	var group := _group_for(camp_id)
	if not group.is_empty():
		if not group.alive.has(id):
			group.alive.append(id)
		group.cleared = false


func on_enemy_died_locally(enemy: Enemy) -> void:
	var group := _group_for(enemy.camp_id)
	if group.is_empty():
		return
	var had: bool = not group.alive.is_empty()
	group.alive.erase(enemy.enemy_id)
	# Every client credits its own player for a camp cleared while they were there.
	if had and group.alive.is_empty() and not group.get("wolves", false) and local_player and local_player.global_position.distance_to(group.pos) < 80.0:
		local_player.contract_progress("camp")


func alert_camp(camp_id: int, attacker: Player) -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.camp_id == camp_id and e.global_position.distance_to(attacker.global_position) < 90.0:
			e.alert(attacker)


func _process(delta: float) -> void:
	if not world_ready:
		return
	if local_player and not local_player.dead:
		_auto_pickup()
	if not Net.is_host():
		return
	_host_timer += delta
	if _host_timer < 2.0:
		return
	_host_timer = 0.0
	var now := Time.get_ticks_msec() / 1000.0
	for c in camps:
		if c.cleared and now >= c.respawn_at and not _player_near(c.pos, 70.0):
			_host_populate_camp(c)
	for d in dens:
		if d.cleared and now >= d.respawn_at and not _player_near(d.pos, 70.0):
			_host_populate_den(d)
	for l in get_tree().get_nodes_in_group("loot"):
		if now - l.spawned_at > LOOT_LIFETIME:
			Net.all(_rpc_loot_taken, [String(l.name), -1])


## Debug builds only: F9 teleports the local player near the closest active camp, facing it.
func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build() or not world_ready or local_player == null:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F9:
		debug_teleport_to_camp()
	# F7: teleport near the closest wolf den.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F7:
		debug_teleport_to_den()
	# F8: teleport next to the closest heat vent.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8 and not vents.is_empty():
		var best: HeatVent = vents[0]
		for v in vents:
			if v.global_position.distance_to(local_player.global_position) < best.global_position.distance_to(local_player.global_position):
				best = v
		var p := best.global_position + Vector3(2.2, 0, 0)
		p.y = builder.ground(p.x, p.z) + 1.0
		local_player.global_position = p
		local_player.velocity = Vector3.ZERO
		hud.message("[debug] Teleported to heat vent %d" % best.vent_id, Color(0.6, 0.6, 1.0))
	# F10 (host): start a random world event 60-90 m away.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F10 and Net.is_host() and events:
		events.start_random("", local_player.global_position, 60.0, 90.0)


func debug_teleport_to_camp() -> void:
	var best: Dictionary = {}
	var best_d := INF
	for c in camps:
		if c.alive.is_empty():
			continue
		var d: float = c.pos.distance_to(local_player.global_position)
		if d < best_d and d > 30.0:
			best_d = d
			best = c
	if best.is_empty():
		return
	var center: Vector3 = best.pos
	var from_dir := (local_player.global_position - center)
	from_dir.y = 0
	from_dir = from_dir.normalized() if from_dir.length() > 0.1 else Vector3.BACK
	var p := center + from_dir * 24.0
	p.y = builder.ground(p.x, p.z) + 1.0
	local_player.global_position = p
	local_player.velocity = Vector3.ZERO
	var to_camp := center - p
	local_player.cam_yaw.rotation.y = atan2(-to_camp.x, -to_camp.z)
	local_player.cam_yaw.global_position = p + Vector3(0, 1.55, 0)
	hud.message("[debug] Teleported to camp %d (Lv %d)" % [best.id, best.level], Color(0.6, 0.6, 1.0))


func _player_near(pos: Vector3, r: float) -> bool:
	for p in get_tree().get_nodes_in_group("players"):
		if p.global_position.distance_to(pos) < r:
			return true
	return false


# ---------------------------------------------------------------- combat
## Called by the local shooter: instant local feedback, damage applied by the host.
## `dtype` (see DamageType) scales the hit by the enemy's resist or weakness to it.
func hit_enemy(enemy: Enemy, dmg: float, crit: bool, pos: Vector3, dtype := "kinetic") -> void:
	dmg *= DamageType.enemy_mult(enemy, dtype)
	FX.damage_number(self, pos, dmg, crit, DamageType.color(dtype) if dtype != "kinetic" else Color.WHITE)
	FX.impact(self, pos, Vector3.UP, Color(0.8, 0.1, 0.1))
	GameData.play_3d("hit", pos, -10.0, 1.3 if crit else 1.0)
	if hud:
		hud.hit_marker(crit)
	if Net.is_host():
		enemy.apply_damage(dmg, local_player)
	else:
		Net.to_host(_rpc_damage_enemy, [String(enemy.name), dmg, Net.my_id()])


## Flashbang: raiders near `pos` mostly miss for `duration` seconds (applied by the host).
func blind_enemies(pos: Vector3, radius: float, duration: float) -> void:
	Net.to_host(_rpc_blind, [pos, radius, duration])


func _rpc_blind(pos: Vector3, radius: float, duration: float) -> void:
	if not Net.is_host():
		return
	var until := Time.get_ticks_msec() / 1000.0 + minf(duration, 6.0)
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.global_position.distance_to(pos) <= minf(radius, 10.0):
			e.blind_until = until


## Marksman's Mark: the host validates and tells every client to show the mark.
func mark_enemy(enemy: Enemy, duration: float) -> void:
	Net.to_host(_rpc_mark, [String(enemy.name), duration])


func _rpc_mark(enemy_name: String, duration: float) -> void:
	if not Net.is_host():
		return
	var e := enemies_root.get_node_or_null(enemy_name) as Enemy
	if e and not e.dead:
		Net.all(e._net_marked, [minf(duration, 12.0)])


## Is the local player allowed to change rig here (spawn area or a cleared camp's fire)?
func can_change_rig(p: Player) -> bool:
	var flat := Vector2(p.global_position.x, p.global_position.z)
	if flat.length() < 30.0 or p.global_position.distance_to(Compass.OUTPOST) < 16.0:
		return true
	for c in camps:
		# Clients only track `alive`; the host also sets `cleared`.
		if (c.cleared or c.alive.is_empty()) and p.global_position.distance_to(c.pos) < 12.0:
			return true
	return false


func _rpc_damage_enemy(enemy_name: String, dmg: float, attacker_id: int) -> void:
	if not Net.is_host():
		return
	var e := enemies_root.get_node_or_null(enemy_name) as Enemy
	var p := players_root.get_node_or_null("P_%d" % attacker_id) as Player
	if e and p and e.global_position.distance_to(p.global_position) < 260.0:
		e.apply_damage(minf(dmg, 500.0), p)


## Host only.
func on_enemy_killed(enemy: Enemy, attacker: Player) -> void:
	if enemy.kind == "wolf":
		_on_wolf_killed(enemy, attacker)
		return
	if enemy.is_structure():
		if attacker:
			Net.to(attacker.peer_id, attacker.grant_xp, [20 + enemy.level * 8, 0, true, false, enemy.kind])
		if events:
			events.host_on_enemy_killed(enemy, attacker)
		return
	var lvl := enemy.level
	if attacker:
		Net.to(attacker.peer_id, attacker.grant_xp, [18 + lvl * 7, randi_range(4, 12) * lvl, true, enemy.elite])
		Net.all(_rpc_feed, ["%s killed a Lv %d Raider" % [attacker.display_name, lvl]])
	var pos := enemy.global_position
	if _loot_rng.randf() < 0.45:
		_host_spawn_loot(pos, {"kind": "weapon", "weapon": GameData.roll_weapon(_loot_rng, lvl)})
	if _loot_rng.randf() < (0.6 if enemy.elite else 0.2):
		_host_spawn_loot(pos, {"kind": "gear", "item": Gear.roll_gear(_loot_rng, lvl, 2 if enemy.elite else 0)})
	if _loot_rng.randf() < 0.65:
		var t: String = GameData.WEAPON_TYPES.keys()[_loot_rng.randi() % GameData.WEAPON_TYPES.size()]
		var amt: int = {"pistol": 24, "smg": 60, "rifle": 45, "shotgun": 10}[t]
		_host_spawn_loot(pos, {"kind": "ammo", "ammo_type": t, "amount": amt})
	if _loot_rng.randf() < 0.35:
		_host_spawn_loot(pos, {"kind": "cash", "amount": randi_range(5, 20) * lvl})
	if _loot_rng.randf() < 0.25:
		_host_spawn_loot(pos, {"kind": "health", "amount": 40})
	if enemy.elite:
		_host_spawn_loot(pos, {"kind": "heatcore", "amount": _loot_rng.randi_range(2, 4)})
	elif _loot_rng.randf() < 0.04:
		_host_spawn_loot(pos, {"kind": "heatcore", "amount": 1})
	if enemy.camp_id >= camps.size():
		if events:
			events.host_on_enemy_killed(enemy, attacker)
		return
	var camp: Dictionary = camps[enemy.camp_id]
	camp.alive.erase(enemy.enemy_id)
	if camp.alive.is_empty() and not camp.cleared:
		camp.cleared = true
		camp.respawn_at = Time.get_ticks_msec() / 1000.0 + CAMP_RESPAWN
		_host_spawn_loot(camp.pos + Vector3(0, 0, 1.5), {"kind": "weapon", "weapon": GameData.roll_weapon(_loot_rng, int(camp.level) + 1, 1)})
		_host_spawn_loot(camp.pos + Vector3(1.5, 0, 0), {"kind": "gear", "item": Gear.roll_gear(_loot_rng, int(camp.level) + 1, 1)})
		_host_spawn_loot(camp.pos + Vector3(-1.5, 0, 0), {"kind": "heatcore", "amount": 1})
		Net.all(_rpc_feed, ["Camp cleared! A reward dropped by the campfire."])


## Host only. Wolves carry no guns: less loot, but alphas carry heatcore and gear.
func _on_wolf_killed(enemy: Enemy, attacker: Player) -> void:
	var lvl := enemy.level
	if attacker:
		Net.to(attacker.peer_id, attacker.grant_xp, [14 + lvl * 5, randi_range(2, 6) * lvl, true, enemy.elite, "wolf"])
		Net.all(_rpc_feed, ["%s killed a Lv %d %s" % [attacker.display_name, lvl, "Pack Alpha" if enemy.elite else "Ice-wolf"]])
	var pos := enemy.global_position
	if _loot_rng.randf() < 0.2:
		var t: String = GameData.WEAPON_TYPES.keys()[_loot_rng.randi() % GameData.WEAPON_TYPES.size()]
		_host_spawn_loot(pos, {"kind": "ammo", "ammo_type": t, "amount": {"pistol": 24, "smg": 60, "rifle": 45, "shotgun": 10}[t]})
	if _loot_rng.randf() < 0.2:
		_host_spawn_loot(pos, {"kind": "health", "amount": 30})
	if _loot_rng.randf() < 0.25:
		_host_spawn_loot(pos, {"kind": "cash", "amount": randi_range(3, 10) * lvl})
	if enemy.elite:
		_host_spawn_loot(pos, {"kind": "gear", "item": Gear.roll_gear(_loot_rng, lvl, 2)})
		_host_spawn_loot(pos, {"kind": "heatcore", "amount": _loot_rng.randi_range(1, 2)})
	elif _loot_rng.randf() < 0.1:
		_host_spawn_loot(pos, {"kind": "gear", "item": Gear.roll_gear(_loot_rng, lvl)})
	var den := _group_for(enemy.camp_id)
	if den.is_empty():
		if events:
			events.host_on_enemy_killed(enemy, attacker)
		return
	den.alive.erase(enemy.enemy_id)
	if den.alive.is_empty() and not den.cleared:
		den.cleared = true
		den.respawn_at = Time.get_ticks_msec() / 1000.0 + DEN_RESPAWN
		Net.all(_rpc_feed, ["A wolf pack has been driven off. They'll be back."])


func _rpc_feed(text: String) -> void:
	if hud:
		hud.message(text)


# ---------------------------------------------------------------- loot
func _host_spawn_loot(pos: Vector3, data: Dictionary) -> void:
	var id := _next_loot_id
	_next_loot_id += 1
	var a := _loot_rng.randf() * TAU
	var p := pos + Vector3(cos(a), 0, sin(a)) * _loot_rng.randf_range(0.6, 1.8)
	p.y = builder.ground(p.x, p.z)
	Net.all(_rpc_spawn_loot, [id, p, data])


func _rpc_spawn_loot(id: int, pos: Vector3, data: Dictionary) -> void:
	if loot_root.has_node("L_%d" % id):
		return
	var l := LootDrop.new()
	l.setup(id, data)
	loot_root.add_child(l)
	l.global_position = pos
	_next_loot_id = maxi(_next_loot_id, id + 1)
	if data.kind in ["weapon", "gear"] and Gear.item_rarity(item_of(data)) >= 4 and local_player and local_player.global_position.distance_to(pos) < 60.0:
		GameData.play_ui("legendary", -2.0)


## The weapon or gear dictionary inside a loot payload ({} for ammo/cash/health).
static func item_of(data: Dictionary) -> Dictionary:
	match data.get("kind", ""):
		"weapon":
			return data.weapon
		"gear":
			return data.item
	return {}


## `items_only`: only weapons and gear (the pickups that need E).
func loot_near(pos: Vector3, radius: float, items_only := false) -> LootDrop:
	var best: LootDrop = null
	var best_d := radius
	for l in get_tree().get_nodes_in_group("loot"):
		if items_only and not (l.data.kind in ["weapon", "gear"]):
			continue
		var d: float = l.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = l
	return best


func try_interact(p: Player) -> void:
	if p.vehicle and transit:
		transit.try_interact(p)
		return
	var npc := npc_near(p)
	if npc:
		npc.talk()
		return
	if hud and p.global_position.distance_to(bounty_board_pos) < BOARD_RANGE:
		hud.toggle_bounties()
		return
	if hud and p.global_position.distance_to(reactor_gate_pos) < GATE_RANGE:
		enter_reactor()
		return
	var l := loot_near(p.global_position, PICKUP_RANGE, true)
	if l == null:
		if transit and transit.try_interact(p):
			return
		var v := vent_near(p)
		if v:
			if v.is_ready():
				v.start_extract(p)
			else:
				var left := int(v.cooldown_left())
				hud.message("This vent is still recovering (%d:%02d)." % [left / 60, left % 60], Color(0.8, 0.8, 0.8))
		return
	var room: bool = p.inventory.has_room() or (l.data.kind == "gear" and p.inventory.gear.get(l.data.item.slot, {}).is_empty())
	if not room:
		hud.message("Backpack full - drop something first (Tab).", Color(1, 0.6, 0.3))
		GameData.play_ui("empty")
		return
	_request_pickup(l)


func _auto_pickup() -> void:
	var l := loot_near(local_player.global_position, AUTO_PICKUP_RANGE)
	if l == null or l.data.kind in ["weapon", "gear"]:
		return
	if l.data.kind == "health" and local_player.health >= local_player.max_health:
		return
	if l.data.kind == "ammo" and int(local_player.inventory.ammo.get(l.data.ammo_type, 0)) >= Inventory.MAX_AMMO.get(l.data.ammo_type, 999):
		return
	_request_pickup(l)


func _request_pickup(l: LootDrop) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _pending_pickups.get(l.name, 0.0) > now:
		return
	_pending_pickups[l.name] = now + 1.0
	Net.to_host(_rpc_request_pickup, [String(l.name), Net.my_id()])


func _rpc_request_pickup(loot_name: String, client_id: int) -> void:
	if not Net.is_host():
		return
	var l := loot_root.get_node_or_null(loot_name) as LootDrop
	if l == null or l.is_queued_for_deletion():
		return
	var p := players_root.get_node_or_null("P_%d" % client_id) as Player
	if p and p.global_position.distance_to(l.global_position) > PICKUP_RANGE + 2.0:
		return
	if l.data.kind == "crate" and events:
		events.host_crate_found(int(l.data.get("event", 0)), client_id)
	Net.all(_rpc_loot_taken, [loot_name, client_id])


func _rpc_loot_taken(loot_name: String, client_id: int) -> void:
	var l := loot_root.get_node_or_null(loot_name) as LootDrop
	if l == null:
		return
	if client_id == Net.my_id() and local_player:
		_apply_loot(l.data)
	l.remove_from_group("loot")
	l.queue_free()


func _apply_loot(data: Dictionary) -> void:
	var inv := local_player.inventory
	match data.kind:
		"weapon":
			var w: Dictionary = data.weapon.duplicate()
			if inv.add_weapon(w):
				hud.message("Picked up %s (%s)" % [w.name, GameData.rarity_name(w.rarity)], GameData.rarity_color(w.rarity))
				GameData.play_ui("pickup_weapon", -2.0)
				local_player.model.one_shot("pickup", 2.0)
		"gear":
			var g: Dictionary = data.item.duplicate(true)
			if inv.add_item(g):
				var where := "equipped" if inv.gear.get(g.slot, {}) == g else "backpack"
				hud.message("Picked up %s (%s %s, %s)" % [g.name, GameData.rarity_name(g.rarity), Gear.SLOT_NAMES[g.slot], where], GameData.rarity_color(g.rarity))
				GameData.play_ui("pickup_weapon", -2.0)
				local_player.model.one_shot("pickup", 2.0)
		"ammo":
			inv.add_ammo(data.ammo_type, int(data.amount))
			GameData.play_ui("pickup_ammo", -8.0)
		"cash":
			inv.cash += int(data.amount)
			inv.changed.emit()
			GameData.play_ui("pickup_cash", -6.0)
		"health":
			local_player.heal(float(data.amount))
			GameData.play_ui("pickup_health", -6.0)
		"heatcore":
			inv.add_heatcore(int(data.amount))
			hud.message("+%d heatcore (%d total)" % [int(data.amount), inv.heatcore], Color(1.0, 0.6, 0.25))
			GameData.play_ui("legendary", -8.0)
		"parts":
			inv.parts += int(data.amount)
			inv.changed.emit()
			hud.message("+%d parts (%d total)" % [int(data.amount), inv.parts], Color(0.8, 0.8, 0.7))
			GameData.play_ui("pickup_ammo", -6.0)
		"shard":
			if Shards.valid(str(data.key)):
				inv.add_shard(str(data.key))
				hud.message("Picked up a %s (K to socket it)" % Shards.name_of(str(data.key)), Shards.tint(str(data.key)))
				GameData.play_ui("legendary", -8.0)
		"drill":
			inv.add_drill(str(data.size))
			hud.message("Picked up a %s drill rig kit (J to deploy on hot ground)" % str(data.size), Color(1.0, 0.7, 0.35))
			GameData.play_ui("pickup_weapon", -4.0)
		"crate":
			hud.message("Sled crate recovered!", Color(0.6, 0.85, 1.0))
			GameData.play_ui("pickup_weapon", -4.0)
	inv.save()


## Called from the inventory screen.
func drop_weapon(w: Dictionary) -> void:
	var pos := local_player.global_position - local_player.global_basis.z * 1.2
	Net.to_host(_rpc_drop_weapon, [pos, w])


func _rpc_drop_weapon(pos: Vector3, w: Dictionary) -> void:
	if Net.is_host():
		_host_spawn_loot(pos, {"kind": "gear", "item": w} if Gear.is_gear(w) else {"kind": "weapon", "weapon": w})


# ---------------------------------------------------------------- late join
func _rpc_request_snapshot(client_id: int) -> void:
	if not Net.is_host():
		return
	var enemies := []
	for e in get_tree().get_nodes_in_group("enemies"):
		enemies.append([e.enemy_id, e.camp_id, e.level, e.home, e.global_position, e.health / e.max_health, e.elite, e.kind])
	var loot := []
	for l in get_tree().get_nodes_in_group("loot"):
		loot.append([l.loot_id, l.global_position, l.data])
	Net.to(client_id, _rpc_snapshot, [enemies, loot, events.snapshot() if events else []])


func _rpc_snapshot(enemies: Array, loot: Array, event_list: Array = []) -> void:
	print("[Net] snapshot: %d enemies, %d loot, %d events" % [enemies.size(), loot.size(), event_list.size()])
	for e in enemies:
		_rpc_spawn_enemy(e[0], e[1], e[2], e[3], e[4], e[5], e[6] if e.size() > 6 else false, e[7] if e.size() > 7 else "raider")
	for l in loot:
		_rpc_spawn_loot(l[0], l[1], l[2])
	if events:
		events.load_snapshot(event_list)
