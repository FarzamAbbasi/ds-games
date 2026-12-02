## Generated valley: a heightfield mesh (with tangents for normal mapping) and matching collision.
extends RefCounted

const SIZE := 420.0
const RES := 256

var step := SIZE / float(RES - 1)
var heights := PackedFloat32Array()
var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()


func _init(seed_value: int) -> void:
	_noise.seed = seed_value
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.0065
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 5
	_detail.seed = seed_value + 1
	_detail.frequency = 0.06
	_detail.fractal_octaves = 3
	heights.resize(RES * RES)
	for z in RES:
		for x in RES:
			heights[z * RES + x] = _raw(-SIZE * 0.5 + x * step, -SIZE * 0.5 + z * step)


func _raw(x: float, z: float) -> float:
	var r := Vector2(x, z).length() / (SIZE * 0.5)
	var ring := smoothstep(0.45, 1.0, r) * 58.0                   # mountains walling in the valley
	var hills := _noise.get_noise_2d(x, z) * 15.0 + _detail.get_noise_2d(x, z) * 0.9
	var basin := -5.0 * (1.0 - smoothstep(0.05, 0.4, r))           # a lake in the middle
	return ring + hills + basin + 2.5


func _h(x: int, z: int) -> float:
	return heights[clampi(z, 0, RES - 1) * RES + clampi(x, 0, RES - 1)]


## Bilinear height at a world position, matching the rendered mesh.
func height_at(x: float, z: float) -> float:
	var fx := clampf((x + SIZE * 0.5) / step, 0.0, RES - 1.001)
	var fz := clampf((z + SIZE * 0.5) / step, 0.0, RES - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var top := lerpf(_h(ix, iz), _h(ix + 1, iz), tx)
	var bottom := lerpf(_h(ix, iz + 1), _h(ix + 1, iz + 1), tx)
	return lerpf(top, bottom, tz)


func normal_at(x: float, z: float) -> Vector3:
	var e := step
	return Vector3(height_at(x - e, z) - height_at(x + e, z), 2.0 * e, height_at(x, z - e) - height_at(x, z + e)).normalized()


func build_mesh(material: Material) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var tangents := PackedFloat32Array()
	var indices := PackedInt32Array()
	verts.resize(RES * RES)
	normals.resize(RES * RES)
	uvs.resize(RES * RES)
	tangents.resize(RES * RES * 4)
	for z in RES:
		for x in RES:
			var i := z * RES + x
			var v := Vector3(-SIZE * 0.5 + x * step, _h(x, z), -SIZE * 0.5 + z * step)
			verts[i] = v
			normals[i] = Vector3(_h(x - 1, z) - _h(x + 1, z), 2.0 * step, _h(x, z - 1) - _h(x, z + 1)).normalized()
			uvs[i] = Vector2(v.x, v.z)
			var t := Vector3(2.0 * step, _h(x + 1, z) - _h(x - 1, z), 0.0).normalized()
			tangents[i * 4] = t.x
			tangents[i * 4 + 1] = t.y
			tangents[i * 4 + 2] = t.z
			tangents[i * 4 + 3] = -1.0
	for z in RES - 1:
		for x in RES - 1:
			var a := z * RES + x
			var b := a + 1
			var c := a + RES
			var d := c + 1
			for idx in [a, b, c, b, d, c]:
				indices.push_back(idx)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = "Terrain"
	return mi


func build_collision() -> StaticBody3D:
	var shape := HeightMapShape3D.new()
	shape.map_width = RES
	shape.map_depth = RES
	var scaled := PackedFloat32Array()
	scaled.resize(heights.size())
	for i in heights.size():
		scaled[i] = heights[i] / step                     # uniform scale below restores real heights
	shape.map_data = scaled
	var col := CollisionShape3D.new()
	col.shape = shape
	col.scale = Vector3(step, step, step)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.add_child(col)
	return body
