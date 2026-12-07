## Third-person orbit camera: mouse (captured) or right stick orbits, wheel or D-pad down (cycle) zooms,
## the SpringArm3D pulls the camera in front of walls and terrain so it never clips through.
## The rig is top_level so it follows the player smoothly instead of inheriting every jolt.
## While locked on, the rig keeps the player and the target in view and camera input switches
## targets instead of orbiting.
class_name CameraRig
extends Node3D

## While locked on, a sideways flick of the camera stick or mouse asks to switch target.
signal target_switch_requested(direction: int)

@export var target_path: NodePath = ^".."
@export var height := 1.55               # look-at height above the player's feet
@export var follow_sharpness := 14.0
@export var min_pitch_deg := -70.0
@export var max_pitch_deg := 35.0
@export var min_distance := 2.2
@export var max_distance := 9.0
@export var zoom_step := 0.6
@export var lock_sharpness := 7.0
## Accumulated sideways mouse movement (pixels) or stick flick that switches lock target.
@export var switch_threshold_mouse := 90.0
@export var max_shake_offset := 0.35
## Sideways camera offset while locked on, so the target is not hidden behind the player.
@export var lock_shoulder_offset := 0.9

var yaw := 0.0
var pitch := deg_to_rad(-16.0)
var distance := 5.0
var sprint_fov_kick := 0.0               # set by the player while sprinting (0..1)
## Enemy the player is locked on to (set by Player), or null.
var lock_target: Node3D = null

var _trauma := 0.0
var _captured_msec := -10000
var _switch_accum := 0.0
var _switch_cooldown := 0.0
var _recenter_yaw := NAN
var _shoulder := 0.0
## During a conversation: the point (an NPC's face) the camera frames past the player's shoulder.
var talk_point := Vector3.INF
var _distance_before_talk := 5.0

@onready var _arm: SpringArm3D = $SpringArm3D
@onready var _camera: Camera3D = $SpringArm3D/Camera3D
@onready var _target: Node3D = get_node(target_path)


func _ready() -> void:
	top_level = true
	if _target is CollisionObject3D:
		_arm.add_excluded_object((_target as CollisionObject3D).get_rid())
	snap_to_target()


func camera() -> Camera3D:
	return _camera


## Jump straight to the target (after spawning / respawning) instead of gliding there.
func snap_to_target(face_yaw := NAN) -> void:
	if not is_nan(face_yaw):
		yaw = face_yaw
	_recenter_yaw = NAN
	global_position = _target.global_position + Vector3.UP * height
	rotation = Vector3(pitch, yaw, 0.0)
	_arm.spring_length = distance


## Smoothly swing behind the player (lock-on pressed with nothing to lock on to).
func recenter(face_yaw: float) -> void:
	_recenter_yaw = face_yaw


## Add camera shake; strength 0..1, stacks and decays quickly.
func shake(strength: float) -> void:
	_trauma = minf(1.0, _trauma + strength)


## True right after a click captured the mouse, so that click is not also an attack.
func just_captured_mouse() -> bool:
	return Time.get_ticks_msec() - _captured_msec < 200


## Convert a 2D move input (x right, y back) into a flat world direction relative to the camera.
func direction_from_input(input: Vector2) -> Vector3:
	return Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		if lock_target:
			_accumulate_switch(rel.x, switch_threshold_mouse)
		else:
			_orbit(-rel.x * deg_to_rad(Settings.mouse_sensitivity), -rel.y * deg_to_rad(Settings.mouse_sensitivity))
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
				and DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # click into the game to take the mouse
			_captured_msec = Time.get_ticks_msec()
	if event.is_action_pressed("camera_zoom_in"):
		distance = maxf(min_distance, distance - zoom_step)
	elif event.is_action_pressed("camera_zoom_out"):
		distance = minf(max_distance, distance + zoom_step)
	elif event.is_action_pressed("camera_zoom_cycle"):
		# Gamepad: step through near / middle / far (the D-pad's other directions are skills).
		var stops := [min_distance + 0.8, 5.0, max_distance - 1.0]
		var next := 0
		for i in stops.size():
			if distance < stops[i] - 0.1:
				next = i
				break
		distance = stops[next]


