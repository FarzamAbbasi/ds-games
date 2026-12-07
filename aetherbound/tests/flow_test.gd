## End-to-end flow through the real SceneLoader: title -> create character -> loading screen ->
## Floor 1 -> pause menu -> Return to Title.  Run: godot --path . res://tests/flow_test.tscn
extends Node

var _failures := 0


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		_failures += 1


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes have their own test (story_test)
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	# Stay alive across scene changes: SceneLoader replaces current_scene, and this node is not it.
	get_tree().current_scene = null
	await _run()
	print("\n%s: %d check(s) failed" % ["FAILED" if _failures else "ALL PASSED", _failures])
	get_tree().quit(1 if _failures else 0)


func _until_loaded(timeout := 20.0) -> void:
	var t := 0.0
	await get_tree().process_frame
	while SceneLoader.is_loading() and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()


func _run() -> void:
	SceneLoader.change_scene("res://scenes/menus/main_menu.tscn")
	await _until_loaded()
	var menu := get_tree().current_scene
	check(menu != null and menu.name == "MainMenu", "title screen loads through SceneLoader")
	menu.begin_button.pressed.emit()
	menu.name_edit.text = "Flowtester"
	menu.enter_button.pressed.emit()
	await get_tree().process_frame
	check(SceneLoader.is_loading(), "Enter the Spire starts loading Floor 1")
	await _until_loaded()
	var floor_node := get_tree().current_scene as FloorBase
	check(floor_node != null, "Floor 1 is the current scene")
	if floor_node == null:
		return
	check(GameState.character_name == "Flowtester" and GameState.current_floor == 1, "GameState holds the new character on floor 1")
	check(not is_instance_valid(menu), "the title scene was freed (one scene in memory)")
	await get_tree().create_timer(0.5).timeout
	check(floor_node.player.is_on_floor(), "player spawned on the ground")

	var esc := InputEventAction.new()
	esc.action = "pause"
	esc.pressed = true
	Input.parse_input_event(esc)
	await get_tree().process_frame
	await get_tree().process_frame
	check(floor_node.pause_menu.is_open() and get_tree().paused, "Esc / Options opens the pause menu")
	floor_node.pause_menu.get_node("%TitleButton").pressed.emit()
	await _until_loaded()
	check(get_tree().current_scene != null and get_tree().current_scene.name == "MainMenu", "Return to Title goes back to the title screen")
	check(not get_tree().paused and not GameState.in_game, "game is unpaused and out of play")
