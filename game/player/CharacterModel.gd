@icon("res://addons/at-icons/node3d/person_body.svg")
class_name CharacterModel
extends Node3D
## Wraps the Quaternius mannequin (Godot/AnimationLibrary_Godot_Standard.glb):
## named animation states, tinting, and a right-hand socket for the gun.

const MODEL_PATH := "res://Godot/AnimationLibrary_Godot_Standard.glb"
const HAND_BONE := "DEF-hand.R"

## Logical state -> animation name in the glb.
const ANIMS := {
	"idle": "Idle_Loop",
	"walk": "Walk_Loop",
	"jog": "Jog_Fwd_Loop",
	"sprint": "Sprint_Loop",
	"crouch_idle": "Crouch_Idle_Loop",
	"crouch_walk": "Crouch_Fwd_Loop",
	"jump": "Jump_Loop",
	"aim": "Pistol_Idle_Loop",
	"shoot": "Pistol_Shoot",
	"reload": "Pistol_Reload",
	"hit": "Hit_Chest",
	"death": "Death01",
	"pickup": "PickUp_Table",
}
const ONE_SHOTS := ["shoot", "reload", "hit", "pickup"]

## Meshy-made character skins (rigged GLBs). The mannequin keeps playing the animations
## hidden and SkinRetarget copies its pose onto the skin. Set `skin` before add_child.
const SKINS := {
	"player": "res://assets/meshy/characters/player.glb",
	"raider": "res://assets/meshy/characters/raider.glb",
	"warden": "res://assets/meshy/characters/warden.glb",   # elite raiders, incl. the reactor Warden
}
## How strongly tint() colours a textured skin (0 = texture only, 1 = fully tinted).
const SKIN_TINT := 0.4

var skin := ""
var skin_root: Node3D           # the Meshy model, when a skin is in use
var anim: AnimationPlayer
var skeleton: Skeleton3D
var hand: BoneAttachment3D
var gun_socket: Node3D
var _gun_root: Node3D           # gun mount at the skin's right hand (skins only)
var state := ""
var _one_shot_until := 0.0
var _resolved := {}
static var _logged_once := false


func _ready() -> void:
	var model: Node3D = load(MODEL_PATH).instantiate()
	model.name = "Mannequin"
	# The mannequin faces +Z; Godot's forward is -Z.
	model.rotation.y = PI
	add_child(model)
	anim = model.find_children("*", "AnimationPlayer", true, false).front()
	skeleton = model.find_children("*", "Skeleton3D", true, false).front()
	# Index every animation by its lowercase name, with and without a "_loop" suffix
	# (Godot's importer may strip that suffix when it marks a clip as looping).
	for a in anim.get_animation_list():
		var key: String = a.get_slice("/", a.get_slice_count("/") - 1).to_lower()
		_resolved[key] = a
		for suffix in ["_loop", "-loop"]:
			if key.ends_with(suffix):
				_resolved[key.trim_suffix(suffix)] = a
			else:
				_resolved[key + suffix] = a
	if not _logged_once:
		_logged_once = true
		var missing := []
		for s in ANIMS:
			if _anim_name(s) == "":
				missing.append(ANIMS[s])
		if not missing.is_empty():
			push_warning("CharacterModel: missing animations %s. Available: %s" % [missing, anim.get_animation_list()])
	for s in ANIMS:
		var a := _anim_name(s)
		if a != "" and not s in ONE_SHOTS and s != "death":
			anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
		elif a != "":
			anim.get_animation(a).loop_mode = Animation.LOOP_NONE
	hand = BoneAttachment3D.new()
	hand.bone_name = HAND_BONE
	skeleton.add_child(hand)
	gun_socket = Node3D.new()
	gun_socket.name = "GunSocket"
	hand.add_child(gun_socket)
	# Hand bone axes: Y runs along the fingers. Point the gun barrel (-Z) along them.
	gun_socket.transform = Transform3D(Basis.from_euler(Vector3(-PI * 0.5, 0, 0)), Vector3(0.0, 0.1, 0.03))
	if skin != "":
		_apply_skin(model)
	play("idle")


## Swap the visible body for a Meshy skin; the mannequin stays as the hidden animation driver.
## Headless servers skip it (nobody sees it, and it saves the texture memory).
func _apply_skin(mannequin: Node3D) -> void:
	var path: String = SKINS.get(skin, "")
	if path == "" or DisplayServer.get_name() == "headless" or not ResourceLoader.exists(path):
		return
	var scene: PackedScene = load(path)
	if scene == null:
		return
	skin_root = scene.instantiate()
	skin_root.name = "Skin"
	skin_root.rotation.y = PI   # Meshy characters face +Z too
	add_child(skin_root)
	for ap in skin_root.find_children("*", "AnimationPlayer", true, false):
		ap.queue_free()
	var target: Skeleton3D = skin_root.find_children("*", "Skeleton3D", true, false).front()
	var rt := SkinRetarget.new()
	rt.name = "Retarget"
	target.add_child(rt)
	if not rt.setup(skeleton, self):
		skin_root.queue_free()
		skin_root = null
		return
	for mi in mannequin.find_children("*", "MeshInstance3D", true, false):
		mi.visible = false
	# The gun follows the skin's hand, turned the way the driver's hand is.
	_gun_root = Node3D.new()
	_gun_root.name = "GunRoot"
	add_child(_gun_root)
	gun_socket.reparent(_gun_root, false)
	rt.hand_follower = _gun_root


func _anim_name(s: String) -> String:
	var wanted: String = ANIMS.get(s, s)
	return _resolved.get(wanted.to_lower(), "")


## Loops/blends to a looping state; ignored while a one-shot is playing (unless forced).
func play(s: String, force := false) -> void:
	if not force and Time.get_ticks_msec() / 1000.0 < _one_shot_until and s != "death":
		return
	if s == state and anim.is_playing():
		return
	var a := _anim_name(s)
	if a == "":
		return
	state = s
	anim.play(a, 0.18)


func one_shot(s: String, speed := 1.0) -> void:
	var a := _anim_name(s)
	if a == "" or state == "death":
		return
	state = s
	anim.play(a, 0.06, speed)
	_one_shot_until = Time.get_ticks_msec() / 1000.0 + anim.get_animation(a).length / speed - 0.1


func is_busy() -> bool:
	return Time.get_ticks_msec() / 1000.0 < _one_shot_until


func tint(c: Color) -> void:
	if skin_root:
		# Keep the painted texture; just lean its colour towards c.
		var k := Color.WHITE.lerp(c, SKIN_TINT)
		for mi in skin_root.find_children("*", "MeshInstance3D", true, false):
			var m3 := mi as MeshInstance3D
			for s in m3.mesh.get_surface_count():
				var base := m3.mesh.surface_get_material(s)
				if base is BaseMaterial3D:
					var m: BaseMaterial3D = base.duplicate()
					m.albedo_color = k
					m3.set_surface_override_material(s, m)
		return
	for mi in find_children("*", "MeshInstance3D", true, false):
		if mi.get_parent() == gun_socket or gun_socket.is_ancestor_of(mi):
			continue
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.7
		(mi as MeshInstance3D).material_override = m


func set_gun(weapon: Dictionary) -> void:
	for c in gun_socket.get_children():
		c.queue_free()
	if weapon.is_empty():
		return
	gun_socket.add_child(WeaponMeshBuilder.build(weapon))


func muzzle_position() -> Vector3:
	for c in gun_socket.get_children():
		var m := c.get_node_or_null("Muzzle")
		if m:
			return m.global_position
	return gun_socket.global_position