func _accumulate_switch(amount: float, threshold: float) -> void:
	if _switch_cooldown > 0.0:
		return
	_switch_accum += amount
	if absf(_switch_accum) >= threshold:
		target_switch_requested.emit(1 if _switch_accum > 0.0 else -1)
		_switch_accum = 0.0
		_switch_cooldown = 0.4


func _orbit(d_yaw: float, d_pitch: float) -> void:
	_recenter_yaw = NAN
	yaw = wrapf(yaw + d_yaw, -PI, PI)
	if Settings.invert_y:
		d_pitch = -d_pitch
	pitch = clampf(pitch + d_pitch, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))


func _process(delta: float) -> void:
	_switch_cooldown = maxf(0.0, _switch_cooldown - delta)
	var stick := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	if talk_point != Vector3.INF:
		_follow_point(talk_point, delta, 0.25)
	elif lock_target and is_instance_valid(lock_target):
		_follow_lock(delta)
		if absf(stick.x) > 0.75:
			_accumulate_switch(signf(stick.x), 0.5)
		else:
			_switch_accum = 0.0
	elif stick != Vector2.ZERO:
		var rate := deg_to_rad(Settings.stick_sensitivity) * delta
		_orbit(-stick.x * rate, -stick.y * rate * 0.7)
	if not is_nan(_recenter_yaw):
		yaw = lerp_angle(yaw, _recenter_yaw, 1.0 - exp(-10.0 * delta))
		if absf(angle_difference(yaw, _recenter_yaw)) < 0.01:
			_recenter_yaw = NAN
	var goal := _target.global_position + Vector3.UP * height
	global_position = global_position.lerp(goal, 1.0 - exp(-follow_sharpness * delta))
	rotation = Vector3(pitch, yaw, 0.0)
	_arm.spring_length = lerpf(_arm.spring_length, distance, 1.0 - exp(-10.0 * delta))
	_camera.fov = lerpf(_camera.fov, Settings.camera_fov + 8.0 * sprint_fov_kick, 1.0 - exp(-6.0 * delta))
	var want_shoulder := lock_shoulder_offset if (lock_target and is_instance_valid(lock_target)) or talk_point != Vector3.INF else 0.0
	_shoulder = lerpf(_shoulder, want_shoulder, 1.0 - exp(-5.0 * delta))
	_apply_shake(delta)


## Frame a conversation: look past the player's shoulder at `point` (the speaker's head).
func frame_conversation(point: Vector3) -> void:
	if talk_point == Vector3.INF:
		_distance_before_talk = distance
	talk_point = point
	distance = clampf(3.0, min_distance, max_distance)


func end_conversation() -> void:
	if talk_point == Vector3.INF:
		return
	talk_point = Vector3.INF
	distance = _distance_before_talk


func _follow_point(point: Vector3, delta: float, lift: float) -> void:
	var to := point - _target.global_position
	var flat := Vector2(to.x, to.z).length()
	if flat < 0.3:
		return
	var want_yaw := atan2(-to.x, -to.z)
	var want_pitch := clampf(atan2(to.y - height - lift, flat), deg_to_rad(-30.0), deg_to_rad(15.0))
	var k := 1.0 - exp(-lock_sharpness * delta)
	yaw = lerp_angle(yaw, want_yaw, k)
	pitch = lerpf(pitch, want_pitch, k)


## Look past the player at the target: yaw behind the player, pitch toward the target's chest.
func _follow_lock(delta: float) -> void:
	var to := lock_target.global_position - _target.global_position
	var flat := Vector2(to.x, to.z).length()
	if flat < 0.3:
		return
	var want_yaw := atan2(-to.x, -to.z)
	var want_pitch := clampf(atan2(to.y - 0.6, flat) - deg_to_rad(14.0), deg_to_rad(-45.0), deg_to_rad(10.0))
	var k := 1.0 - exp(-lock_sharpness * delta)
	yaw = lerp_angle(yaw, want_yaw, k)
	pitch = lerpf(pitch, want_pitch, k)


func _apply_shake(delta: float) -> void:
	if _trauma <= 0.0:
		_camera.h_offset = _shoulder
		_camera.v_offset = 0.0
		return
	var amount := _trauma * _trauma * max_shake_offset
	_camera.h_offset = _shoulder + randf_range(-1.0, 1.0) * amount
	_camera.v_offset = randf_range(-1.0, 1.0) * amount
	_trauma = maxf(0.0, _trauma - delta * 2.5)
