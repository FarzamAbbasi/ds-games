## Milestone 4 world test: dialogue scripts, quests from accept to reward, the merchant, NPC
## markers and the interact prompt, the quest tracker and journal, the Hollow Crypt (navmesh,
## enemies, levers, gates, chests, the boss and its unique flag), travel in and out through the
## stairs, and the layered walk-while-blocking animation.
## Run:   godot --headless --path . res://tests/world_test.tscn
##        godot --path . res://tests/world_test.tscn -- --shots=/tmp/x   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const CRYPT := "res://scenes/world/dungeon/crypt.tscn"
const ENEMY_SCENE := preload("res://scenes/characters/enemies/enemy.tscn")
const MINION := preload("res://data/enemies/skeleton_minion.tres")
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _notices: Array[String] = []
var _quest_events: Array[String] = []


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes have their own test (story_test)
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	EventBus.notice.connect(func(t, _k): _notices.append(t))
	EventBus.quest_changed.connect(func(id, what): _quest_events.append("%s:%s" % [id, what]))
	_data_tests()
	_dialogue_logic_tests()
	await _town_tests()
	await _crypt_tests()
	await _return_tests()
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


func count_of(id: String) -> int:
	return GameState.character.count_of(id)


func npc(id: String) -> Npc:
	for n in get_tree().get_nodes_in_group("interactable"):
		if n is Npc and (n as Npc).npc_id == id:
			return n
	return null


func box() -> DialogueBox:
	return _floor.dialogue_box


## Stand in front of an NPC, facing it.
func face(target: Node3D, dist := 1.6) -> void:
	var dir := target.global_transform.basis.z
	dir.y = 0.0
	if dir.length() < 0.1:
		dir = Vector3.FORWARD
	dir = dir.normalized()
	var pos := target.global_position + dir * dist + Vector3.UP * 0.2
	_p.teleport_to(Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)), pos))
	_p.facing = -dir
	await frames(6)


## Talk to `who` and play the conversation, picking choices whose text contains each entry of
## `picks` in turn. Returns every line shown.
func converse(who: Npc, picks: Array = []) -> PackedStringArray:
	var shown := PackedStringArray()
	var started := who.talk(_p)
	if not started:
		return shown
	var guard := 0
	var last := ""
	while box().is_open() and guard < 300:
		guard += 1
		await frames(1)
		if box().current_text() != last:
			last = box().current_text()
		var options := box().choice_texts()
		if options.size() > 0:
			var pick := 0
			if not picks.is_empty():
				var want: String = picks.pop_front()
				for i in options.size():
					if want in options[i]:
						pick = i
						break
			else:
				pick = options.size() - 1
			shown.append("> " + options[pick])
			box().choose(pick)
		else:
			box().advance()
			if box().is_open() and not box()._typing:
				shown.append(box().current_text())
	await frames(2)
	return shown


func joined(lines: PackedStringArray) -> String:
	return "\n".join(lines)


func kill_foe(data: EnemyData, pos: Vector3) -> Enemy:
	var e := ENEMY_SCENE.instantiate() as Enemy
	e.data = data.duplicate() as EnemyData
	e.data.loot_table = null
	_floor.add_child(e)
	e.global_position = pos
	e.home = pos
	e.set_physics_process(false)
	await frames(1)
	e.health.damage(e.health.current + 50.0)
	await frames(1)
	return e


func load_scene(path: String) -> void:
	if _floor:
		_floor.queue_free()
		await frames(2)
	_floor = (load(path) as PackedScene).instantiate()
	_floor.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_floor)
	_p = _floor.player
	await wait(1.0)


# --- Data ----------------------------------------------------------------------------------

