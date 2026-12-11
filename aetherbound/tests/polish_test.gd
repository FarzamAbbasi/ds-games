## Milestone 13 test: button icons and the hardcore Memorial.
##   - InputHints.icon_spec on keyboard / Xbox / PlayStation / Nintendo for every kind of button
##   - ButtonIcon sizes and redraws; PromptRow templates
##   - the prompts in the game use icons and follow the device: the HUD interact prompt, the
##     dialogue box, cutscenes, the character menu and the shop
##   - an icon sheet of every device (screenshot, windowed)
##   - the Memorial: a hardcore death is recorded before the save is erased, newest first,
##     ordinary deaths aren't, damaged files and entries are survived, the list is capped,
##     and the title screen shows it
## Run:   godot --headless --path . res://tests/polish_test.tscn
##        godot --path . res://tests/polish_test.tscn -- --shots=/tmp/p   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const MENU := "res://scenes/menus/main_menu.tscn"
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}
const ACTIONS := ["interact", "dodge", "skill_1", "skill_2", "attack_light", "attack_heavy", "block", "lock_target",
		"skill_3", "use_potion", "character_menu", "pause", "jump", "chat"]

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player


func _ready() -> void:
	StoryDirector.enabled = false
	SaveManager.save_dir = "user://test_saves_polish/"
	SaveManager.autosave_enabled = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	get_tree().current_scene = null
	_clear_saves()
	GameState.start_new_game("Iconwright", START, false)
	_spec_tests()
	await _widget_tests()
	await _game_prompt_tests()
	await _memorial_tests()
	await _title_tests()
	InputHints.set_device("keyboard")
	GameState.in_game = false
	_clear_saves()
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


func until(cond: Callable, timeout := 5.0) -> bool:
	var t := 0.0
	while not cond.call() and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()


func shot(shot_name: String) -> void:
	if _shots == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(shot_name + ".png"))
	print("  shot  %s" % shot_name)


func until_loaded() -> void:
	await get_tree().process_frame
	await until(func() -> bool: return not SceneLoader.is_loading(), 30.0)
	await wait(0.6)
	_floor = get_tree().current_scene as FloorBase
	_p = _floor.player if _floor else null


func _clear_saves() -> void:
	var dir := SaveManager.save_dir
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(f))


func spec(action: String) -> Dictionary:
	return InputHints.icon_spec(action)


# --- Icon specs ----------------------------------------------------------------------------

func _spec_tests() -> void:
	print("== Icons for each device")
	InputHints.set_device("keyboard")
	check(spec("interact") == {"kind": "key", "text": "E", "family": "keyboard"}, "keyboard: interact is the E key (%s)" % spec("interact"))
	check(spec("pause").text == "Esc" and spec("jump").text == "Space", "long key names are shortened (Esc, Space)")
	check(spec("attack_light").kind == "mouse" and spec("attack_light").button == "left", "light attack: the left mouse button")
	check(spec("attack_heavy").button == "right", "heavy attack: the right mouse button")
	InputHints.set_device("xbox")
	check(spec("interact").kind == "face" and spec("interact").index == 0 and spec("interact").text == "A", "Xbox: interact is A (bottom face button)")
	check(spec("dodge").index == 1 and spec("dodge").text == "B", "Xbox: dodge is B (right)")
	check(spec("attack_light").kind == "shoulder" and spec("attack_light").text == "RB", "Xbox: light attack is the RB shoulder")
	check(spec("attack_heavy").kind == "trigger" and spec("attack_heavy").text == "RT", "Xbox: heavy attack is the RT trigger")
	check(spec("lock_target").kind == "stick" and spec("lock_target").text == "R", "Xbox: lock-on is the right stick")
	check(spec("skill_3").kind == "dpad" and spec("skill_3").dir == "left" and spec("use_potion").dir == "up", "the d-pad, with the pressed arm")
	check(spec("character_menu").kind == "menu" and spec("character_menu").text == "View", "Xbox: the character menu is View")
	InputHints.set_device("playstation")
	check(spec("interact").family == "playstation" and spec("interact").index == 0 and spec("interact").text == "Cross",
			"PlayStation: interact is Cross")
	check(spec("skill_1").index == 2 and spec("skill_2").index == 3, "PlayStation: skills 1 and 2 are Square and Triangle")
	check(spec("block").text == "L1" and spec("attack_heavy").text == "R2", "PlayStation: L1 and R2")
	InputHints.set_device("nintendo")
	check(spec("interact").family == "nintendo" and spec("interact").text == "B", "Nintendo: the bottom button is B")
	InputHints.set_device("xbox")
	check(spec("chat").kind == "key" and spec("chat").text == "Enter", "an action with no pad button falls back to its key (chat: Enter)")
	check(spec("no_such_action").kind == "key" and spec("no_such_action").text == "No Such Action", "an unknown action still draws something")
	check(InputHints.icon_spec("interact", "playstation").text == "Cross" and InputHints.device == "xbox", "an icon can be drawn for another device (Cross, while on Xbox)")
	InputHints.set_device("keyboard")


