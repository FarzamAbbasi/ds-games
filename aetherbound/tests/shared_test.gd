## Milestone 12 test: shared enemies in multiplayer.
## This game hosts on Floor 1 (its player waits in the safe camp). Then:
##   1. A client session in this process ("Xan", like net_test's clients) stands next to a
##      skeleton and checks the protocol from the client's side: snapshots (only enemies in
##      range, only in the host's scene), the skeleton turning on Xan and its hits arriving as
##      hurts, Xan's hits applied, bad hits refused (too big, NaN, wrong types, unknown enemy,
##      too far away, too many per second), a parry, boss ground attacks relayed, kill credit
##      for the player who hit it only, then shared with the party.
##   2. A second Godot process (tests/shared_client.tscn) joins as a real game: its camps are
##      emptied and copies of the host's skeletons appear, they fight it, it kills one with
##      credit (XP) while the host earns nothing, and leaving brings its own skeletons back.
##   3. A boss copy, as a client shows one: the boss bar, phases, and the credit for its defeat
##      (the defeat flag and the next floor).
## Run:   godot --headless --path . res://tests/shared_test.tscn
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}

var _failures := 0
var _floor: FloorBase
var _p: Player
var _port := 0
var _x: NetSession
var _snaps: Array = []
var _hurts: Array = []
var _aoes: Array = []
var _credits: Array[int] = []
var _party_kills: Array[String] = []
var _host_kills := 0


func _ready() -> void:
	StoryDirector.enabled = false
	SaveManager.save_dir = "user://test_saves/"
	get_tree().current_scene = null
	_port = 29000 + randi() % 3000
	GameState.start_new_game("Warden", START, false)
	EventBus.enemy_killed.connect(func(_e: Node3D) -> void: _host_kills += 1)
	await _setup()
	await _protocol_tests()
	await _credit_tests()
	await _process_tests()
	await _boss_copy_tests()
	GameState.in_game = false
	Net.leave()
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


func ne() -> NetEnemies:
	return _floor.net_enemies


## Xan's state at `pos` (a teleport: the test moves Xan around freely).
func move_x(pos: Vector3, scene := "floor_001") -> void:
	_x.send_state({"scene": scene, "pos": pos, "yaw": 0.0, "clip": "Idle", "upper": "", "hp": 1.0, "dead": false,
			"floor": 1, "safe": false}, true)


## The latest snapshot entry Xan got for enemy `id`, or [].
func x_entry(id: int) -> Array:
	if _snaps.is_empty():
		return []
	for e: Array in _snaps.back():
		if int(e[0]) == id:
			return e
	return []


func hit(id: int, amount := 40.0) -> void:
	_x.send_hit(id, [amount, 10.0, 1.0, false, Vector3.FORWARD])


## A living skeleton of Floor 1, away from the camp, the nearest to `from`.
func skeleton_near(from: Vector3, skip: Array = []) -> Enemy:
	var best: Enemy = null
	for e in ne().local_enemies():
		if e.is_dead() or e is Boss or skip.has(e):
			continue
		if best == null or e.global_position.distance_to(from) < best.global_position.distance_to(from):
			best = e
	return best


# --- Setup ---------------------------------------------------------------------------------

func _setup() -> void:
	print("== Hosting Floor 1")
	SceneLoader.change_scene(FLOOR_1, null)
	await get_tree().process_frame
	await until(func() -> bool: return not SceneLoader.is_loading(), 30.0)
	await wait(0.8)
	_floor = get_tree().current_scene as FloorBase
	_p = _floor.player
	check(_floor.net_enemies != null and _floor.net_enemies.get_parent() == _floor, "the floor has a NetEnemies node")
	check(_p.is_in_group("climber") and not _p.can_be_targeted(), "the host's player is a climber, safe in camp")
	check(Net.host_game(_port) == OK and Net.is_host(), "hosting on port %d" % _port)
	_x = NetSession.new()
	_x.name = "Client_Xan"
	get_tree().root.add_child(_x)
	_x.enemies_received.connect(func(s: Array) -> void: _snaps.append(s))
	_x.hurt_received.connect(func(id: int, d: Array) -> void: _hurts.append([id, d]))
	_x.aoe_received.connect(func(d: Array) -> void: _aoes.append(d))
	_x.credit_received.connect(func(id: int) -> void: _credits.append(id))
	_x.party_kill.connect(func(enemy_id: String, _f: String) -> void: _party_kills.append(enemy_id))
	_x.join("127.0.0.1", _port, {"name": "Xan", "level": 6, "appearance": {}})
	check(await until(func() -> bool: return _x.status == "connected"), "Xan joins")
	await until(func() -> bool: return Net.roster.has(_x.my_id) and String(Net.roster[1].get("scene", "")) == "floor_001")
	check(_x.host_scene() == "floor_001", "Xan knows the host is on Floor 1")


