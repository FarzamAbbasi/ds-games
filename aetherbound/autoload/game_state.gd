## The running session: who the character is, where they are, their quests and what they have
## changed in the world. Milestone 7 serializes this into save files, so keep everything here
## plain data (no node references). The character's level, attributes, inventory and equipment
## are in `character`; quests in `quests`; opened chests, pulled levers, beaten bosses in `world_flags`.
## It also forwards gameplay events (kills, zones, talks, interactions, pack changes) to the quest log.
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
var quests: QuestLog = QuestLog.new()
## Named world facts: "chest:crypt:3", "lever:crypt:a", "killed:crypt_warden", dialogue flags...
var world_flags := {}
## Where the player appears in the next scene (an arrival_id of a SceneDoor); "" = the Waystone.
var pending_arrival := ""
## Exact spot to appear at in the next scene (set when a save is loaded); null = not used.
var pending_transform: Variant = null
## Hardcore characters get one life: death deletes their save.
var hardcore := false
## Run statistics shown on the death screen and save slots.
var stats := {"kills": 0, "deaths": 0, "bosses": 0}
## Hour of the day on outdoor floors (0-24) and the current weather (Atmosphere drives both).
var time_of_day := 8.0
var weather := "clear"

const SAVE_VERSION := 1

func _ready() -> void:
	# A usable default character, so a floor scene run on its own (F6 in the editor) has gear.
	_set_character(CharacterSheet.new_character(character_name, appearance))
	EventBus.enemy_killed.connect(func(e: Node3D) -> void:
		stats["kills"] = int(stats.get("kills", 0)) + 1
		if e is Enemy:
			quests.on_kill((e as Enemy).data.id))
	EventBus.player_died.connect(func() -> void: stats["deaths"] = int(stats.get("deaths", 0)) + 1)
	EventBus.current_zone_changed.connect(func(zone: AreaZone, _prev: AreaZone) -> void:
		if zone:
			quests.on_zone(zone.zone_name))
	EventBus.npc_talked.connect(func(npc_id: String) -> void: quests.on_talk(npc_id))
	EventBus.object_interacted.connect(func(id: String) -> void: quests.on_interact(id))
	EventBus.boss_defeated.connect(_on_boss_defeated)


## A boss died: remember it, and open the way to the next floor if it guarded one.
func _on_boss_defeated(boss: Node3D) -> void:
	var data := (boss as Enemy).data as BossData if boss is Enemy else null
	if data == null:
		return
	stats["bosses"] = int(stats.get("bosses", 0)) + 1
	if data.defeat_flag != "":
		set_flag(data.defeat_flag)
	if data.unlocks_floor > highest_floor_unlocked:
		highest_floor_unlocked = data.unlocks_floor
		EventBus.notice.emit("Floor %d unlocked." % data.unlocks_floor, "quest")


func _set_character(sheet: CharacterSheet) -> void:
	if character and character.changed.is_connected(_on_pack_changed):
		character.changed.disconnect(_on_pack_changed)
	character = sheet
	character.changed.connect(_on_pack_changed)
	quests = QuestLog.new(character)


func _on_pack_changed() -> void:
	quests.on_inventory()


func has_flag(flag: String) -> bool:
	return bool(world_flags.get(flag, false))


func set_flag(flag: String, on := true) -> void:
	if has_flag(flag) == on:
		return
	if on:
		world_flags[flag] = true
	else:
		world_flags.erase(flag)
	EventBus.flag_changed.emit(flag, on)


func _process(delta: float) -> void:
	if in_game and not get_tree().paused:
		play_time += delta


func start_new_game(new_name: String, new_appearance: Dictionary, is_hardcore := false) -> void:
	character_name = new_name.strip_edges() if new_name.strip_edges() != "" else "Wanderer"
	appearance = new_appearance.duplicate()
	hardcore = is_hardcore
	stats = {"kills": 0, "deaths": 0, "bosses": 0}
	pending_transform = null
	time_of_day = 8.0
	weather = "clear"
	_set_character(CharacterSheet.new_character(character_name, appearance))
	world_flags = {}
	pending_arrival = ""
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


## Go to another scene of the same floor (a dungeon, back outside) and appear at the SceneDoor
## whose arrival_id is `arrival`. `info` names the place on the loading screen.
func travel(scene_path: String, info: FloorData, arrival: String) -> void:
	pending_arrival = arrival
	SceneLoader.change_scene(scene_path, info)


# --- Saving --------------------------------------------------------------------------------

## Everything about the run as plain JSON-safe data (SaveManager adds the location).
func to_save_dict() -> Dictionary:
	var flags := world_flags.keys()
	flags.sort()
	return {
		"name": character_name, "appearance": appearance.duplicate(), "hardcore": hardcore,
		"character": character.to_dict(), "quests": quests.to_dict(), "flags": flags,
		"current_floor": current_floor, "highest_floor_unlocked": highest_floor_unlocked,
		"play_time": play_time, "stats": stats.duplicate(),
		"time_of_day": time_of_day, "weather": weather,
	}


## Restore a run from to_save_dict() data. Unknown items and quests are dropped quietly.
func load_save_dict(d: Dictionary) -> void:
	character_name = str(d.get("name", "Wanderer"))
	var a: Variant = d.get("appearance", {})
	if a is Dictionary:
		appearance = (a as Dictionary).duplicate()
	hardcore = bool(d.get("hardcore", false))
	var c: Variant = d.get("character", {})
	_set_character(CharacterSheet.from_dict(c if c is Dictionary else {}))
	character.character_name = character_name
	var q: Variant = d.get("quests", {})
	quests = QuestLog.from_dict(q if q is Dictionary else {}, character)
	world_flags = {}
	for f in d.get("flags", []):
		world_flags[str(f)] = true
	current_floor = clampi(int(d.get("current_floor", 1)), 1, 100)
	highest_floor_unlocked = clampi(int(d.get("highest_floor_unlocked", 1)), 1, 100)
	play_time = maxf(0.0, float(d.get("play_time", 0.0)))
	stats = {"kills": 0, "deaths": 0, "bosses": 0}
	var st: Variant = d.get("stats", {})
	if st is Dictionary:
		for k in stats:
			stats[k] = maxi(0, int((st as Dictionary).get(k, 0)))
	time_of_day = fposmod(float(d.get("time_of_day", 8.0)), 24.0)
	weather = str(d.get("weather", "clear"))
	if not weather in ["clear", "cloudy", "rain", "mist"]:
		weather = "clear"
	pending_arrival = ""


func return_to_title() -> void:
	in_game = false
	SceneLoader.change_scene("res://scenes/menus/main_menu.tscn")
