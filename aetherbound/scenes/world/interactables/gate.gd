## An iron portcullis that fills a 4 m passage until a Lever raises it. Built in code: vertical
## bars, cross bars and a collider on layer 1 only (not layer 7), so the crypt navmesh is baked
## as if it were open and enemies path through once it is raised.
class_name Gate
extends Node3D

signal opened
signal closed

@export var gate_id := ""
## Width of the passage it blocks.
@export var width := 4.0
@export var height := 4.0
## Starts raised (an arena gate that drops when a boss fight begins).
@export var starts_open := false

var is_open := false
var _bars: Node3D
var _shape: CollisionShape3D


func _ready() -> void:
	add_to_group("gate")
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.22, 0.22, 0.25)
	iron.metallic = 0.7
	iron.roughness = 0.45
	_bars = Node3D.new()
	add_child(_bars)
	var bar := CylinderMesh.new()
	bar.top_radius = 0.06
	bar.bottom_radius = 0.06
	bar.height = height
	var n := int(width / 0.45)
	for i in n + 1:
		var mi := MeshInstance3D.new()
		mi.mesh = bar
		mi.material_override = iron
		mi.position = Vector3(-width * 0.5 + i * width / n, height * 0.5, 0.0)
		_bars.add_child(mi)
	var cross := BoxMesh.new()
	cross.size = Vector3(width, 0.12, 0.14)
	for y in [0.6, 2.0, 3.4]:
		var mi := MeshInstance3D.new()
		mi.mesh = cross
		mi.material_override = iron
		mi.position = Vector3(0.0, y, 0.0)
		_bars.add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, height, 0.4)
	_shape.shape = box
	_shape.position.y = height * 0.5
	body.add_child(_shape)
	add_child(body)
	if starts_open:
		open(false)


## Raise the gate (instantly when `animated` is false, e.g. when re-entering the crypt).
func open(animated := true) -> void:
	if is_open:
		return
	is_open = true
	_shape.set_deferred("disabled", true)
	if animated:
		AudioManager.play_at("gate", global_position + Vector3.UP * 2.0)
		var tw := create_tween()
		tw.tween_property(_bars, "position:y", height - 0.3, 1.6).set_trans(Tween.TRANS_SINE)
	else:
		_bars.position.y = height - 0.3
	opened.emit()


## Drop the gate again (arena gates when a boss fight starts).
func close(animated := true) -> void:
	if not is_open:
		return
	is_open = false
	_shape.set_deferred("disabled", false)
	if animated:
		AudioManager.play_at("slam", global_position + Vector3.UP * 2.0, -6.0, 1.3)
		var tw := create_tween()
		tw.tween_property(_bars, "position:y", 0.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	else:
		_bars.position.y = 0.0
	closed.emit()