# --- Protocol, from a client session ---------------------------------------------------------

func _protocol_tests() -> void:
	print("== Snapshots")
	var e := skeleton_near(_p.global_position + Vector3(60, 0, 0))
	check(e != null, "a skeleton to fight (%s)" % (e.data.display_name if e else "none"))
	var spot := e.global_position + Vector3(2.0, 0.2, 0.0)
	move_x(spot)
	check(await until(func() -> bool: return _snaps.size() >= 3), "Xan receives snapshots (%d)" % _snaps.size())
	var id := ne().net_id(e)
	check(e.shared and e.has_meta("net_id"), "the skeleton is shared, with id %d" % id)
	var en := x_entry(id)
	check(en.size() == 9 and en[1] == e.data_path and String(en[1]).begins_with("res://data/enemies/") and (en[2] as Vector3).distance_to(e.global_position) < 3.0,
			"its entry: data %s, position" % (en[1] if en.size() > 1 else "?"))
	check(absf(float(en[6]) - e.health.ratio()) < 0.01 and int(en[7]) & NetEnemy.FLAG_DEAD == 0, "health ratio and flags")
	var far := 0
	for x: Array in _snaps.back():
		if (x[2] as Vector3).distance_to(spot) > NetEnemies.RANGE + 5.0:
			far += 1
	check(far == 0 and (_snaps.back() as Array).size() < ne().local_enemies().size(),
			"only enemies within %d m are sent (%d of %d)" % [NetEnemies.RANGE, (_snaps.back() as Array).size(), ne().local_enemies().size()])

	print("== The skeleton fights Xan")
	var avatar: RemoteClimber = _floor.net_avatars.avatars.get(_x.my_id)
	check(avatar != null and avatar.targetable and avatar.is_in_group("climber") and avatar.can_be_targeted(),
			"on the host, Xan's climber can be fought")
	check(await until(func() -> bool: return e.target == avatar and e.in_combat(), 8.0), "the skeleton turns on Xan, not the host")
	check(await until(func() -> bool: return _hurts.size() > 0, 12.0), "its swings reach Xan's game as hurts (%d)" % _hurts.size())
	if _hurts.size() > 0:
		var h: Array = _hurts[0]
		var src := ne().enemy_by_id(int(h[0]))
		check(src != null and src.shared and (h[1] as Array).size() == 6 and float(h[1][0]) > 0.0,
				"a hurt names the shared skeleton that swung (%s) and the damage (%.0f)" % [src.data.display_name if src else "?", float(h[1][0])])
	move_x(spot, "floor_001")
	await wait(0.3)

	print("== Xan's hits")
	var applied := ne().hits_applied
	var hp := e.health.current
	hit(id, 25.0)
	check(await until(func() -> bool: return ne().hits_applied == applied + 1), "a hit within reach is applied")
	check(e.health.current < hp or e.is_staggered() or e.state == Enemy.State.HIT, "and hurts the skeleton (%.0f -> %.0f)" % [hp, e.health.current])
	check(e.remote_hitters.has(_x.my_id) and not e.local_hit, "the skeleton remembers Xan hit it")
	applied = ne().hits_applied
	_x.send_hit(id, [99999.0, 10.0, 1.0, false, Vector3.FORWARD])
	_x.send_hit(id, [NAN, 10.0, 1.0, false, Vector3.FORWARD])
	_x.send_hit(id, ["40", 10.0, 1.0, false, Vector3.FORWARD])
	_x.send_hit(id, [40.0, 10.0, 1.0, false])
	_x.send_hit(987654, [40.0, 10.0, 1.0, false, Vector3.FORWARD])
	_x.send_hit(id, [-5.0, 10.0, 1.0, false, Vector3.FORWARD])
	await wait(0.5)
	check(ne().hits_applied == applied, "too big, NaN, wrong types, missing fields, unknown enemy and negative hits are refused")
	move_x(e.global_position + Vector3(40, 0.2, 0))
	await wait(0.3)
	hit(id)
	await wait(0.4)
	check(ne().hits_applied == applied, "a hit from 40 m away is refused")
	await wait(1.1)
	move_x(e.global_position + Vector3(1.5, 0.2, 0))
	await wait(0.3)
	for i in 25:
		hit(id, 1.0)
	await wait(0.5)
	var burst := ne().hits_applied - applied
	check(burst <= NetSession.HIT_RATE and burst > 0, "a flood of hits is limited to %d a second (%d applied)" % [NetSession.HIT_RATE, burst])
	await wait(1.1)
	move_x(e.global_position + Vector3(1.5, 0.2, 0))
	await wait(0.3)
	_x.send_parry(id)
	check(await until(func() -> bool: return e.is_staggered() or e.is_dead()), "a parry staggers the host's skeleton")

	print("== Boss ground attacks")
	var a := AoeTelegraph.spawn(_floor, e.global_position, 3.0, 1.2, 50.0, e)
	EventBus.aoe_spawned.emit(a)
	check(await until(func() -> bool: return _aoes.size() > 0), "a ground attack here is sent to Xan")
	if _aoes.size() > 0:
		var d: Array = _aoes[0]
		check((d[0] as Vector3).distance_to(a.global_position) < 0.1 and is_equal_approx(float(d[1]), 3.0)
				and is_equal_approx(float(d[3]), 50.0) and int(d[4]) == id, "with its place, size, damage and source")

	print("== Other scenes")
	var n := _snaps.size()
	move_x(Vector3(0, 0, 0), "crypt")
	await wait(0.6)
	var n2 := _snaps.size()
	await wait(0.6)
	check(_snaps.size() == n2, "Xan in the crypt gets no Floor 1 snapshots (%d then %d)" % [n2, _snaps.size()])
	check(not avatar or not is_instance_valid(avatar) or not avatar.is_in_group("climber"), "and can't be fought here")
	move_x(spot)
	await until(func() -> bool: return _snaps.size() > n2)


