## Milestone 8 test: polish, audio and expansion.
##   - audio: buses and volume settings, every sound / music / ambience file, music following the
##     scene, zone and boss fights, footsteps, combat and UI sounds
##   - effects: sparks and dust spawn and clean themselves up
##   - day / night and weather on outdoor floors (not in dungeons), saved with the game, the clock
##   - device-aware prompts (keyboard, Xbox, PlayStation names) on the HUD
##   - Floor 2, the Ironvein Highlands: terrain, camp, zones, NPCs, enemies, lore, the sealed
##     Second Gate, its three quests and its arrival story event
##   - Waystone travel between unlocked floors
## Run:   godot --headless --path . res://tests/expansion_test.tscn
##        godot --path . res://tests/expansion_test.tscn -- --shots=/tmp/x   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const FLOOR_2 := "res://scenes/world/floors/floor_002/floor_002.tscn"
const CRYPT := "res://scenes/world/dungeon/crypt.tscn"
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}
const SOUNDS := ["step_grass", "step_stone", "swing_light", "swing_heavy", "hit", "hit_crit", "block", "parry",
		"guard_break", "dodge", "player_hurt", "player_death", "bones", "level_up", "pickup_item", "pickup_gold",
		"quest_start", "quest_done", "ui_click", "ui_hover", "waystone_rest", "gate", "chest_open", "lever",
		"boss_roar", "slam", "aoe_warn", "enemy_rise", "lore", "land", "drink", "skill"]
const MUSIC := ["title", "dawnhollow", "wilds", "dungeon", "boss", "highlands"]
const AMBIENCE := ["wind", "meadow", "dungeon", "rain", "highlands"]

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _notices: Array[String] = []


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes have their own test (story_test)
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	get_tree().current_scene = null        # survive SceneLoader's scene swaps
	EventBus.notice.connect(func(t, _k): _notices.append(t))
	GameState.start_new_game("Wayfarer", START, false)
	_file_tests()
	await _audio_tests()
	await _atmosphere_tests()
	await _hint_tests()
	await _floor2_tests()
	await _quest_tests()
	await _travel_tests()
	GameState.in_game = false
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


func until_loaded(timeout := 30.0) -> void:
	var t := 0.0
	await get_tree().process_frame
	while SceneLoader.is_loading() and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
	await wait(0.8)
	_floor = get_tree().current_scene as FloorBase
	_p = _floor.player if _floor else null


func goto(path: String, arrival := "") -> void:
	GameState.pending_arrival = arrival
	SceneLoader.change_scene(path, null)
	await until_loaded()


func place(pos: Vector3) -> void:
	_p.teleport_to(Transform3D(Basis(), pos + Vector3.UP * 0.5))
	await frames(40)


func ground(x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 200, z), Vector3(x, -100, z), 1)
	var hit := _floor.get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if not hit.is_empty() else -999.0


func heard(sound: String) -> bool:
	return AudioManager.recent.has(sound)


# --- Files ---------------------------------------------------------------------------------

func _file_tests() -> void:
	print("== Audio files")
	var missing: Array[String] = []
	for s in SOUNDS:
		if not AudioManager.has_sound(s):
			missing.append(s)
	check(missing.is_empty(), "all %d sound effects exist %s" % [SOUNDS.size(), missing])
	check(AudioManager._variants["step_grass"].size() == 3 and AudioManager._variants["hit"].size() == 2, "footsteps and hits have variants")
	var bad: Array[String] = []
	for m in MUSIC:
		if not (load("res://assets/audio/music/%s.ogg" % m) is AudioStreamOggVorbis):
			bad.append(m)
	for a in AMBIENCE:
		if not (load("res://assets/audio/ambience/%s.ogg" % a) is AudioStreamOggVorbis):
			bad.append(a)
	check(bad.is_empty(), "all %d music tracks and %d ambience loops load %s" % [MUSIC.size(), AMBIENCE.size(), bad])
	var long_enough := true
	for m in MUSIC:
		long_enough = long_enough and (load("res://assets/audio/music/%s.ogg" % m) as AudioStream).get_length() > 20.0
	check(long_enough, "every music loop is longer than 20 s")

	print("== Buses and volume")
	for bus in ["Music", "SFX", "Ambience", "UI"]:
		check(AudioServer.get_bus_index(bus) > 0, "the %s bus exists" % bus)
	var old := Settings.music_volume
	Settings.music_volume = 0.5
	AudioManager.apply_volumes()
	var db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))
	check(absf(db - linear_to_db(0.5)) < 0.01, "music volume 50%% = %.1f dB" % db)
	Settings.music_volume = 0.0
	AudioManager.apply_volumes()
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "0% mutes the bus")
	Settings.music_volume = old
	AudioManager.apply_volumes()


