## Put this on a Node3D that holds hand-placed buildings/props (imported glTF scenes).
## At runtime it gives every mesh underneath an exact (trimesh) collider on the "world" layer,
## so imported models need no manual collision setup. Static geometry only.
class_name SolidProps
extends Node3D


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	for mi in find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).create_trimesh_collision()