# --- Kill credit -----------------------------------------------------------------------------

func _kill(e: Enemy) -> void:
	var id := ne().net_id(e)
	var t := 0.0
	while not e.is_dead() and t < 15.0:
		move_x(e.global_position + Vector3(1.5, 0.2, 0))
		await wait(0.12)
		hit(id, 300.0)
		await wait(0.25)
		t += 0.37
	await wait(0.4)


func _credit_tests() -> void:
	print("== Kill credit")
	var e := skeleton_near(_p.global_position + Vector3(60, 0, 0))
	var id := ne().net_id(e)
	var xp := GameState.character.xp
	var kills := _host_kills
	await _kill(e)
	check(e.is_dead() and _credits.has(id), "Xan kills the skeleton and gets the credit")
	check(_host_kills == kills and GameState.character.xp == xp, "the host, who didn't fight and isn't Xan's party, earns nothing")
	await wait(0.3)
	check(not _party_kills.has(e.data.id), "no separate party message (the host credits shared kills)")
	var dead := x_entry(id)
	check(dead.is_empty() or int(dead[7]) & NetEnemy.FLAG_DEAD, "the snapshot shows it dead")

	print("== Party credit")
	Net.invite(_x.my_id)
	await until(func() -> bool: return _x.pending_invites.has(1))
	_x.answer_invite(1, true)
	check(await until(func() -> bool: return Net.my_party() == 1 and _x.my_party() == 1), "the host and Xan form a party")
	var f := skeleton_near(_p.global_position + Vector3(60, 0, 0), [e])
	var fid := ne().net_id(f)
	kills = _host_kills
	await _kill(f)
	check(f.is_dead() and _credits.has(fid), "Xan kills another and gets the credit")
	check(_host_kills == kills + 1, "the host, Xan's party member here, earns it too")
	check(not _party_kills.has(f.data.id), "and nobody is credited twice")
	Net.leave_party()
	await until(func() -> bool: return Net.my_party() == 0)
	_x.leave()
	_x.queue_free()
	await wait(0.5)


# --- A real second game ----------------------------------------------------------------------