# --- Widgets -------------------------------------------------------------------------------

func _widget_tests() -> void:
	print("== ButtonIcon and PromptRow")
	await frames(1)
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_tree().root.add_child(holder)
	var e := ButtonIcon.new("interact", 30.0)
	var space := ButtonIcon.new("jump", 30.0)
	holder.add_child(e)
	holder.add_child(space)
	await frames(1)
	check(is_equal_approx(e.size.y, 30.0) and e.size.x >= 30.0, "a key icon is %.0f x %.0f" % [e.size.x, e.size.y])
	check(space.size.x > e.size.x + 10.0, "a long key (Space) is wider than E")
	InputHints.set_device("playstation")
	await frames(1)
	check(e.spec.kind == "face" and e.spec.text == "Cross" and is_equal_approx(e.size.x, 30.0), "switching to a pad redraws it as Cross")
	InputHints.set_device("keyboard")
	await frames(1)
	check(e.spec.kind == "key", "and back to the key")

	var row := PromptRow.new(18, Color.WHITE)
	holder.add_child(row)
	row.set_template("Tabs  {menu_tab_prev} {menu_tab_next}   Close  {ui_cancel}")
	await frames(1)
	check(row.actions() == ["menu_tab_prev", "menu_tab_next", "ui_cancel"], "a template gives icons for each {action} (%s)" % [row.actions()])
	var words := 0
	for c in row.get_children():
		if c is Label:
			words += 1
	check(words == 2, "and labels for the words between them")
	check(row.text == "Tabs  Q E   Close  Escape", "its text in words: \"%s\"" % row.text)
	var first := row.get_child(0)
	row.set_template("Tabs  {menu_tab_prev} {menu_tab_next}   Close  {ui_cancel}")
	check(row.get_child(0) == first, "setting the same template again changes nothing (safe every frame)")
	holder.queue_free()

	# The icon sheet: every device, every kind of button.
	if _shots != "" and DisplayServer.get_name() != "headless":
		var sheet := PanelContainer.new()
		sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 18)
		sheet.add_child(v)
		get_tree().root.add_child(sheet)
		for d: String in ["keyboard", "xbox", "playstation", "nintendo"]:
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", 14)
			var name_l := Label.new()
			name_l.text = d.capitalize()
			name_l.custom_minimum_size = Vector2(150, 0)
			line.add_child(name_l)
			for a: String in ACTIONS:
				var ic := ButtonIcon.new(a, 44.0)
				ic.device_override = d
				line.add_child(ic)
			v.add_child(line)
		await frames(3)
		await shot("p01_icon_sheet")
		sheet.queue_free()


# --- Prompts in the game -------------------------------------------------------------------

