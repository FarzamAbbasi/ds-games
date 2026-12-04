## Third-person orbit camera: mouse (captured) or right stick orbits, wheel / D-pad zooms,
## the SpringArm3D pulls the camera in front of walls and terrain so it never clips through.
## The rig is top_level so it follows the player smoothly instead of inheriting every jolt.
class_name CameraRig
extends Node3D

@export var target_path: NodePath = ^".."
@export var height := 1.55               # look-at height above the player's feet
@export var follow_sharpness := 14.0
@export var min_pitch_deg := -70.0
@export var max_pitch_deg := 35.0
@export var min_distance := 2.2
@export var max_distance := 9.0
@export var zoom_step := 0.6

var yaw := 0.0
var pitch := deg_to_rad(-16.0)
var distance := 5.0
var sprint_fov_kick := 0.0               # set by the player while sprinting (0..1)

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
	global_position = _target.global_position + Vector3.UP * height
	rotation = Vector3(pitch, yaw, 0.0)
	_arm.spring_length = distance


## Convert a 2D move input (x right, y back) into a flat world direction relative to the camera.
func direction_from_input(input: Vector2) -> Vector3:
	return Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		_orbit(-rel.x * deg_to_rad(Settings.mouse_sensitivity), -rel.y * deg_to_rad(Settings.mouse_sensitivity))
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # click into the game to take the mouse
	if event.is_action_pressed("camera_zoom_in"):
		distance = maxf(min_distance, distance - zoom_step)
	elif event.is_action_pressed("camera_zoom_out"):
		distance = minf(max_distance, distance + zoom_step)


func _orbit(d_yaw: float, d_pitch: float) -> void:
	yaw = wrapf(yaw + d_yaw, -PI, PI)
	if Settings.invert_y:
		d_pitch = -d_pitch
	pitch = clampf(pitch + d_pitch, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))


func _process(delta: float) -> void:
	var stick := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
	if stick != Vector2.ZERO:
		var rate := deg_to_rad(Settings.stick_sensitivity) * delta
		_orbit(-stick.x * rate, -stick.y * rate * 0.7)
	var goal := _target.global_position + Vector3.UP * height
	global_position = global_position.lerp(goal, 1.0 - exp(-follow_sharpness * delta))
	rotation = Vector3(pitch, yaw, 0.0)
	_arm.spring_length = lerpf(_arm.spring_length, distance, 1.0 - exp(-10.0 * delta))
	_camera.fov = lerpf(_camera.fov, Settings.camera_fov + 8.0 * sprint_fov_kick, 1.0 - exp(-6.0 * delta))