func _process_tests() -> void:
	print("== A second game joins (separate process)")
	var result := "user://shared_client_result_%d.json" % _port
	DirAccess.remove_absolute(ProjectSettings.globalize_path(result))
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "res://tests/shared_client.tscn",
			"--", "--port=%d" % _port, "--result=%s" % result]
	var pid := OS.create_process(OS.get_executable_path(), args)
	check(pid > 0, "started the client game (pid %d)" % pid)
	var joined := await until(func() -> bool: return Net.roster.size() == 2, 40.0)
	check(joined, "it joins")
	var id := 0
	for k: int in Net.roster:
		if k != 1:
			id = k
	check(Net.player_name(id) == "Visitor", "as Visitor")
	var xp := GameState.character.xp
	var kills := _host_kills
	var hit_by := await until(func() -> bool:
		for e in ne().local_enemies():
			if e.remote_hitters.has(id):
				return true
		return false, 60.0)
	check(hit_by, "its hits land on the host's skeletons")
	var killed := await until(func() -> bool:
		for e in ne().local_enemies():
			if e.remote_hitters.has(id) and e.is_dead():
				return true
		return false, 40.0)
	check(killed, "and one of them dies here")
	check(_host_kills == kills and GameState.character.xp == xp, "the host earns nothing from it")
	var done := await until(func() -> bool: return not OS.is_process_running(pid), 60.0)
	check(done, "the client game finishes")
	if not done:
		OS.kill(pid)
	var text := FileAccess.get_file_as_string(result)
	var parsed: Variant = JSON.parse_string(text)
	check(parsed is Array and (parsed as Array).size() >= 10, "its results come back (%d checks)" % ((parsed as Array).size() if parsed is Array else 0))
	if parsed is Array:
		for r: Variant in parsed:
			check(bool(r[0]), "client: " + String(r[1]))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(result))


# --- A boss copy (what a client shows during a shared boss fight) ---------------------------

func _boss_copy_tests() -> void:
	print("== A boss copy")
	var data := load("res://data/bosses/first_warden.tres") as BossData
	var c := (load(NetEnemies.NET_ENEMY_SCENE) as PackedScene).instantiate() as NetEnemy
	c.data = data
	c.net_id = 500
	_floor.add_child(c)
	await frames(2)
	check(c.boss == data and c.is_in_group("enemy") and not c.is_in_group("boss"), "a copy of Varkhal is an enemy with boss data")
	var engaged := [false]
	var phases: Array[int] = []
	var cb := func(b: Node3D) -> void: engaged[0] = b == c
	EventBus.boss_engaged.connect(cb)
	var pcb := func(_b: Node3D, i: int) -> void: phases.append(i)
	EventBus.boss_phase_changed.connect(pcb)
	var at := _p.global_position + Vector3(0, 0, -12)
	c.push([500, data.resource_path, at, 0.0, "Idle", "", 1.0, 0, 0])
	await frames(2)
	check(not engaged[0] and not _floor.hud.boss_bar.visible, "dormant: no boss bar")
	c.push([500, data.resource_path, at, 0.0, "Idle", "", 0.9, NetEnemy.FLAG_ENGAGED | NetEnemy.FLAG_FIGHTING, 0])
	await frames(2)
	check(engaged[0] and _floor.hud.boss_bar.visible and "VARKHAL" in _floor.hud.boss_bar._name.text.to_upper(), "engaged: the boss bar shows Varkhal")
	check(is_equal_approx(c.health.ratio(), 0.9), "with the host's health (%.2f)" % c.health.ratio())
	c.push([500, data.resource_path, at, 0.0, "Idle", "", 0.5, NetEnemy.FLAG_ENGAGED | NetEnemy.FLAG_ENRAGED, 1])
	await frames(2)
	check(phases == [1] and "II" in _floor.hud.boss_bar._phase.text and c.enraged, "phase 2 and enraged (%s)" % _floor.hud.boss_bar._phase.text)
	GameState.highest_floor_unlocked = 1
	var kills := _host_kills
	c.credit()
	await frames(2)
	check(c.is_dead() and _host_kills == kills + 1, "credit: the copy dies and the kill counts here")
	check(GameState.has_flag("boss:first_warden") and GameState.highest_floor_unlocked == 2, "the defeat flag is set and Floor 2 unlocks")
	EventBus.boss_engaged.disconnect(cb)
	EventBus.boss_phase_changed.disconnect(pcb)
	c.queue_free()
	await frames(2)
