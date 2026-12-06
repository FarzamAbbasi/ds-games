## Base class for every animated character visual (knight, skeletons, later NPCs).
## The scene's first child must be the imported glTF (which contains an AnimationPlayer).
## Gameplay code talks only to this API: play / play_once / current_clip / clip_length / flash.
class_name CharacterModel
extends Node3D

## Clips that must repeat. The glTF import leaves every clip as play-once.
const LOOPING := ["Idle", "Idle_B", "Idle_Combat", "Unarmed_Idle", "2H_Melee_Idle", "Walking_A", "Walking_B",
		"Walking_C", "Walking_D_Skeletons", "Walking_Backwards", "Running_A", "Running_B", "Running_C",
		"Running_Strafe_Left", "Running_Strafe_Right", "Jump_Idle", "Blocking", "Cheer", "Sit_Floor_Idle",
		"Spellcasting", "Lie_Idle"]

## Height the imported model is scaled to, in metres, and its height in the source file.
@export var target_height := 1.8
@export var source_height := 2.31

var _source: Node3D
var _anim: AnimationPlayer
var _meshes: Array[MeshInstance3D] = []
var _flash_mat: StandardMaterial3D
var _flash_tween: Tween
## Overlay each mesh shows when not flashing (e.g. a rarity glow on the weapon).
var _base_overlay := {}


func _ready() -> void:
	_source = get_child(0) as Node3D
	_source.scale = Vector3.ONE * (target_height / source_height)
	_anim = _source.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip in LOOPING:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	for n in _source.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(n as MeshInstance3D)
	play("Idle")


func has_clip(clip: String) -> bool:
	return _anim.has_animation(clip)


## Cross-fade to `clip`. Does nothing if it is already playing (so it is safe to call every frame).
func play(clip: String, blend := 0.2, speed := 1.0) -> void:
	if not _anim.has_animation(clip):
		push_warning("%s: no animation %s" % [name, clip])
		return
	_anim.speed_scale = speed
	if _anim.current_animation == clip:
		return
	_anim.play(clip, blend)


## Restart `clip` from the beginning even if it is the current one (attacks, dodges, hits).
func play_once(clip: String, blend := 0.1, speed := 1.0) -> void:
	if not _anim.has_animation(clip):
		push_warning("%s: no animation %s" % [name, clip])
		return
	_anim.speed_scale = speed
	_anim.play(clip, blend)
	_anim.seek(0.0, true)


func current_clip() -> String:
	return _anim.current_animation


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
