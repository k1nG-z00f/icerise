class_name Compass
extends Control
## Top-centre heading strip with markers: Kettle Outpost, raider camps, heat vents,
## world events and other players. Everything is read from the World each frame.

const WIDTH := 640.0
const HEIGHT := 56.0
const FOV := 150.0             # degrees of heading shown across the strip
const CAMP_RANGE := 450.0
const VENT_RANGE := 220.0
const OUTPOST := Vector3(10.0, 0.0, -10.0)

const C_OUTPOST := Color(0.45, 0.85, 1.0)
const C_CAMP := Color(1.0, 0.35, 0.3)
const C_CLEARED := Color(0.6, 0.6, 0.6)
const C_VENT := Color(1.0, 0.6, 0.2)
const C_PLAYER := Color(0.45, 1.0, 0.5)

var player: Player
var world: Node


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	offset_left = -WIDTH * 0.5
	offset_right = WIDTH * 0.5
	offset_top = 10.0
	offset_bottom = 10.0 + HEIGHT


func _process(_delta: float) -> void:
	queue_redraw()


## Compass bearing of the camera, clockwise from north (-Z).
func heading() -> float:
	return fposmod(rad_to_deg(-player.cam_yaw.global_rotation.y), 360.0)


static func bearing_to(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return fposmod(rad_to_deg(atan2(d.x, -d.z)), 360.0)


func _x_for(bearing: float) -> float:
	var rel := wrapf(bearing - heading(), -180.0, 180.0)
	if absf(rel) > FOV * 0.5:
		return NAN
	return WIDTH * 0.5 + rel / (FOV * 0.5) * WIDTH * 0.5


func _draw() -> void:
	if player == null or world == null:
		return
	var font := get_theme_default_font()
	draw_rect(Rect2(0, 0, WIDTH, 22), Color(0, 0, 0, 0.35))
	# Ticks every 15 degrees, letters at the cardinals and intercardinals.
	var names := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}
	for deg in range(0, 360, 15):
		var x := _x_for(deg)
		if is_nan(x):
			continue
		if names.has(deg):
			var s: String = names[deg]
			var fs := 16 if deg % 90 == 0 else 12
			var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string_outline(font, Vector2(x - w * 0.5, 17), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.8))
			draw_string(font, Vector2(x - w * 0.5, 17), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.95, 0.7) if deg == 0 else Color.WHITE)
		else:
			draw_line(Vector2(x, 14), Vector2(x, 21), Color(1, 1, 1, 0.5), 1.0)
	draw_line(Vector2(WIDTH * 0.5, 0), Vector2(WIDTH * 0.5, 24), Color(1, 0.9, 0.4), 2.0)
	var me := player.global_position
	_marker(font, me, OUTPOST, C_OUTPOST, "house", true)
	# Settlements: cities and capitals always, towns and villages when near.
	if world.builder:
		for st in world.builder.sites:
			var sd: float = Vector2(st.pos.x - me.x, st.pos.z - me.z).length()
			if st.kind in ["city", "capital"] or sd < 500.0:
				_marker(font, me, st.pos, Color(1.0, 0.85, 0.55), "house", st.kind in ["city", "capital"] and sd > float(st.radius))
	for c in world.camps:
		var d: float = me.distance_to(c.pos)
		if d < CAMP_RANGE and d > 15.0:
			_marker(font, me, c.pos, C_CLEARED if c.alive.is_empty() else C_CAMP, "tri", false)
	for v in world.vents:
		if v.is_ready() and me.distance_to(v.global_position) < VENT_RANGE:
			_marker(font, me, v.global_position, C_VENT, "diamond", false)
	if world.events:
		for ev in world.events.events.values():
			_marker(font, me, ev.pos, world.events.info(ev).color, "star", true)
	for p in get_tree().get_nodes_in_group("players"):
		if p != player:
			_marker(font, me, p.global_position, C_PLAYER, "dot", false)


func _marker(font: Font, me: Vector3, pos: Vector3, c: Color, shape: String, show_dist: bool) -> void:
	var x := _x_for(bearing_to(me, pos))
	if is_nan(x):
		return
	draw_shape(self, Vector2(x, 32), shape, c, 7.0)
	if show_dist:
		var s := "%dm" % int(Vector2(pos.x - me.x, pos.z - me.z).length())
		var sw := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string_outline(font, Vector2(x - sw * 0.5, 52), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color(0, 0, 0, 0.85))
		draw_string(font, Vector2(x - sw * 0.5, 52), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, c)


## Draws a map/compass marker shape centred on `at` (shared with WorldMap).
static func draw_shape(ci: CanvasItem, at: Vector2, shape: String, c: Color, r: float) -> void:
	var pts := PackedVector2Array()
	match shape:
		"tri":
			pts = PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, r * 0.8), at + Vector2(-r, r * 0.8)])
		"diamond":
			pts = PackedVector2Array([at + Vector2(0, -r), at + Vector2(r * 0.75, 0), at + Vector2(0, r), at + Vector2(-r * 0.75, 0)])
		"house":
			pts = PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, -r * 0.1), at + Vector2(r * 0.7, -r * 0.1), at + Vector2(r * 0.7, r), at + Vector2(-r * 0.7, r), at + Vector2(-r * 0.7, -r * 0.1), at + Vector2(-r, -r * 0.1)])
		"star":
			for i in 10:
				var a := -PI * 0.5 + i * PI / 5.0
				pts.append(at + Vector2(cos(a), sin(a)) * (r * 1.15 if i % 2 == 0 else r * 0.5))
		_:
			ci.draw_circle(at, r * 0.75 + 1.5, Color(0, 0, 0, 0.85))
			ci.draw_circle(at, r * 0.75, c)
			return
	var outline := pts.duplicate()
	outline.append(pts[0])
	ci.draw_colored_polygon(pts, c)
	ci.draw_polyline(outline, Color(0, 0, 0, 0.85), 1.5, true)
