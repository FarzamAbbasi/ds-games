## Milestone 5 boss test: Varkhal, Warden of the First Gate, in the Hall of the First Gate.
## Covers the sealed Keep door, the dormant boss waking, the arena gate, the boss bar, telegraphed
## ground attacks (blocking doesn't help, dodging does), the three phases with summons, enrage,
## the fight resetting when the player leaves, and victory: flag, Floor 2 unlock, epic loot, the
## reward chest, the quest hand-in and the boss staying dead.
## Run:   godot --headless --path . res://tests/boss_test.tscn
##        godot --path . res://tests/boss_test.tscn -- --shots=/tmp/x   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const HALL := "res://scenes/world/dungeon/keep_hall.tscn"
const BOSS_DATA := preload("res://data/bosses/first_warden.tres")
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _events: Array[String] = []
var _notices: Array[String] = []


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes have their own test (story_test)
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	EventBus.boss_engaged.connect(func(_b): _events.append("engaged"))
	EventBus.boss_phase_changed.connect(func(_b, i): _events.append("phase%d" % i))
	EventBus.boss_enraged.connect(func(_b): _events.append("enraged"))
	EventBus.boss_reset.connect(func(_b): _events.append("reset"))
	EventBus.boss_defeated.connect(func(_b): _events.append("defeated"))
	EventBus.notice.connect(func(t, _k): _notices.append(t))
	_data_tests()
	await _door_tests()
	await _fight_tests()
	await _victory_tests()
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


func tap(action: String) -> void:
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)


func load_scene(path: String, arrival := "") -> void:
	if _floor:
		_floor.queue_free()
		await frames(2)
	GameState.pending_arrival = arrival
	_floor = (load(path) as PackedScene).instantiate()
	_floor.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_floor)
	_p = _floor.player
	await wait(1.0)


func boss() -> Boss:
	return get_tree().get_first_node_in_group("boss") as Boss


func builder() -> DungeonBuilder:
	return _floor.get_node("Dungeon") as DungeonBuilder


func aoes() -> Array:
	var out := []
	for c in get_tree().get_nodes_in_group("aoe"):
		if not (c as AoeTelegraph).exploded and not c.is_queued_for_deletion():
			out.append(c)
	return out


## Let any special attack in progress finish.
func settle(w: Boss) -> void:
	for i in 300:
		if w.special == "" and w.state != Enemy.State.ATTACK:
			return
		await frames(1)


func toughen() -> void:
	_p.health.set_max(100000.0)


func place(pos: Vector3, face := Vector3.FORWARD) -> void:
	_p.teleport_to(Transform3D(Basis(Vector3.UP, atan2(-face.x, -face.z)), pos + Vector3.UP * 0.2))
	_p.facing = face
	await frames(4)


# --- Data ----------------------------------------------------------------------------------

func _data_tests() -> void:
	print("== Boss data")
	var b := BOSS_DATA
	check(b is BossData and b.phases.size() == 3, "Varkhal has three phases")
	check(b.phase_for(1.0) == 0 and b.phase_for(0.61) == 0 and b.phase_for(0.59) == 1 and b.phase_for(0.29) == 2,
			"phases start at 60 % and 30 % health")
	check(b.unlocks_floor == 2 and b.defeat_flag == "boss:first_warden", "his defeat unlocks Floor 2")
	check(b.loot_table.minimum_rarity >= Rarity.Tier.EPIC, "his loot is epic or better")
	check(ItemDB.get_item("gatewardens_oath") != null and ItemDB.get_item("sigil_of_the_first_gate") != null,
			"his two unique items exist")
	var gate_q := ItemDB.get_quest("the_first_gate")
	check(gate_q != null and gate_q.prerequisite == "below_lumen" and gate_q.turn_in_npc == "maren",
			"The First Gate follows the crypt quest and is handed in to Maren")


# --- The Keep door -------------------------------------------------------------------------

