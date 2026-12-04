@tool
## Scatters copies of a model (trees, rocks, bushes) over an IslandTerrain using MultiMeshes:
## one draw call per mesh part instead of one node per tree. Optional cylinder colliders.
## Placement is seeded, so the same values always give the same forest.
class_name PropScatter
extends Node3D

@export_tool_button("Rebuild", "Reload") var rebuild_action := rebuild

@export var terrain_path: NodePath
@export var source: PackedScene
@export var count := 100
@export var scatter_seed := 1

@export_group("Area")
@export var center := Vector2.ZERO
@export var radius := 180.0
@export var inner_radius := 0.0
## Circles to keep clear: Vector3(x, z, radius).
@export var exclusions: Array[Vector3] = []
@export var avoid_paths := true
@export_range(0.0, 1.0) var min_up := 0.8          # 1 = only perfectly flat ground
@export var height_range := Vector2(-1000.0, 1000.0)
## > 0 groups props into patches: only places where noise exceeds this value get props.
@export_range(0.0, 1.0) var cluster_threshold := 0.0
@export var cluster_frequency := 0.02

@export_group("Instances")
## Final size of the tallest dimension (or height) in metres, picked between x and y.
@export var size_range := Vector2(6.0, 10.0)
@export var size_by_height := true
@export var sink := 0.1                              # fraction of size pushed into the ground
@export var max_tilt_deg := 0.0
@export var align_to_ground := false
## Collider radius as a fraction of size (0 = no collision).
@export var collider_radius := 0.0
@export var visibility_range := 0.0                 # 0 = always drawn
@export var cast_shadows := true

var placed := 0


func _ready() -> void:
	rebuild()


func rebuild() -> void:
	for child in get_children():
		child.queue_free()
	var terrain := get_node_or_null(terrain_path) as IslandTerrain
	if terrain == null or source == null:
		return
	if terrain.heights.is_empty():
		await terrain.ready
	var parts := _mesh_parts()
	if parts.is_empty():
		return
	var bounds: AABB = parts[0].bounds
	for p in parts:
		bounds = bounds.merge(p.bounds)
	var rng := RandomNumberGenerator.new()
	rng.seed = scatter_seed
	var cluster := FastNoiseLite.new()
	cluster.seed = scatter_seed + 101
	cluster.frequency = cluster_frequency

	var xforms: Array[Transform3D] = []
	var attempts := 0
	while xforms.size() < count and attempts < count * 30:
		attempts += 1
		var ang := rng.randf() * TAU
		var r := sqrt(rng.randf_range(inner_radius * inner_radius / maxf(radius * radius, 1.0), 1.0)) * radius
		var x := center.x + cos(ang) * r
		var z := center.y + sin(ang) * r
		if not terrain.is_on_island(x, z):
			continue
		if cluster_threshold > 0.0 and cluster.get_noise_2d(x, z) * 0.5 + 0.5 < cluster_threshold:
			continue
		if avoid_paths and terrain.path_at(x, z) > 0.05:
			continue
		var blocked := false
		for e in exclusions:
			if Vector2(x - e.x, z - e.y).length() < e.z:
				blocked = true
				break
		if blocked:
			continue
		var n := terrain.normal_at(x, z)
		var h := terrain.height_at(x, z)
		if n.y < min_up or h < height_range.x or h > height_range.y:
			continue
		var sz := rng.randf_range(size_range.x, size_range.y)
		var ext := bounds.size.y if size_by_height else maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
		var s := sz / maxf(ext, 0.001)
		var b := Basis(Vector3.UP, rng.randf() * TAU)
		if max_tilt_deg > 0.0:
			b = Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(),
					deg_to_rad(rng.randf_range(0.0, max_tilt_deg))) * b
		if align_to_ground:
			b = Basis(Quaternion(Vector3.UP, n)) * b
		var origin := Vector3(x, h - bounds.position.y * s - sz * sink, z) - global_position
		xforms.append(Transform3D(b.scaled(Vector3.ONE * s), origin))

	for p in parts:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = p.mesh
		mm.instance_count = xforms.size()
		for i in xforms.size():
			mm.set_instance_transform(i, xforms[i] * p.xform)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if visibility_range > 0.0:
			mmi.visibility_range_end = visibility_range
			mmi.visibility_range_end_margin = visibility_range * 0.1
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)

	if collider_radius > 0.0 and not Engine.is_editor_hint():
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		for xf in xforms:
			var sz := xf.basis.get_scale().y * (bounds.size.y if size_by_height else maxf(bounds.size.x, bounds.size.z))
			var shape := CylinderShape3D.new()
			shape.radius = maxf(0.2, sz * collider_radius)
			shape.height = sz
			var col := CollisionShape3D.new()
			col.shape = shape
			col.position = xf.origin + Vector3.UP * sz * 0.5
			body.add_child(col)
		add_child(body)
	placed = xforms.size()


## Every MeshInstance3D in the source scene with its transform relative to the scene root.
func _mesh_parts() -> Array:
	var root := source.instantiate()
	var out := []
	_collect(root, Transform3D.IDENTITY, out)
	root.free()
	return out


func _collect(node: Node, parent_xf: Transform3D, out: Array) -> void:
	var xf := parent_xf
	if node is Node3D:
		xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh:
		var mesh := (node as MeshInstance3D).mesh
		out.append({"mesh": mesh, "xform": xf, "bounds": xf * mesh.get_aabb()})
	for child in node.get_children():
		_collect(child, xf, out)