# --- Audio in play -------------------------------------------------------------------------

func _audio_tests() -> void:
	print("== Music and ambience follow the world")
	await goto(FLOOR_1)
	check(_floor != null and _floor.floor_data.floor_number == 1, "Floor 1 loads")
	check(AudioManager.music_track == "dawnhollow", "Dawnhollow plays its town theme (%s)" % AudioManager.music_track)
	check(AudioManager.ambience_track == "meadow", "with the meadow ambience")
	check(_p.footstep_surface == "grass", "footsteps on Floor 1 are grass")
	await place(Vector3(3, ground(3, -62), -62))
	check(_floor.current_zone and not _floor.current_zone.is_safe_zone, "out on the north road")
	check(AudioManager.music_track == "wilds", "the wilds theme takes over (%s)" % AudioManager.music_track)
	var dummy := Node3D.new()
	_floor.add_child(dummy)
	EventBus.boss_engaged.emit(dummy)
	check(AudioManager.music_track == "boss" and heard("boss_roar"), "a boss fight switches to the boss theme with a roar")
	EventBus.boss_reset.emit(dummy)
	check(AudioManager.music_track == "wilds", "and back when it resets")
	dummy.queue_free()

	print("== Sounds and effects")
	await place(_floor.spawn_waystone.spawn_point.global_position + Vector3(6, 0, 6))
	AudioManager.recent.clear()
	Input.action_press("move_forward")
	await wait(1.5)
	Input.action_release("move_forward")
	check(heard("step_grass"), "walking makes footsteps")
	AudioManager.recent.clear()
	var info := DamageInfo.new()
	info.amount = 1.0
	info.result = DamageInfo.Result.HIT
	info.position = _p.global_position + Vector3.UP
	var live := Effects.live
	EventBus.damage_dealt.emit(_p, info)
	check(heard("hit") and heard("player_hurt"), "a hit on the player sounds")
	check(Effects.live > live, "and throws sparks (%d effects live)" % Effects.live)
	info.result = DamageInfo.Result.BLOCKED
	EventBus.damage_dealt.emit(_p, info)
	check(heard("block"), "a block clangs")
	await wait(1.5)
	check(Effects.live == live, "the sparks clean themselves up")
	await shot("x01_floor1_day")
	var b := Button.new()
	_floor.hud.add_child(b)
	AudioManager.recent.clear()
	b.pressed.emit()
	check(heard("ui_click"), "every button clicks")
	b.queue_free()
	AudioManager.recent.clear()
	EventBus.player_leveled_up.emit(2)
	check(heard("level_up"), "levelling up chimes")


# --- Day / night and weather ---------------------------------------------------------------

