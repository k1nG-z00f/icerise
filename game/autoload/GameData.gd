extends Node
## Static game data: rarities, weapon bases, loot rolls, input map, sound helpers.

const SFX_DIR := "res://Sound FX Starter Pack Vol. 1/"

const RARITIES: Array[Dictionary] = [
	{"name": "Common",    "color": Color(0.82, 0.82, 0.82), "mult": 1.00, "weight": 60.0},
	{"name": "Uncommon",  "color": Color(0.30, 0.90, 0.35), "mult": 1.15, "weight": 25.0},
	{"name": "Rare",      "color": Color(0.25, 0.55, 1.00), "mult": 1.35, "weight": 10.0},
	{"name": "Epic",      "color": Color(0.72, 0.30, 1.00), "mult": 1.60, "weight": 4.0},
	{"name": "Legendary", "color": Color(1.00, 0.60, 0.10), "mult": 2.00, "weight": 1.0},
]

const WEAPON_TYPES := {
	"pistol":  {"name": "Pistol",  "damage": 18.0, "rpm": 320.0, "mag": 12, "reload": 1.2, "spread": 0.6, "range": 120.0, "pellets": 1, "auto": false, "sound": "Hollywood/Titan Handgun.wav"},
	"smg":     {"name": "SMG",     "damage": 8.0,  "rpm": 820.0, "mag": 32, "reload": 1.6, "spread": 2.2, "range": 70.0,  "pellets": 1, "auto": true,  "sound": "Steampunk/Steampunk Gun.wav"},
	"rifle":   {"name": "Rifle",   "damage": 20.0, "rpm": 480.0, "mag": 26, "reload": 2.0, "spread": 0.9, "range": 220.0, "pellets": 1, "auto": true,  "sound": "Sci-Fi/Pulse Sniper.wav"},
	"shotgun": {"name": "Shotgun", "damage": 10.0, "rpm": 85.0,  "mag": 6,  "reload": 2.4, "spread": 6.0, "range": 45.0,  "pellets": 8, "auto": false, "sound": "Hollywood/Mini Rocket Shot.wav"},
}

const PREFIXES := ["Rusty", "Trusty", "Savage", "Swift", "Heavy", "Brutal", "Precise", "Vicious", "Feral", "Hallowed"]

const SFX := {
	"reload": "Hollywood/Heavy Gun Reload.wav",
	"hit": "Medieval/Arrow Hit.wav",
	"hurt": "Retro/Damage.wav",
	"death": "Hollywood/Deathpunch.wav",
	"pickup_weapon": "Medieval/Equip.wav",
	"pickup_cash": "Medieval/Loot Gold.wav",
	"pickup_health": "Retro/Heal.wav",
	"pickup_ammo": "Sci-Fi/Turret Reload.wav",
	"legendary": "Hollywood/Reward.wav",
	"level_up": "Jingles & Stingers/Level Up.wav",
	"ui_click": "UI & Menus/Select.wav",
	"ui_open": "UI & Menus/Inventory.wav",
	"ui_hover": "UI & Menus/Hover Over.wav",
	"ui_start": "UI & Menus/Start.wav",
	"ui_back": "UI & Menus/Quit Out.wav",
	"ui_map": "UI & Menus/Map.wav",
	"ui_notify": "UI & Menus/Notification.wav",
	"empty": "UI & Menus/Error.wav",
	"respawn": "Jingles & Stingers/Load In.wav",
	"ambient": "Environment/Grassy Field Loop.wav",
}

var _stream_cache := {}
var _next_item_id := 0


func _ready() -> void:
	_migrate_old_user_data()
	_setup_input()
	if DisplayServer.get_name() != "headless":
		# Merged into the engine default so Controls under CanvasLayers (the HUD) get it too.
		ThemeDB.get_default_theme().merge_with(UITheme.get_theme())
		ThemeDB.fallback_font_size = 16
		Settings.apply()


## The game was renamed (GD_Firefall -> IceRise), which moved Godot's user:// folder.
## Copy saves/settings across once, renaming "firefall_*" files to "icerise_*".
func _migrate_old_user_data() -> void:
	var new_dir := OS.get_user_data_dir()
	var old_dir := new_dir.get_base_dir().path_join("GD_Firefall")
	var marker := new_dir.path_join(".migrated_from_gd_firefall")
	if new_dir == old_dir or FileAccess.file_exists(marker) or not DirAccess.dir_exists_absolute(old_dir):
		return
	var copied := _copy_tree(old_dir, new_dir)
	var f := FileAccess.open(marker, FileAccess.WRITE)
	if f:
		f.store_string("copied %d files from %s\n" % [copied, old_dir])
	print("[GameData] migrated %d files from the old GD_Firefall data folder" % copied)


func _copy_tree(from: String, to: String) -> int:
	DirAccess.make_dir_recursive_absolute(to)
	var n := 0
	for sub in DirAccess.get_directories_at(from):
		if sub.begins_with(".") or sub == "logs" or sub == "shader_cache" or sub == "vulkan":
			continue
		n += _copy_tree(from.path_join(sub), to.path_join(sub))
	for file in DirAccess.get_files_at(from):
		var dest_name: String = ("icerise_" + file.trim_prefix("firefall_")) if file.begins_with("firefall_") else file
		var dest := to.path_join(dest_name)
		if not FileAccess.file_exists(dest) and DirAccess.copy_absolute(from.path_join(file), dest) == OK:
			n += 1
	return n


