extends Node
## Thin networking layer over GD-Sync. Everything in the game talks to Net, never to
## GDSync directly, so the transport can later be swapped for a dedicated server.
##
## Modes:
##  OFFLINE - solo, no networking; this client is the host.
##  LOCAL   - GD-Sync LAN multiplayer (no API keys needed).
##  ONLINE  - GD-Sync cloud (needs public/private keys in Project > Tools > GD-Sync).
##  DEDICATED - Godot high-level multiplayer (ENet) to our own authoritative headless
##              server (SRV54). The server is peer 1 and always the host.
##
## A GD-Sync "world" is a lobby (a shard). Joining tries shard 1, creates it if missing,
## and moves to the next shard when one is full. A dedicated world is one server process
## (one per port).
##
## Server: `godot --headless -- --server-mode [--port=7777] [--seed=N]`.
## Client override: `-- --server=host:port`.

signal session_ready
signal session_failed(message: String)
signal status(message: String)
signal peer_joined(client_id: int)
signal peer_left(client_id: int)
signal host_changed(i_am_host: bool)

enum Mode { OFFLINE, LOCAL, ONLINE, DEDICATED }

const WORLD_PREFIX := "icerise_world_"
const MAX_SHARDS := 9
const PLAYERS_PER_SHARD := 32
const DEFAULT_SERVER := "54.39.105.5"
const DEFAULT_PORT := 7777
const PROTOCOL := 8  # 2: ice-wolves (enemy kind in spawn/snapshot, grant_xp kind, _net_bite)
                      # 3: rig specializations (new rig ids in _net_rig, Rig._net_surge)
                      # 4: damage types (Player.take_damage gets a third arg, the damage type)
                      # 5: drill rigs + new events (EventDirector._rpc_start extra, _rpc_progress hp,
                      #    _rpc_fx, _rpc_notice, _rpc_request_drill; structure enemy kinds)
                      # 6: travel (Transit seats/pads/snapshot, Vehicle._net_state, Glider._net_glide)
                      # 7: bounties clock + instance in _cl_welcome, Rimewyrm boss, Sunk Reactor
                      #    (World._rpc_request_instance/_rpc_go_instance, Instance._rpc_phase)
                      # 8: new world colliders (Blender trees/rocks, ice shards) and the higher
                      #    Meshy shuttle dock; server and clients must build the same world

var mode: Mode = Mode.OFFLINE
## Server clock minus ours (dedicated server only); bounty resets use server_time().
var clock_offset := 0.0


func server_time() -> float:
	return Time.get_unix_time_from_system() + clock_offset


## "" in the open world; "reactor" inside a Sunk Reactor instance (server: --instance=reactor,
## clients learn it from the welcome; solo: travel_solo()).
var instance := ""
## Where to go back to after an instance (the open-world server we came from).
var home_address := ""
var home_port := 0
## Set while switching servers: the next welcome loads the World scene again.
var _reload_on_welcome := false


## Client: leave this server for another (an instance, or back home). Saves first.
func travel(address: String, port: int) -> void:
	print("[Net] travel to %s:%d" % [address, port])
	in_session = false
	_reload_on_welcome = true
	server_address = address
	server_port = port
	_start_dedicated_client()


func traveling() -> bool:
	return _reload_on_welcome


## Solo / offline: enter or leave an instance without a server.
func travel_solo(p_instance: String) -> void:
	instance = p_instance
	in_session = true
	get_tree().change_scene_to_file("res://game/world/World.tscn")
## True in the headless dedicated server process.
var is_server := false
var server_address := DEFAULT_SERVER
var server_port := DEFAULT_PORT
var _exposed := {}          # method name -> true (dedicated mode only accepts these)
var _enet_connected := false
var player_name := "Player"
var world_seed := 20261202
var shard := 1
var in_session := false
var _signals_connected := false
## Online account sign-in, set by the menu before start(). Empty email = guest (local saves).
var login_email := ""
var login_password := ""
## Non-empty: create this account (username) before logging in.
var create_username := ""
## Non-empty: confirm the account's email with this code before logging in.
var verify_code := ""
## True: only ask GD-Sync to email a new verification code, then return to the menu.
var resend_code_only := false


