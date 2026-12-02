## Ember Vale: fly a spirit-drone around a valley at dusk, gather light shards and relight the beacons.
## Command-line options (after `--`):  --autotest   bot plays the whole game, exit code 0 on success
##                                       --shots=DIR  save a few screenshots to DIR and quit
extends Node3D

const Terrain := preload("res://scripts/terrain.gd")
const Player := preload("res://scripts/player.gd")
const Hud := preload("res://scripts/hud.gd")
const Fx := preload("res://scripts/fx.gd")

const SEED := 7
const BEACON_COUNT := 5
const SHARDS_PER_BEACON := 3
const PICKUP_RANGE := 2.6
const DEPOSIT_RANGE := 6.5
const BEST_PATH := "user://best_time.json"
const WARM := Color(1.0, 0.58, 0.26)

var args := {}
var rng := RandomNumberGenerator.new()
var terrain: Terrain
var water_level := 0.0
var world: Node3D
var env: Environment
var sun: DirectionalLight3D
var player: Player
var hud: Hud
var fireflies: GPUParticles3D
var rock_material: StandardMaterial3D
var shards: Array[Dictionary] = []
var beacons: Array[Dictionary] = []
var occupied: Array[Vector3] = []
var carried := 0
var lit := 0
var elapsed := 0.0
var won := false
var won_at := 0.0
var best := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	rng.seed = SEED
	world = Node3D.new()
	world.name = "World"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	var t0 := Time.get_ticks_msec()
	terrain = Terrain.new(SEED)
	water_level = _water_level()
	rock_material = _rock_material()
	_build_environment()
	_build_terrain()
	_build_water()
	_place_beacons()
	_place_shards()
	_spawn_player()
	_scatter_props()
	_build_grass()
	_build_fireflies()
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.main = self
	layer.add_child(hud)
	best = _load_best()
	print("Ember Vale: world built in %d ms (water level %.1f)" % [Time.get_ticks_msec() - t0, water_level])

	if args.has("autotest"):
		_start_autotest()
	if args.has("shots"):
		_take_shots(args["shots"])


# ---------------------------------------------------------------- world building

func _water_level() -> float:
	var sorted: PackedFloat32Array = terrain.heights.duplicate()
	sorted.sort()
	return sorted[int(sorted.size() * 0.07)]


func _tex(path: String) -> Texture2D:
	return load("res://assets/" + path) as Texture2D


func _rock_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _tex("ground/cliff_side_diff_1k.jpg")
	m.albedo_color = Color(0.85, 0.82, 0.8)
	m.normal_enabled = true
	m.normal_texture = _tex("ground/cliff_side_nor_gl_1k.jpg")
	m.roughness_texture = _tex("ground/cliff_side_rough_1k.jpg")
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(0.3, 0.3, 0.3)
	return m


func _build_environment() -> void:
	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = _tex("sky/belfast_sunset_puresky_2k.hdr")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.background_energy_multiplier = 0.6
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.5
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 1.8
	env.ssil_enabled = true
	env.ssr_enabled = true
	env.ssr_max_steps = 96
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	env.sdfgi_min_cell_size = 0.4
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(1, 1.0)
	env.set_glow_level(3, 1.0)
	env.set_glow_level(5, 0.8)
	env.fog_enabled = true
	env.fog_light_color = Color(0.36, 0.36, 0.46)
	env.fog_density = 0.0016
	env.fog_aerial_perspective = 0.5
	env.fog_sky_affect = 0.1
	env.fog_height = water_level + 4.0
	env.fog_height_density = 0.03
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0045
	env.volumetric_fog_albedo = Color(0.78, 0.78, 0.85)
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_length = 120.0
	env.volumetric_fog_ambient_inject = 0.15
	env.volumetric_fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.12
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	sun = DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.72, 0.52)
	sun.light_energy = 1.3
	sun.light_angular_distance = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 180.0
	sun.light_volumetric_fog_energy = 1.4
	sun.rotation_degrees = Vector3(-10.0, float(args.get("sun", "150")), 0.0)
	world.add_child(sun)


