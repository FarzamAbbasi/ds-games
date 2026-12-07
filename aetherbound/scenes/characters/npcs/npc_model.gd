## Visual for a townsperson: one of the KayKit Adventurers (same rig and clips as the knight)
## with the weapon and prop meshes it should not carry hidden. Animation API from CharacterModel.
class_name NpcModel
extends CharacterModel

## Mesh names to hide (weapons, mugs, spellbooks...).
@export var hidden_meshes: PackedStringArray = []


func _ready() -> void:
	super()
	for mesh_name in hidden_meshes:
		var mi := _source.find_child(mesh_name, true, false) as Node3D
		if mi:
			mi.visible = false
		else:
			push_warning("NpcModel: mesh %s not found" % mesh_name)
