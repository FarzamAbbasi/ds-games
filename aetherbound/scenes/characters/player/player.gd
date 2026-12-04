## Player character controller (Milestone 1: locomotion).
## States: GROUND (idle/walk/run/sprint), AIR (jump/fall), DODGE (roll).
## Milestone 2 adds ATTACK, BLOCK, HIT and DEAD states plus stamina/health components.
class_name Player
extends CharacterBody3D

enum State { GROUND, AIR, DODGE }

@export_group("Speeds (m/s)")
@export var walk_speed := 2.3
@export var run_speed := 5.6
@export var sprint_speed := 8.6
@export var acceleration := 12.0
@export var deceleration := 16.0
@export var air_control := 0.3
@export var turn_sharpness := 12.0

@export_group("Jump")
@export var jump_velocity := 7.8
@export var coyote_time := 0.12          # can still jump this long after walking off a ledge
@export var jump_buffer := 0.12          # a jump pressed this long before landing still counts

@export_group("Dodge")
@export var dodge_distance := 5.0
@export var dodge_time := 0.5
@export var dodge_cooldown := 0.2

var state := State.GROUND
var facing := Vector3.FORWARD            # flat direction the character model faces
var is_sprinting := false
var input_enabled := true

var _coyote := 0.0
var _jump_buffered := 0.0
var _dodge_t := 0.0
var _dodge_dir := Vector3.FORWARD
var _dodge_cd := 0.0
var _land_t := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

@onready var visual: Node3D = $Visual
@onready var model: KnightModel = $Visual/KnightModel
@onready var camera_rig: CameraRig = $CameraRig


func _ready() -> void:
	model.apply_options(GameState.appearance)


## Place the player at `xform` (a spawn marker) and reset motion and camera.
func teleport_to(xform: Transform3D) -> void:
	global_position = xform.origin
	velocity = Vector3.ZERO
	var fwd := -xform.basis.z
	fwd.y = 0.0
	facing = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	visual.rotation.y = atan2(facing.x, facing.z)
	state = State.GROUND
	_dodge_t = 0.0
	camera_rig.snap_to_target(atan2(-facing.x, -facing.z))


func _move_input() -> Vector2:
	if not input_enabled:
		return Vector2.ZERO
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")


func _physics_process(delta: float) -> void:
	var input := _move_input()
	var wish := camera_rig.direction_from_input(input)
	_coyote = coyote_time if is_on_floor() else maxf(0.0, _coyote - delta)
	_jump_buffered = maxf(0.0, _jump_buffered - delta)
	_dodge_cd = maxf(0.0, _dodge_cd - delta)
	_land_t = maxf(0.0, _land_t - delta)
	if input_enabled and Input.is_action_just_pressed("jump"):
		_jump_buffered = jump_buffer

	match state:
		State.GROUND, State.AIR:
			_locomotion(delta, wish, input.length())
		State.DODGE:
			_dodging(delta)

	if not is_on_floor():
		velocity.y -= _gravity * delta
	var was_airborne := state == State.AIR
	move_and_slide()

	if state == State.AIR and is_on_floor() and velocity.y <= 0.0:
		state = State.GROUND
		if was_airborne:
			_land_t = 0.22
			model.play_once("Jump_Land", 0.05)
	elif state == State.GROUND and not is_on_floor() and _coyote <= 0.0:
		state = State.AIR
	_face(delta)
	_animate()


func _locomotion(delta: float, wish: Vector3, amount: float) -> void:
	var walking := Input.is_action_pressed("walk") or amount < 0.55
	is_sprinting = input_enabled and Input.is_action_pressed("sprint") and amount > 0.5 and state == State.GROUND
	var speed := walk_speed if walking else (sprint_speed if is_sprinting else run_speed)
	var target := wish.normalized() * speed * minf(1.0, amount / 0.55 if walking else 1.0)
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var rate := (acceleration if target.length() > horizontal.length() else deceleration)
	if state == State.AIR:
		rate *= air_control
	horizontal = horizontal.lerp(target, 1.0 - exp(-rate * delta))
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if wish.length() > 0.1:
		facing = wish.normalized()
	camera_rig.sprint_fov_kick = 1.0 if is_sprinting else 0.0

	if _jump_buffered > 0.0 and (is_on_floor() or _coyote > 0.0):
		_jump_buffered = 0.0
		_coyote = 0.0
		velocity.y = jump_velocity
		state = State.AIR
		model.play_once("Jump_Start", 0.08, 1.4)
	elif input_enabled and Input.is_action_just_pressed("dodge") and is_on_floor() and _dodge_cd <= 0.0:
		_start_dodge(wish)


func _start_dodge(wish: Vector3) -> void:
	state = State.DODGE
	_dodge_t = 0.0
	_dodge_dir = wish.normalized() if wish.length() > 0.1 else facing
	facing = _dodge_dir
	visual.rotation.y = atan2(facing.x, facing.z)    # roll exactly where the player asked
	model.play_once("Dodge_Forward", 0.05, model.clip_length("Dodge_Forward") / dodge_time)
	camera_rig.sprint_fov_kick = 0.0


func _dodging(delta: float) -> void:
	_dodge_t += delta
	var k := clampf(_dodge_t / dodge_time, 0.0, 1.0)
	# Burst of speed that eases out; the integral over the roll equals dodge_distance.
	var speed := dodge_distance / dodge_time * 2.0 * (1.0 - k)
	velocity.x = _dodge_dir.x * speed
	velocity.z = _dodge_dir.z * speed
	if k >= 1.0:
		state = State.GROUND if is_on_floor() else State.AIR
		_dodge_cd = dodge_cooldown


func _face(delta: float) -> void:
	if state == State.DODGE:
		return
	var goal := atan2(facing.x, facing.z)            # the KayKit model faces +Z
	visual.rotation.y = lerp_angle(visual.rotation.y, goal, 1.0 - exp(-turn_sharpness * delta))


func _animate() -> void:
	match state:
		State.DODGE:
			return
		State.AIR:
			if model.current_clip() != "Jump_Start" or velocity.y < 1.0:
				model.play("Jump_Idle", 0.25)
		State.GROUND:
			if _land_t > 0.0:
				return
			var h := Vector2(velocity.x, velocity.z).length()
			if h < 0.35:
				model.play("Idle", 0.25)
			elif h < 3.0:
				model.play("Walking_A", 0.25, clampf(h / 2.0, 0.6, 1.5))
			elif is_sprinting:
				model.play("Running_B", 0.2, clampf(h / 7.5, 0.9, 1.4))
			else:
				model.play("Running_A", 0.2, clampf(h / 5.6, 0.8, 1.3))
