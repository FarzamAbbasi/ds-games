## The spirit-drone: camera-relative flight, orbit camera on a spring arm, boost, and an optional bot pilot.
extends CharacterBody3D

const Terrain := preload("res://scripts/terrain.gd")
const Fx := preload("res://scripts/fx.gd")

const SPEED := 13.0
const BOOST_SPEED := 30.0
const VERT_SPEED := 8.0
const MAX_CLEARANCE := 34.0
const BOUND := 170.0
const DEADZONE := 0.18

var terrain: Terrain
var water_level := 0.0
var pivot: Node3D
var arm: SpringArm3D
var camera: Camera3D
var model: Node3D
var ring: MeshInstance3D
var light: OmniLight3D
var yaw := 0.0
var pitch := -0.3
var boost := 1.0
var boosting := false
var pad := -1
var bot_enabled := false
var bot_target := Vector3.ZERO
var _t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.6
	col.shape = sphere
	add_child(col)
	_build_model()

	pivot = Node3D.new()
	pivot.top_level = true
	add_child(pivot)
	arm = SpringArm3D.new()
	arm.spring_length = 7.5
	arm.margin = 0.3
	var probe := SphereShape3D.new()
	probe.radius = 0.35
	arm.shape = probe
	arm.add_excluded_object(get_rid())
	pivot.add_child(arm)
	camera = Camera3D.new()
	camera.fov = 68.0
	camera.near = 0.1
	camera.far = 900.0
	camera.current = true
	arm.add_child(camera)
	pivot.global_position = global_position
	pivot.rotation = Vector3(pitch, yaw, 0)


func _build_model() -> void:
	model = Node3D.new()
	add_child(model)
	var core := MeshInstance3D.new()
	var cs := SphereMesh.new()
	cs.radius = 0.24
	cs.height = 0.48
	core.mesh = cs
	core.material_override = Fx.emissive(Color(1.0, 0.72, 0.42), 9.0)
	model.add_child(core)

	var shell := MeshInstance3D.new()
	var ss := SphereMesh.new()
	ss.radius = 0.42
	ss.height = 0.84
	shell.mesh = ss
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.6, 0.75, 0.9, 0.18)
	glass.roughness = 0.04
	glass.metallic = 0.2
	glass.rim_enabled = true
	glass.rim = 0.6
	shell.mesh.surface_set_material(0, glass)
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(shell)

	var bronze := StandardMaterial3D.new()
	bronze.albedo_color = Color(0.32, 0.22, 0.14)
	bronze.metallic = 0.95
	bronze.roughness = 0.28
	ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.56
	tm.outer_radius = 0.66
	tm.rings = 48
	ring.mesh = tm
	ring.material_override = bronze
	model.add_child(ring)
	var halo := MeshInstance3D.new()
	var hm := TorusMesh.new()
	hm.inner_radius = 0.76
	hm.outer_radius = 0.79
	hm.rings = 48
	halo.mesh = hm
	halo.material_override = Fx.emissive(Color(1.0, 0.6, 0.3), 2.5)
	halo.rotation.x = PI * 0.5
	ring.add_child(halo)
	for i in 3:
		var fin := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 0.34, 0.16)
		fin.mesh = bm
		fin.material_override = bronze
		var a := TAU * i / 3.0
		fin.position = Vector3(cos(a) * 0.48, -0.16, sin(a) * 0.48)
		fin.rotation = Vector3(0, -a, 0.35)
		model.add_child(fin)

	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.72, 0.46)
	light.light_energy = 2.6
	light.omni_range = 11.0
	light.shadow_enabled = true
	light.light_volumetric_fog_energy = 2.0
	model.add_child(light)

	var trail := Fx.particles(70, 1.0, 0.22, 3.0)
	trail.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.18
	pm.spread = 180.0
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.5
	pm.gravity = Vector3(0, -0.4, 0)
	pm.scale_curve = Fx.curve([Vector2(0, 1), Vector2(1, 0)])
	pm.color_ramp = Fx.ramp([[0.0, Color(1, 0.85, 0.55, 1)], [1.0, Color(1, 0.35, 0.1, 0)]])
	trail.process_material = pm
	trail.position = Vector3(0, -0.1, 0)
	model.add_child(trail)


func _pad() -> int:
	var pads := Input.get_connected_joypads()
	return pads[0] if pads.size() > 0 else -1


func _stick(ax: JoyAxis, ay: JoyAxis) -> Vector2:
	var v := Vector2(Input.get_joy_axis(pad, ax), Input.get_joy_axis(pad, ay))
	var l := v.length()
	if l < DEADZONE:
		return Vector2.ZERO
	return v / l * minf(1.0, (l - DEADZONE) / (1.0 - DEADZONE))


