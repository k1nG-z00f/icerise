class_name Zones
extends RefCounted
## The Greenmelt's regions. Pure functions of position (no seed), so the server, every
## client and every system (camps, dens, events, map, HUD) agree on where a zone is and
## what level its enemies are.
##
##   Greenmelt Basin (centre) -> four wilds around it (east, south, west, north) ->
##   two frozen outer reaches against the border mountains.
## North is -Z, east is +X.

const INNER := 430.0                 # basin radius
const OUTER := 880.0                 # end of the middle ring
const PLAY_RADIUS := TerrainBuilder.WORLD_SIZE * 0.42

const LIST := [
	{"id": "basin", "name": "Greenmelt Basin", "min": 1, "max": 6, "color": Color(0.55, 0.9, 0.5)},
	{"id": "thornridge", "name": "Thornridge Wilds", "min": 5, "max": 12, "color": Color(0.85, 0.8, 0.45)},
	{"id": "saltmere", "name": "Saltmere Fens", "min": 8, "max": 15, "color": Color(0.45, 0.8, 0.85)},
	{"id": "hollow", "name": "Hollow Pine Weald", "min": 11, "max": 18, "color": Color(0.5, 0.75, 0.45)},
	{"id": "frostfang", "name": "Frostfang Reach", "min": 14, "max": 21, "color": Color(0.7, 0.85, 1.0)},
	{"id": "emberfall", "name": "Emberfall Barrens", "min": 18, "max": 25, "color": Color(1.0, 0.6, 0.35)},
	{"id": "rimeward", "name": "Rimeward Wastes", "min": 23, "max": 30, "color": Color(0.85, 0.9, 1.0)},
]


## Radius with a gentle wobble so zone borders aren't perfect circles.
static func _r(x: float, z: float) -> float:
	var a := atan2(z, x)
	return Vector2(x, z).length() + 35.0 * sin(a * 5.0 + 1.3) + 20.0 * sin(a * 11.0)


static func index_at(x: float, z: float) -> int:
	var r := _r(x, z)
	if r < INNER:
		return 0
	var a := atan2(z, x) + 0.12 * sin(r * 0.006)
	if r < OUTER:
		# 0 east, +pi/2 south (+z), pi west, -pi/2 north.
		var q := posmod(roundi(a / (PI * 0.5)), 4)
		return [1, 2, 3, 4][q]
	# Outer: east and south halves burn hotter (old heat-pump vents), north and west freeze.
	return 5 if (a >= -PI * 0.25 and a < PI * 0.75) else 6


static func at(x: float, z: float) -> Dictionary:
	return LIST[index_at(x, z)]


## 0..1 across the zone, from its inner edge to its outer edge.
static func depth_at(x: float, z: float) -> float:
	var r := _r(x, z)
	var i := index_at(x, z)
	if i == 0:
		return clampf(r / INNER, 0.0, 1.0)
	if i <= 4:
		return clampf((r - INNER) / (OUTER - INNER), 0.0, 1.0)
	return clampf((r - OUTER) / (PLAY_RADIUS - OUTER), 0.0, 1.0)


static func level_at(pos: Vector3) -> int:
	var z := at(pos.x, pos.z)
	return roundi(lerpf(float(z.min), float(z.max), depth_at(pos.x, pos.z)))


static func label(z: Dictionary) -> String:
	return "%s (Lv %d-%d)" % [z.name, int(z.min), int(z.max)]
