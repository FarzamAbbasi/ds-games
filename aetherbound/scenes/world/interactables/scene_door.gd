## A way into another scene of the same floor: the crypt stairs in the Ruins of Old Lumen, and
## the stairs back up inside the crypt. Using it calls GameState.travel(); arriving in a scene
## puts the player at the SceneDoor whose arrival_id matches (its Arrival marker, in front).
## Visual "descent": a stone arch over stairs going down. "ascent": a lit stair-well opening.
## "doorway": a great arch with a dark door, sealed by glowing runes while `required_flag` is unset.
class_name SceneDoor
extends Interactable

@export_file("*.tscn") var target_scene := ""
@export var target_info: FloorData
## arrival_id of the door to appear at in the target scene.
@export var target_arrival := ""
## Players travelling here with this id appear in front of this door.
@export var arrival_id := ""
@export_enum("descent", "ascent", "doorway") var style := "descent"
## While this world flag is unset the door is sealed: using it only shows `locked_text`.
@export var required_flag := ""
@export_multiline var locked_text := "It is sealed."
## Optional terrain: the door sits on its surface (resolved in _ready, before the player spawns).
@export var terrain: IslandTerrain

var arrival: Marker3D
var _seal: MeshInstance3D


func _ready() -> void:
	super()
	add_to_group("arrival")
	radius = 3.8
	focus_height = 1.2
	if terrain:
		global_position.y = terrain.height_at(global_position.x, global_position.z)
	arrival = Marker3D.new()
	arrival.name = "Arrival"
	arrival.position = Vector3(0.0, 0.2, 3.2)
	# The marker faces away from the door (-Z of the marker points out into the world).
	arrival.rotation.y = PI
	add_child(arrival)
	_build_visual()


func is_sealed() -> bool:
	return required_flag != "" and not GameState.has_flag(required_flag)


func prompt_text() -> String:
	return ("Examine %s" % label).strip_edges() if is_sealed() else super()


func _process(_delta: float) -> void:
	if _seal:
		_seal.visible = is_sealed()
		if _seal.visible:
			var mat := _seal.material_override as StandardMaterial3D
			mat.albedo_color.a = 0.55 + 0.25 * sin(Time.get_ticks_msec() * 0.003)


func _on_interact(_player: Player) -> void:
	if is_sealed():
		EventBus.notice.emit(locked_text, "warning")
		return
	if target_scene == "":
		return
	GameState.travel(target_scene, target_info, target_arrival)


func _build_visual() -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.5, 0.48, 0.46)
	stone.roughness = 0.95
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.02, 0.02, 0.03)
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 64
	add_child(body)
	# Two posts and a lintel.
	for x in [-1.9, 1.9]:
		_block(Vector3(0.7, 3.6, 0.9), Vector3(x, 1.8, 0.0), stone, body)
	_block(Vector3(4.5, 0.8, 1.1), Vector3(0.0, 3.9, 0.0), stone, body)
	if style == "doorway":
		# A dark doorway filling the arch, and a rune seal over it while locked.
		var door := MeshInstance3D.new()
		var dm := BoxMesh.new()
		dm.size = Vector3(3.2, 3.5, 0.2)
		door.mesh = dm
		door.material_override = dark
		door.position = Vector3(0.0, 1.75, -0.1)
		add_child(door)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = dm.size
		cs.shape = box
		cs.position = door.position
		body.add_child(cs)
		var rune := StandardMaterial3D.new()
		rune.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rune.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rune.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		rune.albedo_color = Color(0.45, 0.75, 1.0, 0.7)
		_seal = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.9
		tm.outer_radius = 1.05
		_seal.mesh = tm
		_seal.material_override = rune
		_seal.rotation.x = PI * 0.5
		_seal.position = Vector3(0.0, 1.8, 0.05)
		add_child(_seal)
		var cross := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.12, 1.9, 0.02)
		cross.mesh = cm
		cross.material_override = rune
		_seal.add_child(cross)
		cross.rotation.x = -PI * 0.5
		var cross2 := cross.duplicate() as MeshInstance3D
		_seal.add_child(cross2)
		cross2.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
		cross2.rotate_object_local(Vector3.FORWARD, PI * 0.5)
	elif style == "descent":
		# A dark stairwell going down behind the arch, with a low wall around it.
		var hole := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(3.1, 3.0)
		hole.mesh = pm
		hole.material_override = dark
		hole.position = Vector3(0.0, 0.04, -1.6)
		add_child(hole)
		for i in 4:
			var step := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(3.0, 0.12, 0.55)
			step.mesh = sm
			step.material_override = stone
			step.position = Vector3(0.0, -0.1 - i * 0.28, -0.45 - i * 0.6)
			add_child(step)
		for x in [-1.75, 1.75]:
			_block(Vector3(0.4, 0.8, 3.0), Vector3(x, 0.4, -1.6), stone, body)
		_block(Vector3(3.9, 0.8, 0.4), Vector3(0.0, 0.4, -3.2), stone, body)
	else:
		# Stairs climbing up into darkness, lit from above.
		for i in 5:
			_block(Vector3(3.2, 0.3 * (i + 1), 0.6), Vector3(0.0, 0.15 * (i + 1), -0.6 - i * 0.6), stone, body)
		var back := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(3.2, 3.2, 0.1)
		back.mesh = bm
		back.material_override = dark
		back.position = Vector3(0.0, 1.6, -3.4)
		add_child(back)
		var light := OmniLight3D.new()
		light.light_color = Color(0.75, 0.85, 1.0)
		light.light_energy = 1.6
		light.omni_range = 7.0
		light.position = Vector3(0.0, 3.4, -1.5)
		add_child(light)


func _block(size: Vector3, pos: Vector3, mat: Material, body: StaticBody3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = pos
	body.add_child(cs)