func _door_tests() -> void:
	GameState.start_new_game("Tester", START)
	await load_scene(FLOOR_1)
	_floor.get_node("Enemies").queue_free()
	await frames(2)
	print("== Warden's Keep door")
	var door := _floor.get_node("WardensKeep/KeepDoor") as SceneDoor
	var terrain := _floor.get_node("Terrain") as IslandTerrain
	check(door != null and door.target_scene == HALL, "the Keep has a door to the Hall")
	check(absf(door.global_position.y - terrain.height_at(door.global_position.x, door.global_position.z)) < 0.1,
			"it stands on the ground")
	var to_door := door.global_position - door.arrival.global_position
	to_door.y = 0.0
	await place(door.arrival.global_position, to_door.normalized())
	_p.camera_rig.snap_to_target(atan2(-to_door.x, -to_door.z))
	await frames(2)
	check(_p.focus_interactable == door, "the door can be focused")
	check(door.is_sealed() and door.prompt_text().begins_with("Examine"), "sealed at first (%s)" % door.prompt_text())
	_notices.clear()
	await tap("interact")
	await frames(2)
	check(_notices.size() > 0 and "seal" in _notices[-1], "using it explains the seal")
	check(GameState.pending_arrival == "" and is_instance_valid(_floor), "and goes nowhere")
	await shot("b01_keep_door")
	GameState.set_flag("keep_unsealed")
	await frames(2)
	check(not door.is_sealed() and door.prompt_text() == "Enter Warden's Keep", "the crypt quest's flag unseals it")


# --- The fight -----------------------------------------------------------------------------

