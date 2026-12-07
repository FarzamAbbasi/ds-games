## Base class for every animated character visual (knight, skeletons, later NPCs).
## The scene's first child must be the imported glTF (which contains an AnimationPlayer).
## Gameplay code talks only to this API: play / play_once / current_clip / clip_length / flash.
class_name CharacterModel
extends Node3D

## Clips that must repeat. The glTF import leaves every clip as play-once.
const LOOPING := ["Idle", "Idle_B", "Idle_Combat", "Unarmed_Idle", "2H_Melee_Idle", "Walking_A", "Walking_B",
		"Walking_C", "Walking_D_Skeletons", "Walking_Backwards", "Running_A", "Running_B", "Running_C",
		"Running_Strafe_Left", "Running_Strafe_Right", "Jump_Idle", "Blocking", "Cheer", "Sit_Floor_Idle",
		"Spellcasting", "Lie_Idle", "Skeleton_Inactive_Standing_Pose", "Skeleton_Inactive_Floor_Pose"]

## Height the imported model is scaled to, in metres, and its height in the source file.
@export var target_height := 1.8
## Colour multiplied over every mesh (white = none). Gives enemy variants their own look.
@export var tint := Color(1, 1, 1)
@export var source_height := 2.31

var _source: Node3D
var _anim: AnimationPlayer
var _meshes: Array[MeshInstance3D] = []
var _flash_mat: StandardMaterial3D
var _flash_tween: Tween
## Overlay each mesh shows when not flashing (e.g. a rarity glow on the weapon).
var _base_overlay := {}

## Bones driven by the upper clip in play_layered(): the spine and everything above it, plus the
## arm IK controllers of the KayKit rig. Legs and hips keep the lower clip.
const UPPER_BONES := ["spine", "chest", "head", "upperarm.l", "lowerarm.l", "wrist.l", "hand.l", "handslot.l",
		"upperarm.r", "lowerarm.r", "wrist.r", "hand.r", "handslot.r", "elbowIK.l", "handIK.l", "elbowIK.r", "handIK.r"]

var _tree: AnimationTree
var _lower: AnimationNodeAnimation
var _upper: AnimationNodeAnimation
var _lower_speed: AnimationNodeTimeScale
var _layered_upper := ""


func _ready() -> void:
	_source = get_child(0) as Node3D
	_source.scale = Vector3.ONE * (target_height / source_height)
	_anim = _source.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip in LOOPING:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	for n in _source.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(n as MeshInstance3D)
	if tint != Color(1, 1, 1):
		apply_tint(tint)
	play("Idle")


## Multiply every mesh by `colour` (as a permanent overlay that hit flashes respect).
## Meshes added later (weapons) call this again from their model script.
func apply_tint(colour: Color) -> void:
	tint = colour
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	m.albedo_color = colour
	for mesh in find_children("*", "MeshInstance3D", true, false):
		set_base_overlay(mesh as MeshInstance3D, m)


func has_clip(clip: String) -> bool:
	return _anim.has_animation(clip)


## Cross-fade to `clip`. Does nothing if it is already playing (so it is safe to call every frame).
func play(clip: String, blend := 0.2, speed := 1.0) -> void:
	stop_layered()
	if not _anim.has_animation(clip):
		push_warning("%s: no animation %s" % [name, clip])
		return
	_anim.speed_scale = speed
	if _anim.current_animation == clip:
		return
	_anim.play(clip, blend)


## Restart `clip` from the beginning even if it is the current one (attacks, dodges, hits).
func play_once(clip: String, blend := 0.1, speed := 1.0) -> void:
	stop_layered()
	if not _anim.has_animation(clip):
		push_warning("%s: no animation %s" % [name, clip])
		return
	_anim.speed_scale = speed
	_anim.play(clip, blend)
	_anim.seek(0.0, true)


func current_clip() -> String:
	return _anim.current_animation


## False once a play-once clip has finished.
func is_playing() -> bool:
	return is_layered() or _anim.is_playing()


