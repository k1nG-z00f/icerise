class_name Settings
extends RefCounted
## Player options, kept in user://settings.cfg (the same file TerrainBuilder reads the
## grass detail from). apply() runs at startup; the panel below edits and saves them.

const PATH := "user://settings.cfg"

static var sensitivity := 1.0


static func _cfg() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	return cfg


static func get_value(section: String, key: String, default: Variant) -> Variant:
	return _cfg().get_value(section, key, default)


static func set_value(section: String, key: String, value: Variant) -> void:
	var cfg := _cfg()
	cfg.set_value(section, key, value)
	cfg.save(PATH)


static func apply() -> void:
	var cfg := _cfg()
	var fs: bool = cfg.get_value("graphics", "fullscreen", false)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fs else DisplayServer.WINDOW_MODE_WINDOWED)
	var vs: bool = cfg.get_value("graphics", "vsync", true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vs else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(cfg.get_value("graphics", "max_fps", 0))
	var vol: float = cfg.get_value("audio", "master", 0.8)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(vol, 0.0001)))
	AudioServer.set_bus_mute(0, vol <= 0.001)
	sensitivity = float(cfg.get_value("input", "sensitivity", 1.0))


## The options panel, shared by the main menu and the pause screen. `closed` fires on Back.
static func make_panel(on_close: Callable) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 26)
	v.add_child(title)
	v.add_child(HSeparator.new())

	v.add_child(UITheme.heading("Display"))
	_check(v, "Fullscreen", "graphics", "fullscreen", false)
	_check(v, "V-Sync", "graphics", "vsync", true)
	_option(v, "Frame cap", "graphics", "max_fps", 0, [[0, "Unlimited"], [60, "60"], [120, "120"], [144, "144"]])

	v.add_child(UITheme.heading("World detail"))
	_slider(v, "Grass and flowers", "graphics", "detail", 1.0, 0.25, 1.0, 0.05, func(x): return "%d%%" % roundi(x * 100.0))
	v.add_child(UITheme.dim("Grass density applies the next time the world loads.", 13))

	v.add_child(UITheme.heading("Audio"))
	_slider(v, "Master volume", "audio", "master", 0.8, 0.0, 1.0, 0.05, func(x): return "%d%%" % roundi(x * 100.0))

	v.add_child(UITheme.heading("Controls"))
	_slider(v, "Mouse sensitivity", "input", "sensitivity", 1.0, 0.3, 2.5, 0.05, func(x): return "%.2fx" % x)

	v.add_child(HSeparator.new())
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(0, 40)
	back.pressed.connect(func():
		GameData.play_ui("ui_back", -8.0)
		on_close.call())
	v.add_child(back)
	UITheme.wire_sounds(panel)
	return panel


static func _row(v: Control, label: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(170, 0)
	h.add_child(l)
	v.add_child(h)
	return h


static func _check(v: Control, label: String, sec: String, key: String, default: bool) -> void:
	var h := _row(v, label)
	var c := CheckButton.new()
	c.button_pressed = bool(get_value(sec, key, default))
	c.toggled.connect(func(on):
		set_value(sec, key, on)
		apply())
	h.add_child(c)


static func _option(v: Control, label: String, sec: String, key: String, default: int, items: Array) -> void:
	var h := _row(v, label)
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cur := int(get_value(sec, key, default))
	for i in items.size():
		o.add_item(items[i][1], i)
		if int(items[i][0]) == cur:
			o.select(i)
	o.item_selected.connect(func(i):
		set_value(sec, key, items[i][0])
		apply())
	h.add_child(o)


static func _slider(v: Control, label: String, sec: String, key: String, default: float, lo: float, hi: float, step: float, fmt: Callable) -> void:
	var h := _row(v, label)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value = float(get_value(sec, key, default))
	var val := Label.new()
	val.custom_minimum_size = Vector2(56, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.text = fmt.call(s.value)
	s.value_changed.connect(func(x):
		val.text = fmt.call(x)
		set_value(sec, key, x)
		apply())
	h.add_child(s)
	h.add_child(val)
