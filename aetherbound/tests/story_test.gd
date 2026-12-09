## Milestone 6 story test: story events and the director, the cutscene player (camera shots,
## subtitles, titles, skipping, flags, blocking the HUD, menus and damage), the conversation
## camera, lore stones and the journal's Lore list.
## Run:   godot --headless --path . res://tests/story_test.tscn
##        godot --path . res://tests/story_test.tscn -- --shots=/tmp/x   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const CRYPT := "res://scenes/world/dungeon/crypt.tscn"
const HALL := "res://scenes/world/dungeon/keep_hall.tscn"
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}

## Scenes of Floor 1 (later floors add their own story events and lore).
const FLOOR_1_SCENES := ["floor_001", "crypt", "keep_hall"]

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _started: Array[String] = []
var _finished: Array = []           # [id, skipped]
var _notices: Array[String] = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	StoryDirector.enabled = true
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	EventBus.cutscene_started.connect(func(id): _started.append(id))
	EventBus.cutscene_finished.connect(func(id, sk): _finished.append([id, sk]))
	EventBus.notice.connect(func(t, _k): _notices.append(t))
	_data_tests()
	await _intro_tests()
	await _camera_and_lore_tests()
	await _event_tests()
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


func send(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	await get_tree().process_frame


func load_scene(path: String, arrival := "") -> void:
	if _floor:
		_floor.queue_free()
		await frames(2)
	GameState.pending_arrival = arrival
	_floor = (load(path) as PackedScene).instantiate()
	_floor.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_floor)
	_p = _floor.player


func cutscenes() -> CutscenePlayer:
	return _floor.cutscene_player


## Wait (up to `limit` seconds) for a cutscene to start.
func await_start(id: String, limit := 4.0) -> bool:
	var t := 0.0
	while t < limit:
		if _started.has(id):
			return true
		await wait(0.1)
		t += 0.1
	return _started.has(id)


func await_finish(id: String, limit := 40.0) -> bool:
	var t := 0.0
	while t < limit:
		for f in _finished:
			if f[0] == id:
				return true
		await wait(0.1)
		t += 0.1
	return false


func npc(id: String) -> Npc:
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Npc and (n as Npc).npc_id == id:
			return n
	return null


# --- Data ----------------------------------------------------------------------------------

func _data_tests() -> void:
	print("== Story data")
	var f1_events := StoryDirector.events.filter(func(e: StoryEvent) -> bool: return e.scene_key in FLOOR_1_SCENES)
	check(f1_events.size() == 5, "Floor 1 has its five story events (%d of %d in all)" % [f1_events.size(), StoryDirector.events.size()])
	var clean := true
	for e in StoryDirector.events:
		clean = clean and e.cutscene != null and e.cutscene.errors().is_empty()
		if e.cutscene and not e.cutscene.errors().is_empty():
			print("        %s: %s" % [e.id, e.cutscene.errors()])
	check(clean, "every event has a valid cutscene")
	check(StoryDirector.events[0].id == "intro", "events are ordered by priority (intro first)")
	var f1_lore := StoryDirector.all_lore().filter(func(e: LoreEntry) -> bool: return e.floor_number == 1)
	check(f1_lore.size() == 6, "Floor 1 has its six lore entries (%d of %d in all)" % [f1_lore.size(), StoryDirector.lore.size()])
	var titles_ok := true
	for e in StoryDirector.all_lore():
		titles_ok = titles_ok and e.title.length() < 30 and not ":" in e.title and e.paragraphs().size() >= 2
	check(titles_ok, "lore titles are short and every entry has paragraphs")
	var bad := Cutscene.new()
	bad.lines = "shot 1,2,3 look 0,0,0\nzoom 4\nwait soon"
	check(bad.errors().size() == 3, "a broken script reports its errors (%d)" % bad.errors().size())


# --- The opening -----------------------------------------------------------------------------

