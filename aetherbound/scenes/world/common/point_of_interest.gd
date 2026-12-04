## A landmark shown on the HUD compass (and, from Milestone 4, on the world map).
class_name PointOfInterest
extends Marker3D

@export var label := "Landmark"
@export var colour := Color(1.0, 0.85, 0.55)


func _ready() -> void:
	add_to_group("poi")