func _data_tests() -> void:
	print("== Content data")
	var f1_quests := 0
	for id in ["first_steps", "north_road", "chapel_bones", "below_lumen", "the_first_gate"]:
		if ItemDB.get_quest(id) != null:
			f1_quests += 1
	check(f1_quests == 5 and ItemDB.all_quests().size() >= 5, "Floor 1's five quests load (%d in all)" % ItemDB.all_quests().size())
	for id in ["maren", "orrin", "brannoc", "ilsabet", "veyra"]:
		var d := load("res://data/dialogue/%s.tres" % id) as DialogueData
		check(d != null and d.nodes().has("start") and d.errors().is_empty(),
				"dialogue %s parses with no errors %s" % [id, d.errors() if d else "(missing)"])
	for q in ItemDB.all_quests():
		var ok: bool = q.objectives.size() > 0 and q.reward_items.size() == q.reward_counts.size()
		check(ok, "quest %s has objectives and matching reward counts" % q.id)
	var orrin := load("res://data/merchants/orrin.tres") as MerchantData
	check(orrin.stock.size() == 10, "Orrin stocks ten wares")
	var draught := ItemDB.get_item("healing_draught")
	check(orrin.buy_price(draught) > draught.value, "buying costs more than the item is worth (%d)" % orrin.buy_price(draught))
	var warden := load("res://data/enemies/crypt_warden.tres") as EnemyData
	check(warden.id == "crypt_warden" and warden.max_health > 300.0 and warden.loot_table != null,
			"the Crypt Warden is a tough foe with its own loot")


func _dialogue_logic_tests() -> void:
	print("== Dialogue runner")
	var d := DialogueData.new()
	d.lines = """
== start
[flag:met] -> again
Ann: Hello, $name.
* Bye -> end
* Remember me -> end {set_flag:met}
== again
Ann: Back so soon?
"""
	check(d.errors().is_empty(), "a small script parses")
	var bad := DialogueData.new()
	bad.lines = "== start\n-> nowhere\n"
	check(not bad.errors().is_empty(), "a jump to an unknown node is reported")
	GameState.start_new_game("Tester", START)
	var r := DialogueRunner.new()
	var got := []
	r.line_shown.connect(func(s, t): got.append("%s|%s" % [s, t]))
	var choices := []
	r.choices_shown.connect(func(c): choices.append(c))
	var ended := [false]
	r.finished.connect(func(): ended[0] = true)
	r.start(d, GameDialogueContext.new())
	check(got.size() == 1 and got[0] == "Ann|Hello, Tester.", "lines show with $name filled in (%s)" % str(got))
	r.advance()
	check(choices.size() == 1 and choices[0].size() == 2, "the choices follow the line")
	r.choose(1)
	check(ended[0] and GameState.has_flag("met"), "a choice runs its action and ends the talk")
	got.clear()
	ended[0] = false
	r.start(d, GameDialogueContext.new())
	check(got.size() == 1 and got[0].ends_with("Back so soon?"), "a condition takes the other branch next time")
	GameState.set_flag("met", false)


# --- Dawnhollow ----------------------------------------------------------------------------

