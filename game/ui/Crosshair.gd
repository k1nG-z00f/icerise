class_name Crosshair
extends Control
## Centre crosshair with a hit marker flash (yellow on critical hits).

var aiming := false
var _gap := 10.0
var _hit_time := -1.0
var _hit_crit := false


func flash_hit(crit: bool) -> void:
	_hit_time = Time.get_ticks_msec() / 1000.0
	_hit_crit = crit


func _process(delta: float) -> void:
	_gap = lerpf(_gap, 5.0 if aiming else 11.0, clampf(12.0 * delta, 0, 1))
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var col := Color(1, 1, 1, 0.9)
	var l := 8.0
	for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + d * _gap, c + d * (_gap + l), Color(0, 0, 0, 0.6), 4.0)
		draw_line(c + d * _gap, c + d * (_gap + l), col, 2.0)
	draw_circle(c, 1.5, col)
	var age := Time.get_ticks_msec() / 1000.0 - _hit_time
	if age < 0.15:
		var hc := Color(1.0, 0.85, 0.1) if _hit_crit else Color(1, 1, 1)
		hc.a = 1.0 - age / 0.15
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d.normalized() * 7.0, c + d.normalized() * 16.0, hc, 2.5)
