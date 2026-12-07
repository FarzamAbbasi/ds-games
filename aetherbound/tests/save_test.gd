## Milestone 7 test: saving, loading, death and hardcore mode. Uses its own save folder
## (user://test_saves/) and the real SceneLoader, the way the game itself changes scenes.
## Covers:
##   - GameState round trip (character, pack, gear, quests, flags, floor, time, stats)
##   - the arrival, quest and timed (safe zone) autosaves, the "Saved" mark, resting at a Waystone (heal + save, refused in a fight)
##   - files: atomic write with a .bak, falling back to the backup, damaged saves, no-slot games
##   - loading: back to the exact scene and spot, with everything restored
##   - the death screen: cause, XP lost, choices (rise here / return to town / load / title)
##   - hardcore: the save is erased the moment you fall, the only choice is the title
##   - the title screen: Continue, Load Game (slot rows, two-press delete), new game slot + hardcore
##   - the pause menu's "Save and Return to Title"
## Run:   godot --headless --path . res://tests/save_test.tscn
##        godot --path . res://tests/save_test.tscn -- --shots=/tmp/x   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const CRYPT := "res://scenes/world/dungeon/crypt.tscn"
const MENU := "res://scenes/menus/main_menu.tscn"
const START := {"helmet": true, "cape": false, "shield": "badge", "weapon": "1h_sword"}

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _saves: Array = []              # [slot, reason]
var _choices: Array[String] = []
var _notices: Array[String] = []


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes have their own test (story_test)
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	_wipe()
	get_tree().current_scene = null        # survive SceneLoader's scene swaps
	EventBus.game_saved.connect(func(slot, reason): _saves.append([slot, reason]))
	EventBus.death_choice_made.connect(func(c): _choices.append(c))
	EventBus.notice.connect(func(t, _k): _notices.append(t))
	_data_tests()
	await _autosave_tests()
	await _file_tests()
	await _load_tests()
	await _death_tests()
	await _hardcore_tests()
	await _menu_tests()
	_wipe()
	print("\n%s: %d check(s) failed" % ["FAILED" if _failures else "ALL PASSED", _failures])
	get_tree().quit(1 if _failures else 0)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		_failures += 1


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func shot(shot_name: String) -> void:
	if _shots == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(shot_name + ".png"))
	print("  shot  %s" % shot_name)


func _wipe() -> void:
	for i in SaveManager.SLOT_COUNT:
		SaveManager.delete_slot(i)
	SaveManager.current_slot = -1


## Wait for SceneLoader to finish, then pick up the new floor (if it is one).
func until_loaded(timeout := 30.0) -> void:
	var t := 0.0
	await get_tree().process_frame
	while SceneLoader.is_loading() and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
	await wait(0.6)
	_floor = get_tree().current_scene as FloorBase
	_p = _floor.player if _floor else null


func goto(path: String, arrival := "") -> void:
	GameState.pending_arrival = arrival
	SceneLoader.change_scene(path, null)
	await until_loaded()


## Wait (real time) until a save with `reason` arrives, up to `timeout` seconds.
func saved(reason: String, timeout := 5.0) -> bool:
	var t := 0.0
	while t < timeout:
		for s in _saves:
			if s[1] == reason:
				return true
		await wait(0.1)
		t += 0.1
	return false


func place(pos: Vector3) -> void:
	_p.teleport_to(Transform3D(Basis(), pos + Vector3.UP * 0.3))
	await frames(30)


func kill_player() -> void:
	_p.health.damage(_p.health.current + 10.0)
	await frames(2)


func file_text(slot: int, suffix := "") -> String:
	return FileAccess.get_file_as_string(SaveManager.slot_path(slot) + suffix)


# --- Data ----------------------------------------------------------------------------------