func _intro_tests() -> void:
	print("== The opening cutscene")
	GameState.start_new_game("Tester", START)
	_started.clear()
	await load_scene(FLOOR_1)
	check(await await_start("intro"), "a new game opens with the intro")
	var cp := cutscenes()
	await wait(1.0)
	check(cp.is_playing() and cp._cam.current, "the cutscene camera takes over")
	check(_p.cinematic and not _p.input_enabled, "the player is held still")
	check(not _floor.hud.visible, "the HUD hides")
	check(cp._top.visible and cp._root.visible, "letterbox bars show")
	var info := DamageInfo.new()
	info.amount = 30.0
	_p.take_hit(info)
	check(info.result == DamageInfo.Result.IMMUNE, "nothing can hurt the player during it")
	var start_pos := cp._cam.global_position
	await wait(2.5)
	check(cp._cam.global_position.distance_to(start_pos) > 3.0, "the camera flies over Dawnhollow")
	check(cp._title.text == "THE LAST ASCENT" and cp._title.modulate.a > 0.1, "the title card shows")
	check(cp._line.text != "", "subtitles show (\"%s\")" % cp._line.text.left(40))
	await shot("s01_intro")
	await send("character_menu")
	check(not _floor.character_menu.is_open(), "the character menu can't open during it")
	_finished.clear()
	await send("pause")
	await wait(0.3)
	check(_finished.size() == 1 and _finished[0][0] == "intro" and _finished[0][1], "Esc / Circle skips it")
	check(not get_tree().paused and not _floor.pause_menu.is_open(), "skipping doesn't open the pause menu")
	check(_p.camera_rig.camera().current and _floor.hud.visible and not _p.cinematic, "the game camera and HUD return")
	await wait(0.3)
	check(_p.input_enabled, "control returns")
	check(GameState.has_flag("story:intro"), "the intro is marked as seen")
	_started.clear()
	await load_scene(FLOOR_1)
	await wait(1.5)
	check(not _started.has("intro"), "it doesn't play again")

	print("== Skipping still applies flags")
	var c := Cutscene.new()
	c.id = "test_flags"
	c.lines = "say A line long enough to be skipped before it ends.\nflag test_after_skip\nwait 5"
	cutscenes().play(c)
	await wait(0.2)
	cutscenes().skip()
	await wait(0.3)                     # real time: the player runs on process frames
	check(not cutscenes().is_playing() and GameState.has_flag("test_after_skip"), "flags after the skip point are still set")
	var pt := cutscenes().point("1,2,3")
	check(pt.is_equal_approx(_floor.global_position + Vector3(1, 2, 3)), "plain points are scene coordinates")
	var wp := cutscenes().point("@Dawnhollow/Waystone+0,1,0")
	check(wp.is_equal_approx(_floor.get_node("Dawnhollow/Waystone").global_position + Vector3.UP), "@Node+offset points follow nodes")
	check(cutscenes().point("@player").is_equal_approx(_p.global_position), "@player is the player")

	print("== Reading ahead")
	c = Cutscene.new()
	c.id = "test_read"
	c.lines = "say One: The first line, which would take a few seconds to read.\nsay Two: The second line, also slow."
	_finished.clear()
	cutscenes().play(c)
	await wait(0.3)
	check(cutscenes()._speaker.text == "One", "speaker names show above the line")
	await send("interact")
	await wait(0.2)
	check(cutscenes()._speaker.text == "Two", "interact moves on to the next line")
	await send("interact")
	await wait(0.3)
	check(_finished.size() == 1 and not _finished[0][1], "the scene ends normally (not skipped)")
	await wait(0.3)


# --- Conversation camera and lore ------------------------------------------------------------

func _camera_and_lore_tests() -> void:
	print("== Conversation camera")
	var maren := npc("maren")
	var rig := _p.camera_rig
	var dist_before := rig.distance
	_p.teleport_to(Transform3D(Basis(), maren.global_position + maren.global_transform.basis.z * 1.8 + Vector3.UP * 0.2))
	await frames(5)
	maren.talk(_p)
	await wait(0.8)
	var to_npc := (maren.global_position + Vector3.UP * 1.6 - rig.camera().global_position).normalized()
	var fwd := -rig.camera().global_transform.basis.z
	check(rig.talk_point != Vector3.INF and fwd.dot(to_npc) > 0.9, "talking frames the NPC (%.2f)" % fwd.dot(to_npc))
	check(rig.distance < dist_before or is_equal_approx(rig.distance, 3.0), "the camera moves in")
	await shot("s02_talk")
	_floor.dialogue_box.runner.stop()
	await frames(3)
	check(rig.talk_point == Vector3.INF and is_equal_approx(rig.distance, dist_before), "it lets go when the talk ends")
	await wait(0.3)

	print("== Lore stones")
	var stone := _floor.get_node("LoreStones/WaystoneLore") as LoreStone
	var terrain := _floor.get_node("Terrain") as IslandTerrain
	check(stone != null and stone.entry.id == "waystone", "an inscription stands by the Waystone")
	check(absf(stone.global_position.y - terrain.height_at(stone.global_position.x, stone.global_position.z)) < 0.1, "on the ground")
	check(_floor.get_node("LoreStones").get_child_count() == 4, "Floor 1 has four inscriptions")
	var front := stone.global_transform.basis.z
	_p.teleport_to(Transform3D(Basis(Vector3.UP, atan2(front.x, front.z)), stone.global_position + front * 1.5 + Vector3.UP * 0.2))
	_p.facing = -front
	await frames(6)
	check(_p.focus_interactable == stone and stone.prompt_text() == "Read The Waystone", "the prompt says Read")
	_notices.clear()
	_p.focus_interactable.interact(_p)
	await frames(3)
	var box := _floor.dialogue_box
	check(box.is_open() and box.current_speaker() == "The Waystone", "reading shows the inscription")
	check(stone.is_read() and _notices.has("Lore recorded in your journal: The Waystone"), "and records it in the journal")
	await shot("s03_lore")
	var pages := 0
	while box.is_open() and pages < 20:
		box.advance()
		await frames(2)
		box.advance()
		await frames(2)
		pages += 1
	check(not box.is_open() and pages >= 3, "its paragraphs page through (%d)" % pages)
	_notices.clear()
	await wait(0.3)
	stone.read()
	await frames(2)
	check(_notices.is_empty(), "reading it again isn't announced again")
	box.runner.stop()
	await wait(0.3)
	var menu := _floor.character_menu
	menu.open()
	menu.set_tab(1)
	await frames(2)
	var lore_buttons := []
	var note := ""
	for c in menu._lore_list.get_children():
		if c is Button:
			lore_buttons.append((c as Button).text)
		elif c is Label:
			note = (c as Label).text
	check(lore_buttons == ["The Waystone"], "the journal lists it under Lore (%s)" % str(lore_buttons))
	check("5 inscriptions still unread" in note, "and counts the rest (%s)" % note)
	menu._select_lore("waystone")
	await frames(1)
	check(menu._quest_title.text == "The Waystone" and "STAIR IS LONG" in menu._quest_body.text, "selecting it shows the text")
	await shot("s04_journal_lore")
	menu.close()
	await frames(2)