func _atmosphere_tests() -> void:
	print("== Day and night")
	var atm := _floor.atmosphere
	check(atm != null, "Floor 1 has an atmosphere")
	var authored := (load(FLOOR_1) as PackedScene)
	var env_scene: Environment = (_floor.get_node("WorldEnvironment") as WorldEnvironment).environment
	atm.set_time(12.0)
	var noon_energy := atm.sun.light_energy
	check(atm.daylight > 0.99 and noon_energy > 1.0, "noon is full daylight (sun %.2f)" % noon_energy)
	await shot("x02_noon")
	atm.set_weather("clear", true)
	atm.set_time(17.5)
	check(atm.daylight > 0.1 and atm.daylight < 0.99 and atm.sun.light_color.b < atm.sun.light_color.r * 0.8, "dusk is golden")
	await shot("x03_dusk")
	atm.set_time(0.5)
	await wait(0.1)
	check(atm.daylight < 0.01 and atm.sun.light_energy < 0.5, "midnight is dark (light %.2f)" % atm.sun.light_energy)
	check(atm.sun.light_color.b > atm.sun.light_color.r, "and the light turns to cool moonlight")
	check(atm.sky_mat.sky_top_color.v < 0.2, "the sky goes dark")
	check(_floor.hud.clock.visible and _floor.hud.clock.text.begins_with("☾ 00:3"), "the HUD clock: %s" % _floor.hud.clock.text)
	await shot("x04_night")
	check(env_scene == atm.env, "the floor uses its own copy of the environment")
	var fresh := authored.instantiate()
	var fresh_env := (fresh.get_node("WorldEnvironment") as WorldEnvironment).environment
	check(fresh_env.ambient_light_energy > 0.8, "so the scene's own midday look is untouched")
	fresh.free()
	var t0 := GameState.time_of_day
	atm.seconds_per_hour = 0.5
	await wait(1.0)
	check(GameState.time_of_day > t0 + 1.0, "time passes (%.2f → %.2f)" % [t0, GameState.time_of_day])
	atm.seconds_per_hour = 60.0

	print("== Weather")
	atm.set_time(13.0)
	var clear_fog := atm.env.fog_density
	atm.set_weather("rain", true)
	await frames(2)
	check(atm.rain.emitting and AudioManager.weather_track == "rain", "rain falls and patters")
	check(atm.env.fog_density > clear_fog * 2.0 and atm.sun.light_energy < noon_energy * 0.7, "the light dims and the fog thickens")
	await wait(0.1)
	check(_floor.hud.clock.text.ends_with("Rain"), "the clock says Rain")
	await wait(1.2)  # let the first drops fall past the camera
	await shot("x05_rain")
	atm.set_weather("mist", true)
	check(not atm.rain.emitting and atm.env.fog_density > clear_fog * 4.0, "mist: no rain, thick fog")
	atm.set_weather("cloudy")
	check(_notices[-1] == "Clouds gather overhead.", "a weather change is announced")
	await wait(0.3)
	atm.set_weather("clear", true)
	check(AudioManager.weather_track == "" and absf(atm.env.fog_density - clear_fog) < 0.0001, "clear skies again")
	var d := GameState.to_save_dict()
	check(is_equal_approx(float(d["time_of_day"]), GameState.time_of_day) and d["weather"] == "clear", "time and weather are saved")
	GameState.load_save_dict({"time_of_day": 30.5, "weather": "blizzard"})
	check(is_equal_approx(GameState.time_of_day, 6.5) and GameState.weather == "clear", "bad saved values are cleaned up")
	GameState.start_new_game("Wayfarer", START, false)
	await goto(CRYPT, "crypt_entrance")
	check(_floor.atmosphere == null and not _floor.hud.clock.visible, "the crypt has no sky and no clock")
	check(AudioManager.music_track == "dungeon" and AudioManager.ambience_track == "dungeon" and _p.footstep_surface == "stone",
			"the crypt plays dungeon music and ambience, with stone footsteps")


# --- Input hints ---------------------------------------------------------------------------

func _hint_tests() -> void:
	print("== Device-aware prompts")
	_p.input_enabled = false               # the fake presses below must not use the crypt stair
	InputHints.set_device("keyboard")
	check(InputHints.label("interact") == "E", "keyboard: interact is E")
	check(InputHints.label("attack_light") == "Left click", "keyboard: light attack is Left click")
	InputHints.set_device("playstation")
	check(InputHints.label("interact") == "Cross" and InputHints.label("dodge") == "Circle", "PlayStation: Cross / Circle")
	check(InputHints.label("attack_heavy") == "R2", "PlayStation: heavy attack is R2")
	InputHints.set_device("xbox")
	check(InputHints.label("interact") == "A" and InputHints.label("block") == "LB", "Xbox: A / LB")
	check(InputHints.family("DualSense Wireless Controller") == "playstation" and InputHints.family("Xbox Series X Controller") == "xbox"
			and InputHints.family("Nintendo Switch Pro Controller") == "nintendo", "controller names map to families")
	var ev := InputEventKey.new()
	ev.keycode = KEY_W
	ev.physical_keycode = KEY_W
	ev.pressed = true
	Input.parse_input_event(ev)
	await frames(2)
	ev.pressed = false
	Input.parse_input_event(ev)
	check(InputHints.device == "keyboard", "pressing a key switches back to keyboard")
	# Record every switch: in a window a real mouse twitch may switch back to keyboard right away.
	_devices_seen.clear()
	InputHints.device_changed.connect(_on_device_seen)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	Input.parse_input_event(pad)
	await frames(2)
	pad.pressed = false
	Input.parse_input_event(pad)
	InputHints.device_changed.disconnect(_on_device_seen)
	var went_pad := false
	for d: String in _devices_seen:
		went_pad = went_pad or d != "keyboard"
	check(went_pad, "pressing a controller button switches to the pad (%s)" % [_devices_seen])
	InputHints.set_device("keyboard")
	await frames(2)
	_p.input_enabled = true
	check(not SceneLoader.is_loading() and _floor.scene_key() == "crypt", "still in the crypt")