func _data_tests() -> void:
	print("== GameState round trip")
	GameState.start_new_game("Saver", START, false)
	var sheet := GameState.character
	sheet.add_xp(500)
	sheet.gold = 321
	sheet.add_item(ItemInstance.create(ItemDB.get_item("healing_draught"), 3))
	GameState.quests.start("first_steps")
	GameState.set_flag("chest:crypt:3")
	GameState.set_flag("boss:crypt_warden")
	GameState.highest_floor_unlocked = 2
	GameState.play_time = 3725.0
	GameState.stats["kills"] = 12
	var d := GameState.to_save_dict()
	var text := JSON.stringify(d)
	var back: Dictionary = JSON.parse_string(text)
	var level := sheet.level
	var xp := sheet.xp
	var draughts := sheet.count_of("healing_draught")
	var weapon_id := (sheet.equipment["weapon"] as ItemInstance).item.id
	GameState.start_new_game("Somebody Else", {}, true)
	check(GameState.character.gold != 321 and not GameState.has_flag("boss:crypt_warden"), "a new game starts clean")
	GameState.load_save_dict(back)
	sheet = GameState.character
	check(GameState.character_name == "Saver" and sheet.character_name == "Saver", "the name comes back")
	check(GameState.appearance.get("shield") == "badge" and GameState.appearance.get("cape") == false, "so does the appearance")
	check(not GameState.hardcore, "and the mode")
	check(sheet.level == level and sheet.xp == xp and sheet.gold == 321, "level %d, XP and gold survive JSON" % level)
	check(sheet.count_of("healing_draught") == draughts, "the pack survives (%d draughts)" % draughts)
	check(sheet.equipment["weapon"] and (sheet.equipment["weapon"] as ItemInstance).item.id == weapon_id, "the equipped weapon survives")
	check(GameState.quests.active_ids().has("first_steps"), "the active quest survives")
	check(GameState.has_flag("chest:crypt:3") and GameState.has_flag("boss:crypt_warden"), "world flags survive")
	check(GameState.highest_floor_unlocked == 2 and is_equal_approx(GameState.play_time, 3725.0), "floor unlock and play time survive")
	check(int(GameState.stats["kills"]) == 12, "run statistics survive")
	var junk := {"name": "Odd", "character": {"inventory": [{"id": "no_such_item"}], "level": 999},
			"quests": {"entries": {"no_such_quest": {"state": "active"}}}, "flags": ["x"], "current_floor": 500}
	GameState.load_save_dict(junk)
	check(GameState.character.level == CharacterSheet.MAX_LEVEL and GameState.current_floor == 100, "out-of-range numbers are clamped")
	check(GameState.character.inventory[0] == null and GameState.quests.entries.is_empty(), "unknown items and quests are dropped")


# --- Autosave and Waystone -----------------------------------------------------------------

func _autosave_tests() -> void:
	print("== No slot, no files")
	GameState.start_new_game("Saver", START, false)
	SaveManager.current_slot = -1
	await goto(FLOOR_1)
	check(_floor != null and _floor.death_screen != null, "Floor 1 loads with a death screen")
	check(not SaveManager.save_game("manual"), "a game without a slot can't save")
	check(not SaveManager.has_save(0), "and writes nothing")
	var rest := _floor.spawn_waystone.get_node("Rest") as WaystoneRest
	check(rest != null and rest.prompt_text() == "Rest at %s" % _floor.spawn_waystone.waystone_name, "the Waystone offers \"%s\"" % (rest.prompt_text() if rest else "?"))
	_notices.clear()
	rest.interact(_p)
	check(_notices.size() > 0 and _notices[-1].contains("No save slot"), "resting without a slot says so")

	print("== The arrival autosave")
	SaveManager.current_slot = 0
	_saves.clear()
	await goto(FLOOR_1)
	check(await saved("arrived"), "arriving in a scene autosaves")
	check(SaveManager.has_save(0) and file_text(0).contains("\"Saver\""), "slot 1 holds the climber")
	check(_floor.hud.saved_mark.modulate.a > 0.0, "the HUD shows the Saved mark")
	await shot("v01_saved")

	print("== Resting at the Waystone")
	await place(_floor.spawn_waystone.spawn_point.global_position)
	_p.health.damage(40.0)
	_p.stamina.drain(30.0)
	_saves.clear()
	rest = _floor.spawn_waystone.get_node("Rest") as WaystoneRest
	check(rest.interact(_p), "the player rests")
	check(_p.health.current == _p.health.max_health and _p.stamina.current == _p.stamina.max_stamina, "resting restores health and stamina")
	check(_saves.size() == 1 and _saves[0][1] == "waystone", "and saves")
	check(_notices[-1].contains("progress is saved"), "and says so")
	check(FileAccess.file_exists(SaveManager.slot_path(0) + ".bak"), "the previous save is kept as a backup")
	var foe: Enemy = null
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is Enemy and not (e as Enemy).is_dead():
			foe = e
			break
	if foe:
		foe.global_position = _p.global_position + Vector3(4, 0, 0)
		foe.state = Enemy.State.CHASE
		_saves.clear()
		rest.interact(_p)
		check(_saves.is_empty() and _notices[-1].contains("enemies nearby"), "no resting while an enemy is chasing you")
		foe.state = Enemy.State.IDLE
		foe.global_position = foe.home
	else:
		check(false, "found an enemy for the rest-in-combat check")

	print("== Quest autosave")
	_saves.clear()
	check(GameState.quests.start("first_steps") == "", "start First Steps")
	check(await saved("quest"), "starting a quest autosaves")

	print("== Timed autosave in town")
	await place(_floor.spawn_waystone.spawn_point.global_position)
	check(_floor.current_zone and _floor.current_zone.is_safe_zone, "standing in Dawnhollow (a safe zone)")
	_saves.clear()
	SaveManager._since_save = SaveManager.SAFE_ZONE_INTERVAL - 0.2
	check(await saved("timer"), "five minutes in a safe zone autosaves")


