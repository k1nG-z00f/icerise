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


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.08, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(380, 0)
	v.add_theme_constant_override("separation", 12)
	center.add_child(v)
	var title := Label.new()
	title.text = "ICERISE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0))
	v.add_child(title)
	var sub := Label.new()
	sub.text = "Rimrunners of the Greenmelt - open-world shoot & loot"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(HSeparator.new())
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Your name"
	_name_edit.max_length = 16
	_name_edit.text = _load_name()
	if _name_edit.text.is_empty() and SteamService.active:
		_name_edit.text = SteamService.persona.left(16)
	SteamService.set_presence("In the main menu")
	v.add_child(_name_edit)
	_add_button(v, "Play Solo", Net.Mode.OFFLINE)
	_add_button(v, "Play LAN (GD-Sync local)", Net.Mode.LOCAL)
	var acct := Label.new()
	acct.text = "Online account (optional - saves your progress to the cloud):"
	acct.modulate = Color(1, 1, 1, 0.75)
	v.add_child(acct)
	_email_edit = LineEdit.new()
	_email_edit.placeholder_text = "Email (leave empty to play online as a guest)"
	_email_edit.text = _load_setting("email", "")
	v.add_child(_email_edit)
	_pass_edit = LineEdit.new()
	_pass_edit.placeholder_text = "Password"
	_pass_edit.secret = true
	_pass_edit.max_length = 20
	_pass_edit.text_submitted.connect(func(_t): _play(Net.Mode.DEDICATED))
	v.add_child(_pass_edit)
	_create_check = CheckBox.new()
	_create_check.text = "Create a new account (your name above becomes the username)"
	v.add_child(_create_check)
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
	v.add_child(_verify_row)
	# Main online play: the IceRise dedicated server on SRV54 (accounts via icerise-api).
	_add_button(v, "Play Online (IceRise server)" if Net.server_address == Net.DEFAULT_SERVER else "Play Online (%s:%d)" % [Net.server_address, Net.server_port], Net.Mode.DEDICATED)
	# GD-Sync cloud play only when this build carries GD-Sync API keys (dev builds).
	if KEY_STORE.has_keys():
		_add_button(v, "Play Online (GD-Sync cloud)", Net.Mode.ONLINE)
	var quit := Button.new()
	quit.text = "Quit"
	quit.pressed.connect(get_tree().quit)
	v.add_child(quit)
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_status)
	var help := Label.new()
	help.text = "WASD move  Shift sprint  Space jump (hold in air: jetpack)  Shift in air: air dash  C crouch\nRMB aim  LMB fire  R reload  E pick up / talk  1/2/wheel swap\nQ / F abilities  G ultimate  H medkit  J drill rig  X glider  L glider pad  B change rig (outpost, spawn or cleared camp)\nV shoulder  Tab inventory  P perks  K shards  M map  Esc menu"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.modulate = Color(1, 1, 1, 0.6)
	v.add_child(help)
	if not Net.session_ready.is_connected(_on_ready):
		Net.session_ready.connect(_on_ready)
		Net.session_failed.connect(_on_failed)
		Net.status.connect(_on_status)
	_dev_autoplay.call_deferred()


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
	if mode >= 0 and not Net.in_session:
		_play(mode)


func _add_button(parent: Control, text: String, mode: int) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 42)
	b.pressed.connect(_play.bind(mode))
	parent.add_child(b)
	_buttons.append(b)


func _play(mode: int) -> void:
	GameData.play_ui("ui_click")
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
