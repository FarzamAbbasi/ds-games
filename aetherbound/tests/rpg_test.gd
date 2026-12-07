## Milestone 3 RPG test: character sheet maths, XP and levels, attributes, equipment, inventory,
## rarity, saving to a dictionary, then the real Floor 1 for kill rewards, loot pickup, potions,
## skills, the character menu, the HUD and the defeat penalty.
## Run:   godot --headless --path . res://tests/rpg_test.tscn
##        godot --path . res://tests/rpg_test.tscn -- --shots=/tmp/x   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const ENEMY_SCENE := preload("res://scenes/characters/enemies/enemy.tscn")
const MINION := preload("res://data/enemies/skeleton_minion.tres")
const WARRIOR := preload("res://data/enemies/skeleton_warrior.tres")
const ARENA := Vector2(38.0, -32.0)
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _terrain: IslandTerrain
var _notices: Array[String] = []
var _pickups: Array = []              # [item, amount]
var _level_events: Array[int] = []


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes have their own test (story_test)
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	EventBus.notice.connect(func(t, _k): _notices.append(t))
	EventBus.loot_picked_up.connect(func(i, n): _pickups.append([i, n]))
	EventBus.player_leveled_up.connect(func(l): _level_events.append(l))
	_sheet_tests()
	await _world_tests()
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


## Held-state input (what the player polls with is_action_just_pressed).
func tap(action: String) -> void:
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)


## Event input (what menus read in _unhandled_input).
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
	await get_tree().process_frame


func item(id: String, amount := 1, tier := Rarity.Tier.COMMON) -> ItemInstance:
	return ItemInstance.create(ItemDB.get_item(id), amount, tier)


func index_of(sheet: CharacterSheet, id: String) -> int:
	for i in sheet.inventory.size():
		var inst: ItemInstance = sheet.inventory[i]
		if inst and inst.item.id == id:
			return i
	return -1


func ground(x: float, z: float) -> Vector3:
	return Vector3(x, _terrain.height_at(x, z) + 0.1, z)


func at(dx: float, dz: float) -> Vector3:
	return ground(ARENA.x + dx, ARENA.y + dz)


func place_player(face_yaw := 0.0) -> void:
	_p.teleport_to(Transform3D(Basis(Vector3.UP, face_yaw), at(0, 0)))
	await frames(3)


func dummy(data: EnemyData, pos: Vector3) -> Enemy:
	var e := ENEMY_SCENE.instantiate() as Enemy
	e.data = data.duplicate() as EnemyData
	_floor.add_child(e)
	e.global_position = pos
	e.home = pos
	var f := _p.global_position - pos
	f.y = 0.0
	e.facing = f.normalized()
	e.visual.rotation.y = atan2(e.facing.x, e.facing.z)
	e.set_physics_process(false)
	return e


func loot_nodes() -> Array[LootDrop]:
	var out: Array[LootDrop] = []
	for n in get_tree().get_nodes_in_group("loot"):
		if not n.is_queued_for_deletion():
			out.append(n as LootDrop)
	return out


func clear_loot() -> void:
	for d in loot_nodes():
		d.remove_from_group("loot")
		d.queue_free()
	await frames(1)


## Walk the player over every drop until all are picked up (or `seconds` pass).
func collect(seconds := 6.0) -> void:
	var t := 0.0
	while t < seconds and not loot_nodes().is_empty():
		var d: LootDrop = loot_nodes()[0]
		_p.teleport_to(Transform3D(Basis(), d.global_position))
		await frames(6)
		t += 0.1
		if is_instance_valid(d) and not d.is_queued_for_deletion() and (d.wait_for_leave or d._age < d.pickup_delay):
			await wait(0.2)
			t += 0.2


# --- Pure sheet maths ----------------------------------------------------------------------