func _build_terrain() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("grass_albedo", _tex("ground/aerial_grass_rock_diff_1k.jpg"))
	mat.set_shader_parameter("grass_normal", _tex("ground/aerial_grass_rock_nor_gl_1k.jpg"))
	mat.set_shader_parameter("grass_rough", _tex("ground/aerial_grass_rock_rough_1k.jpg"))
	mat.set_shader_parameter("rock_albedo", _tex("ground/cliff_side_diff_1k.jpg"))
	mat.set_shader_parameter("rock_normal", _tex("ground/cliff_side_nor_gl_1k.jpg"))
	mat.set_shader_parameter("rock_rough", _tex("ground/cliff_side_rough_1k.jpg"))
	mat.set_shader_parameter("water_level", water_level)
	world.add_child(terrain.build_mesh(mat))
	world.add_child(terrain.build_collision())


func _noise_normal(freq: float, s: int) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = s
	n.frequency = freq
	n.fractal_octaves = 3
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 512
	t.seamless = true
	t.as_normal_map = true
	t.bump_strength = 5.0
	t.noise = n
	return t


func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(Terrain.SIZE, Terrain.SIZE)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	mat.set_shader_parameter("ripples_a", _noise_normal(0.012, 3))
	mat.set_shader_parameter("ripples_b", _noise_normal(0.025, 9))
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = plane
	mi.material_override = mat
	mi.position.y = water_level
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)


## Random flat-enough dry spot inside the ring of radii, at least `spacing` from everything placed so far.
func _find_spot(min_r: float, max_r: float, spacing: float, min_up := 0.82, max_h := 40.0) -> Vector3:
	for i in 600:
		var ang := rng.randf() * TAU
		var r := rng.randf_range(min_r, max_r)
		var x := cos(ang) * r
		var z := sin(ang) * r
		var h := terrain.height_at(x, z)
		if h < water_level + 0.6 or h > max_h or terrain.normal_at(x, z).y < min_up:
			continue
		var ok := true
		for q in occupied:
			if Vector2(q.x - x, q.z - z).length() < spacing:
				ok = false
				break
		if ok:
			return Vector3(x, h, z)
	return Vector3.INF


