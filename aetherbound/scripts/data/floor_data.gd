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
## Music tracks (assets/audio/music, without .ogg): in safe zones, and everywhere else.
@export var music_town := ""
@export var music_wild := ""
## Ambience loop (assets/audio/ambience) and the footstep surface ("grass" or "stone").
@export var ambience := ""
@export var footsteps := "grass"
## Outdoor floors get a day / night cycle and weather; dungeons don't.
@export var outdoors := false
## Relative chances of each weather when it changes, e.g. {"clear": 5, "rain": 2}.
@export var weather_weights := {"clear": 5, "cloudy": 3, "rain": 2, "mist": 1}
## Lore lines shown on the loading screen, one picked at random.
@export_multiline var loading_tips: PackedStringArray = []


func title() -> String:
	return "Floor %d  ·  %s" % [floor_number, display_name]


func random_tip() -> String:
	if loading_tips.is_empty():
		return ""
	return loading_tips[randi() % loading_tips.size()]