func _key(k: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(k) else 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
		yaw -= event.relative.x * 0.004
		pitch = clampf(pitch - event.relative.y * 0.003, -1.25, 0.45)


func _physics_process(dt: float) -> void:
	pad = _pad()
	var wish := Vector3.ZERO
	var vert := 0.0
	var want_boost := false
	if bot_enabled:
		var steer := _bot_steer(dt)
		wish = Vector3(steer.x, 0, steer.z)
		vert = steer.y
		want_boost = Vector2(bot_target.x - position.x, bot_target.z - position.z).length() > 45.0 and boost > 0.4
	else:
		var move := Vector2.ZERO
		var look := Vector2.ZERO
		if pad >= 0:
			move = _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
			look = _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
			if Input.is_joy_button_pressed(pad, JOY_BUTTON_A):
				vert += 1.0
			if Input.is_joy_button_pressed(pad, JOY_BUTTON_B) or Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT) > 0.4:
				vert -= 1.0
			want_boost = Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) > 0.4 or Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)
		move += Vector2(_key(KEY_D) - _key(KEY_A), _key(KEY_S) - _key(KEY_W))
		look += Vector2(_key(KEY_RIGHT) - _key(KEY_LEFT), _key(KEY_DOWN) - _key(KEY_UP))
		vert += _key(KEY_SPACE) - maxf(_key(KEY_CTRL), _key(KEY_C))
		want_boost = want_boost or Input.is_physical_key_pressed(KEY_SHIFT)
		if move.length() > 1.0:
			move = move.normalized()
		yaw -= look.x * 2.4 * dt
		pitch = clampf(pitch - look.y * 1.7 * dt, -1.25, 0.45)
		wish = Basis(Vector3.UP, yaw) * Vector3(move.x, 0, move.y)
	vert = clampf(vert, -1.0, 1.0)

	boosting = want_boost and boost > 0.05 and wish.length() > 0.2
	boost = clampf(boost + (-0.38 if boosting else 0.2) * dt, 0.0, 1.0)
	var speed := BOOST_SPEED if boosting else SPEED
	var target := wish * speed + Vector3.UP * vert * VERT_SPEED
	velocity = velocity.lerp(target, 1.0 - exp(-(2.5 if boosting else 4.5) * dt))

	var ground := terrain.height_at(position.x, position.z)
	if position.y > ground + MAX_CLEARANCE:
		velocity.y = minf(velocity.y, -3.0)
	if position.y < maxf(ground, water_level) + 1.0:
		velocity.y = maxf(velocity.y, 2.5)                   # hover cushion over ground and water
	var flat := Vector2(position.x, position.z)
	if flat.length() > BOUND:
		var push := -flat.normalized() * (flat.length() - BOUND) * 3.0
		velocity.x += push.x
		velocity.z += push.y
	move_and_slide()


## Bot pilot (used by the automated test): fly high between targets, drop down on arrival.
func _bot_steer(dt: float) -> Vector3:
	var to := bot_target - global_position
	var flat := Vector3(to.x, 0, to.z)
	var d := flat.length()
	var alt := bot_target.y
	if d > 12.0:
		var g := -INF
		var dir := flat / d
		for k in 5:
			var p := global_position + dir * (k * 6.0)
			g = maxf(g, terrain.height_at(p.x, p.z))
		alt = maxf(g + 10.0, bot_target.y)
	if d > 1.0:
		yaw = lerp_angle(yaw, atan2(-flat.x, -flat.z), 1.0 - exp(-2.0 * dt))
	var w := flat.normalized() * clampf(d / 5.0, 0.0, 1.0) if d > 0.01 else Vector3.ZERO
	return Vector3(w.x, clampf((alt - global_position.y) * 0.4, -1.0, 1.0), w.z)


func _process(dt: float) -> void:
	_t += dt
	pivot.global_position = pivot.global_position.lerp(global_position + Vector3(0, 0.8, 0), 1.0 - exp(-8.0 * dt))
	pivot.rotation = Vector3(pitch, yaw, 0)
	camera.fov = lerpf(camera.fov, 80.0 if boosting else 68.0, 1.0 - exp(-3.0 * dt))
	ring.rotation.y += dt * (6.0 if boosting else 2.0)
	ring.rotation.x = sin(_t * 0.7) * 0.4
	var lv := Basis(Vector3.UP, yaw).inverse() * velocity
	var k := 1.0 - exp(-5.0 * dt)
	model.position.y = sin(_t * 2.2) * 0.1
	model.rotation.y = lerp_angle(model.rotation.y, yaw, k)
	model.rotation.x = lerpf(model.rotation.x, clampf(lv.z * 0.025, -0.5, 0.5), k)
	model.rotation.z = lerpf(model.rotation.z, clampf(-lv.x * 0.03, -0.5, 0.5), k)
	light.light_energy = lerpf(light.light_energy, 2.6, 1.0 - exp(-2.0 * dt))


func flash() -> void:
	light.light_energy = 8.0


func rumble(weak: float, strong: float, seconds: float) -> void:
	if pad >= 0:
		Input.start_joy_vibration(pad, weak, strong, seconds)


func set_view(new_yaw: float, new_pitch: float) -> void:
	yaw = new_yaw
	pitch = new_pitch
	pivot.rotation = Vector3(pitch, yaw, 0)
	pivot.global_position = global_position + Vector3(0, 0.8, 0)