func _fight_tests() -> void:
	# Set up the quest so the kill counts: the crypt quest done, level 5.
	var sheet := GameState.character
	GameState.quests.entries["below_lumen"] = {"state": "done", "progress": [1, 1, 1, 1]}
	while sheet.level < 5:
		sheet.add_xp(300)
	check(GameState.quests.start("the_first_gate") == "", "The First Gate can be accepted at level %d" % sheet.level)

	print("== The Hall of the First Gate")
	await load_scene(HALL, "keep_entrance")
	toughen()
	var b := builder()
	var w: Boss = null
	for i in 300:                       # physics frames: the boss spawns on its spawner's first ones
		w = boss()
		if w and w.model.current_clip() != "":
			break
		await frames(1)
	check(b.entrance != null and _p.global_position.distance_to(b.entrance.arrival.global_position) < 1.5,
			"the player arrives inside the doors")
	check(GameState.quests.objective_done("the_first_gate", 0), "entering counts for the quest")
	check(w != null and w.data.id == "first_warden", "Varkhal is in the hall")
	check(w.model.current_clip() == BOSS_DATA.dormant_clip and not w.engaged, "he stands dormant (%s)" % w.model.current_clip())
	check(b.arena_gates.size() == 1 and b.arena_gates[0].is_open, "the arena gate is up")
	check(b.chests.size() == 1 and not b.chests[0].is_present(), "the reward chest is not there yet")
	check(not _floor.hud.boss_bar.visible, "no boss bar yet")
	await shot("b02_hall")

	print("== Waking")
	_events.clear()
	await place(w.global_position + Vector3(0, 0, -9), Vector3.BACK)
	await wait(0.8)
	check(w.engaged and _events.has("engaged"), "walking up wakes him")
	check(w.special == "awaken", "he rises (%s)" % w.special)
	var info := DamageInfo.new()
	info.amount = 50.0
	info.source = _p
	w.take_hit(info)
	check(info.result == DamageInfo.Result.IMMUNE and w.health.ratio() == 1.0, "he can't be hurt while rising")
	await frames(2)
	var bar := _floor.hud.boss_bar
	check(bar.visible and bar._name.text == "Varkhal" and "First Gate" in bar._title.text, "the boss bar shows his name and title")
	check("The Warden Wakes" in bar._phase.text, "and phase I (%s)" % bar._phase.text)
	await wait(0.6)
	check(not b.arena_gates[0].is_open, "the arena gate drops behind the player")
	await wait(3.0)
	check(w.special == "" and w.state in [Enemy.State.CHASE, Enemy.State.ATTACK], "then he fights (%s)" % Enemy.State.keys()[w.state])
	await shot("b03_fight")

	print("== Ground attacks")
	var hp := _p.health.current
	var a := AoeTelegraph.spawn(_floor, _p.global_position + Vector3(8, 0, 0), 2.0, 0.3, 40.0, w)
	await wait(0.5)
	check(a == null or not is_instance_valid(a) or a.exploded, "a circle bursts after its warning")
	check(is_equal_approx(_p.health.current, hp), "standing outside it is safe")
	w.set_physics_process(false)                      # hold him still for the next checks
	Input.action_press("block")
	await frames(6)
	hp = _p.health.current
	AoeTelegraph.spawn(_floor, _p.global_position, 2.5, 0.3, 40.0, w)
	await wait(0.5)
	check(_p.health.current < hp, "blocking does not stop it (%.0f damage)" % (hp - _p.health.current))
	Input.action_release("block")
	await wait(1.0)
	hp = _p.health.current
	AoeTelegraph.spawn(_floor, _p.global_position, 2.5, 0.35, 40.0, w)
	await wait(0.25)
	Input.action_press("move_left")
	await tap("dodge")
	await wait(0.4)
	Input.action_release("move_left")
	check(is_equal_approx(_p.health.current, hp), "a dodge roll through it avoids it")
	w.set_physics_process(true)
	await wait(1.0)

	print("== Ground slam")
	await settle(w)
	w.global_position = w.home
	await place(w.home + Vector3(0, 0, -2.5), Vector3.BACK)
	w._special_cd = 0.0
	w._attack_cd = 0.0
	var saw_slam := false
	for i in 60:
		await frames(1)
		if w.special == "slam":
			saw_slam = true
			break
	check(saw_slam, "close up, phase I uses the ground slam")
	var circles := aoes()
	check(circles.size() == 1 and absf((circles[0] as AoeTelegraph).radius - 4.5) < 0.01, "a 4.5 m circle around him")
	await shot("b04_slam")
	for i in 200:                       # physics time, not wall time (slow GPUs lag behind)
		if w.special == "":
			break
		await frames(1)
	check(w.special == "", "the slam ends")

	print("== Phase II")
	_events.clear()
	var speed1 := w.data.run_speed
	w.health.damage(w.health.max_health * 0.42)
	await frames(3)
	check(w.phase == 1 and _events.has("phase1"), "at 58 % he enters phase II")
	check(w.special == "roar" and w.is_immune(), "and roars (immune)")
	check(w.adds.size() == 2, "two Thralls rise (%d)" % w.adds.size())
	check(w.data.run_speed > speed1, "he moves faster (%.1f -> %.1f)" % [speed1, w.data.run_speed])
	check("Bones Answer" in bar._phase.text, "the bar shows phase II")
	await wait(3.0)
	print("== Bone nova")
	await settle(w)
	w.global_position = w.home
	await place(w.home + Vector3(0, 0, -10), Vector3.BACK)
	w._special_cd = 0.0
	var saw_nova := false
	var most := 0
	for i in 150:
		await frames(1)
		if w.special == "nova":
			saw_nova = true
		most = maxi(most, aoes().size())
		if saw_nova and w.special == "":
			break
	check(saw_nova, "at range, phase II casts the bone nova")
	check(most >= 2, "circles land under the player one after another (%d at once)" % most)
	await shot("b05_nova")

	print("== Phase III and enrage")
	check(w.engaged, "the fight is still on")
	_events.clear()
	w.health.damage(w.health.current - w.health.max_health * 0.25)
	await frames(3)
	check(w.phase == 2 and _events.has("phase2"), "at 25 % he enters phase III")
	check(w.adds.size() >= 2, "more Thralls rise")
	var mult := w.damage_multiplier()
	w.fight_time = BOSS_DATA.enrage_time - 0.05
	await wait(0.3)
	check(w.enraged and _events.has("enraged"), "after %d s he enrages" % int(BOSS_DATA.enrage_time))
	check(w.damage_multiplier() > mult * 1.4, "enraged he hits harder (×%.2f)" % w.damage_multiplier())
	check(bar._enrage.text == "ENRAGED", "the bar says ENRAGED")

	print("== Leaving resets the fight")
	_events.clear()
	var adds_before := w.adds.duplicate()
	b.arena_gates[0].open(false)
	await place(b.entrance.arrival.global_position, Vector3.FORWARD)
	await wait(1.5)
	check(_events.has("reset") and not w.engaged, "stepping back to the threshold resets him")
	var adds_gone := true
	for e in adds_before:
		adds_gone = adds_gone and not is_instance_valid(e)
	check(adds_gone and aoes().is_empty(), "his Thralls and circles vanish")
	check(b.arena_gates[0].is_open, "the arena gate stays up")
	check(w.phase == 0 and not w.enraged, "back to phase I, calm")
	await wait(8.0)
	check(is_equal_approx(w.health.ratio(), 1.0) and w.state == Enemy.State.IDLE, "he walks home and heals fully")
	check(not bar.visible, "the boss bar is gone")