func _town_tests() -> void:
	GameState.start_new_game("Tester", START)
	await load_scene(FLOOR_1)
	_floor.get_node("Enemies").queue_free()
	for n in get_tree().get_nodes_in_group("enemy"):
		n.queue_free()
	await frames(2)
	var sheet := GameState.character
	var terrain := _floor.get_node("Terrain") as IslandTerrain

	print("== NPCs in Dawnhollow")
	var ids := ["maren", "orrin", "brannoc", "ilsabet", "veyra"]
	var all_there := true
	var grounded := true
	for id in ids:
		var n := npc(id)
		all_there = all_there and n != null and n.model != null
		if n:
			grounded = grounded and absf(n.global_position.y - terrain.height_at(n.global_position.x, n.global_position.z)) < 0.5
	check(all_there, "all five NPCs stand in town with their models")
	check(grounded, "they stand on the ground")
	var maren := npc("maren")
	var orrin := npc("orrin")
	var brannoc := npc("brannoc")
	var ilsabet := npc("ilsabet")
	var veyra := npc("veyra")
	check(maren.marker_text() == "!", "Maren shows a ! (she has a quest)")
	check(brannoc.marker_text() == "", "Brannoc has nothing yet (his quest needs the first one)")
	check(GameState.quests.status("chapel_bones") == QuestLog.Status.LOCKED, "the chapel quest is locked at level 1")

	print("== Interact prompt")
	await face(maren)
	check(_p.focus_interactable == maren, "standing in front of Maren focuses her")
	await frames(2)
	var prompt := _floor.hud.find_child("Prompt", true, false) as PromptRow
	check(prompt.visible and "Talk to Elder Maren" in prompt.text, "the HUD prompt says \"%s\"" % prompt.text)
	check(prompt.actions() == ["interact"], "with the interact button drawn as an icon")
	var y0 := _p.global_position.y
	await tap("interact")
	await frames(2)
	check(box().is_open(), "pressing interact opens the dialogue")
	check(not _p.input_enabled, "the player stands still while talking")
	check(_p.global_position.y - y0 < 0.3, "the interact press does not also jump")
	check(box().current_speaker() == "Maren", "the speaker is Maren (%s)" % box().current_speaker())
	await shot("w01_dialogue")
	box().runner.stop()
	check(not box().is_open(), "ending the talk closes the box")
	await wait(0.5)
	check(_p.input_enabled, "control comes back after the talk (%s)" % _p.input_enabled)

	print("== Quest: Fresh from the Waystone")
	_notices.clear()
	var lines := await converse(maren, ["What happens now", "I'll go"])
	check(GameState.quests.status("first_steps") == QuestLog.Status.ACTIVE, "accepting starts the quest")
	check(_notices.has("Quest accepted: Fresh from the Waystone"), "the accept is announced")
	check("Orrin" in _floor.hud.tracker_text(), "the tracker lists the objectives (%s)" % _floor.hud.tracker_text().replace("\n", " / "))
	check(maren.marker_text() == "?" or maren.marker_text() == "·?", "Maren now shows a grey ?")
	await converse(orrin, ["Goodbye"])
	check(GameState.quests.objective_done("first_steps", 0), "talking to Orrin ticks his objective")
	lines = await converse(brannoc)
	check("Maren's newest" in joined(lines), "Brannoc greets a newcomer from Maren")
	check(GameState.quests.status("first_steps") == QuestLog.Status.READY, "both talks done: ready to hand in")
	check(maren.marker_text() == "?", "Maren shows a gold ?")
	var gold0 := sheet.gold
	var xp_total0 := sheet.level * 100000 + sheet.xp
	var draughts0 := count_of("healing_draught")
	await converse(maren)
	check(GameState.quests.status("first_steps") == QuestLog.Status.DONE, "handing in completes it")
	check(sheet.gold == gold0 + 25, "25 gold paid (%d -> %d)" % [gold0, sheet.gold])
	check(count_of("healing_draught") == draughts0 + 2, "two Healing Draughts given")
	check(sheet.level * 100000 + sheet.xp > xp_total0, "XP paid")
	check(brannoc.marker_text() == "!", "Brannoc now offers his quest")

	print("== Quest: Clearing the North Road")
	await converse(brannoc, ["clear the road"])
	check(GameState.quests.status("north_road") == QuestLog.Status.ACTIVE, "accepted")
	for i in 5:
		await kill_foe(MINION, _p.global_position + Vector3(30 + i * 2, 0, 30))
	check(GameState.quests.progress("north_road", 0) == 5, "five Thrall kills counted")
	check(GameState.quests.status("north_road") == QuestLog.Status.READY, "ready to hand in")
	check(_quest_events.has("north_road:ready"), "the ready event fires")
	await converse(brannoc)
	var kite := -1
	for i in sheet.inventory.size():
		var inst: ItemInstance = sheet.inventory[i]
		if inst and inst.item.id == "crested_kite":
			kite = i
	check(kite >= 0 and (sheet.inventory[kite] as ItemInstance).rarity >= Rarity.Tier.UNCOMMON,
			"the reward is an uncommon Crested Kite")
	check(GameState.quests.status("below_lumen") != QuestLog.Status.AVAILABLE or sheet.level >= 3,
			"Veyra's quest still needs level 3")

	print("== Quest: Bones for the Chapel")
	while sheet.level < 3:
		sheet.add_xp(200)
	check(ilsabet.marker_text() == "!", "at level %d Ilsabet offers her quest" % sheet.level)
	await converse(ilsabet, ["gather"])
	sheet.add_item(ItemInstance.create(ItemDB.get_item("bone_shard"), 6))
	check(GameState.quests.status("chapel_bones") == QuestLog.Status.ACTIVE, "six shards alone are not enough")
	sheet.add_item(ItemInstance.create(ItemDB.get_item("grave_dust"), 3))
	check(GameState.quests.status("chapel_bones") == QuestLog.Status.READY, "with the dust it is ready")
	sheet.add_item(ItemInstance.create(ItemDB.get_item("bone_shard"), 2))
	await converse(ilsabet)
	check(GameState.quests.status("chapel_bones") == QuestLog.Status.DONE, "handed in")
	check(count_of("bone_shard") == 2 and count_of("grave_dust") == 0, "only the asked-for remains are taken")
	check(count_of("bone_charm") == 1, "the Bone Charm is given")

	print("== Merchant")
	sheet.gold = 500
	await converse(orrin, ["wares"])
	await frames(2)
	var shop := _floor.shop_menu
	check(shop.is_open(), "\"Show me your wares\" opens Orrin's shop")
	check(get_tree().paused, "trading pauses the game")
	await shot("w02_shop")
	var price := shop.merchant.buy_price(shop.merchant.stock[0])
	var have := count_of("healing_draught")
	check(shop.buy(0) == "", "buying a draught works")
	check(sheet.gold == 500 - price and count_of("healing_draught") == have + 1, "gold paid, draught in the pack")
	var shard := -1
	for i in sheet.inventory.size():
		var inst: ItemInstance = sheet.inventory[i]
		if inst and inst.item.id == "bone_shard":
			shard = i
	var gold_before_sale := sheet.gold
	var shard_price := shop.merchant.sell_price(sheet.inventory[shard])
	check(shop.sell(shard) == "", "selling a bone shard works")
	check(sheet.gold == gold_before_sale + shard_price and count_of("bone_shard") == 1, "one sold for %d gold" % shard_price)
	sheet.gold = 0
	check(shop.buy(0) != "", "without gold the purchase is refused")
	shop.close()
	await frames(3)
	check(not shop.is_open() and not get_tree().paused, "closing the shop resumes play")

	print("== Journal and tracker")
	await converse(veyra, ["I'll go down"])
	check(GameState.quests.status("below_lumen") == QuestLog.Status.ACTIVE, "Veyra's quest accepted")
	check("What Sleeps Below Lumen" in _floor.hud.tracker_text(), "the tracker shows the crypt quest")
	var menu := _floor.character_menu
	menu.open()
	menu.set_tab(1)
	await frames(2)
	check(menu.tab == 1 and menu._journal_page.visible, "the character menu has a Journal tab")
	check(menu.journal_selected != "", "the journal selects a quest (%s)" % menu.journal_selected)
	await shot("w03_journal")
	menu.set_tab(0)
	menu.close()
	await frames(2)

	print("== Walking while blocking")
	_p.teleport_to(Transform3D(Basis(), Vector3(4, terrain.height_at(4, 14) + 0.3, 14)))
	await frames(10)
	Input.action_press("block")
	await frames(10)
	Input.action_press("move_forward")
	await frames(25)
	check(_p.state == Player.State.BLOCK and _p.model.is_layered(), "moving while blocking plays legs + shield arm")
	check(_p.model.layered_upper() == "Blocking", "the upper body holds the block")
	Input.action_release("move_forward")
	await frames(25)
	check(not _p.model.is_layered(), "standing still drops back to the full-body block")
	Input.action_release("block")
	await frames(10)

	print("== The crypt stair in the ruins")
	var door := _floor.get_node("RuinsOfOldLumen/CryptStair") as SceneDoor
	check(door != null and door.target_scene == CRYPT and door.arrival_id == "crypt_exit", "the stair leads to the crypt")
	check(absf(door.global_position.y - terrain.height_at(door.global_position.x, door.global_position.z)) < 0.1,
			"the stair sits on the ground")
	# Walk into the ruins zone so the REACH objective ticks.
	_p.teleport_to(Transform3D(Basis(), door.arrival.global_position + Vector3.UP * 0.3))
	await wait(0.6)
	check(GameState.quests.objective_done("below_lumen", 0), "reaching the Ruins of Old Lumen counts")
	_p.facing = -door.arrival.global_transform.basis.z
	await frames(6)
	check(_p.focus_interactable == door, "the stair can be used (%s)" % (_p.focus_interactable.name if _p.focus_interactable else "nothing"))
	await shot("w04_stair")


