## Static description of one floor of the Spire. One .tres per floor lives in res://data/floors/.
## Adding a floor = new FloorData resource + a scene (usually inheriting the floor template).
class_name FloorData
extends Resource

@export_range(1, 100) var floor_number := 1
@export var display_name := ""
## Short line under the name on banners and the loading screen.
@export var subtitle := ""
@export_file("*.tscn") var scene_path := ""
@export var recommended_level := 1
## Lore lines shown on the loading screen, one picked at random.
@export_multiline var loading_tips: PackedStringArray = []


func title() -> String:
	return "Floor %d  ·  %s" % [floor_number, display_name]


func random_tip() -> String:
	if loading_tips.is_empty():
		return ""
	return loading_tips[randi() % loading_tips.size()]