func is_online() -> bool:
	return mode != Mode.OFFLINE


func is_host() -> bool:
	if mode == Mode.DEDICATED:
		return is_server
	return not is_online() or GDSync.is_host()


func my_id() -> int:
	if mode == Mode.DEDICATED:
		return multiplayer.get_unique_id()
	return 1 if not is_online() else GDSync.get_client_id()


func host_id() -> int:
	if mode == Mode.DEDICATED:
		return 1
	return 1 if not is_online() else GDSync.get_host()


func sender_id() -> int:
	if mode == Mode.DEDICATED:
		var s := multiplayer.get_remote_sender_id()
		return s if s != 0 else my_id()
	return my_id() if not is_online() else GDSync.get_sender_id()


func clients() -> Array:
	if mode == Mode.DEDICATED:
		return Array(multiplayer.get_peers()).filter(func(p): return p != 1) + ([] if is_server else [my_id()])
	return [1] if not is_online() else GDSync.lobby_get_all_clients()


func world_name() -> String:
	if mode == Mode.DEDICATED:
		return "SRV54:%d" % server_port if server_address == DEFAULT_SERVER else "%s:%d" % [server_address, server_port]
	return WORLD_PREFIX + str(shard)


# ---------------------------------------------------------------- session
func start(p_mode: int, p_name: String) -> void:
	mode = p_mode as Mode
	player_name = p_name if p_name.strip_edges() != "" else "Player"
	shard = 1
	in_session = false
	if mode == Mode.OFFLINE:
		world_seed = 20261202
		in_session = true
		session_ready.emit.call_deferred()
		return
	if mode == Mode.DEDICATED:
		# Account sign-in (HTTPS API on SRV54) happens before joining the game server.
		if login_email != "":
			status.emit("Signing in...")
			var err: String = await CloudSave.login_flow()
			if err != "":
				print("[Cloud] sign-in stopped: %s" % err)
				session_failed.emit(err)
				return
			player_name = CloudSave.username
		_start_dedicated_client()
		return
	_connect_signals()
	status.emit("Connecting...")
	if mode == Mode.LOCAL:
		GDSync.start_local_multiplayer()
	else:
		GDSync.start_multiplayer()


func _ready() -> void:
	# CloudSave is autoloaded after Net; connect once every autoload is in the tree.
	(func(): CloudSave.status.connect(func(m: String): status.emit(m))).call_deferred()
	var server_mode := false
	for a in Array(OS.get_cmdline_args()) + Array(OS.get_cmdline_user_args()):
		if a == "--server-mode":
			server_mode = true
		elif a.begins_with("--port="):
			server_port = int(a.trim_prefix("--port="))
		elif a.begins_with("--instance="):
			instance = a.trim_prefix("--instance=")
		elif a.begins_with("--seed="):
			world_seed = int(a.trim_prefix("--seed="))
		elif a.begins_with("--server="):
			var hp: String = a.trim_prefix("--server=")
			var i := hp.rfind(":")
			if i > 0:
				server_address = hp.substr(0, i)
				server_port = int(hp.substr(i + 1))
			else:
				server_address = hp
	if server_mode:
		_drop_editor_tooling.call_deferred()   # root is still adding autoloads
		_start_server.call_deferred()


## Dedicated servers run on the editor binary, so the MCP tooling autoloads (godot_mcp_toolkit's
## runtime server on 127.0.0.1:6570, godot_ai's debugger log ferry) would start in every server
## process: only the first of five on one host could bind the port, and the rest spam debugger
## errors. Remove them; their _exit_tree closes the listener and unhooks the logger.
func _drop_editor_tooling() -> void:
	for n in ["MCPRuntimeServer", "_mcp_game_helper"]:
		var node := get_tree().root.get_node_or_null(n)
		if node:
			node.get_parent().remove_child(node)
			node.queue_free()
			print("[Server] editor tooling autoload %s removed" % n)