# --- Files ---------------------------------------------------------------------------------

func _file_tests() -> void:
	print("== Files")
	var main := file_text(0)
	var parsed: Variant = JSON.parse_string(main)
	check(parsed is Dictionary and int(parsed["version"]) == GameState.SAVE_VERSION, "the save is versioned JSON")
	var loc: Dictionary = parsed["location"]
	check(loc["scene"] == FLOOR_1 and (loc["position"] as Array).size() == 3, "it records the scene and the spot")
	check(str(parsed["summary"]["place"]) != "", "and a place name (%s)" % parsed["summary"]["place"])
	check(not FileAccess.file_exists(SaveManager.slot_path(0) + ".tmp"), "no temporary file is left behind")
	var info := SaveManager.slot_info(0)
	check(info.get("name") == "Saver" and int(info.get("floor")) == 1, "slot_info summarises it")
	check(SaveManager.describe(0).begins_with("Slot 1  ·  Saver  ·  Level"), "describe(): %s" % SaveManager.describe(0).replace("\n", " / "))
	check(SaveManager.describe(1) == "Slot 2  ·  Empty", "an empty slot says so")
	check(SaveManager.latest_slot() == 0 and SaveManager.first_free_slot() == 1, "latest and first free slots")
	# Damage the main file: the backup takes over.
	var f := FileAccess.open(SaveManager.slot_path(0), FileAccess.WRITE)
	f.store_string("{ this is not json")
	f.close()
	check(not SaveManager.read_slot(0).is_empty(), "a damaged save falls back to its backup")
	check(not SaveManager.slot_info(0).has("damaged"), "so the slot still loads")
	# Both copies damaged.
	f = FileAccess.open(SaveManager.slot_path(2), FileAccess.WRITE)
	f.store_string("[1, 2, 3]")
	f.close()
	check(SaveManager.slot_info(2).has("damaged") and SaveManager.describe(2).contains("Damaged"), "an unreadable slot is reported as damaged")
	check(not SaveManager.load_game(2), "and can't be loaded")
	SaveManager.delete_slot(2)
	check(not SaveManager.has_save(2), "delete_slot removes it")
	# Restore a good main file for the next steps.
	check(SaveManager.save_game("manual"), "saving again repairs slot 1")


# --- Loading -------------------------------------------------------------------------------

