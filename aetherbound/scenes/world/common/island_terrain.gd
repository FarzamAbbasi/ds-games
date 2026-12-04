@tool
## A floor's ground: a floating island built from noise, with flattened plateaus (towns, ruins,
## lake beds), dirt paths baked into vertex colours, and cliffs that drop into the void at the rim.
## Generates a render mesh and a matching HeightMapShape3D. Runs in the editor too (@tool), so
## level designers see the terrain while placing buildings; press "Rebuild" after changing values.
class_name IslandTerrain
extends Node3D

@export_tool_button("Rebuild", "Reload") var rebuild_action := rebuild

@export_group("Shape")
@export var size := 440.0
@export_range(32, 512) var resolution := 221
@export var noise_seed := 11
@export var island_radius := 190.0
@export var base_height := 8.0
@export var hill_height := 18.0
@export var hill_frequency := 0.0075
@export var cliff_depth := 190.0

@export_group("Features")
## Flattened areas: Vector4(centre x, centre z, radius, height).
@export var plateaus: Array[Vector4] = []
## Dirt paths, each a polyline of (x, z) points.
@export var paths: Array[PackedVector2Array] = []
@export var path_width := 4.0

@export_group("Look")
@export var material: Material

var step := 2.0
var heights := PackedFloat32Array()
var path_mask := PackedFloat32Array()
var _noise := FastNoiseLite.new()
var _edge := FastNoiseLite.new()
var _detail := FastNoiseLite.new()


func _ready() -> void:
	rebuild()


func rebuild() -> void:
	for child in get_children():
		child.queue_free()
	_setup_noise()
	step = size / float(resolution - 1)
	heights.resize(resolution * resolution)
	path_mask.resize(resolution * resolution)
	for z in resolution:
		for x in resolution:
			var wx := -size * 0.5 + x * step
			var wz := -size * 0.5 + z * step
			var s := _sample(wx, wz)
			heights[z * resolution + x] = s.x
			path_mask[z * resolution + x] = s.y
	add_child(_build_mesh())
	if not Engine.is_editor_hint():
		add_child(_build_collision())


func _setup_noise() -> void:
	_noise.seed = noise_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = hill_frequency
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 4
	_edge.seed = noise_seed + 7
	_edge.frequency = 0.02
	_detail.seed = noise_seed + 3
	_detail.frequency = 0.08


## Returns Vector2(height, path weight 0..1) for a world position.
func _sample(x: float, z: float) -> Vector2:
	var h := base_height + (_noise.get_noise_2d(x, z) * 0.5 + 0.5) * hill_height
	h += _detail.get_noise_2d(x, z) * 0.35
	for p in plateaus:
		var d := Vector2(x - p.x, z - p.y).length()
		var w := 1.0 - smoothstep(p.z * 0.7, p.z * 1.35, d)
		h = lerpf(h, p.w, w)
	var pw := 0.0
	for line in paths:
		for i in line.size() - 1:
			var d := _segment_distance(Vector2(x, z), line[i], line[i + 1])
			pw = maxf(pw, 1.0 - smoothstep(path_width * 0.35, path_width * 0.75, d))
	h -= pw * 0.12
	var rim := island_radius + _edge.get_noise_2d(x, z) * 16.0
	var t := Vector2(x, z).length() / rim
	var cliff := smoothstep(0.97, 1.07, t)
	h = lerpf(h, h - cliff_depth + _edge.get_noise_2d(z, x) * 25.0, cliff)
	return Vector2(h, pw * (1.0 - cliff))


static func _segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _h(ix: int, iz: int) -> float:
	return heights[clampi(iz, 0, resolution - 1) * resolution + clampi(ix, 0, resolution - 1)]


func _grid(x: float, z: float) -> Vector2:
	return Vector2(clampf((x + size * 0.5) / step, 0.0, resolution - 1.001),
			clampf((z + size * 0.5) / step, 0.0, resolution - 1.001))


## Ground height at a world (x, z), interpolated exactly like the rendered triangles' corners.
func height_at(x: float, z: float) -> float:
	var g := _grid(x - global_position.x, z - global_position.z)
	var ix := int(g.x)
	var iz := int(g.y)
	var tx := g.x - ix
	var tz := g.y - iz
	var top := lerpf(_h(ix, iz), _h(ix + 1, iz), tx)
	var bottom := lerpf(_h(ix, iz + 1), _h(ix + 1, iz + 1), tx)
	return lerpf(top, bottom, tz) + global_position.y


func normal_at(x: float, z: float) -> Vector3:
	var e := step
	return Vector3(height_at(x - e, z) - height_at(x + e, z), 2.0 * e,
			height_at(x, z - e) - height_at(x, z + e)).normalized()


func path_at(x: float, z: float) -> float:
	var g := _grid(x - global_position.x, z - global_position.z)
	return path_mask[int(round(g.y)) * resolution + int(round(g.x))]


## True if (x, z) is on the island top (not the cliffs or the void).
func is_on_island(x: float, z: float) -> bool:
	return Vector2(x - global_position.x, z - global_position.z).length() < island_radius - 14.0


func _build_mesh() -> MeshInstance3D:
	var n := resolution * resolution
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	verts.resize(n)
	normals.resize(n)
	colors.resize(n)
	uvs.resize(n)
	for z in resolution:
		for x in resolution:
			var i := z * resolution + x
			var v := Vector3(-size * 0.5 + x * step, heights[i], -size * 0.5 + z * step)
			verts[i] = v
			normals[i] = Vector3(_h(x - 1, z) - _h(x + 1, z), 2.0 * step, _h(x, z - 1) - _h(x, z + 1)).normalized()
			colors[i] = Color(path_mask[i], 0.0, 0.0)
			uvs[i] = Vector2(v.x, v.z)
	indices.resize((resolution - 1) * (resolution - 1) * 6)
	var k := 0
	for z in resolution - 1:
		for x in resolution - 1:
			var a := z * resolution + x
			var c := a + resolution
			indices[k] = a
			indices[k + 1] = a + 1
			indices[k + 2] = c
			indices[k + 3] = a + 1
			indices[k + 4] = c + 1
			indices[k + 5] = c
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material:
		mesh.surface_set_material(0, material)
	var mi := MeshInstance3D.new()
	mi.name = "TerrainMesh"
	mi.mesh = mesh
	return mi


func _build_collision() -> StaticBody3D:
	var shape := HeightMapShape3D.new()
	shape.map_width = resolution
	shape.map_depth = resolution
	var scaled := PackedFloat32Array()
	scaled.resize(heights.size())
	for i in heights.size():
		scaled[i] = heights[i] / step              # the uniform scale below restores metres
	shape.map_data = scaled
	var col := CollisionShape3D.new()
	col.shape = shape
	col.scale = Vector3.ONE * step
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_child(col)
	return body
