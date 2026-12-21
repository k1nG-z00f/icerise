class_name Models
extends RefCounted
## Instances the Blender-built models in res://assets/models (made by tools/blender).
##
## Contract with the asset scripts:
## - Surfaces using the material named "Accent" are re-tinted at runtime (e.g. by rarity).
## - Named empties (Muzzle, Beacon, FirePoint, UsePoint, Light, ...) arrive as Node3D markers.
## Every call returns null when a model is missing, so callers can fall back to primitives.

const PATH := "res://assets/models/%s/%s.glb"
## Meshy-made replacements (single textured mesh, arbitrary scale/orientation). When one
## exists its Blender model becomes an invisible layout reference: the Meshy mesh is turned by
## MESHY_YAW, scaled so its largest side matches the Blender model's, set on the same base and
## centre, and the Blender markers (Muzzle, FirePoint, ...) are carried over proportionally.
## The accent colour then tints the whole texture lightly (it has no separate Accent parts).
const MESHY_PATH := "res://assets/meshy/%s/%s.glb"
## Extra yaw (radians) that turns a Meshy model to face the way its Blender model does.
## Meshy guns come barrel-left (-X) in their side view; the game's guns point along -Z.
const MESHY_YAW := {
	"weapons/*": -PI * 0.5,
	"props/turret": PI,
}
const MESHY_TINT := 0.3
## Set false to go back to the Blender models everywhere.
static var use_meshy := true

static var _scenes := {}
static var _tints := {}
static var _conform := {}      # "cat/model" -> {xf: Transform3D, markers: [[name, Transform3D]]}


static func _scene(path: String) -> PackedScene:
	var ps: PackedScene = _scenes.get(path)
	if ps == null and ResourceLoader.exists(path):
		ps = load(path) as PackedScene
		if ps:
			_scenes[path] = ps
	return ps


static func instance(category: String, model: String, accent: Variant = null) -> Node3D:
	var ps := _scene(PATH % [category, model])
	if ps == null:
		return null
	var meshy := _scene(MESHY_PATH % [category, model]) if use_meshy else null
	if meshy:
		return _meshy_instance(category, model, ps, meshy, accent)
	var n := ps.instantiate() as Node3D
	if n and accent is Color:
		tint_accent(n, accent)
	return n


static func _meshy_instance(category: String, model: String, ref: PackedScene, meshy: PackedScene,
		accent: Variant) -> Node3D:
	var key := "%s/%s" % [category, model]
	var root := Node3D.new()
	root.name = model
	var m := meshy.instantiate() as Node3D
	root.add_child(m)
	if not _conform.has(key):
		_conform[key] = _measure(key, ref, root, m)
	var c: Dictionary = _conform[key]
	m.transform = c.xf
	for mk in c.markers:
		var marker := Marker3D.new()
		marker.name = mk[0]
		marker.transform = mk[1]
		root.add_child(marker)
	if accent is Color:
		tint_whole(root, accent, MESHY_TINT)
	return root


## A Meshy model with no Blender reference (vehicles, world machines, the glider): turned by
## `rot`, scaled uniformly to fit inside `fit` (metres; an axis of 0 is ignored), centred on
## X/Z and stood on y = 0. Null when the file is missing or use_meshy is off, so callers can
## keep building their primitives.
static func meshy_fit(category: String, model: String, fit: Vector3, rot := Basis.IDENTITY) -> Node3D:
	if not use_meshy:
		return null
	var ps := _scene(MESHY_PATH % [category, model])
	if ps == null:
		return null
	var root := Node3D.new()
	root.name = model
	var m := ps.instantiate() as Node3D
	root.add_child(m)
	m.transform = Transform3D(rot, Vector3.ZERO)
	var b := bounds(root)
	var s := INF
	for i in 3:
		if fit[i] > 0.0 and b.size[i] > 0.0001:
			s = minf(s, fit[i] / b.size[i])
	if s == INF:
		s = 1.0
	m.transform = Transform3D(rot.scaled(Vector3.ONE * s), Vector3.ZERO)
	b = bounds(root)
	m.position = Vector3(-b.get_center().x, -b.position.y, -b.get_center().z)
	return root


