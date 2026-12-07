## Milestone 2 combat test. Drives the real Floor 1 scene, player and enemies with simulated input.
## Run:   godot --path . res://tests/combat_test.tscn                    (opens a window)
##        godot --path . res://tests/combat_test.tscn -- --shots=/tmp/x  (also saves screenshots)
##        godot --headless --path . res://tests/combat_test.tscn         (no window, no screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const ENEMY_SCENE := preload("res://scenes/characters/enemies/enemy.tscn")
const MINION := preload("res://data/enemies/skeleton_minion.tres")
const WARRIOR := preload("res://data/enemies/skeleton_warrior.tres")
## Open meadow east of the north road, outside every safe zone and away from the camps.
const ARENA := Vector2(38.0, -32.0)

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _terrain: IslandTerrain
var _hits: Array[Array] = []          # [target, info] from EventBus.damage_dealt
var _killed: Array[Node3D] = []
var _died := 0
var _respawn_reasons: Array[String] = []
var _lock_events := 0


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes have their own test (story_test)
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	EventBus.damage_dealt.connect(func(t, i): _hits.append([t, i]))
	EventBus.enemy_killed.connect(func(e): _killed.append(e))
	EventBus.player_died.connect(func(): _died += 1)
	EventBus.player_respawned.connect(func(r): _respawn_reasons.append(r))
	EventBus.lock_target_changed.connect(func(_t): _lock_events += 1)
	await _run()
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
	print("  shot  %s  (%d fps)" % [shot_name, Engine.get_frames_per_second()])


func tap(action: String) -> void:
	Input.action_press(action)
	await frames(2)
	Input.action_release(action)


func ground(x: float, z: float) -> Vector3:
	return Vector3(x, _terrain.height_at(x, z) + 0.1, z)


## Arena point offset from ARENA by (dx, dz), on the ground.
func at(dx: float, dz: float) -> Vector3:
	return ground(ARENA.x + dx, ARENA.y + dz)


func place_player(face_yaw := 0.0) -> void:
	_p.teleport_to(Transform3D(Basis(Vector3.UP, face_yaw), at(0, 0)))
	await frames(3)


## A training dummy: a real Enemy whose AI is switched off, so it only reacts to hits.
func dummy(data: EnemyData, pos: Vector3, block := -1.0) -> Enemy:
	var d := data.duplicate() as EnemyData
	if block >= 0.0:
		d.block_chance = block
	var e := ENEMY_SCENE.instantiate() as Enemy
	e.data = d
	_floor.add_child(e)
	e.global_position = pos
	e.home = pos
	e.facing = (_p.global_position - pos).normalized()
	e.facing.y = 0.0
	e.facing = e.facing.normalized()
	e.visual.rotation.y = atan2(e.facing.x, e.facing.z)
	e.set_physics_process(false)
	return e


## A full AI enemy facing the player.
func live_enemy(data: EnemyData, pos: Vector3) -> Enemy:
	var e := ENEMY_SCENE.instantiate() as Enemy
	e.data = data.duplicate()
	_floor.add_child(e)
	e.global_position = pos
	e.home = pos
	var f := _p.global_position - pos
	f.y = 0.0
	e.facing = f.normalized()
	return e


func fake_hit(from: Node3D, amount := 10.0, heavy := false) -> DamageInfo:
	var info := DamageInfo.new()
	info.amount = amount
	info.is_heavy = heavy
	info.knockback = 1.0
	info.source = from
	var d := _p.global_position - from.global_position
	d.y = 0.0
	info.direction = d.normalized()
	info.position = _p.global_position
	_p.hurtbox.receive(info)
	return info


func last_hit_on(target: Node3D) -> DamageInfo:
	for i in range(_hits.size() - 1, -1, -1):
		if _hits[i][0] == target:
			return _hits[i][1]
	return null


func clear_enemies() -> void:
	for n in get_tree().get_nodes_in_group("enemy"):
		n.remove_from_group("enemy")
		n.queue_free()
	await frames(2)


