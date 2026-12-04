@tool
## A low-poly floating island chunk: grassy top, rocky cone underneath.
## Used for distant islands in the sky (the floors above and around) and the title screen.
class_name FloatingIsland
extends MeshInstance3D

@export var radius := 20.0:
	set(v):
		radius = v
		_rebuild()
@export var depth := 26.0:
	set(v):
		depth = v
		_rebuild()
@export var island_seed := 1:
	set(v):
		island_seed = v
		_rebuild()
@export var top_colour := Color(0.42, 0.66, 0.27)
@export var rock_colour := Color(0.5, 0.45, 0.42)

const SIDES := 28
const RINGS := 7


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var noise := FastNoiseLite.new()
	noise.seed = island_seed
	noise.frequency = 0.9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Rings from the rim (k=0) downward to the tip (k=RINGS); the top cap is a fan.
	var rings: Array[PackedVector3Array] = []
	for k in RINGS + 1:
		var t := float(k) / RINGS
		var ring := PackedVector3Array()
		for i in SIDES:
			var a := TAU * i / SIDES
			var wobble := 1.0 + noise.get_noise_2d(cos(a) * 3.0, k * 1.7) * 0.25
			var r := radius * pow(1.0 - t, 1.35) * wobble
			var y := -depth * t + noise.get_noise_2d(i * 0.7, k) * depth * 0.06 * (1.0 - t)
			ring.append(Vector3(cos(a) * r, y, sin(a) * r))
		rings.append(ring)
	var top := Vector3(0, radius * 0.06, 0)
	for i in SIDES:
		var j := (i + 1) % SIDES
		_tri(st, top, rings[0][j], rings[0][i], top_colour)
	for k in RINGS:
		for i in SIDES:
			var j := (i + 1) % SIDES
			var shade := rock_colour.darkened(0.08 * k)
			if k == 0:
				shade = top_colour.lerp(rock_colour, 0.65)
			_tri(st, rings[k][i], rings[k][j], rings[k + 1][i], shade)
			_tri(st, rings[k][j], rings[k + 1][j], rings[k + 1][i], shade)
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	st.set_material(m)
	mesh = st.commit()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # far away; would shade the floor


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	for v in [a, b, c]:
		st.set_color(col)
		st.add_vertex(v)
