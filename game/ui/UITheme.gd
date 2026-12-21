class_name UITheme
extends RefCounted
## The game's look: dark frosted-glass panels, ice-blue accents, warm amber highlights.
## Built in code and set on the root window at startup (GameData), so every Control in
## menus and the HUD picks it up without per-node overrides.

const ICE := Color(0.55, 0.85, 1.0)
const ICE_DIM := Color(0.32, 0.55, 0.7)
const AMBER := Color(1.0, 0.78, 0.4)
const TEXT := Color(0.9, 0.94, 0.97)
const TEXT_DIM := Color(0.62, 0.7, 0.78)
const PANEL := Color(0.06, 0.09, 0.13, 0.9)
const DANGER := Color(1.0, 0.45, 0.4)

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _make()
	return _theme


static func box(bg: Color, border := Color(0, 0, 0, 0), bw := 0, radius := 6, pad := 10.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad + 2.0
	s.content_margin_right = pad + 2.0
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	s.anti_aliasing = true
	return s


static func _make() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16

	# Panels: frosted dark glass with a thin icy rim and a soft shadow.
	var panel := box(PANEL, Color(ICE, 0.35), 1, 10, 16.0)
	panel.shadow_color = Color(0, 0, 0, 0.45)
	panel.shadow_size = 12
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PopupPanel", panel)
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.04, 0.06, 0.09, 0.96), Color(ICE, 0.5), 1, 6, 8.0))
	t.set_color("font_color", "TooltipLabel", TEXT)

	# Labels
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.8))
	t.set_color("default_color", "RichTextLabel", TEXT)

	# Buttons: left accent bar on hover, bright rim when focused (keyboard and pad).
	var normal := box(Color(0.1, 0.15, 0.21, 0.92), Color(ICE, 0.22), 1, 6, 12.0)
	var hover := box(Color(0.14, 0.23, 0.32, 0.96), Color(ICE, 0.7), 1, 6, 12.0)
	hover.border_width_left = 4
	var pressed := box(Color(0.2, 0.34, 0.46, 1.0), ICE, 1, 6, 12.0)
	pressed.border_width_left = 4
	var disabled := box(Color(0.08, 0.1, 0.13, 0.7), Color(1, 1, 1, 0.06), 1, 6, 12.0)
	var focus := box(Color(0, 0, 0, 0), Color(AMBER, 0.9), 2, 7, 12.0)
	for cls in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", cls, normal)
		t.set_stylebox("hover", cls, hover)
		t.set_stylebox("pressed", cls, pressed)
		t.set_stylebox("hover_pressed", cls, pressed)
		t.set_stylebox("disabled", cls, disabled)
		t.set_stylebox("focus", cls, focus)
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_focus_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, Color(TEXT_DIM, 0.5))
	# CheckBox / CheckButton: flat rows.
	var flat := box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 6, 6.0)
	var flat_hover := box(Color(1, 1, 1, 0.05), Color(0, 0, 0, 0), 0, 6, 6.0)
	for cls in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", cls, flat)
		t.set_stylebox("pressed", cls, flat)
		t.set_stylebox("hover", cls, flat_hover)
		t.set_stylebox("hover_pressed", cls, flat_hover)
		t.set_stylebox("focus", cls, box(Color(0, 0, 0, 0), Color(AMBER, 0.8), 1, 6, 6.0))
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, TEXT)

	# Text fields
	var field := box(Color(0.03, 0.05, 0.08, 0.92), Color(ICE, 0.25), 1, 6, 10.0)
	var field_focus := box(Color(0.04, 0.07, 0.11, 0.96), ICE, 1, 6, 10.0)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field_focus)
	t.set_stylebox("read_only", "LineEdit", field)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(TEXT_DIM, 0.6))
	t.set_color("caret_color", "LineEdit", ICE)
	t.set_color("selection_color", "LineEdit", Color(ICE, 0.35))

	# Progress bars and sliders
	t.set_stylebox("background", "ProgressBar", box(Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.08), 1, 4, 0.0))
	t.set_stylebox("fill", "ProgressBar", box(ICE_DIM, Color(0, 0, 0, 0), 0, 4, 0.0))
	t.set_color("font_color", "ProgressBar", TEXT)
	var slider := box(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.1), 1, 3, 0.0)
	slider.content_margin_top = 3
	slider.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", slider)
	var fill := box(ICE_DIM, Color(0, 0, 0, 0), 0, 3, 0.0)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)

	# Separators, scrollbars, tabs
	var sep := StyleBoxLine.new()
	sep.color = Color(ICE, 0.18)
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 10)
	var bar := box(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 0, 4, 0.0)
	var grab := box(Color(ICE, 0.35), Color(0, 0, 0, 0), 0, 4, 0.0)
	var grab_h := box(Color(ICE, 0.6), Color(0, 0, 0, 0), 0, 4, 0.0)
	for cls in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", cls, bar)
		t.set_stylebox("grabber", cls, grab)
		t.set_stylebox("grabber_highlight", cls, grab_h)
		t.set_stylebox("grabber_pressed", cls, grab_h)
	t.set_stylebox("tab_selected", "TabContainer", box(Color(0.14, 0.23, 0.32, 1.0), ICE, 1, 6, 12.0))
	t.set_stylebox("tab_unselected", "TabContainer", box(Color(0.07, 0.1, 0.14, 0.9), Color(ICE, 0.15), 1, 6, 12.0))
	t.set_stylebox("tab_hovered", "TabContainer", box(Color(0.11, 0.17, 0.24, 0.95), Color(ICE, 0.4), 1, 6, 12.0))
	t.set_stylebox("panel", "TabContainer", box(Color(0.05, 0.08, 0.11, 0.6), Color(ICE, 0.15), 1, 6, 12.0))
	return t


## A section heading in menus: small caps-ish, icy, spaced.
static func heading(text: String, size := 14) -> Label:
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", ICE)
	return l


static func dim(text: String, size := 14) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## Hover and click sounds for every button under `root`.
static func wire_sounds(root: Node) -> void:
	for b in root.find_children("*", "BaseButton", true, false):
		if not b.has_meta("_snd"):
			b.set_meta("_snd", true)
			b.mouse_entered.connect(func(): if not b.disabled: GameData.play_ui("ui_hover", -18.0))