func _game_prompt_tests() -> void:
	print("== Prompts in the game")
	SceneLoader.change_scene(FLOOR_1, null)
	await until_loaded()
	var maren: Npc = null
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Npc and (n as Npc).npc_id == "maren":
			maren = n
	var at := maren.global_position + maren.global_basis.z * 2.0
	_p.teleport_to(Transform3D(Basis(Vector3.UP, atan2(maren.global_basis.z.x, maren.global_basis.z.z)), at + Vector3.UP * 0.2))
	_p.facing = -maren.global_basis.z
	await until(func() -> bool: return _p.focus_interactable == maren)
	var prompt := _floor.hud.find_child("Prompt", true, false) as PromptRow
	await frames(2)
	check(prompt != null and prompt.visible and prompt.actions() == ["interact"] and "Talk to Elder Maren" in prompt.text,
			"the HUD prompt: an icon, then \"%s\"" % (prompt.text if prompt else "?"))
	InputHints.set_device("playstation")
	await frames(2)
	var icon := prompt.get_child(0) as ButtonIcon
	check(icon.spec.text == "Cross" and prompt.text.begins_with("Cross"), "with a controller it shows Cross")
	await shot("p02_hud_prompt_pad")
	InputHints.set_device("keyboard")
	await frames(2)
	check(icon.spec.text == "E", "and E on the keyboard")
	await shot("p03_hud_prompt_keys")

	maren.talk(_p)
	await frames(3)
	var hint := _floor.dialogue_box.find_child("Hint", true, false) as PromptRow
	check(hint != null and hint.actions() == ["interact"] and hint.text == "Continue  E", "the dialogue box: Continue with the interact icon")
	await shot("p04_dialogue_hint")
	var guard := 0
	while _floor.dialogue_box.is_open() and guard < 100:
		guard += 1
		var options: Array = _floor.dialogue_box.choice_texts()
		if options.size() > 0:
			_floor.dialogue_box.choose(options.size() - 1)
		else:
			_floor.dialogue_box.advance()
		await frames(1)

	var cs := _floor.cutscene_player
	var cs_hint: PromptRow = cs.find_child("Hint", true, false) if cs else null
	check(cs_hint != null and cs_hint.actions() == ["pause"] and cs_hint.text == "Escape  skip", "cutscenes: the skip prompt (%s)" % (cs_hint.text if cs_hint else "none"))

	_floor.character_menu.open()
	await frames(2)
	var keys := _floor.character_menu.find_child("Keys", true, false) as PromptRow
	check(keys != null and keys.actions() == ["menu_tab_prev", "menu_tab_next", "character_menu", "ui_cancel"],
			"the character menu: tab and close icons")
	await shot("p05_character_menu")
	_floor.character_menu.close()
	await frames(2)

	var shop := _floor.shop_menu
	var leave := shop.find_child("LeaveHint", true, false) as PromptRow
	check(leave != null and leave.actions() == ["ui_cancel"] and (shop.find_child("LeaveButton", true, false) as Button).text == "Leave",
			"the shop: Leave, with the cancel icon beside it")


# --- The Memorial --------------------------------------------------------------------------

func _die() -> void:
	_p.health.damage(_p.health.current + 10.0)
	await frames(3)