## Works out once per model how to place the Meshy mesh onto the Blender reference.
static func _measure(key: String, ref: PackedScene, root: Node3D, m: Node3D) -> Dictionary:
	var r := ref.instantiate() as Node3D
	var rb := bounds(r)
	var yaw: float = MESHY_YAW.get(key, MESHY_YAW.get(key.get_slice("/", 0) + "/*", 0.0))
	m.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)
	var mb := bounds(root)
	var big := maxf(mb.size.x, maxf(mb.size.y, mb.size.z))
	var want := maxf(rb.size.x, maxf(rb.size.y, rb.size.z))
	var s := want / big if big > 0.0001 else 1.0
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
	m.transform = Transform3D(basis, Vector3.ZERO)
	mb = bounds(root)
	var off := Vector3(rb.get_center().x - mb.get_center().x, rb.position.y - mb.position.y, rb.get_center().z - mb.get_center().z)
	m.transform = Transform3D(basis, off)
	mb = bounds(root)
	var markers := []
	for n: Node3D in r.find_children("*", "Node3D", true, false):
		if n is MeshInstance3D or n is VisualInstance3D or n.get_child_count() > 0 and n.find_children("*", "MeshInstance3D", true, false).size() > 0:
			continue
		var xf := local_xform(r, n)
		var u := (xf.origin - rb.position) / rb.size.max(Vector3.ONE * 0.0001)
		xf.origin = mb.position + u * mb.size
		markers.append([n.name, xf])
	r.free()
	return {"xf": m.transform, "markers": markers}


## Lean every surface's colour towards `c` (keeps the texture). Shared per colour + material.
static func tint_whole(root: Node, c: Color, amount: float) -> void:
	var k := Color.WHITE.lerp(c, amount)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null:
				continue
			var key := "%d|%s" % [m.get_instance_id(), k.to_html()]
			var t: BaseMaterial3D = _tints.get(key)
			if t == null:
				t = m.duplicate() as BaseMaterial3D
				t.albedo_color = k
				_tints[key] = t
			mi.set_surface_override_material(i, t)


## Re-colour every "Accent" surface under `root`. Tinted materials are shared per colour.
static func tint_accent(root: Node, c: Color) -> void:
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if m == null or m.resource_name != "Accent":
				continue
			var key := c.to_html()
			var t: BaseMaterial3D = _tints.get(key)
			if t == null:
				t = m.duplicate() as BaseMaterial3D
				t.albedo_color = c
				t.emission_enabled = true
				t.emission = c
				_tints[key] = t
			mi.set_surface_override_material(i, t)


## Transform of node `n` relative to `root` (works before either is in the tree).
static func local_xform(root: Node3D, n: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur and cur != root:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t


## Position of a named marker relative to `root`, or `fallback` if the model has none.
static func marker_pos(root: Node3D, marker: String, fallback := Vector3.ZERO) -> Vector3:
	var m := root.find_child(marker, true, false) as Node3D
	return local_xform(root, m).origin if m else fallback


## Move a nested marker so it is a direct child of `root` (code looks it up by name there).
static func hoist_marker(root: Node3D, marker: String) -> Node3D:
	var m := root.find_child(marker, true, false) as Node3D
	if m == null or m.get_parent() == root:
		return m
	var xf := local_xform(root, m)
	m.get_parent().remove_child(m)
	m.owner = null
	m.transform = xf
	root.add_child(m)
	m.owner = root
	return m


## Bounding box of every mesh under `root`, in root space.
static func bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var b := local_xform(root, mi) * mi.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


## Uniformly scale a model so its bounding box is `height` tall.
static func fit_height(n: Node3D, height: float) -> void:
	var h := bounds(n).size.y
	if h > 0.001:
		n.scale = Vector3.ONE * (height / h)


## Uniformly scale a model so its largest dimension is `size`.
static func fit_size(n: Node3D, size: float) -> void:
	var s := bounds(n).size
	var m := maxf(s.x, maxf(s.y, s.z))
	if m > 0.001:
		n.scale = Vector3.ONE * (size / m)


## A model with a box collider around it, as a StaticBody3D added to `parent`.
## The body is placed at `pos` (parent space) with `yaw`; `height` > 0 rescales the model.
static func solid(parent: Node, category: String, model: String, pos: Vector3, yaw := 0.0,
		height := 0.0, accent: Variant = null) -> StaticBody3D:
	var n := instance(category, model, accent)
	if n == null:
		return null
	if height > 0.0:
		fit_height(n, height)
	var body := StaticBody3D.new()
	body.add_child(n)
	var b := bounds(n)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = b.size * n.scale
	cs.shape = shape
	cs.position = b.get_center() * n.scale
	body.add_child(cs)
	parent.add_child(body)
	body.position = pos
	body.rotation.y = yaw
	return body