# --- Floor 2 -------------------------------------------------------------------------------

func _floor2_tests() -> void:
	print("== The Ironvein Highlands")
	var data := GameState.floor_data(2)
	check(data != null and data.display_name == "Ironvein Highlands" and data.outdoors, "Floor 2 has data")
	GameState.highest_floor_unlocked = 2
	check(GameState.enter_floor(2), "enter Floor 2")
	await until_loaded()
	check(_floor != null and _floor.scene_key() == "floor_002", "Floor 2 loads")
	check(GameState.current_floor == 2, "current floor is 2")
	check(_p.is_on_floor() and _p.global_position.distance_to(_floor.spawn_waystone.spawn_point.global_position) < 2.0,
			"the player stands at the Ironvein Waystone")
	check(_floor.current_zone and _floor.current_zone.zone_name == "Ironvein Camp" and _floor.current_zone.is_safe_zone,
			"the camp is a safe zone")
	check(AudioManager.music_track == "highlands" and AudioManager.ambience_track == "highlands" and _p.footstep_surface == "stone",
			"highland music, wind and stone footsteps")
	check(_floor.atmosphere != null, "the highlands have day, night and weather")
	var camp := ground(0, 42)
	var ridge := ground(0, -135)
	var quarry := ground(105, -30)
	check(absf(camp - 20.0) < 1.5 and absf(ridge - 46.0) < 1.5 and absf(quarry - 8.0) < 1.5,
			"terrain: camp %.1f, ridge %.1f, quarry %.1f" % [camp, ridge, quarry])
	# Walk the road from the camp (z 42) up to the ridge top (z -134) in 4 m steps: no step may
	# rise more than 3 m (a slope the character body can climb).
	var climb := true
	var last := camp
	var worst := ""
	for k in range(1, 45):
		var z := 42.0 - k * 4.0
		var h := ground(lerpf(1, 3, minf(k / 40.0, 1.0)), z)
		if absf(h - last) >= 3.0:
			climb = false
			worst += " z%d:%.1f->%.1f" % [int(z), last, h]
		last = h
	check(climb, "the road from the camp to the ridge is a walkable climb%s" % worst)
	await shot("x06_floor2_camp")
	var npcs := {}
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Npc:
			npcs[(n as Npc).npc_id] = n
	check(npcs.has("pell") and npcs.has("hadda"), "Pell and Hadda are in camp")
	check(npcs.has("hadda") and (npcs["hadda"] as Npc).merchant != null, "Hadda keeps a shop")
	await wait(1.0)
	var kinds := {}
	for e in get_tree().get_nodes_in_group("enemy"):
		kinds[(e as Enemy).data.id] = e
	check(kinds.has("rustbone_thrall") and kinds.has("ironbound_sentinel") and kinds.size() == 2, "Rustbone Thralls and Ironbound Sentinels roam: %s" % [kinds.keys()])
	if kinds.has("ironbound_sentinel"):
		var s := kinds["ironbound_sentinel"] as Enemy
		check(s.data.level == 8 and s.model.tint != Color(1, 1, 1), "Ironbound Sentinels are level 8 and iron-tinted")
	var lore := 0
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is LoreStone:
			lore += 1
	check(lore == 3, "three lore stones (%d)" % lore)
	var gate := _floor.find_child("SecondGate", true, false) as SceneDoor
	check(gate != null and gate.is_sealed() and gate.prompt_text() == "Examine The Second Gate", "the Second Gate is sealed")
	GameState.highest_floor_unlocked = 2
	var ev := StoryDirector.get_event("floor2_arrival")
	check(ev != null and StoryDirector.is_eligible(ev), "the arrival story event is ready on Floor 2")
	check(ev.cutscene.errors().is_empty(), "and its cutscene script is valid")


