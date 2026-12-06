## The part of a character that can be hit. Lives on the "hurtboxes" physics layer (6) and forwards
## every hit to its receiver (the Player or Enemy), which must implement take_hit(info: DamageInfo).
class_name Hurtbox
extends Area3D

## Hits from a Hitbox with the same team are ignored (no friendly fire).
@export var team := "enemy"
## Node that handles hits. Defaults to the parent.
@export var receiver_path: NodePath = ^".."

var _receiver: Node


func _ready() -> void:
	collision_layer = 1 << 5          # layer 6: hurtboxes
	collision_mask = 0
	monitoring = false
	monitorable = true
	_receiver = get_node(receiver_path)


func is_active() -> bool:
	return monitorable and is_inside_tree()


## Turn the hurtbox off (dead characters) or on again (respawn).
func set_active(on: bool) -> void:
	set_deferred("monitorable", on)


func owner_node() -> Node3D:
	return _receiver as Node3D


func receive(info: DamageInfo) -> void:
	_receiver.take_hit(info)