func stop() -> void:
	if mode == Mode.DEDICATED:
		_close_peer()
	elif is_online():
		GDSync.lobby_leave()
		GDSync.stop_multiplayer()
	CloudSave.reset()
	login_password = ""
	in_session = false
	instance = ""
	mode = Mode.OFFLINE


func _connect_signals() -> void:
	if _signals_connected:
		return
	_signals_connected = true
	GDSync.connected.connect(_on_connected)
	GDSync.connection_failed.connect(func(err: int): session_failed.emit("Connection failed (error %d). Online play needs GD-Sync API keys." % err))
	GDSync.disconnected.connect(_on_disconnected)
	GDSync.lobby_joined.connect(_on_lobby_joined)
	GDSync.lobby_join_failed.connect(_on_lobby_join_failed)
	GDSync.lobby_created.connect(_on_lobby_created)
	GDSync.lobby_creation_failed.connect(_on_lobby_creation_failed)
	GDSync.client_joined.connect(_on_client_joined)
	GDSync.client_left.connect(_on_client_left)
	GDSync.host_changed.connect(_on_host_changed)


func _on_disconnected() -> void:
	if in_session:
		session_failed.emit("Disconnected from server.")


func _on_lobby_created(_lobby: String) -> void:
	GDSync.lobby_join(world_name())


func _on_client_joined(id: int) -> void:
	if in_session and id != my_id():
		print("[Net] peer joined %d" % id)
		peer_joined.emit(id)


func _on_client_left(id: int) -> void:
	if in_session:
		peer_left.emit(id)


func _on_host_changed(me: bool, _id: int) -> void:
	host_changed.emit(me)


func _on_connected() -> void:
	if mode == Mode.ONLINE and login_email != "":
		if resend_code_only:
			session_failed.emit(await CloudSave.resend_code(login_email, login_password))
			return
		var err: String
		if verify_code != "":
			err = await CloudSave.verify_and_sign_in(login_email, verify_code, login_password)
		elif create_username != "":
			err = await CloudSave.create_and_sign_in(login_email, create_username, login_password)
		else:
			err = await CloudSave.sign_in(login_email, login_password)
		if err == "":
			err = await CloudSave.fetch()
		if err != "":
			print("[Cloud] sign-in stopped: %s" % err)
			session_failed.emit(err)
			return
		player_name = CloudSave.username
	GDSync.player_set_username(player_name)
	status.emit("Joining %s..." % world_name())
	GDSync.lobby_join(world_name())


func _on_lobby_join_failed(_lobby: String, _err: int) -> void:
	# Lobby missing (or full / closed): try to create it. If creation fails too, it
	# exists but is full, so move on to the next shard.
	status.emit("Creating %s..." % world_name())
	var seed_value := randi()
	GDSync.lobby_create(world_name(), "", true, PLAYERS_PER_SHARD, {"game": "icerise"}, {"seed": seed_value})


func _on_lobby_creation_failed(_lobby: String, _err: int) -> void:
	shard += 1
	if shard > MAX_SHARDS:
		session_failed.emit("All worlds are full.")
		return
	status.emit("World full, trying %s..." % world_name())
	GDSync.lobby_join(world_name())


func _on_lobby_joined(_lobby: String) -> void:
	world_seed = int(GDSync.lobby_get_data("seed", 20261202))
	# Cloud lobbies elect the host just after the join; wait for it so the world
	# knows who simulates enemies.
	if mode == Mode.ONLINE and GDSync.get_host() <= 0:
		status.emit("Waiting for host...")
		var t := get_tree().create_timer(6.0)
		while GDSync.get_host() <= 0 and t.time_left > 0.0:
			await get_tree().process_frame
	in_session = true
	status.emit("Joined %s" % world_name())
	print("[Net] joined %s mode=%d host=%s id=%d seed=%d" % [world_name(), mode, GDSync.is_host(), my_id(), world_seed])
	session_ready.emit()