func _run() -> void:
	GameState.start_new_game("Tester", {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"})
	_floor = load(FLOOR_1).instantiate()
	_floor.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_floor)
	_p = _floor.player
	_terrain = _floor.get_node("Terrain")
	await wait(1.5)

	print("== Enemy camps on Floor 1")
	var enemies := get_tree().get_nodes_in_group("enemy")
	check(enemies.size() == 14, "six camps spawned 14 enemies (%d)" % enemies.size())
	var grounded := 0
	for e in enemies:
		var en := e as Enemy
		var gap := en.global_position.y - _terrain.height_at(en.global_position.x, en.global_position.z)
		if en.is_on_floor() or absf(gap) < 1.0:
			grounded += 1
	check(grounded == enemies.size(), "every enemy stands on the ground (%d/%d)" % [grounded, enemies.size()])
	var camp: EnemySpawner = _floor.get_node("Enemies/RuinsSentinels")
	_p.teleport_to(Transform3D(Basis(Vector3.UP, deg_to_rad(90.0)), ground(camp.global_position.x + 7.0, camp.global_position.z)))
	await wait(1.0)
	await shot("c01_ruins_camp")
	for c in _floor.get_node("Enemies").get_children():
		c.set_physics_process(false)
	_floor.get_node("Enemies").queue_free()
	await clear_enemies()

	print("== Light combo")
	await place_player(0.0)
	var target := dummy(MINION, at(0, -1.9))
	target.health.set_max(500.0)
	await frames(2)
	var stamina_before := _p.stamina.current
	await tap("attack_light")
	check(_p.state == Player.State.ATTACK, "light attack starts an attack")
	check(_p.model.current_clip() == "1H_Melee_Attack_Slice_Diagonal", "first swing plays Slice_Diagonal (%s)" % _p.model.current_clip())
	check(_p.stamina.current < stamina_before - 10.0, "attacking costs stamina (%.0f -> %.0f)" % [stamina_before, _p.stamina.current])
	var clips: Array[String] = [_p.model.current_clip()]
	for i in 2:
		await wait(0.2)
		await tap("attack_light")              # pressed during the swing: queued and chained
		for f in 60:
			await frames(1)
			if _p.model.current_clip() != clips[-1]:
				break
		clips.append(_p.model.current_clip())
	check(clips == ["1H_Melee_Attack_Slice_Diagonal", "1H_Melee_Attack_Slice_Horizontal", "1H_Melee_Attack_Stab"],
			"three-hit combo chains (%s)" % ", ".join(clips))
	await shot("c02_combo")
	await wait(1.2)
	var light_hits := _hits.filter(func(h): return h[0] == target and h[1].result == DamageInfo.Result.HIT)
	check(light_hits.size() == 3, "each swing of the combo hits once (%d hits)" % light_hits.size())
	check(target.health.current < 500.0 - 35.0, "the dummy lost health (%.0f / 500)" % target.health.current)
	check(_p.state == Player.State.GROUND, "control returns after the combo")

	print("== Heavy attack and stagger")
	var before := target.health.current
	target._poise_damage = 0.0
	await tap("attack_heavy")
	check(_p.model.current_clip() == "1H_Melee_Attack_Chop", "heavy attack plays Chop")
	await wait(1.2)
	var heavy_dmg := before - target.health.current
	var light_dmg := float(light_hits[0][1].final_amount)
	check(heavy_dmg > light_dmg * 1.8, "heavy hits harder than light (%.0f vs %.0f)" % [heavy_dmg, light_dmg])
	check(target.state == Enemy.State.STAGGER or target._state_t < 2.0, "heavy poise damage staggers a thrall")
	target._stagger(1.5)
	await tap("attack_light")
	await wait(0.6)
	var crit := last_hit_on(target)
	check(crit != null and crit.critical, "hitting a staggered enemy is a critical hit")
	await wait(0.8)

	print("== Stamina")
	_p.stamina.current = 0.0
	var exhausted := [false]
	_p.stamina.exhausted.connect(func(): exhausted[0] = true, CONNECT_ONE_SHOT)
	await tap("attack_light")
	check(_p.state == Player.State.GROUND and exhausted[0], "no stamina, no attack (bar flashes)")
	await wait(1.6)
	check(_p.stamina.current > 10.0, "stamina regenerates (%.0f)" % _p.stamina.current)
	_p.stamina.restore_full()

	print("== Killing an enemy")
	var victim := dummy(MINION, at(0, -1.9))
	target.queue_free()
	target.remove_from_group("enemy")
	await frames(2)
	var swings := 0
	while not victim.is_dead() and swings < 12:
		_p.stamina.restore_full()
		await tap("attack_light")
		await wait(0.75)
		swings += 1
	check(victim.is_dead(), "a Hollow Thrall dies after %d light attacks" % swings)
	check(_killed.has(victim), "EventBus.enemy_killed fired")
	check(_floor.hud.get_node("%Toast").text == "Hollow Thrall defeated", "HUD announces the kill")
	check(not victim.hurtbox.is_active() or not victim.hurtbox.monitorable, "dead enemies cannot be hit")
	await shot("c03_kill")
	await wait(Enemy.CORPSE_TIME + 2.0)
	check(not is_instance_valid(victim), "the corpse sinks and is removed")

	print("== Lock-on")
	await place_player(0.0)
	_p.camera_rig.snap_to_target(0.0)
	var left := dummy(WARRIOR, at(-3.5, -9.0))
	var right := dummy(MINION, at(3.5, -9.0))
	await frames(5)
	_lock_events = 0
	await tap("lock_target")
	check(_p.lock_target != null, "lock-on picks a target")
	check(_lock_events == 1, "EventBus.lock_target_changed fired")
	await wait(1.2)
	var to := _p.lock_target.global_position - _p.global_position
	var want_yaw := atan2(-to.x, -to.z)
	check(absf(angle_difference(_p.camera_rig.yaw, want_yaw)) < 0.15, "camera turns toward the target")
	var frame_name: String = _floor.hud.get_node("%TargetName").text
	check(_floor.hud.get_node("%TargetFrame").visible and frame_name.begins_with(_p.lock_target.display_name()),
			"target frame shows %s" % frame_name)
	await shot("c04_lock_on")
	var first := _p.lock_target
	var cam := _p.camera_rig.camera()
	var other_side := 1 if cam.unproject_position(first.aim_point()).x < cam.unproject_position((right if first == left else left).aim_point()).x else -1
	_p.camera_rig.target_switch_requested.emit(other_side)
	await frames(2)
	check(_p.lock_target != null and _p.lock_target != first, "flicking sideways switches target")
	var second := _p.lock_target
	second.health.damage(9999.0)
	await frames(3)
	check(_p.lock_target == first, "when the target dies, the lock moves to the next enemy")
	Input.action_press("move_right")
	await wait(0.6)
	Input.action_release("move_right")
	check(_p.model.current_clip() == "Running_Strafe_Right", "moving sideways while locked strafes (%s)" % _p.model.current_clip())
	await tap("lock_target")
	check(_p.lock_target == null and _p.camera_rig.lock_target == null, "pressing lock again releases the target")
	await clear_enemies()
	await wait(0.3)

	print("== Enemy AI: notice, chase, attack")
	await place_player(0.0)
	_p.health.restore_full()
	var hunter := live_enemy(MINION, at(0, -11.0))
	var noticed := false
	for i in 40:
		await wait(0.1)
		if hunter.state in [Enemy.State.ALERT, Enemy.State.CHASE, Enemy.State.ATTACK]:
			noticed = true
			break
	check(noticed, "the thrall notices the player at 11 m")
	var closed := false
	for i in 50:
		await wait(0.1)
		if hunter.global_position.distance_to(_p.global_position) < hunter.data.attack_range + 0.3:
			closed = true
			break
	check(closed, "it chases into attack range")
	var hp := _p.health.current
	for i in 80:
		await wait(0.1)
		if _p.health.current < hp:
			break
	check(_p.health.current < hp, "its attack damages the player (%.0f -> %.0f)" % [hp, _p.health.current])
	check(last_hit_on(_p) != null and last_hit_on(_p).result == DamageInfo.Result.HIT, "the hit is reported for damage numbers")
	await frames(2)
	check(_floor.hud.get_node("%HealthBar").ratio < 1.0, "the HUD health bar drops")
	await shot("c05_enemy_attack")

	print("== Blocking a real attack")
	_p.health.restore_full()
	_p.stamina.restore_full()
	if _p.lock_target == null:
		await tap("lock_target")              # face the enemy wherever it circles to
	check(_p.lock_target == hunter, "locked on to the attacking thrall")
	await wait(0.6)
	Input.action_press("block")
	await wait(0.4)
	check(_p.state == Player.State.BLOCK, "holding block raises the guard")
	var blocked: DamageInfo = null
	var start_hits := _hits.size()
	for i in 80:
		await wait(0.1)
		for j in range(start_hits, _hits.size()):
			if _hits[j][0] == _p:
				blocked = _hits[j][1]
		if blocked:
			break
	await shot("c06_block")
	Input.action_release("block")
	check(blocked != null and blocked.result == DamageInfo.Result.BLOCKED, "the enemy's swing is blocked")
	check(blocked != null and blocked.final_amount <= ceili(blocked.amount * Player.BLOCK_PASS_SHIELD) + 1,
			"a shield block lets only a little damage through (%d of %.0f)" % [blocked.final_amount if blocked else -1, blocked.amount if blocked else 0.0])
	check(_p.stamina.current < _p.stamina.max_stamina, "blocking costs stamina")
	hunter.set_physics_process(false)
	await wait(0.3)

	print("== Parry")
	_p.health.restore_full()
	Input.action_press("block")
	await frames(3)
	hp = _p.health.current
	var parry := fake_hit(hunter, 12.0)
	check(parry.result == DamageInfo.Result.PARRIED, "blocking just before the hit parries it")
	check(_p.health.current == hp, "a parry takes no damage")
	check(hunter.state == Enemy.State.STAGGER, "the attacker is staggered by the parry")
	Input.action_release("block")
	await wait(0.4)

	print("== Dodge invulnerability")
	_p.stamina.restore_full()
	hp = _p.health.current
	Input.action_press("move_left")
	await frames(1)
	await tap("dodge")
	Input.action_release("move_left")
	var dodge_info := fake_hit(hunter, 12.0)
	check(dodge_info.result == DamageInfo.Result.EVADED and _p.health.current == hp, "hits pass through the start of a roll")
	await wait(0.6)
	var after_roll := fake_hit(hunter, 12.0)
	check(after_roll.result == DamageInfo.Result.HIT and _p.health.current < hp, "after the roll the player can be hit again")
	await wait(0.6)

	print("== Enemy guard")
	await clear_enemies()
	await place_player(0.0)
	_p.stamina.restore_full()
	var guard := dummy(WARRIOR, at(0, -1.9), 1.0)
	await frames(3)
	await tap("attack_light")
	await wait(0.8)
	check(last_hit_on(guard) != null and last_hit_on(guard).result == DamageInfo.Result.BLOCKED, "a shielded sentinel blocks light attacks")
	await wait(0.6)
	_p.stamina.restore_full()
	await tap("attack_heavy")
	await wait(1.2)
	check(last_hit_on(guard) != null and last_hit_on(guard).result == DamageInfo.Result.GUARD_BREAK, "a heavy attack breaks its guard")
	check(guard.state == Enemy.State.STAGGER or guard._state_t < 1.0, "a broken guard staggers it")
	await clear_enemies()

	print("== Greatsword")
	# Weapons now come from the character sheet: put a greatsword in the pack and equip it.
	var sheet := GameState.character
	sheet.add_item(ItemInstance.create(ItemDB.get_item("climbers_greatsword")))
	var gs_index := -1
	for i in sheet.inventory.size():
		var it: ItemInstance = sheet.inventory[i]
		if it and it.item.id == "climbers_greatsword":
			gs_index = i
	check(sheet.equip_from(gs_index) == "", "the greatsword can be equipped from the pack")
	await frames(1)
	check(not _p.has_shield(), "the greatsword uses both hands (no shield)")
	await place_player(0.0)
	var front := dummy(MINION, at(0, -2.0))
	var behind := dummy(MINION, at(0, 2.0))
	front.health.set_max(500.0)
	behind.health.set_max(500.0)
	await frames(3)
	_p.stamina.restore_full()
	await tap("attack_light")
	var gclips: Array[String] = [_p.model.current_clip()]
	for i in 2:
		await wait(0.25)
		await tap("attack_light")              # queued during the swing
		for f in 90:
			await frames(1)
			if _p.model.current_clip() != gclips[-1]:
				break
		gclips.append(_p.model.current_clip())
	await wait(1.4)
	check(gclips == ["2H_Melee_Attack_Slice", "2H_Melee_Attack_Stab", "2H_Melee_Attack_Spin"],
			"greatsword combo (%s)" % ", ".join(gclips))
	check(behind.health.current < 500.0, "the spinning finisher also hits the enemy behind")
	# Back to the sword and shield for the rest of the run.
	for slot_item in [["climbers_greatsword", "travelers_sword"], ["", "pinewood_buckler"]]:
		for i in sheet.inventory.size():
			var it: ItemInstance = sheet.inventory[i]
			if it and it.item.id == slot_item[1]:
				sheet.equip_from(i)
				break
	check(_p.has_shield() and not _p.uses_greatsword(), "sword and shield re-equipped")
	await clear_enemies()

	print("== Safe zone")
	await place_player(0.0)
	_p.health.restore_full()
	var chaser := live_enemy(MINION, at(0, -6.0))
	for i in 30:
		await wait(0.1)
		if chaser.state == Enemy.State.CHASE:
			break
	check(chaser.state in [Enemy.State.CHASE, Enemy.State.ATTACK, Enemy.State.ALERT], "the thrall is chasing")
	_floor.respawn_player()
	await wait(0.8)
	check(_p.in_safe_zone, "the player is in Dawnhollow")
	check(chaser.state == Enemy.State.RETURN or chaser.state == Enemy.State.IDLE, "the enemy gives up at the safe zone")
	var immune := fake_hit(chaser, 50.0)
	check(immune.result == DamageInfo.Result.IMMUNE and _p.health.current == _p.health.max_health, "nothing can hurt the player in a safe zone")
	await clear_enemies()

	print("== Defeat and respawn")
	await place_player(0.0)
	var killer := dummy(WARRIOR, at(0, -2.0))
	await frames(3)
	_died = 0
	_p.health.damage(_p.health.current - 5.0)
	fake_hit(killer, 40.0)
	check(_p.is_dead() and _died == 1, "health 0 kills the player (EventBus.player_died)")
	check(_p.model.current_clip() == "Death_A", "the death animation plays")
	await wait(1.5)
	check(_floor.death_screen.is_open(), "the death screen appears")
	await shot("c07_defeat")
	await tap("attack_light")
	check(_p.state == Player.State.DEAD, "a defeated player cannot act")
	await wait(_floor.defeat_respawn_delay)
	check(_floor.death_screen.has_choices() and _floor.death_screen.choices[0] == "here", "it offers to rise at the Waystone first")
	check(_p.is_dead(), "and waits for a choice")
	_floor.death_screen.choose("here")
	await frames(2)
	check(not _p.is_dead() and _p.health.current == _p.health.max_health, "the player is revived with full health")
	check(_p.global_position.distance_to(_floor.spawn_waystone.spawn_point.global_position) < 1.5, "...at the Waystone")
	check(_respawn_reasons.has("defeated"), "EventBus.player_respawned(\"defeated\") fired")
	await clear_enemies()
	await wait(1.0)
	check(Engine.time_scale == 1.0, "hit-stop always restores normal time")
