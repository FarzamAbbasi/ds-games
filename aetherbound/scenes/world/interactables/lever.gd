## A wall lever that raises the Gate with the same gate_id. One use; the world flag
## "lever:<scene>:<lever_id>" keeps it pulled (and the gate raised) when the scene is loaded again.
## Built in code: a stone base with an iron handle.
class_name Lever
extends Interactable

@export var lever_id := ""
@export var gate_id := ""

var pulled := false
var _handle: Node3D


func _ready() -> void:
	super()
	prompt = "Pull"
	label = "Lever"
	radius = 2.2
	focus_height = 1.0
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.42, 0.4, 0.38)
	stone.roughness = 0.9
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.25, 0.24, 0.26)
	iron.metallic = 0.7
	iron.roughness = 0.4
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.7, 1.0, 0.5)
	base.mesh = bm
	base.material_override = stone
	base.position.y = 0.5
	add_child(base)
	_handle = Node3D.new()
	_handle.position = Vector3(0.0, 0.95, 0.0)
	add_child(_handle)
	var stick := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.05
	sm.bottom_radius = 0.05
	sm.height = 0.8
	stick.mesh = sm
	stick.material_override = iron
	stick.position.y = 0.4
	_handle.add_child(stick)
	var knob := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radius = 0.1
	km.height = 0.2
	knob.mesh = km
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.6, 0.12, 0.1)
	knob.material_override = red
	knob.position.y = 0.82
	_handle.add_child(knob)
	_handle.rotation.x = 0.7
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.7, 1.0, 0.5)
	shape.shape = box
	shape.position.y = 0.5
	body.add_child(shape)
	add_child(body)
	if GameState.has_flag(flag()):
		pulled = true
		_handle.rotation.x = -0.7
		_open_gate.call_deferred(false)


func flag() -> String:
	return "lever:%s:%s" % [scene_key(), lever_id]


func can_interact(_player: Player) -> bool:
	return enabled and not pulled


func _on_interact(_player: Player) -> void:
	pull()


func pull() -> void:
	if pulled:
		return
	pulled = true
	GameState.set_flag(flag())
	AudioManager.play_at("lever", global_position + Vector3.UP)
	var tw := create_tween()
	tw.tween_property(_handle, "rotation:x", -0.7, 0.35).set_trans(Tween.TRANS_BACK)
	_open_gate(true)
	EventBus.notice.emit("Somewhere, iron grinds against stone.", "info")


func gate() -> Gate:
	for g in get_tree().get_nodes_in_group("gate"):
		if (g as Gate).gate_id == gate_id:
			return g
	return null


func _open_gate(animated: bool) -> void:
	var g := gate()
	if g:
		g.open(animated)