func _place_beacons() -> void:
	for i in BEACON_COUNT:
		var p := _find_spot(45.0, 125.0, 55.0, 0.9, 30.0)
		if p == Vector3.INF:
			p = _find_spot(30.0, 140.0, 30.0, 0.8, 40.0)
		occupied.append(p)
		beacons.append(_make_beacon(p))


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _cyl(top: float, bottom: float, height: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = 24
	return c


func _make_beacon(p: Vector3) -> Dictionary:
	var root := Node3D.new()
	root.position = p
	root.rotation.y = rng.randf() * TAU
	world.add_child(root)
	_mesh(_cyl(2.0, 2.6, 1.4), rock_material, Vector3(0, 0.2, 0), root)
	_mesh(_cyl(0.85, 1.25, 6.4), rock_material, Vector3(0, 4.1, 0), root)
	var crown := TorusMesh.new()
	crown.inner_radius = 0.8
	crown.outer_radius = 1.5
	crown.rings = 32
	_mesh(crown, rock_material, Vector3(0, 7.4, 0), root)

	var orb_mat := Fx.emissive(Color(0.35, 0.55, 1.0), 1.2)
	var orb_mesh := SphereMesh.new()
	orb_mesh.radius = 0.7
	orb_mesh.height = 1.4
	_mesh(orb_mesh, orb_mat, Vector3(0, 8.1, 0), root)

	var sockets: Array[StandardMaterial3D] = []
	for i in SHARDS_PER_BEACON:
		var sm := Fx.emissive(Color(0.2, 0.3, 0.5), 0.4)
		var gem := SphereMesh.new()
		gem.radius = 0.18
		gem.height = 0.36
		var a := TAU * i / SHARDS_PER_BEACON
		_mesh(gem, sm, Vector3(cos(a) * 1.55, 7.55, sin(a) * 1.55), root)
		sockets.append(sm)

	var light := OmniLight3D.new()
	light.position = Vector3(0, 8.8, 0)
	light.light_color = Color(0.45, 0.6, 1.0)
	light.light_energy = 0.8
	light.omni_range = 9.0
	light.shadow_enabled = true
	light.light_volumetric_fog_energy = 2.0
	root.add_child(light)

	var flame := Fx.particles(110, 1.1, 0.9, 3.5)
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.5
	pm.direction = Vector3.UP
	pm.spread = 14.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.6
	pm.gravity = Vector3(0, 1.5, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.scale_curve = Fx.curve([Vector2(0, 0.5), Vector2(0.3, 1.0), Vector2(1, 0)])
	pm.color_ramp = Fx.ramp([[0.0, Color(1, 0.95, 0.75, 1)], [0.4, Color(1, 0.5, 0.15, 0.9)], [1.0, Color(0.6, 0.1, 0.02, 0)]])
	flame.process_material = pm
	flame.position = Vector3(0, 8.3, 0)
	flame.emitting = false
	root.add_child(flame)

	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pillar_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pillar_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pillar_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(1, 1, 1, 0))
	fade.gradient.set_color(1, Color(1, 1, 1, 1))
	fade.fill_from = Vector2(0, 0)
	fade.fill_to = Vector2(0, 1)
	pillar_mat.albedo_texture = fade
	pillar_mat.albedo_color = Color(1.0, 0.6, 0.3, 0.22)
	var pillar := _mesh(_cyl(0.3, 0.45, 110.0), pillar_mat, Vector3(0, 63.5, 0), root)
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pillar.visible = false

	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.4
	cyl.height = 7.6
	shape.shape = cyl
	shape.position.y = 3.8
	body.add_child(shape)
	root.add_child(body)
	return {"root": root, "pos": p + Vector3(0, 8.1, 0), "fill": 0, "lit": false, "light": light,
			"flame": flame, "orb": orb_mat, "sockets": sockets, "pillar": pillar}


func _place_shards() -> void:
	var crystal := SphereMesh.new()            # 4 sides, 1 ring: an elongated octahedron
	crystal.radial_segments = 4
	crystal.rings = 1
	crystal.radius = 0.3
	crystal.height = 1.0
	var mat := Fx.emissive(Color(0.5, 0.88, 1.0), 6.0, Color(0.3, 0.5, 0.6))
	for i in BEACON_COUNT * SHARDS_PER_BEACON:
		var p := _find_spot(14.0, 145.0, 18.0, 0.6, 46.0)
		if p == Vector3.INF:
			p = _find_spot(14.0, 145.0, 8.0, 0.5, 50.0)
		occupied.append(p)
		var node := Node3D.new()
		node.position = p + Vector3(0, 1.6, 0)
		world.add_child(node)
		_mesh(crystal, mat, Vector3.ZERO, node).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var light := OmniLight3D.new()
		light.light_color = Color(0.5, 0.85, 1.0)
		light.light_energy = 1.4
		light.omni_range = 6.0
		node.add_child(light)
		var glints := Fx.particles(14, 1.6, 0.12, 4.0)
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.7
		pm.gravity = Vector3(0, 0.5, 0)
		pm.color_ramp = Fx.ramp([[0.0, Color(0.6, 0.9, 1, 0)], [0.3, Color(0.6, 0.9, 1, 1)], [1.0, Color(0.6, 0.9, 1, 0)]])
		glints.process_material = pm
		node.add_child(glints)
		shards.append({"node": node, "taken": false, "phase": rng.randf() * TAU, "base": node.position.y})


func _spawn_player() -> void:
	var p := _find_spot(20.0, 45.0, 10.0, 0.85, 30.0)
	occupied.append(p)
	player = Player.new()
	player.terrain = terrain
	player.water_level = water_level
	player.position = p + Vector3(0, 3.0, 0)
	world.add_child(player)
	player.set_view(atan2(p.x, p.z), -0.25)          # face the lake in the middle


func _first_mesh_aabb(node: Node, xf: Transform3D, out: Array) -> void:
	var here: Transform3D = xf * ((node as Node3D).transform if node is Node3D else Transform3D.IDENTITY)
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		out.append(here * (node as MeshInstance3D).mesh.get_aabb())
	for c in node.get_children():
		_first_mesh_aabb(c, here, out)


func _scene_aabb(inst: Node3D) -> AABB:
	var boxes := []
	_first_mesh_aabb(inst, Transform3D.IDENTITY, boxes)
	var box: AABB = boxes[0]
	for b in boxes:
		box = box.merge(b)
	return box


func _add_prop(scene: PackedScene, p: Vector3, size: float, by_height: bool, tilt: float) -> void:
	var inst: Node3D = scene.instantiate()
	var box := _scene_aabb(inst)
	var ext := box.size.y if by_height else maxf(box.size.x, maxf(box.size.y, box.size.z))
	var s := size / ext
	inst.scale = Vector3.ONE * s
	inst.rotation = Vector3(rng.randf_range(-tilt, tilt), rng.randf() * TAU, rng.randf_range(-tilt, tilt))
	inst.position = p - Vector3(0, box.position.y * s + box.size.y * s * 0.12, 0)
	world.add_child(inst)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	if by_height:
		var c := CylinderShape3D.new()
		c.radius = clampf(minf(box.size.x, box.size.z) * s * 0.18, 0.3, 1.0)
		c.height = size
		shape.shape = c
		shape.position.y = size * 0.5
	else:
		var bx := BoxShape3D.new()
		bx.size = box.size * s * 0.8
		shape.shape = bx
		shape.position.y = bx.size.y * 0.4
		shape.rotation = inst.rotation
	body.position = p
	body.add_child(shape)
	world.add_child(body)


func _scatter_props() -> void:
	var rocks: Array[PackedScene] = [
		load("res://assets/models/boulder_01/boulder_01_1k.gltf"),
		load("res://assets/models/namaqualand_boulder_02/namaqualand_boulder_02_1k.gltf"),
	]
	var tree: PackedScene = load("res://assets/models/dead_tree_trunk/dead_tree_trunk_1k.gltf")
	for i in 95:
		var p := _find_spot(10.0, 180.0, 7.0, 0.55, 75.0)
		if p == Vector3.INF:
			continue
		occupied.append(p)
		var big := rng.randf() < 0.15
		_add_prop(rocks[i % 2], p, rng.randf_range(7.0, 13.0) if big else rng.randf_range(2.0, 5.0), false, 0.3)
	for i in 18:
		var p := _find_spot(15.0, 150.0, 10.0, 0.88, 30.0)
		if p == Vector3.INF:
			continue
		occupied.append(p)
		_add_prop(tree, p, rng.randf_range(4.0, 7.0), false, 0.04)


func _blade_tuft() -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var levels := [[0.0, 1.0], [0.4, 0.7], [0.75, 0.38]]
	for b in 6:
		var a := rng.randf() * PI
		var side := Vector3(cos(a), 0, sin(a))
		var lean := Vector3(-sin(a), 0, cos(a)) * rng.randf_range(-0.15, 0.15)
		var off := Vector3(rng.randf_range(-0.25, 0.25), 0, rng.randf_range(-0.25, 0.25))
		var hgt := rng.randf_range(0.22, 0.48)
		var w := 0.022
		var start := verts.size()
		for lv in levels:
			var y: float = lv[0]
			var centre: Vector3 = off + Vector3(0, y * hgt, 0) + lean * y * y
			verts.append(centre - side * w * lv[1])
			verts.append(centre + side * w * lv[1])
			uvs.append(Vector2(0, y))
			uvs.append(Vector2(1, y))
		verts.append(off + Vector3(0, hgt, 0) + lean)
		uvs.append(Vector2(0.5, 1.0))
		for i in 7:
			normals.append(Vector3.UP)
		for t in [0, 2, 1, 1, 2, 3, 2, 4, 3, 3, 4, 5, 4, 6, 5]:
			idx.append(start + t)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass.gdshader")
	mesh.surface_set_material(0, mat)
	return mesh


func _build_grass() -> void:
	var tuft := _blade_tuft()
	var chunk := 28.0
	var n := 0
	for cx in range(-6, 6):
		for cz in range(-6, 6):
			var xforms: Array[Transform3D] = []
			for i in 2000:
				var x := (cx + rng.randf()) * chunk
				var z := (cz + rng.randf()) * chunk
				var h := terrain.height_at(x, z)
				if h < water_level + 0.4 or h > 30.0 or terrain.normal_at(x, z).y < 0.86:
					continue
				var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.3))
				xforms.append(Transform3D(b, Vector3(x, h - 0.05, z)))
			if xforms.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = tuft
			mm.instance_count = xforms.size()
			for i in xforms.size():
				mm.set_instance_transform(i, xforms[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 85.0
			mmi.visibility_range_end_margin = 12.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			world.add_child(mmi)
			n += xforms.size()
	print("grass tufts: %d" % n)


func _build_fireflies() -> void:
	fireflies = Fx.particles(380, 7.0, 0.14, 6.0)
	fireflies.local_coords = false
	fireflies.visibility_aabb = AABB(Vector3(-70, -30, -70), Vector3(140, 60, 140))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(45, 7, 45)
	pm.gravity = Vector3.ZERO
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.4
	pm.spread = 180.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.5
	pm.turbulence_noise_scale = 6.0
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	pm.color_ramp = Fx.ramp([[0.0, Color(1, 0.85, 0.35, 0)], [0.2, Color(1, 0.85, 0.35, 1)],
			[0.5, Color(0.9, 1, 0.4, 0.3)], [0.75, Color(1, 0.85, 0.35, 1)], [1.0, Color(1, 0.85, 0.35, 0)]])
	fireflies.process_material = pm
	world.add_child(fireflies)


# ---------------------------------------------------------------- game loop

func _process(dt: float) -> void:
	if get_tree().paused:
		return
	if not won:
		elapsed += dt
	var t := Time.get_ticks_msec() / 1000.0
	for s in shards:
		if s.taken:
			continue
		var node: Node3D = s.node
		node.rotation.y += dt * 1.4
		node.position.y = s.base + sin(t * 1.8 + s.phase) * 0.25
		if player.global_position.distance_to(node.global_position) < PICKUP_RANGE:
			_collect(s)
	for b in beacons:
		if not b.lit and carried > 0 and player.global_position.distance_to(b.pos) < DEPOSIT_RANGE:
			_deposit(b)
	var p := player.global_position
	fireflies.global_position = Vector3(p.x, maxf(terrain.height_at(p.x, p.z), water_level) + 4.0, p.z)


func _collect(s: Dictionary) -> void:
	s.taken = true
	carried += 1
	var node: Node3D = s.node
	var tw := create_tween()
	tw.tween_property(node, "scale", Vector3.ONE * 0.01, 0.25)
	tw.tween_callback(node.queue_free)
	player.flash()
	player.rumble(0.35, 0.0, 0.12)
	hud.toast("Light shard gathered  (carrying %d)" % carried)
	_log("shard %d/%d" % [shards.filter(func(x): return x.taken).size(), shards.size()])


func _deposit(b: Dictionary) -> void:
	var give := mini(carried, SHARDS_PER_BEACON - b.fill)
	for i in give:
		var sm: StandardMaterial3D = b.sockets[b.fill + i]
		sm.emission = Color(1.0, 0.7, 0.35)
		sm.emission_energy_multiplier = 6.0
	b.fill += give
	carried -= give
	player.rumble(0.2, 0.2, 0.15)
	if b.fill >= SHARDS_PER_BEACON:
		_light_beacon(b)
	else:
		hud.toast("Beacon needs %d more" % (SHARDS_PER_BEACON - b.fill))


func _light_beacon(b: Dictionary, quiet := false) -> void:
	if b.lit:
		return
	b.lit = true
	lit += 1
	var light: OmniLight3D = b.light
	light.light_color = Color(1.0, 0.62, 0.32)
	light.omni_range = 30.0
	var orb: StandardMaterial3D = b.orb
	orb.emission = Color(1.0, 0.7, 0.35)
	(b.flame as GPUParticles3D).emitting = true
	(b.pillar as Node3D).visible = true
	var tw := create_tween()
	tw.tween_property(light, "light_energy", 6.0, 1.5).from(0.5)
	tw.parallel().tween_property(orb, "emission_energy_multiplier", 10.0, 1.5)
	# The valley warms up a little with every beacon.
	env.volumetric_fog_albedo = env.volumetric_fog_albedo.lerp(Color(1.0, 0.75, 0.6), 0.2)
	if quiet:
		return
	player.rumble(0.6, 0.9, 0.5)
	_log("beacon %d/%d lit at %.1fs" % [lit, beacons.size(), elapsed])
	if lit == beacons.size():
		_win()
	else:
		hud.toast("A beacon burns again  (%d / %d)" % [lit, beacons.size()])


func _win() -> void:
	won = true
	won_at = Time.get_ticks_msec() / 1000.0
	if best <= 0.0 or elapsed < best:
		best = elapsed
		_save_best()
	if args.has("autotest"):
		print("AUTOTEST PASS: all %d beacons lit in %.1f s of game time" % [lit, elapsed])
		get_tree().quit(0)


func _load_best() -> float:
	if not FileAccess.file_exists(BEST_PATH):
		return 0.0
	var data = JSON.parse_string(FileAccess.get_file_as_string(BEST_PATH))
	return float(data.get("best", 0.0)) if data is Dictionary else 0.0


func _save_best() -> void:
	if args.has("autotest"):
		return
	var f := FileAccess.open(BEST_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"best": best}))


