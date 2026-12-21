class_name Settlements
extends Node3D
## Villages, towns, cities and capitals. Sites are planned from the seed before the
## terrain is generated (TerrainBuilder flattens the ground under each), then built here
## from the Blender buildings in assets/models/buildings. Colliders are built on the
## server too; meshes, lights and signs only where there is a screen.

const KINDS := {
	"village": {"radius": 26.0, "label": "Village"},
	"town": {"radius": 42.0, "label": "Town"},
	"city": {"radius": 62.0, "label": "City"},
	"capital": {"radius": 80.0, "label": "Capital"},
}

## Per zone (Zones.LIST order): the settlements it gets, with fixed names for the big ones.
const PLAN := [
	[["capital", "Kettlehold"], ["town", ""], ["village", ""], ["village", ""]],
	[["city", "Thornwick"], ["town", ""], ["village", ""], ["village", ""]],
	[["city", "Saltmere"], ["town", ""], ["village", ""], ["village", ""]],
	[["city", "Pinehollow"], ["town", ""], ["village", ""], ["village", ""]],
	[["city", "Fangmoor"], ["town", ""], ["village", ""], ["village", ""]],
	[["town", ""], ["village", ""], ["village", ""]],
	[["capital", "Rimegate"], ["village", ""], ["village", ""]],
]

const TOWN_NAMES := ["Ashwell", "Brinecross", "Coldharbor", "Deepford", "Emberwick", "Frosthill",
	"Greywater", "Hearthmoor", "Ironmere", "Kilnbridge"]
const VILLAGE_NAMES := ["Alder Hollow", "Birchend", "Copperstead", "Dunmere", "Eastrill", "Fernwold",
	"Gullstone", "Hookbay", "Icebrook", "Juniper Rise", "Kettleford", "Larkspur", "Mossvale",
	"Northcairn", "Oakhearth", "Pikesend", "Quarrytop", "Rushby", "Sleetwater", "Tallowmere"]

const MODEL := "res://assets/models/buildings/%s.glb"


## Picks every site. `raw` is the terrain height function before flattening.
## Returns [{name, kind, zone, pos (with plateau height), radius}].
static func plan(seed_value: int, raw: Callable, slope: Callable) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 1200
	var towns := TOWN_NAMES.duplicate()
	var villages := VILLAGE_NAMES.duplicate()
	var sites: Array = []
	for zi in PLAN.size():
		for entry in PLAN[zi]:
			var kind: String = entry[0]
			var r: float = KINDS[kind].radius
			var name: String = entry[1]
			if name.is_empty():
				var pool: Array = towns if kind == "town" else villages
				name = pool.pop_at(rng.randi() % pool.size())
			var site := _find_site(rng, zi, kind, r, sites, raw)
			if site.is_empty():
				push_warning("[Settlements] no room for %s in %s" % [name, Zones.LIST[zi].name])
				continue
			site.name = name
			sites.append(site)
	return sites


static func _find_site(rng: RandomNumberGenerator, zi: int, kind: String, r: float, sites: Array, raw: Callable) -> Dictionary:
	var lo: float = [60.0, Zones.INNER, Zones.INNER, Zones.INNER, Zones.INNER, Zones.OUTER, Zones.OUTER][zi]
	var hi: float = [Zones.INNER, Zones.OUTER, Zones.OUTER, Zones.OUTER, Zones.OUTER, Zones.PLAY_RADIUS, Zones.PLAY_RADIUS][zi]
	if kind == "capital" and zi == 0:
		lo = 200.0
		hi = 340.0
	for t in 1500:
		var a := rng.randf() * TAU
		var d := rng.randf_range(lo + r, hi - r)
		var x := cos(a) * d
		var z := sin(a) * d
		if Zones.index_at(x, z) != zi:
			continue
		if Vector2(x - Compass.OUTPOST.x, z - Compass.OUTPOST.z).length() < r + 70.0:
			continue
		# Flat enough: compare the ground around the edge of the site.
		var hs: Array[float] = [raw.call(x, z)]
		for k in 8:
			var ka := k * TAU / 8.0
			hs.append(raw.call(x + cos(ka) * r, z + sin(ka) * r))
		var h_min: float = hs.min()
		var h_max: float = hs.max()
		var relax := minf(t / 1500.0, 1.0)
		if h_min < TerrainBuilder.WATER_LEVEL + 2.5 or h_max > 105.0 or h_max - h_min > r * (0.25 + 0.35 * relax):
			continue
		var ok := true
		for s in sites:
			if Vector2(x - s.pos.x, z - s.pos.z).length() < r + float(s.radius) + 160.0:
				ok = false
				break
		if not ok:
			continue
		var avg := 0.0
		for h in hs:
			avg += h
		avg /= hs.size()
		return {"kind": kind, "zone": zi, "pos": Vector3(x, avg, z), "radius": r}
	return {}