func _sheet_tests() -> void:
	print("== Starting character")
	var s := CharacterSheet.new_character("Sheet", START)
	check(ItemDB.count() >= 19, "item database loaded %d items" % ItemDB.count())
	check(s.level == 1 and s.xp == 0 and s.attribute_points == 0, "starts at level 1 with no XP or points")
	check((s.equipment["weapon"] as ItemInstance).item.id == "travelers_sword", "starts with the Traveler's Sword")
	check((s.equipment["offhand"] as ItemInstance).item.id == "pinewood_buckler", "the round shield becomes the Pinewood Buckler")
	check(s.equipment["head"] != null and s.equipment["back"] != null, "helmet and cloak equipped")
	check(s.count_of("healing_draught") == 3, "three healing draughts in the pack")
	check(is_equal_approx(s.max_health(), 100.0), "max health 60 + 8 x 5 VIT = 100 (%.0f)" % s.max_health())
	check(is_equal_approx(s.max_stamina(), 105.0), "max stamina 75 + 5 x 5 END + 5 cloak = 105 (%.0f)" % s.max_stamina())
	check(is_equal_approx(s.damage(), 14.0), "damage = sword 14 at STR 5 (%.1f)" % s.damage())
	check(is_equal_approx(s.defense(), 7.0), "defence 3 + 3 + 1 = 7 (%.0f)" % s.defense())
	check(is_equal_approx(s.damage_taken_multiplier(), 50.0 / 57.0), "defence 7 lets %.0f%% of damage through" % (s.damage_taken_multiplier() * 100.0))
	check(is_equal_approx(s.carry_capacity(), 65.0) and s.carried_weight() < 10.0,
			"carrying %.1f of 65" % s.carried_weight())
	var two := CharacterSheet.new_character("Two", {"helmet": false, "cape": false, "shield": "spike", "weapon": "2h_sword"})
	check(two.weapon_kind() == "2h_sword" and two.equipment["offhand"] == null and two.equipment["head"] == null,
			"a greatsword start has no shield, and no helmet when it was hidden")

	print("== XP and levels")
	check(CharacterSheet.xp_for_level(1) == 60 and CharacterSheet.xp_for_level(4) == 480, "XP curve 60 x level^1.5")
	var ups := [0]
	s.leveled_up.connect(func(_l): ups[0] += 1)
	check(s.add_xp(59) == 0 and s.level == 1, "59 XP is not enough for level 2")
	check(s.add_xp(1) == 1 and s.level == 2 and s.xp == 0, "60 XP reaches level 2")
	check(s.attribute_points == 3, "a level grants 3 attribute points")
	var gained := s.add_xp(CharacterSheet.xp_for_level(2) + CharacterSheet.xp_for_level(3) + 10)
	check(gained == 2 and s.level == 4 and s.xp == 10, "a big XP gain can give several levels (Lv %d, %d XP)" % [s.level, s.xp])
	check(ups[0] == 3 and s.attribute_points == 9, "leveled_up fired for every level")
	check(s.xp_for_kill(45, 3) == 41, "a lower-level foe gives less XP (%d)" % s.xp_for_kill(45, 3))
	check(s.xp_for_kill(45, 8) == 63, "a stronger foe gives more XP (%d)" % s.xp_for_kill(45, 8))
	check(s.xp_for_kill(45, 30) == 68, "capped at 150%% (%d)" % s.xp_for_kill(45, 30))
	check(s.xp_for_kill(18, -50) == 2, "a trivial foe still gives a little")
	s.xp = 100
	check(s.lose_xp_fraction(0.1) == 10 and s.xp == 90, "defeat loses 10%% of current XP, never a level")

	print("== Attributes")
	var hp := s.max_health()
	check(s.spend_point("vitality") and s.attributes["vitality"] == 6 and s.attribute_points == 8, "spend a point on vitality")
	check(is_equal_approx(s.max_health(), hp + 8.0), "vitality adds 8 health")
	s.spend_point("strength")
	check(is_equal_approx(s.damage(), 14.0 * 1.04), "strength adds 4%% weapon damage (%.2f)" % s.damage())
	check(is_equal_approx(s.carry_capacity(), 68.0), "strength adds carry weight")
	var spd := s.attack_speed()
	s.spend_point("agility")
	check(s.attack_speed() > spd and s.stamina_regen_multiplier() > 1.0, "agility speeds up attacks and stamina regen")
	check(not s.spend_point("luck"), "an unknown attribute cannot be raised")
	s.attribute_points = 0
	check(not s.spend_point("endurance"), "no points, no raise")

	print("== Equipment")
	var e := CharacterSheet.new_character("Gear", START)
	e.add_item(item("militia_blade"))
	var bi := index_of(e, "militia_blade")
	check(e.equip_error(bi).contains("level 2"), "the Militia Blade needs level 2 (%s)" % e.equip_error(bi))
	check(e.equip_from(bi) != "" and (e.equipment["weapon"] as ItemInstance).item.id == "travelers_sword", "it stays in the pack")
	e.add_xp(60)
	check(e.equip_from(bi) == "" and is_equal_approx(e.damage(), 16.0), "equipped at level 2: damage 16 (%.1f)" % e.damage())
	check(index_of(e, "travelers_sword") >= 0, "the old sword went into the pack")
	e.add_item(item("climbers_greatsword"))
	check(e.equip_from(index_of(e, "climbers_greatsword")) == "" and e.weapon_kind() == "2h_sword", "equip a greatsword")
	check(e.equipment["offhand"] == null and index_of(e, "pinewood_buckler") >= 0, "the greatsword moves the shield into the pack")
	check(not e.has_shield() and e.appearance()["shield"] == "none", "no shield shown with a greatsword")
	check(e.equip_error(index_of(e, "pinewood_buckler")).contains("two-handed"), "a shield can't join a greatsword (%s)" % e.equip_error(index_of(e, "pinewood_buckler")))
	check(e.unequip("weapon") != "", "the weapon can't be taken off")
	var def := e.defense()
	check(e.unequip("head") == "" and e.equipment["head"] == null and e.defense() < def, "taking off the helmet lowers defence")
	check(e.appearance()["helmet"] == false, "and hides it on the model")
	check(e.unequip("head") != "", "nothing to take off twice")

	print("== Inventory")
	var inv := CharacterSheet.new_character("Pack", START)
	var used := CharacterSheet.INVENTORY_SIZE - inv.free_slots()
	inv.add_item(item("healing_draught", 4))
	check(inv.count_of("healing_draught") == 7 and CharacterSheet.INVENTORY_SIZE - inv.free_slots() == used,
			"draughts stack into the same slot")
	inv.add_item(item("healing_draught", 5))
	check(inv.count_of("healing_draught") == 12 and CharacterSheet.INVENTORY_SIZE - inv.free_slots() == used + 1,
			"a stack holds 10; the rest starts a new slot")
	var taken := inv.remove_at(index_of(inv, "healing_draught"), 2)
	check(taken.count == 2 and inv.count_of("healing_draught") == 10, "take two out of a stack")
	while inv.free_slots() > 0:
		inv.add_item(item("bone_charm"))
	check(not inv.can_add(item("knights_sallet")) and not inv.add_item(item("knights_sallet")), "a full pack refuses gear")
	check(inv.add_item(item("healing_draught", 1)), "but still tops up a partial stack")
	check(inv.unequip("back") == "Your pack is full.", "can't unequip into a full pack")

	print("== Weight")
	var w := CharacterSheet.new_character("Heavy", START)
	check(not w.is_overburdened(), "starting gear is light")
	for i in 10:
		w.add_item(item("tower_pavise"))
	check(w.is_overburdened(), "ten tower shields overburden (%.1f / %.0f)" % [w.carried_weight(), w.carry_capacity()])

	print("== Rarity")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var counts := [0, 0, 0, 0, 0, 0]
	for i in 20000:
		counts[Rarity.roll(rng)] += 1
	check(counts[0] > 11000 and counts[0] < 13000, "about 60%% common (%d / 20000)" % counts[0])
	check(counts[1] > counts[2] and counts[2] > counts[3] and counts[3] > counts[4], "rarer tiers are less common %s" % str(counts))
	var min_ok := true
	for i in 500:
		min_ok = min_ok and Rarity.roll(rng, Rarity.Tier.RARE) >= Rarity.Tier.RARE
	check(min_ok, "a minimum tier is respected")
	var rare := ItemInstance.create(ItemDB.get_item("militia_blade"), 1, Rarity.Tier.RARE)
	check(is_equal_approx(rare.stat("damage"), 20.0), "Rare multiplies base damage by 1.25 (%.1f)" % rare.stat("damage"))
	check(rare.display_name() == "Dawnhollow Militia Blade" and rare.colour() == Rarity.colour_of(Rarity.Tier.RARE), "rarity colours the name")
	var rolled_ok := true
	for i in 200:
		var r := ItemInstance.roll(ItemDB.get_item("militia_blade"), rng)
		rolled_ok = rolled_ok and r.bonuses.size() <= Rarity.bonus_count(r.rarity) and \
				(r.rarity == 0 or not r.bonuses.is_empty())
	check(rolled_ok, "rolled gear gets one bonus stat per tier above Common")
	check(ItemInstance.roll(ItemDB.get_item("travelers_sword"), rng, Rarity.Tier.EPIC).rarity == 0, "starter gear never rolls rarity")
	check(ItemInstance.roll(ItemDB.get_item("bone_shard"), rng, Rarity.Tier.EPIC).rarity == 0, "materials never roll rarity")

	print("== Loot tables")
	var thrall: LootTable = MINION.loot_table
	var sentinel: LootTable = WARRIOR.loot_table
	check(thrall != null and sentinel != null and MINION.xp_reward == 18 and WARRIOR.xp_reward == 45, "enemies carry XP and loot tables")
	var drops := 0
	var gold := 0
	var gold_range := Vector2i(1000, -1)
	for i in 1000:
		drops += sentinel.roll_items(rng).size()
		var g := thrall.roll_gold(rng)
		gold += g
		gold_range = Vector2i(mini(gold_range.x, g), maxi(gold_range.y, g))
	check(gold_range == Vector2i(2, 8), "Thrall gold stays in 2..8 (%s)" % str(gold_range))
	check(drops > 1100 and drops < 1700, "a Sentinel drops about 1.4 items (%d / 1000 kills)" % drops)
	check(gold > 4000 and gold < 6000, "a Thrall drops about 5 gold (%d / 1000)" % gold)

	print("== Save data")
	var src := CharacterSheet.new_character("Saver", START)
	src.add_xp(200)
	src.spend_point("agility")
	src.gold = 321
	src.add_item(ItemInstance.roll(ItemDB.get_item("lumen_sabre"), rng, Rarity.Tier.EPIC))
	var d := src.to_dict()
	var back := CharacterSheet.from_dict(JSON.parse_string(JSON.stringify(d)))
	check(JSON.stringify(back.to_dict()) == JSON.stringify(d), "to_dict -> JSON -> from_dict round-trips exactly")
	check(back.level == src.level and back.gold == 321 and is_equal_approx(back.damage(), src.damage()), "level, gold and stats survive")