# --- The Hollow Crypt ----------------------------------------------------------------------

func _crypt_tests() -> void:
	print("== Entering the crypt")
	GameState.pending_arrival = "crypt_entrance"
	await load_scene(CRYPT)
	var b := _floor.get_node("Dungeon") as DungeonBuilder
	check(b.entrance != null, "the builder made the entrance stairs")
	check(_p.global_position.distance_to(b.entrance.arrival.global_position) < 1.5, "the player arrives at the bottom of the stairs")
	check(GameState.pending_arrival == "", "the arrival is used up")
	check(GameState.quests.objective_done("below_lumen", 1), "entering counts as reaching the Hollow Crypt")
	check(b.light_count() >= 8, "torches light the halls (%d)" % b.light_count())
	check(b.chests.size() == 2 and b.levers.size() == 2 and b.gates.size() == 2, "two chests, two levers, two gates")
	await shot("w05_crypt")

	print("== Navigation")
	var map := b.nav_region.get_navigation_map()
	var from := b.cell_center(7, 2)
	var to := b.cell_center(7, 18)
	var path := NavigationServer3D.map_get_path(map, from, to, true)
	check(path.size() >= 2 and path[path.size() - 1].distance_to(to) < 1.5, "a path runs from the entrance to the boss room")
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	check(length >= from.distance_to(to) - 0.5, "the path keeps to the corridors (%.1f m)" % length)
	var side := NavigationServer3D.map_get_path(map, b.cell_center(2, 5), b.cell_center(12, 13), true)
	check(side.size() > 2, "going between rooms bends around the walls (%d points)" % side.size())

	print("== Enemies")
	var by_kind := {}
	for s in b.spawners:
		by_kind[s.enemy_data.id] = by_kind.get(s.enemy_data.id, 0) + 1
	check(by_kind.get("skeleton_minion", 0) == 3 and by_kind.get("skeleton_warrior", 0) == 2 and by_kind.get("crypt_warden", 0) == 1,
			"three Thralls, two Sentinels and the Warden (%s)" % str(by_kind))
	await wait(0.5)
	var thrall: Enemy = null
	for n in get_tree().get_nodes_in_group("enemy"):
		if (n as Enemy).data.id == "skeleton_minion":
			thrall = n
	check(thrall != null, "the thralls are up")
	if thrall:
		var start := thrall.global_position
		_p.teleport_to(Transform3D(Basis(), thrall.global_position + Vector3(0, 0.3, 5)))
		await wait(2.5)
		check(thrall.global_position.distance_to(start) > 1.0, "a thrall comes after the player across the crypt floor")
		check(absf(thrall.global_position.y) < 0.6, "and stays on the floor")
		thrall.health.damage(9999.0)
		await frames(2)

	print("== Gates and levers")
	var gate_a := b.gates[0]
	var lever_a: Lever = null
	var lever_b: Lever = null
	for l in b.levers:
		if l.gate_id == "A":
			lever_a = l
		elif l.gate_id == "B":
			lever_b = l
	check(gate_a.gate_id == "A" and not gate_a.is_open, "gate A starts shut")
	var space := _floor.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(gate_a.global_position + Vector3(0, 1, -2), gate_a.global_position + Vector3(0, 1, 2), 1)
	check(not space.intersect_ray(ray).is_empty(), "a shut gate blocks the passage")
	await face(lever_a, 1.2)
	check(_p.focus_interactable == lever_a, "standing at the lever focuses it")
	await tap("interact")
	await wait(0.5)
	check(lever_a.pulled and gate_a.is_open, "pulling it raises gate A")
	await frames(2)
	check(space.intersect_ray(ray).is_empty(), "the passage is open")
	check(lever_b.interact_id == "crypt_seal_lever", "the inner lever is the quest's seal")
	lever_b.interact(_p)
	await frames(2)
	check(GameState.quests.objective_done("below_lumen", 2), "pulling the seal lever counts for the quest")
	check(b.gates[1].is_open, "and raises gate B")

	print("== Chests")
	var chest := b.chests[0]
	check(not chest.golden and b.chests[1].golden, "an iron chest and a golden one")
	for d in get_tree().get_nodes_in_group("loot"):
		d.queue_free()
	await frames(1)
	chest.interact(_p)
	await frames(2)
	var drops := get_tree().get_nodes_in_group("loot").size()
	check(chest.opened and drops >= 4, "opening it throws out items and gold (%d drops)" % drops)
	check(GameState.has_flag(chest.flag()), "the chest is remembered (%s)" % chest.flag())
	check(not chest.can_interact(_p), "an open chest can't be opened again")
	b.chests[1].interact(_p)
	await frames(2)
	var rare := true
	for d in get_tree().get_nodes_in_group("loot"):
		var ld := d as LootDrop
		if ld.item and ld.item.item.id != "bone_shard" and ld.item.item.id in ["lumen_sabre", "warden_breaker", "thornback_shield", "tower_pavise", "bonewarden_helm", "ember_of_lumen", "mirrormere_mantle"] \
				and ld.global_position.distance_to(b.chests[1].global_position) < 4.0:
			rare = rare and ld.item.rarity >= Rarity.Tier.RARE
	check(rare, "the golden chest's gear is rare or better")
	await shot("w06_chest")

	print("== The Crypt Warden")
	var boss: Enemy = null
	for n in get_tree().get_nodes_in_group("enemy"):
		if (n as Enemy).data.id == "crypt_warden":
			boss = n
	check(boss != null, "the Warden waits in the deepest hall")
	if boss:
		boss.health.damage(boss.health.current + 10.0)
		await frames(3)
	check(GameState.has_flag("boss:crypt_warden"), "its death sets the boss flag")
	check(GameState.quests.status("below_lumen") == QuestLog.Status.READY, "the crypt quest is ready to hand in")

	print("== Coming back")
	GameState.pending_arrival = "crypt_entrance"
	await load_scene(CRYPT)
	b = _floor.get_node("Dungeon") as DungeonBuilder
	await wait(0.5)
	check(b.chests[0].opened and b.chests[1].opened, "opened chests stay open")
	check(b.levers[0].pulled and b.gates[0].is_open and b.gates[1].is_open, "levers stay pulled and gates stay raised")
	var warden_back := false
	for n in get_tree().get_nodes_in_group("enemy"):
		warden_back = warden_back or (n as Enemy).data.id == "crypt_warden"
	check(not warden_back, "the Warden does not rise again")
	await face(b.entrance, 2.4)
	check(_p.focus_interactable == b.entrance, "the stairs up can be used")
	check(b.entrance.target_arrival == "crypt_exit" and b.entrance.target_scene.ends_with("floor_001.tscn"), "they lead back to the ruins")


