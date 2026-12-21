class_name AbilityBar
extends Control
## Bottom-centre HUD strip: rig name, Q / F / G ability tiles with cooldowns and
## ultimate charge, and the jetpack fuel gauge.

const TILE := Vector2(92, 64)

var player: Player
var _rig_label: Label
var _tiles: Array[Dictionary] = []   # {panel, name, key, overlay, timer, style}
var _medkit: Dictionary
var _fuel_bar: ProgressBar
var _fuel_style: StyleBoxFlat
var _rig_id := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Explicit anchors/offsets: centre-bottom, 320 x 110.
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -205
	offset_right = 205
	offset_top = -118
	offset_bottom = -8
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 4)
	add_child(v)
	_rig_label = Label.new()
	_rig_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rig_label.custom_minimum_size = Vector2(410, 0)
	_rig_label.add_theme_font_size_override("font_size", 15)
	_rig_label.add_theme_constant_override("outline_size", 6)
	_rig_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	v.add_child(_rig_label)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	for i in 3:
		_tiles.append(_make_tile(row, Rig.KEYS[i]))
	_medkit = _make_tile(row, "H")
	_medkit.name.text = "Medkit"
	_fuel_bar = ProgressBar.new()
	_fuel_bar.show_percentage = false
	_fuel_bar.custom_minimum_size = Vector2(410, 7)
	_fuel_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fuel_style = StyleBoxFlat.new()
	_fuel_style.bg_color = Color(0.45, 0.8, 1.0)
	_fuel_style.set_corner_radius_all(3)
	var bg := UITheme.box(Color(0.02, 0.03, 0.05, 0.6), Color(1, 1, 1, 0.12), 1, 3, 0.0)
	_fuel_bar.add_theme_stylebox_override("fill", _fuel_style)
	_fuel_bar.add_theme_stylebox_override("background", bg)
	v.add_child(_fuel_bar)


func _make_tile(parent: Control, key: String) -> Dictionary:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = TILE
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.08, 0.11, 0.82)
	style.set_border_width_all(2)
	style.border_color = Color(0.4, 0.4, 0.4)
	style.set_corner_radius_all(8)
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 6
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.6)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.size_flags_vertical = Control.SIZE_SHRINK_END
	panel.add_child(overlay)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(v)
	var k := _small_label(v, key, 18)
	var n := _small_label(v, "", 12)
	var timer := _small_label(v, "", 12)
	return {"panel": panel, "key": k, "name": n, "overlay": overlay, "timer": timer, "style": style}


func _small_label(parent: Control, text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _process(_delta: float) -> void:
	if player == null or player.rig == null:
		visible = false
		return
	visible = not player.dead
	var rig := player.rig
	var key := "%s:%d" % [rig.id, rig.level]
	if key != _rig_id:
		_rig_id = key
		_rig_label.text = "%s  Lv %d  -  %s bonus   (B: change rig)" % [rig.title, rig.level, GameData.WEAPON_TYPES.get(rig.weapon_bonus_type, {"name": "?"}).name]
		_rig_label.add_theme_color_override("font_color", rig.color)
		for i in 3:
			_tiles[i].name.text = rig.abilities[i].name
			_tiles[i].panel.tooltip_text = rig.abilities[i].desc
	for i in 3:
		var t: Dictionary = _tiles[i]
		var frac := 0.0   # portion still unavailable
		var ready := false
		if not rig.slot_unlocked(i):
			frac = 1.0
			t.timer.text = "Lv %d" % Rig.SLOT_LEVEL[i]
		elif i == 2:
			frac = 1.0 - rig.ult_charge / Rig.ULT_MAX
			ready = rig.ult_ready()
			t.timer.text = "READY" if ready else "%d%%" % int(rig.ult_charge)
		else:
			var left := rig.cooldown_left(i)
			ready = left <= 0.0
			frac = left / maxf(float(rig.abilities[i].cooldown), 0.01)
			t.timer.text = "" if ready else "%.1f" % left
		var h: float = TILE.y * clampf(frac, 0.0, 1.0)
		t.overlay.custom_minimum_size = Vector2(TILE.x - 4, h)
		t.overlay.size = Vector2(TILE.x - 4, h)
		t.style.border_color = rig.color if ready else Color(0.35, 0.35, 0.35)
		if i == 2 and rig.ult_decaying():
			# Out of combat: the charge is bleeding off.
			t.style.border_color = Color(0.45, 0.65, 1.0)
			t.timer.text = "%d%% cooling" % int(rig.ult_charge)
	# Medkit (H): needs a medkit in its gear slot.
	var mk_frac := 1.0
	var mk_ready := false
	if not player.has_medkit():
		_medkit.timer.text = "none"
	else:
		var left := player.medkit_cooldown_left()
		mk_ready = left <= 0.0
		mk_frac = left / Player.MEDKIT_COOLDOWN
		_medkit.timer.text = "" if mk_ready else "%.1f" % left
	var mh: float = TILE.y * clampf(mk_frac, 0.0, 1.0)
	_medkit.overlay.custom_minimum_size = Vector2(TILE.x - 4, mh)
	_medkit.overlay.size = Vector2(TILE.x - 4, mh)
	_medkit.style.border_color = Color(0.4, 1.0, 0.5) if mk_ready else Color(0.35, 0.35, 0.35)
	var jp := player.jetpack
	if jp:
		_fuel_bar.max_value = jp.max_fuel
		_fuel_bar.value = jp.fuel
		_fuel_style.bg_color = Color(0.45, 0.8, 1.0) if jp.fuel >= Jetpack.MIN_TO_START else Color(1.0, 0.4, 0.3)
