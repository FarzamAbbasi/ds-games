## The running session: who the character is and where they are.
## Milestone 7 serializes this into save files, so keep everything here plain data (no node
## references). The character's level, attributes, inventory and equipment are in `character`.
extends Node

const FLOOR_DATA_PATH := "res://data/floors/floor_%03d.tres"

var character_name := "Wanderer"
## Choices made at character creation (KnightModel.apply_options() keys). In play, what the
## knight shows comes from the equipped items: character.appearance().
var appearance := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}
## Level, XP, attributes, gold, inventory and equipment.
var character: CharacterSheet = CharacterSheet.new()
var current_floor := 1
var highest_floor_unlocked := 1
var play_time := 0.0
var in_game := false


func _ready() -> void:
	# A usable default character, so a floor scene run on its own (F6 in the editor) has gear.
	character = CharacterSheet.new_character(character_name, appearance)


func _process(delta: float) -> void:
	if in_game and not get_tree().paused:
		play_time += delta


func start_new_game(new_name: String, new_appearance: Dictionary) -> void:
	character_name = new_name.strip_edges() if new_name.strip_edges() != "" else "Wanderer"
	appearance = new_appearance.duplicate()
	character = CharacterSheet.new_character(character_name, appearance)
	current_floor = 1
	highest_floor_unlocked = 1
	play_time = 0.0


## Data for a floor, or null if that floor has not been built yet.
func floor_data(floor_number: int) -> FloorData:
	var path := FLOOR_DATA_PATH % floor_number
	if not ResourceLoader.exists(path):
		return null
	return load(path) as FloorData


func enter_floor(floor_number: int) -> bool:
	var data := floor_data(floor_number)
	if data == null:
		push_error("Floor %d has no data at %s" % [floor_number, FLOOR_DATA_PATH % floor_number])
		return false
	current_floor = floor_number
	SceneLoader.change_scene(data.scene_path, data)
	return true


func return_to_title() -> void:
	in_game = false
	SceneLoader.change_scene("res://scenes/menus/main_menu.tscn")
