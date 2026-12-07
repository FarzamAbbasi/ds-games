## Waystone: the glowing crystal at the heart of every town. Players arrive and respawn here.
## Resting at one (its WaystoneRest interact point) heals and saves the game.
class_name Waystone
extends Node3D

@export var waystone_name := "Waystone"

@onready var spawn_point: Marker3D = $SpawnPoint
@onready var _crystal: Node3D = $Crystal
@onready var _rings: Node3D = $Rings
var _t := 0.0


func _ready() -> void:
	add_to_group("waystone")
	# The stone platform gets a sloped (cone) collider instead of a vertical-edged cylinder, so
	# players can walk up onto it; the plinth keeps its own cylinder shape from the scene.
	var cone := CylinderMesh.new()
	cone.top_radius = 1.5
	cone.bottom_radius = 3.1
	cone.height = 1.05
	cone.radial_segments = 12
	var platform := CollisionShape3D.new()
	platform.shape = cone.create_convex_shape()
	platform.position.y = 0.52
	$Body.add_child(platform)
	var rest := WaystoneRest.new()
	rest.name = "Rest"
	rest.waystone = self
	rest.label = waystone_name
	add_child(rest)


func _process(delta: float) -> void:
	_t += delta
	_crystal.position.y = 4.2 + sin(_t * 1.3) * 0.18
	_crystal.rotation.y += delta * 0.6
	_rings.rotation.y -= delta * 0.35
	_rings.rotation.x = sin(_t * 0.4) * 0.12
