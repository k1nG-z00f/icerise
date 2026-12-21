extends Control
## Title screen: pick a name and how to play (solo, LAN, online).

var _name_edit: LineEdit
var _email_edit: LineEdit
var _pass_edit: LineEdit
var _create_check: CheckBox
const KEY_STORE := preload("res://addons/GD-Sync/Scripts/KeyStore.gd")
var _verify_row: HBoxContainer
var _code_edit: LineEdit
var _status: Label
var _buttons: Array[Button] = []


const CONTROLS := [
	["Move", "W A S D"], ["Sprint", "Shift"], ["Jump / jetpack", "Space (hold in air)"], ["Air dash", "Shift in air"],
	["Crouch", "C"], ["Aim / fire", "RMB / LMB"], ["Reload", "R"], ["Pick up / talk", "E"], ["Swap weapon", "1 / 2 / wheel"],
	["Abilities", "Q / F"], ["Ultimate", "G"], ["Medkit", "H"], ["Drill rig", "J"], ["Glider / pad", "X / L"],
	["Change rig", "B (outpost, spawn, cleared camp)"], ["Shoulder swap", "V"], ["Inventory", "Tab"], ["Perks / shards", "P / K"],
	["World map", "M"], ["Menu", "Esc"],
]

var _account_box: VBoxContainer
var _account_toggle: Button
var _side: Control
var _main_card: Control


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sm := ShaderMaterial.new()
	sm.shader = load("res://game/ui/menu_bg.gdshader")
	bg.material = sm
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 48)
	margin.add_child(cols)

	# Left column: title and the play card.
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(430, 0)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 14)
	cols.add_child(left)
	var title := Label.new()
	title.text = "ICERISE"
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", Color(0.82, 0.95, 1.0))
	title.add_theme_color_override("font_shadow_color", Color(0.3, 0.7, 1.0, 0.55))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 0)
	title.add_theme_constant_override("shadow_outline_size", 18)
	left.add_child(title)
	var sub := Label.new()
	sub.text = "RIMRUNNERS OF THE GREENMELT"
	sub.add_theme_font_size_override("font_size", 15)
	sub.add_theme_color_override("font_color", UITheme.AMBER)
	left.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	left.add_child(gap)

	var card := PanelContainer.new()
	_main_card = card
	left.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	v.add_child(UITheme.heading("Callsign"))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Your name"
	_name_edit.max_length = 16
	_name_edit.text = _load_name()
	if _name_edit.text.is_empty() and SteamService.active:
		_name_edit.text = SteamService.persona.left(16)
	SteamService.set_presence("In the main menu")
	v.add_child(_name_edit)
	v.add_child(HSeparator.new())
	_add_button(v, "Play Solo", Net.Mode.OFFLINE, true)
	_add_button(v, "Play LAN", Net.Mode.LOCAL)
	# Main online play: the IceRise dedicated server on SRV54 (accounts via icerise-api).
	_add_button(v, "Play Online" if Net.server_address == Net.DEFAULT_SERVER else "Play Online (%s:%d)" % [Net.server_address, Net.server_port], Net.Mode.DEDICATED)
	# GD-Sync cloud play only when this build carries GD-Sync API keys (dev builds).
	if KEY_STORE.has_keys():
		_add_button(v, "Play Online (GD-Sync cloud)", Net.Mode.ONLINE)

	# Online account, folded away unless one is remembered.
	_account_toggle = Button.new()
	_account_toggle.flat = true
	_account_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_account_toggle.add_theme_color_override("font_color", UITheme.ICE)
	v.add_child(_account_toggle)
	_account_box = VBoxContainer.new()
	_account_box.add_theme_constant_override("separation", 8)
	v.add_child(_account_box)
	_account_box.add_child(UITheme.dim("Optional: an account saves your progress to the cloud. Without one you play online as a guest.", 13))
	_email_edit = LineEdit.new()
	_email_edit.placeholder_text = "Email"
	_email_edit.text = _load_setting("email", "")
	_account_box.add_child(_email_edit)
	_pass_edit = LineEdit.new()
	_pass_edit.placeholder_text = "Password"
	_pass_edit.secret = true
	_pass_edit.max_length = 20
	_pass_edit.text_submitted.connect(func(_t): _play(Net.Mode.DEDICATED))
	_account_box.add_child(_pass_edit)
	_create_check = CheckBox.new()
	_create_check.text = "Create a new account (callsign becomes the username)"
	_account_box.add_child(_create_check)
	_verify_row = HBoxContainer.new()
	_verify_row.visible = false
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "Verification code from your email"
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.text_submitted.connect(func(_t): _play(Net.Mode.DEDICATED))
	_verify_row.add_child(_code_edit)
	var resend := Button.new()
	resend.text = "Resend code"
	resend.pressed.connect(_resend_code)
	_verify_row.add_child(resend)
	_account_box.add_child(_verify_row)
	_account_toggle.pressed.connect(func(): _set_account_open(not _account_box.visible))
	_set_account_open(not _email_edit.text.is_empty())

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	left.add_child(row)
	for spec in [["Settings", _show_settings], ["Controls", _show_controls], ["Quit", get_tree().quit]]:
		var b := Button.new()
		b.text = spec[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 38)
		b.pressed.connect(spec[1])
		row.add_child(b)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", UITheme.AMBER)
	left.add_child(_status)

	# Right column: settings / controls panels appear here.
	_side = CenterContainer.new()
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(_side)

	var foot := Label.new()
	foot.text = "v%s%s" % [ProjectSettings.get_setting("application/config/version", "1"),
		("   -   Steam: " + SteamService.persona) if SteamService.active else ""]
	foot.add_theme_font_size_override("font_size", 12)
	foot.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.7))
	foot.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	foot.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.position -= Vector2(20, 14)
	add_child(foot)

	UITheme.wire_sounds(self)
	# Fade in.
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.5)
	if _buttons.size() > 0 and not Net.is_server:
		var first := _buttons[0]
		(func(): if first.is_inside_tree(): first.grab_focus()).call_deferred()
	if not Net.session_ready.is_connected(_on_ready):
		Net.session_ready.connect(_on_ready)
		Net.session_failed.connect(_on_failed)
		Net.status.connect(_on_status)
	_dev_autoplay.call_deferred()


