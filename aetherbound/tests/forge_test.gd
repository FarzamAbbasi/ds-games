## Milestone 10 test: the Second Gate, the Cinder Forge and Korrath.
##   - data: the cinder cores, Korrath's BossData, loot tables, quests, story events, lore
##   - The Cold Seal: Hadda's quest, cores from Ironbound Sentinels, the seal opening
##   - the Second Gate leads into the Cinder Forge; its skeletons are Floor 2's
##   - Korrath: dormant, waking, three phases, Rustbone summons, defeat, epic loot, the chest,
##     Floor 3 unlocked, the quest ready
##   - back through the gate; Pell hands out the Sigil of the Second Gate; Korrath stays dead
##   - the three new story events become eligible at the right moments
## Run:   godot --headless --path . res://tests/forge_test.tscn
##        godot --path . res://tests/forge_test.tscn -- --shots=/tmp/f   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_2 := "res://scenes/world/floors/floor_002/floor_002.tscn"
const FORGE := "res://scenes/world/dungeon/cinder_forge.tscn"
const BOSS := preload("res://data/bosses/iron_warden.tres")
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _events: Array[String] = []
var _notices: Array[String] = []


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes are checked for eligibility, not played
	SaveManager.save_dir = "user://test_saves/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	get_tree().current_scene = null
	EventBus.boss_engaged.connect(_on_boss_event.bind("engaged"))
	EventBus.boss_phase_changed.connect(_on_phase)
	EventBus.boss_defeated.connect(_on_boss_event.bind("defeated"))
	EventBus.notice.connect(_on_notice)
	GameState.start_new_game("Forgewalker", START, false)
	_data_tests()
	await _seal_tests()
	await _forge_tests()
	await _fight_tests()
	await _return_tests()
	GameState.in_game = false
	print("\n%s: %d check(s) failed" % ["FAILED" if _failures else "ALL PASSED", _failures])
	get_tree().quit(1 if _failures else 0)


func _on_boss_event(_b: Node, what: String) -> void:
	_events.append(what)


func _on_phase(_b: Node, i: int) -> void:
	_events.append("phase%d" % i)


func _on_notice(text: String, _k: String) -> void:
	_notices.append(text)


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


func goto(path: String, info: FloorData, arrival := "") -> void:
	GameState.pending_arrival = arrival
	SceneLoader.change_scene(path, info)
	await until_loaded()


func place(pos: Vector3, face := Vector3.FORWARD) -> void:
	_p.teleport_to(Transform3D(Basis(Vector3.UP, atan2(-face.x, -face.z)), pos + Vector3.UP * 0.2))
	_p.facing = face
	await frames(4)


func npc(id: String) -> Npc:
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Npc and (n as Npc).npc_id == id:
			return n
	return null


## Talk to `id` until the conversation ends, always picking the first choice (accept / go on).
func talk(id: String, last_choice := false) -> Array[String]:
	var said: Array[String] = []
	var box := _floor.dialogue_box
	npc(id).talk(_p)
	var guard := 0
	while box.is_open() and guard < 300:
		guard += 1
		await frames(1)
		var options := box.choice_texts()
		if options.size() > 0:
			box.choose(options.size() - 1 if last_choice else 0)
		else:
			said.append(box.current_text())
			box.advance()
	await frames(2)
	return said


func boss() -> Boss:
	return get_tree().get_first_node_in_group("boss") as Boss


func builder() -> DungeonBuilder:
	return _floor.get_node("Dungeon") as DungeonBuilder


func gate() -> SceneDoor:
	return _floor.get_node("CinderRidge/SecondGate") as SceneDoor


func event_eligible(id: String) -> bool:
	return StoryDirector.is_eligible(StoryDirector.get_event(id))


# --- Data ----------------------------------------------------------------------------------

func _data_tests() -> void:
	print("== Data")
	var core := ItemDB.get_item("cinder_core")
	check(core != null and core.kind == ItemData.Kind.MATERIAL and not core.can_roll_rarity, "Cinder Core is a material")
	var table := load("res://data/enemies/ironbound_sentinel.tres").loot_table as LootTable
	var has_core := false
	for it in table.items:
		has_core = has_core or it.id == "cinder_core"
	check(has_core, "Ironbound Sentinels can drop Cinder Cores")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var cores := 0
	for i in 40:
		for inst in table.roll_items(rng):
			if inst.item.id == "cinder_core":
				cores += inst.count
	check(cores >= 6, "about every other Sentinel drops one (%d cores from 40 kills)" % cores)
	check(BOSS.display_name == "Korrath" and BOSS.title == "Warden of the Second Gate" and BOSS.level == 10, "Korrath's data")
	check(BOSS.phases.size() == 3 and BOSS.unlocks_floor == 3 and BOSS.defeat_flag == "boss:iron_warden", "three phases; his fall unlocks Floor 3")
	check(BOSS.phases[2].summon_data != null and BOSS.phases[2].summon_data.id == "rustbone_thrall", "he summons Rustbone Thralls")
	check(BOSS.max_health > 1100.0 and BOSS.base_damage > 26.0, "he is tougher than Varkhal")
	for id in ["korraths_cinderblade", "ironwarden_aegis", "sigil_of_the_second_gate"]:
		check(ItemDB.get_item(id) != null, "item %s exists" % id)
	check((load("res://data/loot/iron_warden.tres") as LootTable).minimum_rarity == Rarity.Tier.EPIC, "his loot is epic or better")
	check(ItemDB.get_quest("the_cold_seal") != null and ItemDB.get_quest("the_iron_warden") != null, "the two quests load")
	check(ItemDB.get_quest("the_cold_seal").prerequisite == "second_gate" and ItemDB.get_quest("the_iron_warden").prerequisite == "the_cold_seal",
			"they follow The Second Gate")
	for id in ["second_gate_wakes", "korrath_wakes", "second_gate_open"]:
		check(StoryDirector.get_event(id) != null and StoryDirector.get_event(id).cutscene != null, "story event %s" % id)
	var tally := false
	for e in StoryDirector.all_lore():
		tally = tally or (e.id == "forge_tally" and e.floor_number == 2)
	check(tally, "the Forge Tally lore entry belongs to Floor 2")