func _load_tests() -> void:
	print("== Loading")
	var spot := _floor.spawn_waystone.spawn_point.global_position + Vector3(9, 0, 4)
	await place(spot)
	var here := _p.global_position
	GameState.character.gold = 777
	GameState.set_flag("lever:crypt:test")
	check(SaveManager.save_game("manual"), "save at a new spot")
	GameState.character.gold = 1
	GameState.set_flag("lever:crypt:test", false)
	GameState.set_flag("spoiled")
	await goto(CRYPT, "crypt_entrance")
	check(_floor.scene_key() == "crypt", "wander off into the crypt")
	check(SaveManager.load_game(0), "load slot 1")
	await until_loaded()
	check(_floor != null and _floor.scene_file_path == FLOOR_1, "back on Floor 1")
	check(_p.global_position.distance_to(here) < 1.0, "at the exact spot (%.2f m away)" % _p.global_position.distance_to(here))
	check(GameState.character.gold == 777 and GameState.has_flag("lever:crypt:test") and not GameState.has_flag("spoiled"),
			"with the saved gold and flags")
	check(GameState.pending_transform == null, "the load position is used once")
	await shot("v02_loaded")


# --- Death ---------------------------------------------------------------------------------

func _death_tests() -> void:
	print("== The death screen")
	await place(_floor.spawn_waystone.spawn_point.global_position + Vector3(0, 0, -40))
	GameState.character.xp = 100
	_p.last_hit_by = "Hollow Sentinel"
	_saves.clear()
	await kill_player()
	var ds := _floor.death_screen
	check(ds.is_open() and ds._title.text == "YOU HAVE FALLEN", "the death screen opens")
	check(ds._cause.text == "Felled by Hollow Sentinel.", "it names the killer")
	check(ds._cost.text.begins_with("Lost 10 XP"), "and the cost (%s)" % ds._cost.text)
	check(GameState.character.xp == 90, "the XP is taken at once, so quitting can't dodge it")
	check(not SaveManager.can_save(), "nothing is saved while dead")
	await wait(_floor.defeat_respawn_delay + 0.3)
	check(ds.has_choices() and Array(ds.choices) == ["here", "load", "title"], "choices on Floor 1: %s" % ", ".join(ds.choices))
	check((ds._buttons.get_child(0) as Button).text == "Rise at %s" % _floor.respawn_name(), "\"%s\"" % (ds._buttons.get_child(0) as Button).text)
	await shot("v03_death")
	ds.choose("load")
	await until_loaded()
	check(_choices.has("load") and not _p.is_dead(), "Load the last save brings the player back")
	check(GameState.character.gold == 777, "with the saved state")

	print("== Death in a dungeon")
	await goto(CRYPT, "crypt_entrance")
	await kill_player()
	ds = _floor.death_screen
	await wait(_floor.defeat_respawn_delay + 0.3)
	check(Array(ds.choices) == ["here", "town", "load", "title"], "in the crypt: %s" % ", ".join(ds.choices))
	check((ds._buttons.get_child(1) as Button).text.begins_with("Return to"), "\"%s\"" % (ds._buttons.get_child(1) as Button).text)
	ds.choose("town")
	await until_loaded()
	check(_floor.scene_file_path == FLOOR_1 and not _p.is_dead(), "Return to town wakes the player on Floor 1")
	check(_p.global_position.distance_to(_floor.spawn_waystone.spawn_point.global_position) < 2.0, "at the Waystone")
	check(await saved("arrived"), "and the arrival autosaves")


# --- Hardcore ------------------------------------------------------------------------------

func _hardcore_tests() -> void:
	print("== Hardcore")
	GameState.hardcore = true
	SaveManager.current_slot = 1
	check(SaveManager.save_game("manual") and SaveManager.has_save(1), "a hardcore climber saves to slot 2")
	check(SaveManager.slot_info(1).get("hardcore") == true and SaveManager.describe(1).contains("HARDCORE"), "the slot is marked hardcore")
	await place(_floor.spawn_waystone.spawn_point.global_position + Vector3(0, 0, -40))
	await kill_player()
	check(not SaveManager.has_save(1) and SaveManager.current_slot == -1, "falling erases the save at once")
	var ds := _floor.death_screen
	check(ds._title.text == "YOUR CLIMB IS OVER" and ds._cost.text.contains("erased"), "the screen says the climb is over")
	check(ds._summary.text.begins_with("Saver  ·  Level"), "with the run's summary: %s" % ds._summary.text)
	await wait(_floor.defeat_respawn_delay + 0.3)
	check(Array(ds.choices) == ["title"], "the only choice is the title")
	await shot("v04_hardcore")
	ds.choose("here")
	check(ds.is_open(), "choices that aren't offered are ignored")
	ds.choose("title")
	await until_loaded()
	check(get_tree().current_scene and get_tree().current_scene.name == "MainMenu", "back at the title")
	GameState.hardcore = false