# ---------------------------------------------------------------- dedicated server
func _start_server() -> void:
	mode = Mode.DEDICATED
	is_server = true
	player_name = "Server"
	Engine.max_fps = 60   # headless would otherwise spin the idle loop at 100% CPU
	in_session = true
	print("[Server] building world, seed=%d" % world_seed)
	get_tree().change_scene_to_file("res://game/world/World.tscn")


## Server: called by World once the world is built, so nobody joins a half-built world.
func server_listen() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(server_port, PLAYERS_PER_SHARD)
	if err != OK:
		printerr("[Server] cannot listen on UDP %d (error %d)" % [server_port, err])
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = peer
	_connect_mp_signals()
	print("[Server] listening on UDP %d, seed=%d, protocol=%d" % [server_port, world_seed, PROTOCOL])


func _start_dedicated_client() -> void:
	_close_peer()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(server_address, server_port)
	if err != OK:
		session_failed.emit.call_deferred("Could not start a connection to %s:%d (error %d)." % [server_address, server_port, err])
		return
	multiplayer.multiplayer_peer = peer
	_connect_mp_signals()
	status.emit("Connecting to %s..." % world_name())


func _close_peer() -> void:
	_enet_connected = false
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func _connect_mp_signals() -> void:
	if multiplayer.peer_connected.is_connected(_on_mp_peer_connected):
		return
	multiplayer.peer_connected.connect(_on_mp_peer_connected)
	multiplayer.peer_disconnected.connect(_on_mp_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_mp_connected)
	multiplayer.connection_failed.connect(_on_mp_failed)
	multiplayer.server_disconnected.connect(_on_mp_server_disconnected)


func _on_mp_peer_connected(id: int) -> void:
	if mode != Mode.DEDICATED or id == 1:
		return
	if is_server:
		print("[Server] peer connected %d" % id)
	if in_session:
		peer_joined.emit(id)


func _on_mp_peer_disconnected(id: int) -> void:
	if mode != Mode.DEDICATED or id == 1:
		return
	if is_server:
		print("[Server] peer left %d" % id)
	if in_session:
		peer_left.emit(id)


func _on_mp_connected() -> void:
	_enet_connected = true
	status.emit("Joining %s..." % world_name())
	_srv_join.rpc_id(1, PROTOCOL, player_name)


func _on_mp_failed() -> void:
	if mode == Mode.DEDICATED:
		session_failed.emit("Could not reach the server %s:%d." % [server_address, server_port])


func _on_mp_server_disconnected() -> void:
	if mode == Mode.DEDICATED:
		if _reload_on_welcome:
			return   # we closed it ourselves to switch servers
		session_failed.emit("Disconnected from server." if in_session else "The server closed the connection.")
		in_session = false


## Client -> server handshake.
@rpc("any_peer", "call_remote", "reliable")
func _srv_join(protocol: int, p_name: String) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if protocol != PROTOCOL:
		_cl_rejected.rpc_id(id, "Version mismatch (server %d, client %d). Update the game." % [PROTOCOL, protocol])
		get_tree().create_timer(1.0).timeout.connect(_kick.bind(id))
		return
	if instance != "":
		var w := get_tree().root.get_node_or_null("World")
		var inst: Instance = w.instance if w else null
		var full := w != null and w.get_tree().get_nodes_in_group("players").size() >= Instance.PARTY_MAX
		if inst == null or inst.locked() or full:
			_cl_rejected.rpc_id(id, "That reactor run has already started (or is full).")
			get_tree().create_timer(1.0).timeout.connect(_kick.bind(id))
			return
	print("[Server] %d joined as '%s'" % [id, p_name.left(16)])
	_cl_welcome.rpc_id(id, world_seed, Time.get_unix_time_from_system(), instance)