## Legs play `lower` (e.g. a walk) while the upper body plays `upper` (e.g. the guard pose).
## Safe to call every frame. Any play() / play_once() call ends the layering.
func play_layered(lower: String, upper: String, lower_speed := 1.0) -> void:
	if not (_anim.has_animation(lower) and _anim.has_animation(upper)):
		push_warning("%s: no animation %s or %s" % [name, lower, upper])
		return
	if _tree == null:
		_build_tree(upper)
	_lower.animation = lower
	_upper.animation = upper
	_tree.set("parameters/lower_speed/scale", lower_speed)
	if not _tree.active:
		_anim.active = false
		_tree.active = true
	_layered_upper = upper


func is_layered() -> bool:
	return _tree != null and _tree.active


## Upper-body clip while layered, else "".
func layered_upper() -> String:
	return _layered_upper if is_layered() else ""


## [clip, upper clip] playing now (the legs' clip while layered, else upper is ""). Multiplayer
## sends it so other players' copies of this character play the same thing.
func clip_state() -> Array[String]:
	if is_layered():
		return [String(_lower.animation), _layered_upper]
	return [String(_anim.current_animation), ""]


## Play what clip_state() returned on another machine. Unknown clips are ignored.
func apply_clip_state(clip: String, upper: String) -> void:
	if upper != "" and has_clip(clip) and has_clip(upper):
		play_layered(clip, upper)
	elif has_clip(clip):
		play(clip, 0.15)


func stop_layered() -> void:
	if _tree == null or not _tree.active:
		return
	_tree.active = false
	_anim.active = true
	_layered_upper = ""


## lower -> TimeScale -> Blend2(filtered to UPPER_BONES) <- upper; blend fixed at 1.
func _build_tree(sample_upper: String) -> void:
	var bt := AnimationNodeBlendTree.new()
	_lower = AnimationNodeAnimation.new()
	_upper = AnimationNodeAnimation.new()
	_lower_speed = AnimationNodeTimeScale.new()
	var blend := AnimationNodeBlend2.new()
	blend.filter_enabled = true
	# Filter paths must match the animation tracks exactly, so take them from a real clip.
	var anim := _anim.get_animation(sample_upper)
	for i in anim.get_track_count():
		var path := anim.track_get_path(i)
		if path.get_subname_count() > 0 and String(path.get_subname(0)) in UPPER_BONES:
			blend.set_filter_path(path, true)
	bt.add_node("lower", _lower, Vector2(0, 0))
	bt.add_node("lower_speed", _lower_speed, Vector2(200, 0))
	bt.add_node("upper", _upper, Vector2(0, 200))
	bt.add_node("blend", blend, Vector2(400, 100))
	bt.connect_node("lower_speed", 0, "lower")
	bt.connect_node("blend", 0, "lower_speed")
	bt.connect_node("blend", 1, "upper")
	bt.connect_node("output", 0, "blend")
	_tree = AnimationTree.new()
	_tree.name = "LayerTree"
	_tree.active = false
	_anim.add_sibling(_tree)
	_tree.root_node = _tree.get_path_to(_anim.get_node(_anim.root_node))
	_tree.anim_player = _tree.get_path_to(_anim)
	_tree.tree_root = bt
	_tree.set("parameters/blend/blend_amount", 1.0)


func clip_length(clip: String) -> float:
	return _anim.get_animation(clip).length if _anim.has_animation(clip) else 0.0


## Brief coloured overlay on every mesh (hit feedback).
func flash(colour := Color(1, 1, 1), seconds := 0.18) -> void:
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_flash_mat.albedo_color = Color(colour, 0.85)
	for m in _meshes:
		m.material_overlay = _flash_mat
	if _flash_tween:
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_mat, "albedo_color:a", 0.0, seconds)
	_flash_tween.tween_callback(_clear_flash)


func _clear_flash() -> void:
	for m in _meshes:
		m.material_overlay = _base_overlay.get(m)


## Permanent overlay for one mesh (null removes it). Survives hit flashes.
func set_base_overlay(mesh: MeshInstance3D, material: Material) -> void:
	if material:
		_base_overlay[mesh] = material
	else:
		_base_overlay.erase(mesh)
	if _flash_tween == null or not _flash_tween.is_running():
		mesh.material_overlay = material