func _quest_tests() -> void:
	print("== Floor 2 quests")
	var q := GameState.quests
	var sheet := GameState.character
	while sheet.level < 7:
		sheet.add_xp(400)
	check(q.status("highland_welcome") == QuestLog.Status.LOCKED, "Air Like Iron needs The First Gate first")
	q.entries["the_first_gate"] = {"state": "done", "progress": [1, 1, 1]}
	check(q.start("highland_welcome") == "", "Pell gives Air Like Iron")
	EventBus.npc_talked.emit("hadda")
	check(q.objective_done("highland_welcome", 0), "meeting Hadda counts")
	await place(Vector3(100, ground(100, -32), -32))
	check(_floor.current_zone.zone_name == "Rustfall Quarry", "the quarry is a zone")
	check(q.status("highland_welcome") == QuestLog.Status.READY, "seeing the quarry finishes it")
	await shot("x07_quarry")
	check(q.complete("highland_welcome") == "" and sheet.count_of("greater_healing_draught") >= 2, "hand-in pays out draughts")
	check(q.start("rustfall_quarry") == "", "Hadda gives Rust in the Quarry")
	for i in 6:
		q.on_kill("rustbone_thrall")
	for i in 2:
		q.on_kill("ironbound_sentinel")
	sheet.add_item(ItemInstance.create(ItemDB.get_item("iron_ore"), 4))
	check(q.status("rustfall_quarry") == QuestLog.Status.READY, "six Thralls, two Sentinels and four ore")
	check(q.complete("rustfall_quarry") == "" and sheet.count_of("ironvein_longsword") == 1, "the reward is an Ironvein Longsword")
	check(sheet.count_of("iron_ore") == 0, "the ore is handed over")
	check(q.start("second_gate") == "", "Pell gives The Second Gate")
	await place(Vector3(0, ground(0, -132), -132))
	check(q.objective_done("second_gate", 0), "reaching the Cinder Ridge counts")
	var gate := _floor.find_child("SecondGate", true, false) as SceneDoor
	_notices.clear()
	gate.interact(_p)
	var described := false
	for n in _notices:
		described = described or n.contains("seal is cold")
	check(described, "examining the gate describes the seal")
	check(q.status("second_gate") == QuestLog.Status.READY and q.complete("second_gate") == "", "the quest completes")
	check(sheet.count_of("ironheart_charm") == 1, "with an Ironheart Charm")
	await shot("x08_second_gate")


# --- Waystone travel -----------------------------------------------------------------------

func _travel_tests() -> void:
	print("== Waystone travel")
	await place(_floor.spawn_waystone.spawn_point.global_position)
	var rest := _floor.spawn_waystone.get_node("Rest") as WaystoneRest
	check(rest.prompt_text() == "Use Ironvein Waystone", "with two floors open the Waystone says \"%s\"" % rest.prompt_text())
	rest.interact(_p)
	var menu := _floor.waystone_menu
	check(menu.is_open() and menu.destinations == [1, 2], "its menu lists Floors 1 and 2")
	check((menu.find_child("Floor2", true, false) as Button).disabled, "Floor 2 (here) can't be chosen")
	check(not _p.input_enabled, "the player stands still while it is open")
	await shot("x09_waystone_menu")
	check(not menu.travel(3), "unopened floors can't be reached")
	_p.health.damage(30.0)
	(menu.find_child("Rest", true, false) as Button).pressed.emit()
	check(not menu.is_open() and _p.input_enabled and _p.health.current == _p.health.max_health, "Rest and save heals and closes the menu")
	rest.interact(_p)
	check(menu.travel(1), "travel to Floor 1")
	await until_loaded()
	check(_floor.scene_key() == "floor_001" and GameState.current_floor == 1, "the Waystone carries the player down to Floor 1")
	check(_p.global_position.distance_to(_floor.spawn_waystone.spawn_point.global_position) < 2.0, "arriving at the Dawnhollow Waystone")
	(_floor.spawn_waystone.get_node("Rest") as WaystoneRest).interact(_p)
	check(_floor.waystone_menu.travel(2), "and back up")
	await until_loaded()
	check(_floor.scene_key() == "floor_002", "on Floor 2 again")
	GameState.highest_floor_unlocked = 1
	_notices.clear()
	(_floor.spawn_waystone.get_node("Rest") as WaystoneRest).interact(_p)
	check(not _floor.waystone_menu.is_open() and _notices.size() > 0 and _notices[-1].begins_with("You rest"),
			"with one floor open the Waystone just rests")


var _devices_seen: Array[String] = []


func _on_device_seen(d: String) -> void:
	_devices_seen.append(d)