func _kick(id: int) -> void:
	if _enet_ready() and id in multiplayer.get_peers():
		multiplayer.multiplayer_peer.disconnect_peer(id)


@rpc("authority", "call_remote", "reliable")
func _cl_welcome(seed_value: int, server_unix := 0.0, p_instance := "") -> void:
	world_seed = seed_value
	instance = p_instance
	if instance == "":
		home_address = server_address
		home_port = server_port
	if server_unix > 0.0:
		clock_offset = server_unix - Time.get_unix_time_from_system()
		print("[Net] server clock offset %.1f s" % clock_offset)
	in_session = true
	status.emit("Joined %s" % world_name())
	print("[Net] joined %s mode=%d id=%d seed=%d%s" % [world_name(), mode, my_id(), world_seed, " instance=" + instance if instance != "" else ""])
	if _reload_on_welcome:
		_reload_on_welcome = false
		get_tree().change_scene_to_file("res://game/world/World.tscn")
	session_ready.emit()


@rpc("authority", "call_remote", "reliable")
func _cl_rejected(message: String) -> void:
	session_failed.emit(message)


## Generic remote call: run `method` on the node at `path` (exposed methods only).
@rpc("any_peer", "call_remote", "reliable")
func _r(path: NodePath, method: StringName, args: Array) -> void:
	_dispatch(path, method, args)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _u(path: NodePath, method: StringName, args: Array) -> void:
	_dispatch(path, method, args)


func _dispatch(path: NodePath, method: StringName, args: Array) -> void:
	if not _exposed.has(method):
		return
	var n := get_node_or_null(path)
	if n == null or not n.has_method(method):
		return   # not loaded here yet (e.g. still in the menu) or already freed
	n.callv(method, args)


func _send(target: int, c: Callable, args: Array, reliable: bool) -> void:
	var obj := c.get_object() as Node
	if obj == null or not obj.is_inside_tree() or not _enet_ready():
		return
	if _reload_on_welcome and not is_server:
		return   # switching servers: the old world must not talk to the new one
	var path := obj.get_path()
	var m := c.get_method()
	if target == 0:
		if reliable:
			_r.rpc(path, m, args)
		else:
			_u.rpc(path, m, args)
	elif reliable:
		_r.rpc_id(target, path, m, args)
	else:
		_u.rpc_id(target, path, m, args)


func _enet_ready() -> bool:
	var p := multiplayer.multiplayer_peer
	return p != null and not p is OfflineMultiplayerPeer and p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


# ---------------------------------------------------------------- remote calls
## Must be called (on every client) for any method invoked remotely.
func expose(callables: Array) -> void:
	for c in callables:
		_exposed[(c as Callable).get_method()] = true
	if not is_online() or mode == Mode.DEDICATED:
		return
	for c in callables:
		GDSync.expose_func(c)


## Run on every client, including this one.
func all(c: Callable, args: Array = []) -> void:
	c.callv(args)
	others(c, args)


## Run on every other client.
func others(c: Callable, args: Array = [], reliable := true) -> void:
	if not is_online():
		return
	if mode == Mode.DEDICATED:
		_send(0, c, args, reliable)
		return
	# GD-Sync signs unreliable packets with the private API key; in LAN mode without
	# keys that spams "Key must not be empty" every packet, so LAN sends everything reliably.
	if reliable or mode == Mode.LOCAL:
		GDSync.call_func.callv([c] + args)
	else:
		GDSync.call_func_unreliable.callv([c] + args)


## Run on one client (locally if it is us).
func to(client_id: int, c: Callable, args: Array = []) -> void:
	if client_id == my_id() or not is_online():
		c.callv(args)
	elif mode == Mode.DEDICATED:
		_send(client_id, c, args, true)
	else:
		GDSync.call_func_on.callv([client_id, c] + args)


func to_host(c: Callable, args: Array = []) -> void:
	to(host_id(), c, args)