func _set_account_open(open: bool) -> void:
	_account_box.visible = open
	_account_toggle.text = ("v  " if open else ">  ") + "Online account"


func _clear_side() -> void:
	for c in _side.get_children():
		c.queue_free()


func _show_settings() -> void:
	GameData.play_ui("ui_click")
	_clear_side()
	_side.add_child(Settings.make_panel(_clear_side))


func _show_controls() -> void:
	GameData.play_ui("ui_click")
	_clear_side()
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(500, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var t := Label.new()
	t.text = "Controls"
	t.add_theme_font_size_override("font_size", 26)
	v.add_child(t)
	v.add_child(HSeparator.new())
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 5)
	v.add_child(grid)
	for c in CONTROLS:
		var a := Label.new()
		a.text = c[0]
		a.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		grid.add_child(a)
		var k := Label.new()
		k.text = c[1]
		k.add_theme_color_override("font_color", UITheme.AMBER)
		grid.add_child(k)
	v.add_child(HSeparator.new())
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(0, 40)
	back.pressed.connect(_clear_side)
	v.add_child(back)
	UITheme.wire_sounds(panel)
	_side.add_child(panel)


## Debug builds: `-- --autoplay=lan|solo|online|srv54 --name=Bob` skips the menu (for
## multi-instance tests). `--server=host:port` (read by Net) points srv54 at another server.
func _dev_autoplay() -> void:
	if not OS.is_debug_build() or Net.is_server:
		return
	var mode := -1
	var args: Array = Array(OS.get_cmdline_user_args())
	# Test launches play as a guest unless an account is passed explicitly.
	if args.any(func(a): return a.begins_with("--autoplay=")) and not args.any(func(a): return a.begins_with("--email=")):
		_email_edit.text = ""
		# Without --name, a test would reuse the remembered name and so share its save file
		# with any other test running at the same time: one process's saves then overwrite the
		# other's progress (seen as the reactor bounty "resetting" after the trip home).
		if not args.any(func(a): return a.begins_with("--name=")):
			_name_edit.text = "test%d" % OS.get_process_id()
	for a in args:
		if a.begins_with("--name="):
			_name_edit.text = a.trim_prefix("--name=")
		elif a.begins_with("--email="):
			_email_edit.text = a.trim_prefix("--email=")
		elif a.begins_with("--password="):
			_pass_edit.text = a.trim_prefix("--password=")
		elif a == "--create":
			_create_check.button_pressed = true
		elif a.begins_with("--verify="):
			_verify_row.visible = true
			_code_edit.text = a.trim_prefix("--verify=")
		elif a.begins_with("--autoplay="):
			mode = {"solo": Net.Mode.OFFLINE, "lan": Net.Mode.LOCAL, "online": Net.Mode.ONLINE, "srv54": Net.Mode.DEDICATED, "dedicated": Net.Mode.DEDICATED}.get(a.trim_prefix("--autoplay="), -1)
	if "--menushot" in args:
		await _menushots()
		return
	if mode >= 0 and not Net.in_session:
		_play(mode)