# ---------------------------------------------------------------- building
var world: Node
var visuals := true
var _meshes := {}
var _rng := RandomNumberGenerator.new()
## Per site being built: model -> [far, transforms]; flushed into one MultiMesh each.
var _batch := {}


func build(p_world: Node, sites: Array, seed_value: int) -> void:
	world = p_world
	visuals = DisplayServer.get_name() != "headless"
	name = "Settlements"
	for i in sites.size():
		_rng.seed = seed_value + 1300 + i * 17
		_build_site(sites[i])


func _mesh(m: String) -> Mesh:
	if not _meshes.has(m):
		var ps := load(MODEL % m) as PackedScene
		var mesh: Mesh = null
		if ps:
			var n := ps.instantiate()
			var mi := n.find_children("*", "MeshInstance3D", true, false)
			if not mi.is_empty():
				mesh = (mi[0] as MeshInstance3D).mesh
			n.free()
		_meshes[m] = mesh
	return _meshes[m]


## Places one building with a box collider from its mesh bounds (below-ground plinth excluded).
func _place(root: Node3D, m: String, local: Vector3, yaw: float, far := 650.0) -> void:
	var mesh := _mesh(m)
	if mesh == null:
		return
	var at := root.position + local.rotated(Vector3.UP, root.rotation.y)
	var gy: float = world.builder.ground(at.x, at.z) - root.position.y
	var t := Transform3D(Basis(Vector3.UP, yaw), Vector3(local.x, gy, local.z))
	var aabb := mesh.get_aabb()
	var top := aabb.end.y
	var body := StaticBody3D.new()
	body.transform = t
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var walk := m in ["gate"]
	if walk:
		# Two pillars, open in the middle.
		for sx in [-1.0, 1.0]:
			var pc := CollisionShape3D.new()
			var pb := BoxShape3D.new()
			pb.size = Vector3(3.0, 9.0, 3.0)
			pc.shape = pb
			pc.position = Vector3(sx * 4.5, 4.5, 0)
			body.add_child(pc)
	else:
		box.size = Vector3(aabb.size.x, top, aabb.size.z)
		cs.shape = box
		cs.position = Vector3(aabb.get_center().x, top * 0.5, aabb.get_center().z)
		body.add_child(cs)
	root.add_child(body)
	if visuals:
		if not _batch.has(m):
			_batch[m] = [far, []]
		_batch[m][1].append(t)