func _log(msg: String) -> void:
	if args.has("autotest"):
		print(msg)


# ---------------------------------------------------------------- menus

func _button(e: InputEvent) -> String:
	if e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_A: return "confirm"
			JOY_BUTTON_B: return "back"
			JOY_BUTTON_START: return "pause"
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.physical_keycode:
			KEY_ENTER, KEY_SPACE: return "confirm"
			KEY_BACKSPACE, KEY_Q: return "back"
			KEY_ESCAPE, KEY_P: return "pause"
	return ""


func _input(e: InputEvent) -> void:
	var b := _button(e)
	if b == "":
		return
	if won:
		if Time.get_ticks_msec() / 1000.0 - won_at < 1.5:
			return
		if b == "confirm":
			get_tree().reload_current_scene()
		elif b == "back":
			get_tree().quit()
	elif get_tree().paused:
		if b == "confirm" or b == "pause":
			get_tree().paused = false
		elif b == "back":
			get_tree().quit()
	elif b == "pause":
		get_tree().paused = true
		hud.intro = 0.0


# ---------------------------------------------------------------- automation

func _start_autotest() -> void:
	player.bot_enabled = true
	hud.intro = 0.0
	Engine.time_scale = 3.0
	Engine.max_physics_steps_per_frame = 12
	get_tree().create_timer(240.0, true, false, true).timeout.connect(func():
		print("AUTOTEST FAIL: timeout with %d/%d beacons, %d shards carried" % [lit, beacons.size(), carried])
		get_tree().quit(1))


