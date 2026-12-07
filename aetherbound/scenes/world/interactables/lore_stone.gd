## An inscribed standing stone. Reading it shows its LoreEntry in the dialogue box, records it in
## the journal (world flag "lore:<id>") and announces it the first time. Built in code: a weathered
## slab with faintly glowing lines of script that dim once read.
class_name LoreStone
extends Interactable

@export var entry: LoreEntry
## Optional terrain to stand on (resolved in _ready); otherwise snapped on the first physics frame.
@export var terrain: IslandTerrain

var _glow: StandardMaterial3D
var _snapped := false


func _ready() -> void:
	super()
	prompt = "Read"
	label = entry.title if entry else "Inscription"
	radius = 2.3
	focus_height = 1.1
	if terrain:
		global_position.y = terrain.height_at(global_position.x, global_position.z)
		_snapped = true
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.46, 0.45, 0.44)
	stone.roughness = 0.95
	var slab := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.1, 1.7, 0.32)
	slab.mesh = bm
	slab.material_override = stone
	slab.position = Vector3(0.0, 0.8, 0.0)
	slab.rotation.z = 0.04
	add_child(slab)
	var base := MeshInstance3D.new()
	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(1.4, 0.2, 0.6)
	base.mesh = base_mesh
	base.material_override = stone
	base.position.y = 0.05
	add_child(base)
	_glow = StandardMaterial3D.new()
	_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow.albedo_color = Color(0.5, 0.8, 1.0, 0.8)
	for i in 5:
		var line := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.75 - (i % 2) * 0.2, 0.05, 0.01)
		line.mesh = lm
		line.material_override = _glow
		line.position = Vector3(0.0, 1.3 - i * 0.2, 0.17)
		add_child(line)
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 64
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.1, 1.7, 0.4)
	shape.shape = box
	shape.position.y = 0.85
	body.add_child(shape)
	add_child(body)
	_refresh_glow()


func _physics_process(_delta: float) -> void:
	if not _snapped:
		_snapped = true
		snap_to_ground()


func is_read() -> bool:
	return entry != null and GameState.has_flag(entry.read_flag())


func can_interact(_player: Player) -> bool:
	return enabled and entry != null


func _on_interact(_player: Player) -> void:
	read()


## Show the text (and record it). Returns false if the dialogue box was busy.
func read() -> bool:
	var f := _floor()
	if f == null or f.dialogue_box == null:
		return false
	if not f.dialogue_box.read(entry.title, entry.paragraphs(), focus_point() + Vector3.UP * 0.4):
		return false
	if not is_read():
		GameState.set_flag(entry.read_flag())
		EventBus.lore_read.emit(entry.id)
		EventBus.notice.emit("Lore recorded in your journal: %s" % entry.title, "quest")
	_refresh_glow()
	return true


func _refresh_glow() -> void:
	_glow.albedo_color.a = 0.35 if is_read() else 0.85


func _floor() -> FloorBase:
	var n: Node = get_parent()
	while n and not (n is FloorBase):
		n = n.get_parent()
	return n as FloorBase