func _victory_tests() -> void:
	print("== Victory")
	var b := builder()
	var w := boss()
	_events.clear()
	await place(w.global_position + Vector3(0, 0, -9), Vector3.BACK)
	await wait(4.0)
	check(w.engaged, "he wakes again")
	for d in get_tree().get_nodes_in_group("loot"):
		d.queue_free()
	await frames(1)
	var lvl := GameState.character.level
	w.health.damage(w.health.current + 10.0)
	await frames(4)
	check(_events.has("defeated") and w.is_dead(), "Varkhal falls")
	check(GameState.has_flag("boss:first_warden"), "his defeat is remembered")
	check(GameState.highest_floor_unlocked == 2, "Floor 2 is unlocked")
	check(_notices.has("Floor 2 unlocked."), "and announced")
	check(GameState.quests.status("the_first_gate") == QuestLog.Status.READY, "the quest is ready to hand in")
	check(GameState.character.level > lvl, "the XP gives a level (%d -> %d)" % [lvl, GameState.character.level])
	var epic := 0
	var items := 0
	for d in get_tree().get_nodes_in_group("loot"):
		var ld := d as LootDrop
		if ld.item:
			items += 1
			if ld.item.rarity >= Rarity.Tier.EPIC:
				epic += 1
	check(items == 2 and epic == 2, "two epic (or better) items drop (%d/%d)" % [epic, items])
	await wait(0.5)
	check(b.arena_gates[0].is_open, "the arena gate rises")
	check(b.chests[0].is_present() and b.chests[0].can_interact(_p), "the reward chest appears")
	check("VICTORY" == _floor.hud._banner_title.text or _floor.hud._banners.size() > 0, "a VICTORY banner shows")
	await shot("b06_victory")
	b.chests[0].interact(_p)
	await frames(2)
	check(b.chests[0].opened, "the chest opens")
	await wait(2.5)
	check(not _floor.hud.boss_bar.visible, "the boss bar fades away")

	print("== He stays dead")
	await load_scene(HALL, "keep_entrance")
	await wait(0.5)
	check(boss() == null, "no Varkhal when coming back")
	check(builder().chests[0].is_present() and builder().chests[0].opened, "the opened chest is still there")

	print("== Back to Maren")
	await load_scene(FLOOR_1, "keep_exit")
	var door := _floor.get_node("WardensKeep/KeepDoor") as SceneDoor
	check(_p.global_position.distance_to(door.arrival.global_position) < 1.5, "leaving the hall puts you at the Keep door")
	var maren: Npc = null
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Npc and (n as Npc).npc_id == "maren":
			maren = n
	check(maren.marker_text() == "?", "Maren waits with a ?")
	var box := _floor.dialogue_box
	maren.talk(_p)
	var guard := 0
	while box.is_open() and guard < 200:
		guard += 1
		await frames(1)
		var options := box.choice_texts()
		if options.size() > 0:
			box.choose(options.size() - 1)
		else:
			box.advance()
	await frames(2)
	check(GameState.quests.status("the_first_gate") == QuestLog.Status.DONE, "The First Gate is complete")
	var sigil := false
	for inst in GameState.character.inventory:
		if inst and (inst as ItemInstance).item.id == "sigil_of_the_first_gate" and (inst as ItemInstance).rarity >= Rarity.Tier.EPIC:
			sigil = true
	check(sigil, "Maren gives the Sigil of the First Gate (epic)")