func _physics_process(_dt: float) -> void:
	if not player.bot_enabled or won:
		return
	var me := player.global_position
	var target_beacon: Dictionary = {}
	for b in beacons:
		if not b.lit and (target_beacon.is_empty() or me.distance_to(b.pos) < me.distance_to(target_beacon.pos)):
			target_beacon = b
	var open := shards.filter(func(s): return not s.taken)
	if target_beacon.is_empty():
		return
	if carried >= SHARDS_PER_BEACON - target_beacon.fill or open.is_empty():
		player.bot_target = target_beacon.pos
	else:
		var nearest: Node3D = open[0].node
		for s in open:
			if me.distance_to(s.node.global_position) < me.distance_to(nearest.global_position):
				nearest = s.node
		player.bot_target = nearest.global_position


func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(name + ".png"))
	print("saved %s  (%d fps)" % [name, Engine.get_frames_per_second()])


func _take_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	hud.intro = 0.0
	await get_tree().create_timer(4.0).timeout
	await _shot(dir, "1_spawn")
	player.set_view(player.yaw + PI * 0.75, -0.18)
	await get_tree().create_timer(2.0).timeout
	await _shot(dir, "2_turned")
	var b: Dictionary = beacons[0]
	var bp: Vector3 = b.pos
	_light_beacon(b, true)
	var away := Vector3(bp.x, 0, bp.z).normalized()
	player.global_position = bp + away * 12.0 + Vector3(0, -3.0, 0)
	player.set_view(atan2(away.x, away.z), -0.05)
	await get_tree().create_timer(3.0).timeout
	await _shot(dir, "3_beacon")
	for other in beacons:
		_light_beacon(other, true)
	player.global_position = Vector3(-70, terrain.height_at(-70, -70) + 28.0, -70)
	player.set_view(atan2(-70.0, -70.0), -0.3)
	await get_tree().create_timer(3.0).timeout
	await _shot(dir, "4_overview")
	get_tree().quit()