# ---------------------------------------------------------------- input
func _setup_input() -> void:
	_key("move_forward", [KEY_W, KEY_UP])
	_key("move_back", [KEY_S, KEY_DOWN])
	_key("move_left", [KEY_A, KEY_LEFT])
	_key("move_right", [KEY_D, KEY_RIGHT])
	_key("jump", [KEY_SPACE])
	_key("sprint", [KEY_SHIFT])
	_key("crouch", [KEY_C])
	_key("reload", [KEY_R])
	_key("interact", [KEY_E])
	_key("slot_1", [KEY_1])
	_key("slot_2", [KEY_2])
	_key("inventory", [KEY_TAB, KEY_I])
	_key("shoulder_swap", [KEY_V])
	_key("pause", [KEY_ESCAPE])
	_key("ability_1", [KEY_Q])
	_key("ability_2", [KEY_F])
	_key("ultimate", [KEY_G])
	_key("rig_menu", [KEY_B])
	_key("map", [KEY_M])
	_key("perks", [KEY_P])
	_key("shards", [KEY_K])
	_key("medkit", [KEY_H])
	_key("deploy_drill", [KEY_J])
	_key("glide", [KEY_X])
	_key("glider_pad", [KEY_L])
	_mouse("fire", MOUSE_BUTTON_LEFT)
	_mouse("aim", MOUSE_BUTTON_RIGHT)
	_mouse("swap_weapon", MOUSE_BUTTON_WHEEL_UP)
	_mouse("swap_weapon", MOUSE_BUTTON_WHEEL_DOWN)


func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)


func _key(action: String, keys: Array) -> void:
	_ensure(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _mouse(action: String, button: int) -> void:
	_ensure(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


# ---------------------------------------------------------------- loot rolls
func rarity_color(r: int) -> Color:
	return RARITIES[clampi(r, 0, RARITIES.size() - 1)].color


func rarity_name(r: int) -> String:
	return RARITIES[clampi(r, 0, RARITIES.size() - 1)].name


func roll_rarity(rng: RandomNumberGenerator, level: int, min_rarity := 0) -> int:
	# Higher levels shift weight toward better rarities.
	var weights: Array[float] = []
	var total := 0.0
	for i in RARITIES.size():
		var w: float = RARITIES[i].weight * (1.0 + 0.08 * level * i)
		if i < min_rarity:
			w = 0.0
		weights.append(w)
		total += w
	var pick := rng.randf() * total
	for i in weights.size():
		pick -= weights[i]
		if pick <= 0.0:
			return i
	return RARITIES.size() - 1


func new_item_id() -> String:
	_next_item_id += 1
	return "%d_%d_%d" % [Time.get_ticks_usec() % 1000000, _next_item_id, randi() % 10000]


func roll_weapon(rng: RandomNumberGenerator, level: int, min_rarity := 0, type := "") -> Dictionary:
	if type == "":
		type = WEAPON_TYPES.keys()[rng.randi() % WEAPON_TYPES.size()]
	var base: Dictionary = WEAPON_TYPES[type]
	var rarity := roll_rarity(rng, level, min_rarity)
	var mult: float = RARITIES[rarity].mult
	var lvl_mult := 1.0 + 0.12 * (level - 1)
	var w := {
		"id": new_item_id(),
		"type": type,
		"rarity": rarity,
		"level": level,
		"name": "%s %s" % [PREFIXES[rng.randi() % PREFIXES.size()], base.name],
		"damage": snappedf(base.damage * mult * lvl_mult * rng.randf_range(0.9, 1.1), 0.1),
		"rpm": snappedf(base.rpm * rng.randf_range(0.9, 1.1 + 0.05 * rarity), 1.0),
		"mag": int(base.mag * rng.randf_range(0.9, 1.0 + 0.1 * rarity)),
		"reload": snappedf(base.reload * rng.randf_range(0.85 - 0.03 * rarity, 1.1), 0.01),
		"spread": snappedf(base.spread * rng.randf_range(0.8 - 0.05 * rarity, 1.1), 0.01),
		"range": base.range,
		"pellets": base.pellets,
		"auto": base.auto,
	}
	w.mag = maxi(w.mag, 2)
	Gear.add_weapon_traits(rng, w)
	return w


func starter_weapon() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var w := roll_weapon(rng, 1, 0, "pistol")
	w.rarity = 0
	w.name = "Trusty Pistol"
	w.damage = WEAPON_TYPES.pistol.damage
	w.stats = {}
	w.erase("element")
	w.sockets = 1
	w.socketed = []
	return w


func weapon_dps(w: Dictionary) -> float:
	return w.damage * w.pellets * w.rpm / 60.0


func weapon_sound(w: Dictionary) -> String:
	return WEAPON_TYPES[w.type].sound


# ---------------------------------------------------------------- audio
func stream(rel_path: String) -> AudioStream:
	if SFX.has(rel_path):
		rel_path = SFX[rel_path]
	if _stream_cache.has(rel_path):
		return _stream_cache[rel_path]
	var s: AudioStream = null
	var full := SFX_DIR + rel_path
	if ResourceLoader.exists(full):
		s = load(full)
	_stream_cache[rel_path] = s
	return s


## Plays a positional sound in the current scene. `what` is a SFX key or a path relative to the SFX pack.
func play_3d(what: String, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	var s := stream(what)
	var tree := get_tree()
	if s == null or tree.current_scene == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.max_distance = 140.0
	p.unit_size = 6.0
	tree.current_scene.add_child(p)
	p.global_position = pos
	p.play()
	p.finished.connect(p.queue_free)


func play_ui(what: String, volume_db := -4.0) -> void:
	var s := stream(what)
	if s == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = volume_db
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)