func _flush(root: Node3D) -> void:
	for m in _batch:
		var list: Array = _batch[m][1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _mesh(m)
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = m
		mmi.multimesh = mm
		mmi.visibility_range_end = float(_batch[m][0])
		mmi.visibility_range_end_margin = 40.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(mmi)
	_batch.clear()


func _build_site(s: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "%s_%s" % [str(s.kind).capitalize(), str(s.name).replace(" ", "")]
	root.position = s.pos
	root.rotation.y = _rng.randf() * TAU
	add_child(root)
	var r: float = s.radius
	_batch.clear()
	match s.kind:
		"village":
			_ring(root, ["cabin", "cabin", "house", "cabin", "house"], r * 0.62, 5)
			_place(root, "well", Vector3.ZERO, 0.0)
			_lamps(root, 2, r * 0.35)
		"town":
			_ring(root, ["house", "cabin", "longhouse", "house", "cabin", "stonehouse", "house", "cabin"], r * 0.55, 8)
			_ring(root, ["cabin", "house", "cabin", "house", "cabin", "cabin"], r * 0.88, 6, 0.4)
			_place(root, "well", Vector3.ZERO, 0.0)
			for i in 3:
				_place(root, "stall", Vector3(cos(i * 2.1) * 8.0, 0, sin(i * 2.1) * 8.0), -i * 2.1 + PI * 0.5)
			_lamps(root, 4, r * 0.3)
		"city":
			_place(root, "longhouse", Vector3(0, 0, -12), 0.0, 900.0)
			_ring(root, ["stonehouse", "house", "longhouse", "house", "stonehouse", "house", "longhouse", "house"], r * 0.42, 8, 0.2)
			_ring(root, ["house", "cabin", "house", "stonehouse", "cabin", "house", "cabin", "house", "cabin", "house", "stonehouse", "cabin"], r * 0.7, 12, 0.5)
			for i in 4:
				_place(root, "stall", Vector3(-9.0 + i * 6.0, 0, 6.0), PI)
			_place(root, "well", Vector3(0, 0, 14), 0.0)
			_walls(root, r * 0.98)
			_lamps(root, 6, r * 0.3)
		"capital":
			_place(root, "hall", Vector3(0, 0, -16), 0.0, 1400.0)
			for sx in [-1.0, 1.0]:
				_place(root, "tower", Vector3(sx * 16.0, 0, -22), 0.0, 1400.0)
			_ring(root, ["stonehouse", "longhouse", "stonehouse", "house", "longhouse", "stonehouse", "house", "longhouse"], r * 0.45, 8, 0.15, PI * 0.35)
			_ring(root, ["house", "stonehouse", "cabin", "house", "longhouse", "house", "cabin", "stonehouse", "house", "cabin", "house", "longhouse", "cabin", "house"], r * 0.72, 14, 0.4)
			for i in 6:
				_place(root, "stall", Vector3(-15.0 + i * 6.0, 0, 10.0), PI)
			_place(root, "well", Vector3(0, 0, 20), 0.0)
			_walls(root, r * 0.98)
			_lamps(root, 8, r * 0.32)
	_flush(root)
	if visuals:
		var l := Label3D.new()
		l.text = "%s\n%s - %s" % [s.name, KINDS[s.kind].label, Zones.label(Zones.LIST[s.zone])]
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.font_size = 48
		l.outline_size = 10
		l.pixel_size = 0.006
		l.modulate = Color(1.0, 0.9, 0.65)
		l.position = Vector3(0, 9.0 if s.kind in ["village", "town"] else 16.0, 0)
		l.visibility_range_end = r + 90.0
		root.add_child(l)


## Buildings around a ring, facing the centre. `skip` leaves gaps in the front arc
## (fraction of the ring kept clear around angle `clear_at`) for a plaza or the hall.
func _ring(root: Node3D, models: Array, radius: float, count: int, jitter := 0.25, clear_at := INF) -> void:
	for i in count:
		var a := (i + 0.5) * TAU / count + _rng.randf_range(-jitter, jitter) * (TAU / count) * 0.5
		if clear_at != INF and absf(wrapf(a - clear_at, -PI, PI)) < 0.45:
			continue
		var p := Vector3(cos(a), 0, sin(a)) * radius * _rng.randf_range(0.93, 1.05)
		# Door (+z) toward the centre.
		var yaw := atan2(-p.x, -p.z)
		_place(root, models[i % models.size()], p, yaw)


## Stone wall around a city or capital with four gates and corner towers.
func _walls(root: Node3D, radius: float) -> void:
	var seg := 10.0
	var n := int(TAU * radius / seg)
	for i in n:
		var a := i * TAU / n
		var p := Vector3(cos(a), 0, sin(a)) * radius
		var yaw := atan2(-p.x, -p.z)   # wall runs along local x, tangent to the ring
		var gate_slot := false
		for g in 4:
			if absf(wrapf(a - g * PI * 0.5, -PI, PI)) < (seg * 0.5) / radius:
				gate_slot = true
		if gate_slot:
			_place(root, "gate", p, yaw, 1000.0)
		elif i % maxi(n / 8, 1) == 0:
			_place(root, "tower", p, yaw, 1000.0)
		else:
			_place(root, "wall", p, yaw, 800.0)


func _lamps(root: Node3D, count: int, radius: float) -> void:
	for i in count:
		var a := (i + 0.25) * TAU / count
		var p := Vector3(cos(a), 0, sin(a)) * radius
		_place(root, "lamp", p, 0.0, 300.0)
		if visuals:
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.72, 0.4)
			light.light_energy = 1.6
			light.omni_range = 12.0
			light.distance_fade_enabled = true
			light.distance_fade_begin = 90.0
			light.distance_fade_length = 30.0
			var at := root.position + p.rotated(Vector3.UP, root.rotation.y)
			light.position = Vector3(p.x, world.builder.ground(at.x, at.z) - root.position.y + 3.9, p.z)
			root.add_child(light)


## The settlement whose area contains this point (with `margin` m of slack), or {}.
static func site_at(sites: Array, pos: Vector3, margin := 0.0) -> Dictionary:
	for s in sites:
		if Vector2(pos.x - s.pos.x, pos.z - s.pos.z).length() < float(s.radius) + margin:
			return s
	return {}