func _memorial_tests() -> void:
	print("== The Memorial")
	check(SaveManager.memorial().is_empty(), "empty at first")
	# An ordinary climber falls: no name on the Memorial.
	await _die()
	check(SaveManager.memorial().is_empty(), "an ordinary death isn't recorded")
	await until(func() -> bool: return _floor.death_screen.has_choices(), 10.0)
	_floor.death_screen.choose("here")
	await until(func() -> bool: return not _p.is_dead(), 6.0)

	# A hardcore climber falls in the Hollow Woods.
	GameState.hardcore = true
	GameState.character_name = "Aldren"
	while GameState.character.level < 4:
		GameState.character.add_xp(400)
	GameState.stats["kills"] = 17
	SaveManager.current_slot = 0
	check(SaveManager.save_game("manual") and SaveManager.has_save(0), "a hardcore climber saves to slot 1")
	_p.last_hit_by = "a Hollow Sentinel"
	await _die()
	var m := SaveManager.memorial()
	check(m.size() == 1 and m[0].name == "Aldren", "their name goes on the Memorial")
	check(m[0].level == GameState.character.level and m[0].floor == 1 and m[0].kills == 17, "with level %d, Floor 1 and 17 foes" % int(m[0].get("level", 0)))
	check(m[0].cause == "a Hollow Sentinel" and String(m[0].floor_name) != "" and float(m[0].time) > 1.0e9, "what felled them, the floor's name and the date")
	check(not SaveManager.has_save(0), "and their save is erased, as before")
	check(_floor.death_screen._cost.text.contains("Memorial"), "the death screen says the name is carved on the Memorial")
	if _shots != "":
		await wait(2.2)
	await shot("p06_hardcore_death")
	var line := SaveManager.memorial_line(m[0])
	check(line.begins_with("Aldren  ·  Level") and line.contains("Felled by a Hollow Sentinel") and line.contains("17 foes"), "its line: %s" % line.replace("\n", " / "))

	# A second one: newest first.
	GameState.character_name = "Brisa"
	_p.last_hit_by = ""
	SaveManager.record_fallen("")
	m = SaveManager.memorial()
	check(m.size() == 2 and m[0].name == "Brisa" and m[1].name == "Aldren", "the newest name comes first")
	check(SaveManager.memorial_line(m[0]).contains("Lost to the Spire"), "a death with no killer reads \"Lost to the Spire\"")

	# Damaged entries and files.
	var text := FileAccess.get_file_as_string(SaveManager.memorial_path())
	var arr: Array = JSON.parse_string(text)
	arr.append(42)
	arr.append({"level": 3})
	arr.append({"name": "Corin", "level": "nine", "cause": 7})
	var f := FileAccess.open(SaveManager.memorial_path(), FileAccess.WRITE)
	f.store_string(JSON.stringify(arr))
	f.close()
	m = SaveManager.memorial()
	check(m.size() == 3 and m[2].name == "Corin" and m[2].level == 0 and m[2].cause == "", "bad entries are skipped or cleaned (%d kept)" % m.size())
	f = FileAccess.open(SaveManager.memorial_path(), FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	check(SaveManager.memorial().is_empty(), "a damaged file reads as empty, without an error")
	for i in SaveManager.MEMORIAL_MAX + 5:
		GameState.character_name = "Climber %d" % i
		SaveManager.record_fallen("")
	m = SaveManager.memorial()
	check(m.size() == SaveManager.MEMORIAL_MAX and m[0].name == "Climber %d" % (SaveManager.MEMORIAL_MAX + 4),
			"it keeps the newest %d names" % SaveManager.MEMORIAL_MAX)
	# Leave two real names for the title screen.
	DirAccess.remove_absolute(SaveManager.memorial_path())
	GameState.character_name = "Aldren"
	SaveManager.record_fallen("a Hollow Sentinel")
	GameState.character_name = "Brisa"
	SaveManager.record_fallen("Varkhal")
	GameState.hardcore = false
	await until(func() -> bool: return _floor.death_screen.has_choices(), 10.0)
	_floor.death_screen.choose("title")
	await until_loaded()


func _title_tests() -> void:
	print("== The title screen")
	var menu := get_tree().current_scene
	check(menu != null and menu.name == "MainMenu", "back at the title")
	await wait(0.3)
	check(menu.memorial_button.visible and menu.memorial_button.get_index() < menu.settings_button.get_index(),
			"a Memorial button, before Settings")
	menu.memorial_button.pressed.emit()
	await frames(2)
	check(menu.memorial_panel.visible and not menu.main_buttons.visible, "it opens the Memorial")
	var rows: Array = menu.memorial_list.get_children()
	check(rows.size() == 2 and (rows[0] as Label).text.begins_with("Brisa") and (rows[1] as Label).text.begins_with("Aldren"),
			"listing both names, newest first")
	check((rows[0] as Label).text.contains("Felled by Varkhal"), "with what felled them")
	await shot("p07_memorial")
	menu._show_main()
	await frames(2)
	check(not menu.memorial_panel.visible and menu.main_buttons.visible, "Back returns to the title")
	DirAccess.remove_absolute(SaveManager.memorial_path())
	menu._refresh_saves()
	check(not menu.memorial_button.visible, "with no names the button is hidden")
