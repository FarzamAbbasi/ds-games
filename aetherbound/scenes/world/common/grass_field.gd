## Wind-swept grass tufts over an IslandTerrain, split into square chunks so the
## renderer can cull and fade far chunks (visibility ranges). Runtime only: too heavy for the editor.
class_name GrassField
extends Node3D

@export var terrain_path: NodePath
@export var chunk_size := 24.0
@export var tufts_per_chunk := 900
@export var draw_distance := 70.0
@export var grass_seed := 5
@export var max_height := 1000.0
## Circles kept clear (plazas, building floors): Vector3(x, z, radius).
@export var exclusions: Array[Vector3] = []
@export var material: ShaderMaterial

var tuft_count := 0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	var terrain := get_node(terrain_path) as IslandTerrain
	var rng := RandomNumberGenerator.new()
	rng.seed = grass_seed
	var tuft := _tuft_mesh(rng)
	var half := terrain.island_radius
	var chunks := int(ceil(half * 2.0 / chunk_size))
	for cx in chunks:
		for cz in chunks:
			var x0 := -half + cx * chunk_size
			var z0 := -half + cz * chunk_size
			var xforms: Array[Transform3D] = []
			for i in tufts_per_chunk:
				var x := x0 + rng.randf() * chunk_size
				var z := z0 + rng.randf() * chunk_size
				if not terrain.is_on_island(x, z) or terrain.path_at(x, z) > 0.15:
					continue
				if terrain.normal_at(x, z).y < 0.82:
					continue
				var h := terrain.height_at(x, z)
				if h > max_height or _excluded(x, z):
					continue
				var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.35))
				xforms.append(Transform3D(b, Vector3(x, h - 0.04, z)))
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
			mmi.visibility_range_end = draw_distance
			mmi.visibility_range_end_margin = 12.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			add_child(mmi)
			tuft_count += xforms.size()


func _excluded(x: float, z: float) -> bool:
	for e in exclusions:
		if Vector2(x - e.x, z - e.y).length() < e.z:
			return true
	return false


## One tuft = 7 tapered blades. UV.y goes 0 at the root to 1 at the tip (the shader sways tips).
func _tuft_mesh(rng: RandomNumberGenerator) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var levels := [[0.0, 1.0], [0.45, 0.75], [0.8, 0.4]]
	for blade in 7:
		var a := rng.randf() * PI
		var side := Vector3(cos(a), 0, sin(a))
		var lean := Vector3(-sin(a), 0, cos(a)) * rng.randf_range(-0.12, 0.12)
		var off := Vector3(rng.randf_range(-0.22, 0.22), 0, rng.randf_range(-0.22, 0.22))
		var hgt := rng.randf_range(0.3, 0.6)
		var w := 0.035
		var start := verts.size()
		for lv in levels:
			var y: float = lv[0]
			var c: Vector3 = off + Vector3(0, y * hgt, 0) + lean * y * y
			verts.append(c - side * w * float(lv[1]))
			verts.append(c + side * w * float(lv[1]))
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
	mesh.surface_set_material(0, material)
	return mesh
