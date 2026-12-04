## A named region of a floor (town, field, ruins). Tells the HUD when the player enters or
## leaves it. Zones may overlap: the HUD shows the active zone with the highest priority.
## Give it a CollisionShape3D child (a tall cylinder is usual).
class_name AreaZone
extends Area3D

@export var zone_name := "Unnamed Zone"
@export var description := ""
## Safe zones protect players (no combat damage from Milestone 2 on, respawn anchor).
@export var is_safe_zone := false
@export var zone_priority := 1


func _ready() -> void:
	collision_layer = 16        # layer 5 "triggers"
	collision_mask = 2          # layer 2 "player"
	monitorable = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if body is Player:
		EventBus.zone_entered.emit(self)


func _on_body_exited(body: Node3D) -> void:
	if body is Player:
		EventBus.zone_exited.emit(self)