func _return_tests() -> void:
	print("== Back on Floor 1")
	GameState.pending_arrival = "crypt_exit"
	await load_scene(FLOOR_1)
	var door := _floor.get_node("RuinsOfOldLumen/CryptStair") as SceneDoor
	check(_p.global_position.distance_to(door.arrival.global_position) < 1.5, "the player comes up out of the crypt stair")
	var veyra := npc("veyra")
	check(veyra.marker_text() == "?", "Veyra waits with a ?")
	var sheet := GameState.character
	var gold0 := sheet.gold
	var lines := await converse(veyra)
	check(GameState.quests.status("below_lumen") == QuestLog.Status.DONE, "the crypt quest is complete")
	check(sheet.gold == gold0 + 120, "120 gold paid")
	var sabre := false
	for inst in sheet.inventory:
		if inst and (inst as ItemInstance).item.id == "lumen_sabre" and (inst as ItemInstance).rarity >= Rarity.Tier.RARE:
			sabre = true
	check(sabre, "the Lumen Sabre (rare) is given")
	check("seal on Warden's Keep" in joined(lines) and GameState.has_flag("keep_unsealed"), "Veyra breaks the seal on the Keep")
	check(GameState.quests.active_ids().size() <= 1 and not GameState.quests.active_ids().has("below_lumen"), "only the Keep quest can still be open")
	var saved := GameState.quests.to_dict()
	var copy := QuestLog.from_dict(saved, sheet)
	check(copy.status("below_lumen") == QuestLog.Status.DONE and copy.status("north_road") == QuestLog.Status.DONE,
			"the quest log saves and loads")