# --- The Cold Seal -------------------------------------------------------------------------

func _seal_tests() -> void:
	print("== The Cold Seal")
	# The earlier Floor 1 and Floor 2 quests are done, as a climber arriving here would have them.
	for id in ["first_steps", "north_road", "chapel_bones", "below_lumen", "the_first_gate", "highland_welcome",
			"rustfall_quarry", "second_gate"]:
		GameState.quests.entries[id] = {"state": "done", "progress": []}
	GameState.set_flag("boss:first_warden")
	GameState.set_flag("met_hadda")
	GameState.highest_floor_unlocked = 2
	var sheet := GameState.character
	while sheet.level < 8:
		sheet.add_xp(500)
	await goto(FLOOR_2, GameState.floor_data(2))
	check(_floor != null and _floor.scene_key() == "floor_002", "on Floor 2 (level %d)" % sheet.level)
	_floor.get_node("Enemies").queue_free()
	await frames(2)
	check(gate().is_sealed() and "Hadda" in gate().locked_text, "the Second Gate is sealed, and hints at Hadda")
	check(npc("hadda").marker_text() == "!", "Hadda has a quest (!)")
	await talk("hadda")
	check(GameState.quests.status("the_cold_seal") == QuestLog.Status.ACTIVE, "Hadda gives The Cold Seal")
	sheet.add_item(ItemInstance.create(ItemDB.get_item("cinder_core"), 2))
	await frames(2)
	check(GameState.quests.status("the_cold_seal") == QuestLog.Status.ACTIVE and GameState.quests.progress("the_cold_seal", 0) == 2,
			"two cores: 2 / 3")
	sheet.add_item(ItemInstance.create(ItemDB.get_item("cinder_core"), 1))
	await frames(2)
	check(GameState.quests.status("the_cold_seal") == QuestLog.Status.READY, "three cores: ready")
	check(not event_eligible("second_gate_wakes"), "the waking cutscene waits for the seal")
	var said := await talk("hadda")
	check(GameState.quests.status("the_cold_seal") == QuestLog.Status.DONE, "handing in completes it")
	check(sheet.count_of("cinder_core") == 0, "Hadda takes the cores")
	check(GameState.has_flag("second_gate_unsealed"), "the seal is broken (flag set)")
	var mentions := false
	for line in said:
		mentions = mentions or "seal just went warm" in line
	check(mentions, "Hadda says the seal went warm")
	check(GameState.quests.status("the_iron_warden") == QuestLog.Status.ACTIVE, "and sends you through: The Iron Warden")
	check(event_eligible("second_gate_wakes"), "the gate-waking cutscene is now due on Floor 2")
	await frames(2)
	check(not gate().is_sealed() and gate().prompt_text() == "Enter The Second Gate", "the Second Gate opens (%s)" % gate().prompt_text())
	await place(gate().arrival.global_position, Vector3.FORWARD)
	await shot("f01_gate_open")


# --- The Cinder Forge ----------------------------------------------------------------------

func _forge_tests() -> void:
	print("== The Cinder Forge")
	gate().interact(_p)
	await until_loaded()
	check(_floor != null and _floor.scene_key() == "cinder_forge", "the gate leads into the Cinder Forge")
	var b := builder()
	check(b.entrance != null and _p.global_position.distance_to(b.entrance.arrival.global_position) < 1.5, "arriving inside the gate")
	check(GameState.quests.objective_done("the_iron_warden", 0), "passing the gate counts for the quest")
	check(_floor.floor_data.floor_number == 2 and GameState.current_floor == 2, "still Floor 2")
	var w: Boss = null
	for i in 300:
		w = boss()
		if w and w.model.current_clip() != "":
			break
		await frames(1)
	check(w != null and w.data.id == "iron_warden", "Korrath is in the forge")
	check(w != null and w.model.current_clip() == BOSS.dormant_clip and not w.engaged, "dormant")
	check(event_eligible("korrath_wakes"), "his introduction is due")
	var kinds := {}
	for s in b.spawners:
		if s.enemy_data and not s.enemy_data is BossData:
			kinds[s.enemy_data.id] = true
	check(kinds.has("rustbone_thrall") and kinds.has("ironbound_sentinel") and not kinds.has("skeleton_minion"),
			"the forge's skeletons are Floor 2's (%s)" % str(kinds.keys()))
	check(b.arena_gates.size() == 1 and b.arena_gates[0].is_open, "the arena gate is up")
	check(b.chests.size() == 1 and not b.chests[0].is_present(), "the hoard isn't there yet")
	check(b.lore_stones.size() == 1 and b.lore_stones[0].entry.id == "forge_tally", "the Forge Tally is on the wall")
	await shot("f02_forge")


