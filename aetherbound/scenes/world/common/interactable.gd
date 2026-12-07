## Anything the player can use with the interact button (E / Cross): NPCs, chests, levers, doors.
## The player picks the closest enabled Interactable within `radius` (preferring ones in front)
## and the HUD shows "[E] <prompt_text()>". Subclasses override _on_interact(); the base class
## reports the use to quests through EventBus.object_interacted(interact_id).
class_name Interactable
extends Node3D

signal interacted(player: Player)

## Verb shown in the prompt, e.g. "Talk", "Open", "Pull".
@export var prompt := "Use"
## Name shown after the verb, e.g. "Talk to Orrin".
@export var label := ""
## Quest id for INTERACT objectives ("" = not used by quests).
@export var interact_id := ""
@export var radius := 2.4
@export var enabled := true
## Height of the point the player measures to (and the HUD prompt anchors to).
@export var focus_height := 1.0


func _ready() -> void:
	add_to_group("interactable")


func can_interact(_player: Player) -> bool:
	return enabled


func prompt_text() -> String:
	return ("%s %s" % [prompt, label]).strip_edges()


func focus_point() -> Vector3:
	return global_position + Vector3.UP * focus_height


## Called by the player. Returns true if something happened.
func interact(player: Player) -> bool:
	if not can_interact(player):
		return false
	_on_interact(player)
	interacted.emit(player)
	if interact_id != "":
		EventBus.object_interacted.emit(interact_id)
	return true


## Override in subclasses.
func _on_interact(_player: Player) -> void:
	pass


## Name of the scene this belongs to (its FloorBase's file name), for world flags such as
## "chest:crypt:2" that must not collide between scenes.
func scene_key() -> String:
	var n: Node = self
	while n:
		if n is FloorBase:
			return n.scene_file_path.get_file().get_basename() if n.scene_file_path != "" else String(n.name)
		n = n.get_parent()
	return "world"


## Put this node on the ground below it (first physics frame, when collision is ready).
func snap_to_ground(mask := 1) -> void:
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3.UP * 30.0
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 80.0, mask)
	var own: Array[RID] = []
	for body in find_children("*", "CollisionObject3D", true, false):
		own.append((body as CollisionObject3D).get_rid())
	query.exclude = own
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		global_position.y = (hit["position"] as Vector3).y