# --- Event triggers ---------------------------------------------------------------------------

func _event_tests() -> void:
	print("== Events wait for conversations")
	_started.clear()
	var maren := npc("maren")
	maren.talk(_p)
	await frames(2)
	GameState.set_flag("keep_unsealed")
	await wait(1.5)
	check(not _started.has("keep_unsealed"), "a flag set mid-conversation waits")
	_floor.dialogue_box.runner.stop()
	check(await await_start("keep_unsealed", 3.0), "then the Keep's seal breaking plays")
	await wait(2.0)
	await shot("s05_keep_seal")
	cutscenes().skip()
	await frames(3)

	print("== The crypt")
	_started.clear()
	await load_scene(CRYPT, "crypt_entrance")
	check(await await_start("crypt_first"), "first time in the crypt: a look around")
	var b := _floor.get_node("Dungeon") as DungeonBuilder
	check(b.lore_stones.size() == 1 and b.lore_stones[0].entry.id == "crypt_seal", "the crypt has its inscription")
	_finished.clear()
	for i in 8:
		await wait(0.6)
		if not cutscenes().is_playing():
			break
		await send("interact")
	check(await await_finish("crypt_first", 15.0), "it plays through (reading ahead)")
	check(not _finished.is_empty() and not _finished[0][1], "without being skipped")

	print("== Varkhal's hall")
	_started.clear()
	await load_scene(HALL, "keep_entrance")
	check(await await_start("varkhal_wakes"), "entering the hall shows Varkhal")
	await wait(0.5)
	var boss := get_tree().get_first_node_in_group("boss") as Boss
	check(boss != null and cutscenes().point("@boss+0,2.6,0").is_equal_approx(boss.global_position + Vector3(0, 2.6, 0)),
			"@boss points at him")
	check(boss != null and not boss.engaged, "he stays dormant while it plays")
	await wait(5.5)
	await shot("s06_varkhal")
	cutscenes().skip()
	await frames(3)
	var hall_lore := (_floor.get_node("Dungeon") as DungeonBuilder).lore_stones
	check(hall_lore.size() == 1 and hall_lore[0].entry.id == "varkhal_oath", "Varkhal's Oath is carved in the hall")

	print("== After the gate")
	_started.clear()
	GameState.set_flag("boss:first_warden")
	await load_scene(FLOOR_1, "keep_exit")
	check(await await_start("first_gate_open", 4.0), "back outside after the win: the way up opens")
	var saw_title := false
	for i in 120:
		await wait(0.1)
		if cutscenes()._title.text == "FLOOR 2 UNLOCKED" and cutscenes()._title.modulate.a > 0.2:
			saw_title = true
			break
	check(saw_title, "FLOOR 2 UNLOCKED")
	await shot("s07_floor2")
	cutscenes().skip()
	await frames(3)
	var all_done := true
	for e in StoryDirector.events:
		if e.scene_key in FLOOR_1_SCENES:
			all_done = all_done and GameState.has_flag(e.done_flag())
	check(all_done, "every Floor 1 story event has played once")
