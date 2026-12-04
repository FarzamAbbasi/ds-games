## Visual-only knight: shows/hides gear meshes (customization, later equipment) and plays animations.
## Shared by the player and the main-menu preview. Gameplay code never touches the imported
## model directly; it goes through this script, so swapping the model later only changes this file.
class_name KnightModel
extends Node3D

## Height the imported model is scaled to, in metres.
const TARGET_HEIGHT := 1.8
const SOURCE_HEIGHT := 2.31          # measured from the KayKit Knight's bind pose

const SHIELDS := {
	"none": "",
	"round": "Round_Shield",
	"badge": "Badge_Shield",
	"rectangle": "Rectangle_Shield",
	"spike": "Spike_Shield",
}
const WEAPONS := {
	"1h_sword": "1H_Sword",
	"2h_sword": "2H_Sword",
}
## Clips that must repeat. The glTF import leaves every clip as play-once.
const LOOPING := ["Idle", "Walking_A", "Walking_B", "Running_A", "Running_B", "Jump_Idle",
		"2H_Melee_Idle", "Blocking", "Cheer", "Sit_Floor_Idle"]

@onready var _source: Node3D = $Knight
@onready var _anim: AnimationPlayer = $Knight/AnimationPlayer

var _gear := {}          # mesh name -> MeshInstance3D


func _ready() -> void:
	_source.scale = Vector3.ONE * (TARGET_HEIGHT / SOURCE_HEIGHT)
	for name in ["1H_Sword_Offhand", "Badge_Shield", "Rectangle_Shield", "Round_Shield", "Spike_Shield",
			"1H_Sword", "2H_Sword", "Knight_Helmet", "Knight_Cape"]:
		var mi := _source.find_child(name, true, false) as MeshInstance3D
		if mi:
			_gear[name] = mi
		else:
			push_warning("KnightModel: mesh %s not found in model" % name)
	for clip in LOOPING:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	apply_options(GameState.appearance)
	play("Idle")


## options: {"helmet": bool, "cape": bool, "shield": key of SHIELDS, "weapon": key of WEAPONS}
func apply_options(options: Dictionary) -> void:
	_set_visible("Knight_Helmet", bool(options.get("helmet", true)))
	_set_visible("Knight_Cape", bool(options.get("cape", true)))
	_set_visible("1H_Sword_Offhand", false)
	var weapon: String = options.get("weapon", "1h_sword")
	for key in WEAPONS:
		_set_visible(WEAPONS[key], key == weapon)
	# A two-handed sword needs both hands, so it hides the shield.
	var shield: String = "none" if weapon == "2h_sword" else options.get("shield", "round")
	for key in SHIELDS:
		if SHIELDS[key] != "":
			_set_visible(SHIELDS[key], key == shield)


func _set_visible(mesh_name: String, on: bool) -> void:
	if _gear.has(mesh_name):
		(_gear[mesh_name] as Node3D).visible = on


## Cross-fade to `clip`. Does nothing if it is already playing (so it is safe to call every frame).
func play(clip: String, blend := 0.2, speed := 1.0) -> void:
	if not _anim.has_animation(clip):
		push_warning("KnightModel: no animation %s" % clip)
		return
	_anim.speed_scale = speed
	if _anim.current_animation == clip:
		return
	_anim.play(clip, blend)


## Restart `clip` from the beginning even if it is the current one (attacks, dodges, landings).
func play_once(clip: String, blend := 0.1, speed := 1.0) -> void:
	if not _anim.has_animation(clip):
		push_warning("KnightModel: no animation %s" % clip)
		return
	_anim.speed_scale = speed
	_anim.play(clip, blend)
	_anim.seek(0.0, true)


func current_clip() -> String:
	return _anim.current_animation


func clip_length(clip: String) -> float:
	return _anim.get_animation(clip).length if _anim.has_animation(clip) else 0.0