func _fight_tests() -> void:
	print("== Korrath")
	var b := builder()
	var w := boss()
	_p.health.set_max(100000.0)
	for e in get_tree().get_nodes_in_group("enemy"):
		if e != w and e is Enemy:
			(e as Enemy).queue_free()
	_events.clear()
	await place(w.global_position + Vector3(0, 0, -9), Vector3.BACK)
	var woke := false
	for i in 300:
		await frames(1)
		if w.engaged:
			woke = true
			break
	check(woke and _events.has("engaged"), "walking up wakes him")
	await wait(3.0)
	check(_floor.hud.boss_bar.visible and "KORRATH" in _floor.hud.boss_bar._name.text.to_upper(), "the boss bar names him")
	await shot("f03_korrath")
	w.health.damage(w.health.max_health * 0.45)
	await wait(1.0)
	check(_events.has("phase1"), "below 60%%: phase 2 (%s)" % str(_events))
	w.health.damage(w.health.current - w.health.max_health * 0.25)
	for i in 400:                # the phase changes once the roar of the last one has finished
		if _events.has("phase2"):
			break
		await frames(1)
	check(_events.has("phase2"), "below 30%: phase 3, White Heat")
	var summoned := false
	for i in 400:
		for e in get_tree().get_nodes_in_group("enemy"):
			if e != w and e is Enemy and (e as Enemy).data.id == "rustbone_thrall":
				summoned = true
		if summoned:
			break
		await frames(1)
	check(summoned, "he calls Rustbone Thralls from the slag")
	for d in get_tree().get_nodes_in_group("loot"):
		d.queue_free()
	var lvl := GameState.character.level
	w.health.damage(w.health.current + 10.0)
	await frames(6)
	check(_events.has("defeated") and w.is_dead(), "Korrath falls")
	check(GameState.has_flag("boss:iron_warden"), "his defeat is remembered")
	check(GameState.highest_floor_unlocked == 3, "Floor 3 is unlocked")
	check(_notices.has("Floor 3 unlocked."), "and announced")
	check(GameState.quests.status("the_iron_warden") == QuestLog.Status.READY, "The Iron Warden is ready to hand in")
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
	await wait(0.6)
	check(b.arena_gates[0].is_open, "the arena gate rises")
	check(b.chests[0].is_present(), "the forge hoard appears")
	b.chests[0].interact(_p)
	await frames(2)
	check(b.chests[0].opened, "it opens")
	await shot("f04_victory")


func _return_tests() -> void:
	print("== Back through the gate")
	var b := builder()
	b.entrance.interact(_p)
	await until_loaded()
	check(_floor.scene_key() == "floor_002", "leaving the forge returns to the Highlands")
	check(_p.global_position.distance_to(gate().arrival.global_position) < 1.5, "at the Second Gate")
	check(event_eligible("second_gate_open"), "the FLOOR 3 UNLOCKED cutscene is due")
	check(not event_eligible("korrath_wakes"), "Korrath's introduction will never play again")
	_floor.get_node("Enemies").queue_free()
	await frames(2)
	await place(npc("pell").global_position + Vector3(0, 0, 2.5), Vector3.FORWARD)
	check(npc("pell").marker_text() == "?", "Pell waits with a ?")
	await talk("pell")
	check(GameState.quests.status("the_iron_warden") == QuestLog.Status.DONE, "Pell takes the report: quest complete")
	var sigil := false
	for inst in GameState.character.inventory:
		if inst and (inst as ItemInstance).item.id == "sigil_of_the_second_gate" and (inst as ItemInstance).rarity >= Rarity.Tier.EPIC:
			sigil = true
	check(sigil, "Pell gives the Sigil of the Second Gate (epic)")
	var after := await talk("pell")
	var floor3 := false
	for line in after:
		floor3 = floor3 or "Floor Three" in line
	check(floor3, "Pell talks about Floor Three now")
	await talk("hadda", true)
	check(not _floor.dialogue_box.is_open() and not _floor.shop_menu.is_open(), "Hadda's dialogue still ends cleanly (Farewell)")

	print("== He stays dead")
	await goto(FORGE, load("res://data/floors/cinder_forge.tres"), "forge_entrance")
	await wait(0.5)
	check(boss() == null, "no Korrath when coming back")
	check(builder().chests[0].is_present() and builder().chests[0].opened, "the opened hoard is still there")
