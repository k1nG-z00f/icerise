class_name RigPicker
extends PanelContainer
## Rig selection panel (B at Kettle Outpost, the spawn area or a cleared camp's campfire).
## One row per base rig: the rig itself, then its two specializations, which unlock when
## the base rig reaches Rig.BASE_CAP. Hover a card for the full ability descriptions.

signal picked(rig_id: String)

const CARD := Vector2(282, 176)

var _rows: VBoxContainer


func _ready() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -462
	offset_right = 462
	offset_top = -290
	offset_bottom = 290
	visible = false
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 14)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	m.add_child(v)
	var title := Label.new()
	title.text = "CHOOSE YOUR RIG   (B / Esc to close)"
	title.add_theme_font_size_override("font_size", 22)
	v.add_child(title)
	var hint := Label.new()
	hint.text = "Each rig levels on its own (to %d). At %d its two specializations unlock and level on to %d. Hover a card for ability details." % [Rig.BASE_CAP, Rig.BASE_CAP, Rig.SPEC_CAP]
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.75, 0.85, 0.95))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 10)
	scroll.add_child(_rows)


func open(current_id: String, inv: Inventory) -> void:
	for c in _rows.get_children():
		c.queue_free()
	for base in Rig.base_ids():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_rows.add_child(row)
		row.add_child(_card(base, current_id, inv))
		for spec in Rig.SPECS[base]:
			row.add_child(_card(spec, current_id, inv))
	visible = true


func _card(rig_id: String, current_id: String, inv: Inventory) -> Button:
	var r := Rig.create(rig_id)
	var b := Button.new()
	b.custom_minimum_size = CARD
	b.add_theme_font_size_override("font_size", 13)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var lvl := inv.rig_level(rig_id) if inv else Rig.start_level(rig_id)
	var cap := Rig.cap_of(rig_id)
	var unlocked := inv == null or inv.spec_unlocked(rig_id)
	var lines := ""
	if not unlocked:
		var parent := Rig.parent_of(rig_id)
		lines = "%s   (locked)\nSpecialization of %s.\nUnlocks at %s level %d (now %d).\n\n%s" % [
			r.title, Rig.title_of(parent), Rig.title_of(parent), Rig.BASE_CAP, inv.rig_level(parent), r.tagline]
		b.disabled = true
	else:
		var prog := ""
		if lvl < cap and inv:
			prog = "  (%d/%d xp)" % [inv.rig_progress(rig_id), Rig.xp_needed(lvl)]
		lines = "%s%s\nLevel %d/%d%s\nHP %d  Shield %d  Speed %d%%  Fuel %d\n+%d%% %s damage\n" % [
			r.title, "  (current)" if rig_id == current_id else "", lvl, cap, prog,
			int(r.max_health + Rig.LEVEL_HEALTH * (lvl - 1)), int(r.max_shield), int(r.speed_mult * 100), int(r.max_fuel),
			int(round((r.weapon_bonus + Rig.LEVEL_DAMAGE * (lvl - 1)) * 100)),
			GameData.WEAPON_TYPES[r.weapon_bonus_type].name]
		for i in 3:
			var locked: bool = not Rig.is_spec_id(rig_id) and lvl < Rig.SLOT_LEVEL[i]
			lines += "\n[%s] %s%s" % [Rig.KEYS[i], r.abilities[i].name, ("  (Lv %d)" % Rig.SLOT_LEVEL[i]) if locked else ""]
		b.pressed.connect(func(): picked.emit(rig_id))
	var tip := "%s\n%s\n" % [r.title, r.tagline]
	for i in 3:
		tip += "\n[%s] %s: %s" % [Rig.KEYS[i], r.abilities[i].name, r.abilities[i].desc]
	b.tooltip_text = tip
	b.text = lines
	b.add_theme_color_override("font_color", r.color)
	b.add_theme_color_override("font_disabled_color", Color(0.5, 0.5, 0.55))
	r.free()
	return b