# --- Title screen and pause menu -----------------------------------------------------------

func _menu_tests() -> void:
	print("== The title screen")
	var menu := get_tree().current_scene
	await wait(0.2)
	check(menu.continue_button.visible and menu.continue_button.text.contains("Saver"), "Continue: \"%s\"" % menu.continue_button.text)
	check(menu.load_button.visible and menu.begin_button.text == "New Climber", "Load Game shows, and Begin becomes New Climber")
	check(menu.continue_button.has_focus(), "Continue has focus")
	menu.load_button.pressed.emit()
	await frames(2)
	check(menu.load_panel.visible and menu._slot_rows.get_child_count() == 3, "the Load Game panel lists three slots")
	var row1: Node = menu._slot_rows.get_node("Slot1")
	var row2: Node = menu._slot_rows.get_node("Slot2")
	check(not (row1.get_node("Load") as Button).disabled and (row2.get_node("Load") as Button).disabled, "slot 1 can load, empty slot 2 can't")
	await shot("v05_load_panel")
	# Two-press delete on a throwaway copy in slot 3.
	DirAccess.copy_absolute(SaveManager.slot_path(0), SaveManager.slot_path(2))
	menu._refresh_slot_rows()
	await frames(1)
	(menu._slot_rows.get_node("Slot3/Delete") as Button).pressed.emit()
	await frames(1)
	check(SaveManager.has_save(2) and (menu._slot_rows.get_node("Slot3/Delete") as Button).text == "Confirm delete", "the first Delete asks to confirm")
	(menu._slot_rows.get_node("Slot3/Delete") as Button).pressed.emit()
	await frames(1)
	check(not SaveManager.has_save(2), "the second one deletes")
	menu._show_main()

	print("== A new climber")
	menu.begin_button.pressed.emit()
	await frames(2)
	check(menu.create_panel.visible and menu.slot_option.get_selected_id() == 1, "the first free slot (2) is picked")
	menu.slot_option.select(0)
	menu._update_slot_warning()
	check(menu.slot_warning.visible, "choosing a used slot warns that it will be replaced")
	menu.slot_option.select(1)
	menu._update_slot_warning()
	check(not menu.slot_warning.visible, "a free slot doesn't")
	menu.hardcore_check.button_pressed = true
	menu.name_edit.text = "Ironclad"
	await shot("v06_create")
	menu.enter_button.pressed.emit()
	await until_loaded()
	check(GameState.character_name == "Ironclad" and GameState.hardcore and SaveManager.current_slot == 1, "the new climber is hardcore in slot 2")
	check(await saved("arrived") and SaveManager.slot_info(1).get("name") == "Ironclad", "and is saved on arrival")
	check(SaveManager.slot_info(0).get("name") == "Saver", "slot 1 is untouched")

	print("== Save and Return to Title")
	_floor.pause_menu.open()
	check(_floor.pause_menu._info.text.contains("Hardcore") and _floor.pause_menu._info.text.contains("Slot 2"), "the pause menu shows the mode and slot")
	_saves.clear()
	_floor.pause_menu.get_node("%TitleButton").pressed.emit()
	await until_loaded()
	check(_saves.size() > 0 and _saves[0][1] == "quit", "leaving saves first")
	menu = get_tree().current_scene
	check(menu.name == "MainMenu" and not get_tree().paused, "back at the title, unpaused")
	menu.continue_button.pressed.emit()
	await until_loaded()
	check(_floor != null and GameState.character_name == "Ironclad", "Continue loads the most recent save")
	GameState.hardcore = false
	GameState.in_game = false