# --- In the world --------------------------------------------------------------------------

func _world_tests() -> void:
	GameState.start_new_game("Tester", START)
	_floor = load(FLOOR_1).instantiate()
	_floor.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_floor)
	_p = _floor.player
	_terrain = _floor.get_node("Terrain")
	await wait(1.5)
	for c in _floor.get_node("Enemies").get_children():
		c.set_physics_process(false)
	_floor.get_node("Enemies").queue_free()
	for n in get_tree().get_nodes_in_group("enemy"):
		n.remove_from_group("enemy")
		n.queue_free()
	await frames(2)
	var sheet := GameState.character

	print("== Player uses the sheet")
	check(_p.sheet == sheet, "the player reads the GameState character")
	check(is_equal_approx(_p.health.max_health, 100.0) and is_equal_approx(_p.stamina.max_stamina, 105.0),
			"health and stamina come from the sheet (%.0f / %.0f)" % [_p.health.max_health, _p.stamina.max_stamina])
	sheet.attribute_points = 1
	sheet.spend_point("vitality")
	await frames(1)
	check(is_equal_approx(_p.health.max_health, 108.0), "spending vitality raises max health at once")

	print("== Kill rewards")
	await place_player(0.0)
	var foe := dummy(WARRIOR, at(0, -6))
	var table := foe.data.loot_table.duplicate() as LootTable
	table.drop_chance = 1.0
	table.rolls = 2
	table.gold_min = 10
	table.gold_max = 10
	table.items = [ItemDB.get_item("bone_shard")] as Array[ItemData]
	table.weights = PackedFloat32Array([1.0])
	foe.data.loot_table = table
	await frames(2)
	var xp_before := sheet.xp
	var expected := sheet.xp_for_kill(45, 3)
	foe.health.damage(foe.health.current + 10.0)
	await frames(2)
	check(sheet.xp == xp_before + expected, "killing a Sentinel gives %d XP (%d -> %d)" % [expected, xp_before, sheet.xp])
	check(_notices.has("+%d XP" % expected), "the XP gain is announced")
	var drops := loot_nodes()
	check(drops.size() == 3, "two item drops and a pile of gold pop out (%d)" % drops.size())
	await wait(0.8)
	var spread := true
	for dn in drops:
		var g := _terrain.height_at(dn.global_position.x, dn.global_position.z)
		spread = spread and absf(dn.global_position.y - g) < 0.6 and dn.global_position.distance_to(foe.global_position) < 3.0
	check(spread, "drops land on the ground around the body")
	await shot("r01_loot")
	var gold_before := sheet.gold
	_pickups.clear()
	await collect()
	check(loot_nodes().is_empty(), "walking over the drops picks them all up")
	check(sheet.gold == gold_before + 10, "gold goes into the purse (%d)" % sheet.gold)
	check(sheet.count_of("bone_shard") >= 2, "bone shards in the pack (%d)" % sheet.count_of("bone_shard"))
	check(_pickups.size() == 3, "each pickup is reported to the HUD feed (%d)" % _pickups.size())

	print("== Magnet and full pack")
	var shard_drop := _floor.spawn_drop(item("grave_dust"), 0, _p.global_position + Vector3(0.0, 0.8, 0.0), 0.0)
	await wait(1.6)
	check(not is_instance_valid(shard_drop) or shard_drop.is_queued_for_deletion(), "a drop within 2.6 m drifts to the player")
	var saved_inv := sheet.inventory.duplicate()
	for i in sheet.inventory.size():
		if sheet.inventory[i] == null:
			sheet.inventory[i] = item("bone_charm")
	_notices.clear()
	var blocked := _floor.spawn_drop(item("knights_sallet"), 0, _p.global_position + Vector3(0.5, 0.8, 0.0), 0.0)
	await wait(1.2)
	_p.teleport_to(Transform3D(Basis(), blocked.global_position))
	await wait(0.3)
	check(is_instance_valid(blocked) and not blocked.is_queued_for_deletion(), "a full pack leaves the item on the ground")
	check(_notices.any(func(n): return n.contains("pack is full")), "and says so")
	sheet.inventory = saved_inv
	await wait(0.3)
	check(not is_instance_valid(blocked) or blocked.is_queued_for_deletion(), "after making room it is picked up")
	await clear_loot()

	print("== Healing draught")
	await place_player(0.0)
	_p.health.damage(50.0)
	var hp := _p.health.current
	var draughts := sheet.count_of("healing_draught")
	await tap("use_potion")
	check(is_equal_approx(_p.health.current, hp + 40.0), "a draught heals 40 (%.0f -> %.0f)" % [hp, _p.health.current])
	check(sheet.count_of("healing_draught") == draughts - 1, "and is used up")
	check(_p.model.current_clip() == "Use_Item", "the drinking animation plays")
	await tap("use_potion")
	check(sheet.count_of("healing_draught") == draughts - 1, "drinking has a short cooldown")
	await wait(1.8)
	_p.health.restore_full()
	_notices.clear()
	await tap("use_potion")
	check(sheet.count_of("healing_draught") == draughts - 1 and _notices.has("You are already at full health."),
			"no drinking at full health")
	var keep := sheet.inventory.duplicate()
	for i in sheet.inventory.size():
		var inst: ItemInstance = sheet.inventory[i]
		if inst and inst.item.kind == ItemData.Kind.CONSUMABLE:
			sheet.inventory[i] = null
	_p.health.damage(10.0)
	check(_p.drink_potion() == "You have no healing draughts.", "no draughts left: a clear message")
	sheet.inventory = keep
	_p.health.restore_full()

	print("== Skills")
	await place_player(0.0)
	var target := dummy(MINION, at(0, -2.4))
	target.health.set_max(800.0)
	await frames(2)
	_p.stamina.restore_full()
	var st := _p.stamina.current
	await tap("skill_1")
	check(_p.state == Player.State.ATTACK and _p.model.current_clip() != "", "Gale Thrust starts (%s)" % _p.model.current_clip())
	check(_p.stamina.current <= st - 18.0 + 0.5, "it costs 18 stamina")
	check(_p.skill_cooldowns[0] > 5.0, "and goes on a 6 s cooldown")
	await wait(1.4)
	check(target.health.current < 800.0, "the thrust hits the target (%.0f / 800)" % target.health.current)
	check(_p.use_skill(0).contains("not ready"), "it can't be used again during the cooldown")
	check(_p.use_skill(1).contains("level 3"), "Whirling Ember is locked until level 3")
	check(_p.use_skill(2).contains("level 5"), "Second Wind is locked until level 5")
	await shot("r02_skill")
	sheet.add_xp(CharacterSheet.xp_for_level(sheet.level) - sheet.xp)
	sheet.add_xp(CharacterSheet.xp_for_level(sheet.level))
	sheet.add_xp(CharacterSheet.xp_for_level(sheet.level))
	sheet.add_xp(CharacterSheet.xp_for_level(sheet.level))
	await frames(2)
	check(sheet.level == 5 and _level_events.has(5), "levels reach the HUD and player (Lv %d)" % sheet.level)
	check(is_equal_approx(_p.health.current, _p.health.max_health), "a level-up refills health")
	await wait(1.0)
	_p.stamina.restore_full()
	var hp_before := target.health.current
	check(_p.use_skill(1) == "", "Whirling Ember unlocked at level 3+")
	await wait(1.4)
	check(target.health.current < hp_before, "the spin hits")
	await wait(0.4)
	_p.health.damage(60.0)
	_p.stamina.current = 5.0
	var low := _p.health.current
	check(_p.use_skill(2) == "", "Second Wind can be used")
	check(_p.health.current >= low + _p.health.max_health * 0.35 - 0.5, "it heals 35%% (%.0f -> %.0f)" % [low, _p.health.current])
	check(is_equal_approx(_p.stamina.current, _p.stamina.max_stamina), "and refills stamina")
	await wait(2.4)
	check(_p.use_skill(3).contains("level 8"), "Sundering Quake waits for level 8")
	target.queue_free()
	_p.health.restore_full()

	print("== Overburdened")
	await place_player(0.0)
	_p.stamina.restore_full()
	await tap("dodge")
	var light_cost := _p.stamina.max_stamina - _p.stamina.current
	await wait(1.2)
	var heavy_items: Array[ItemInstance] = []
	while not sheet.is_overburdened():
		var hv := item("tower_pavise")
		sheet.add_item(hv)
		heavy_items.append(hv)
	_p.stamina.restore_full()
	await tap("dodge")
	var heavy_cost := _p.stamina.max_stamina - _p.stamina.current
	check(heavy_cost > light_cost * 1.7, "overburdened dodges cost double (%.0f vs %.0f)" % [heavy_cost, light_cost])
	await wait(1.2)
	for i in sheet.inventory.size():
		if sheet.inventory[i] in heavy_items:
			sheet.inventory[i] = null
	sheet.changed.emit()

	print("== Character menu")
	var menu := _floor.character_menu
	await send("character_menu")
	check(menu.is_open() and get_tree().paused, "I opens the character menu and pauses the game")
	check(not _floor.pause_menu.is_open(), "the pause menu stays closed")
	await shot("r03_menu")
	sheet.add_item(item("warden_breaker", 1, Rarity.Tier.EPIC))
	var wb := index_of(sheet, "warden_breaker")
	check(menu._pack_icons[wb].glyph == "greatsword" and menu._pack_icons[wb].border == Rarity.colour_of(Rarity.Tier.EPIC),
			"pack slots show the item icon in its rarity colour")
	menu._select_pack(wb)
	check(menu._d_name.text.begins_with("Warden-Breaker") and menu._d_stats.text.contains("Damage"), "details show the selected item")
	check(menu._d_stats.text.contains("(+"), "and compare it with the equipped weapon")
	check(menu.primary_action() == "" and _p.uses_greatsword(), "Equip puts the greatsword in the knight's hands")
	check(not _p.has_shield() and index_of(sheet, "pinewood_buckler") >= 0, "the shield went to the pack")
	check(sheet.weapon_glow().a > 0.0, "an Epic weapon glows")
	menu._select_slot("weapon")
	check(menu._d_primary.disabled, "the weapon slot can't be emptied")
	menu._select_slot("head")
	check(menu.primary_action() == "" and sheet.equipment["head"] == null, "Unequip takes off the helmet")
	menu._select_pack(index_of(sheet, "knights_sallet"))
	check(menu.primary_action() == "" and sheet.equipment["head"] != null, "and Equip puts it back")
	var points := sheet.attribute_points
	var str_before: int = sheet.attributes["strength"]
	menu.spend("strength")
	check(sheet.attributes["strength"] == str_before + 1 and sheet.attribute_points == points - 1, "the + button spends a point")
	_p.health.damage(30.0)
	var hp_menu := _p.health.current
	menu._select_pack(index_of(sheet, "healing_draught"))
	check(menu.primary_action() == "" and _p.health.current > hp_menu, "Use drinks a draught from the menu")
	menu._select_pack(index_of(sheet, "bone_shard"))
	var shards := sheet.count_of("bone_shard")
	await send("item_drop")
	check(sheet.count_of("bone_shard") == 0 and shards > 0, "Drop empties that slot")
	var dropped := loot_nodes()
	check(dropped.size() == 1 and dropped[0].wait_for_leave, "and the stack lies on the ground")
	await send("pause")
	check(not menu.is_open() and not get_tree().paused and not _floor.pause_menu.is_open(),
			"Esc closes the menu without opening the pause menu")
	await wait(1.0)
	check(loot_nodes().size() == 1, "a dropped item is not picked straight back up")
	_p.teleport_to(Transform3D(Basis(), at(8, 0)))
	await wait(0.4)
	_p.teleport_to(Transform3D(Basis(), dropped[0].global_position))
	await wait(1.0)
	check(sheet.count_of("bone_shard") == shards, "after walking away and back, it can be picked up")
	await send("character_menu")
	await send("character_menu")
	check(not menu.is_open() and not get_tree().paused, "I toggles the menu closed again")
	await send("pause")
	check(_floor.pause_menu.is_open(), "Esc still opens the pause menu in play")
	await send("character_menu")
	check(not menu.is_open(), "the character menu can't open over the pause menu")
	_floor.pause_menu.close()
	await frames(2)

	print("== HUD")
	var hud := _floor.hud
	check(hud._xp_text.text.begins_with("Lv %d" % sheet.level), "the HUD shows the level (%s)" % hud._xp_text.text)
	check(hud._action_bar._skill_icons.size() == 4 and hud._action_bar._potion != null, "four skill slots and a potion slot")
	hud._action_bar.refresh()
	check(not hud._action_bar._skill_icons[2].locked and hud._action_bar._skill_icons[3].locked, "Sundering Quake shows as locked")
	check(hud._action_bar._potion.count == sheet.count_of("healing_draught") + sheet.count_of("greater_healing_draught"),
			"the potion slot counts draughts (%d)" % hud._action_bar._potion.count)
	check(hud._feed.get_child_count() > 0, "the pickup feed has lines")
	await shot("r04_hud")

	print("== Defeat penalty")
	sheet.xp = 100
	_p.health.damage(_p.health.current + 1.0)
	await wait(_floor.defeat_respawn_delay + 0.6)
	_floor.death_screen.choose("here")
	await frames(2)
	check(not _p.is_dead(), "the player wakes at the Waystone")
	check(sheet.xp == 90, "defeat costs 10%% of current XP (%d)" % sheet.xp)
	check(_notices.has("Lost 10 XP."), "and says how much")