func _menushots() -> void:
	for step in ["menu", "settings", "controls"]:
		if step == "settings":
			_show_settings()
		elif step == "controls":
			_show_controls()
		await get_tree().create_timer(1.2).timeout
		var path := "user://menushot_%s.png" % step
		get_viewport().get_texture().get_image().save_png(path)
		print("[MENU] %s -> %s" % [step, ProjectSettings.globalize_path(path)])
	get_tree().quit()


func _add_button(parent: Control, text: String, mode: int, primary := false) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48 if primary else 42)
	b.add_theme_font_size_override("font_size", 20 if primary else 17)
	if primary:
		var st := UITheme.box(Color(0.16, 0.36, 0.5, 0.95), UITheme.ICE, 1, 6, 12.0)
		b.add_theme_stylebox_override("normal", st)
	b.pressed.connect(_play.bind(mode))
	parent.add_child(b)
	_buttons.append(b)


func _play(mode: int) -> void:
	GameData.play_ui("ui_start")
	var n := _name_edit.text.strip_edges()
	if n == "":
		n = "Player%d" % (randi() % 1000)
		_name_edit.text = n
	_save_name(n)
	Net.login_email = ""
	Net.login_password = ""
	Net.create_username = ""
	Net.verify_code = ""
	Net.resend_code_only = false
	if (mode == Net.Mode.ONLINE or mode == Net.Mode.DEDICATED) and _email_edit.text.strip_edges() != "":
		var email := _email_edit.text.strip_edges()
		var pw := _pass_edit.text
		if pw.length() < 3 or pw.length() > 20:
			_status.text = "Password must be 3-20 characters."
			return
		if _create_check.button_pressed and (n.length() < 3 or n.length() > 20):
			_status.text = "Username (your name) must be 3-20 characters."
			return
		Net.login_email = email
		Net.login_password = pw
		Net.create_username = n if _create_check.button_pressed else ""
		if _verify_row.visible and _code_edit.text.strip_edges() != "":
			Net.verify_code = _code_edit.text.strip_edges()
			Net.create_username = ""
		_save_setting("email", email)
	for b in _buttons:
		b.disabled = true
	_status.text = "Starting..."
	Net.start(mode, n)


func _on_ready() -> void:
	if not is_inside_tree():
		return
	get_tree().change_scene_to_file("res://game/world/World.tscn")


func _on_failed(msg: String) -> void:
	if OS.is_debug_build():
		print("[Menu] failed: %s" % msg)
	if not is_inside_tree():
		return
	_status.text = msg
	for b in _buttons:
		b.disabled = false
	# Unverified email: the account exists now, so show the code field and stop "creating".
	if CloudSave.needs_verification:
		_verify_row.visible = true
		_create_check.button_pressed = false
		_code_edit.grab_focus()
	Net.stop()


func _resend_code() -> void:
	var email := _email_edit.text.strip_edges()
	if email == "" or _pass_edit.text.length() < 3:
		_status.text = "Enter your email and password first."
		return
	Net.login_email = email
	Net.login_password = _pass_edit.text
	Net.create_username = ""
	Net.verify_code = ""
	Net.resend_code_only = true
	for b in _buttons:
		b.disabled = true
	_status.text = "Requesting a new code..."
	Net.start(Net.Mode.ONLINE, _name_edit.text.strip_edges())


func _on_status(msg: String) -> void:
	if OS.is_debug_build():
		print("[Menu] status: %s" % msg)
	if is_inside_tree():
		_status.text = msg


func _load_name() -> String:
	return _load_setting("name", "")


func _save_name(n: String) -> void:
	_save_setting("name", n)


func _load_setting(key: String, default: String) -> String:
	var cfg := ConfigFile.new()
	if cfg.load("user://icerise_settings.cfg") == OK:
		return str(cfg.get_value("player", key, default))
	return default


## Read-modify-write so other keys (e.g. the rig) are kept. Never stores passwords.
func _save_setting(key: String, value: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://icerise_settings.cfg")
	cfg.set_value("player", key, value)
	cfg.save("user://icerise_settings.cfg")
