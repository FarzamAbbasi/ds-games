## The client half of the Milestone 12 test (shared enemies). shared_test.tscn starts this in a
## second Godot process, exactly like another player's game: it loads Floor 1, joins the host,
## and plays against the host's enemies. Its checks are written as JSON to --result=PATH, which
## the host test reads and reports.
## Run by shared_test; by hand: godot --headless --path . res://tests/shared_client.tscn -- --port=N --result=user://r.json
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const START := {"helmet": false, "cape": true, "shield": "none", "weapon": "2h_sword"}

var _results: Array = []
var _result_path := "user://shared_client_result.json"
var _port := 0
var _floor: FloorBase
var _p: Player


func _ready() -> void:
	StoryDirector.enabled = false
	SaveManager.save_dir = "user://test_saves_client/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			_port = int(a.trim_prefix("--port="))
		elif a.begins_with("--result="):
			_result_path = a.trim_prefix("--result=")
	get_tree().current_scene = null
	GameState.start_new_game("Visitor", START, false)
	await _run()
	_finish()


func check(ok: bool, what: String) -> void:
	_results.append([ok, what])
	print(("  ok    " if ok else "  FAIL  ") + what)


func _finish() -> void:
	var f := FileAccess.open(_result_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_results))
		f.close()
	GameState.in_game = false
	Net.leave()
	get_tree().quit(0)


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func until(cond: Callable, timeout := 10.0) -> bool:
	var t := 0.0
	while not cond.call() and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()


func copies() -> Array:
	return _floor.net_enemies.copies.values().filter(func(c: NetEnemy) -> bool: return is_instance_valid(c))


func _nearest_living() -> NetEnemy:
	var best: NetEnemy = null
	for c: NetEnemy in copies():
		if c.is_dead():
			continue
		if best == null or c.global_position.distance_to(_p.global_position) < best.global_position.distance_to(_p.global_position):
			best = c
	return best


func _run() -> void:
	SceneLoader.change_scene(FLOOR_1, null)
	await get_tree().process_frame
	await until(func() -> bool: return not SceneLoader.is_loading(), 30.0)
	await wait(0.8)
	_floor = get_tree().current_scene as FloorBase
	_p = _floor.player
	var own := _floor.net_enemies.local_enemies().size()
	check(own > 0, "offline, Floor 1 runs its own skeletons (%d)" % own)

	Net.join_game("127.0.0.1", _port)
	var joined := await until(func() -> bool: return Net.status == "connected")
	check(joined, "joined the host on port %d" % _port)
	if not joined:
		return
	var shared := await until(func() -> bool: return _floor.net_enemies.shared)
	check(shared, "the host is on Floor 1 too: its enemies are shared here")
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(_floor.net_enemies.local_enemies().is_empty(), "this game's own skeletons are gone")
	var all_suspended := true
	var camps: Array[Vector3] = []
	for n in get_tree().get_nodes_in_group("enemy_spawner"):
		all_suspended = all_suspended and (n as EnemySpawner).suspended
		camps.append((n as Node3D).global_position)
	check(all_suspended and camps.size() > 0, "every camp is suspended (%d)" % camps.size())

	# Walk (teleport) to the nearest camp: the host's skeletons there come into range.
	camps.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(_p.global_position) < b.distance_to(_p.global_position))
	var camp := camps[0]
	var q := PhysicsRayQueryParameters3D.create(camp + Vector3.UP * 60, camp + Vector3.DOWN * 60, 1)
	var hit := _floor.get_world_3d().direct_space_state.intersect_ray(q)
	var spot: Vector3 = (hit["position"] as Vector3) if not hit.is_empty() else camp
	_p.health.set_max(100000.0)
	_p.teleport_to(Transform3D(Basis(), spot + Vector3(3, 0.3, 3)))
	_floor.net_avatars.mark_teleport()
	var seen := await until(func() -> bool: return copies().size() > 0)
	check(seen, "copies of the host's skeletons appear (%d)" % copies().size())
	if not seen:
		return
	var c: NetEnemy = copies()[0]
	for other: NetEnemy in copies():
		if other.global_position.distance_to(_p.global_position) < c.global_position.distance_to(_p.global_position):
			c = other
	check(c.is_in_group("enemy") and c.data != null and c.data.resource_path.begins_with("res://data/enemies/"),
			"a copy is an ordinary enemy here (%s)" % c.data.display_name)
	await wait(0.5)
	check(c.global_position.distance_to(spot) < 40.0, "it stands where the host's skeleton is")

	# The host's skeletons attack this player; the hits arrive here as hurts.
	_p.global_position = c.global_position + Vector3(1.5, 0.3, 0)
	_floor.net_avatars.mark_teleport()
	var hurt := await until(func() -> bool: return _p.health.current < _p.health.max_health, 25.0)
	check(hurt, "the host's skeletons fight this player (health %d / %d)" % [_p.health.current, _p.health.max_health])

	# Hit the copy until it dies: the host applies the hits and credits the kill.
	var xp_before := GameState.character.xp + GameState.character.level * 100000
	var kills_before := int(GameState.stats.get("kills", 0))
	var t := 0.0
	var switched := 0
	while t < 40.0 and not (is_instance_valid(c) and c.credited):
		# Keep at a living copy (the one picked may die to something else or leave range).
		if not is_instance_valid(c) or c.is_dead():
			c = _nearest_living()
			switched += 1
			if c == null:
				await wait(0.3)
				t += 0.3
				continue
		_p.global_position = c.global_position + Vector3(1.2, 0.3, 0)
		_floor.net_avatars.mark_teleport()
		await wait(0.1)              # let the host see where this player now stands
		var info := DamageInfo.new()
		info.amount = 150.0
		info.poise_damage = 20.0
		info.knockback = 1.0
		info.source = _p
		info.direction = (c.global_position - _p.global_position).normalized()
		c.take_hit(info)
		await wait(0.2)
		t += 0.3
	check(is_instance_valid(c) and c.credited and c.is_dead(),
			"the copy dies when the host's skeleton does, with the kill credited (%.0f s, %d switches)" % [t, switched])
	await wait(0.6)
	var xp_after := GameState.character.xp + GameState.character.level * 100000
	check(xp_after > xp_before, "the kill gives XP here")
	check(int(GameState.stats.get("kills", 0)) == kills_before + 1, "and counts as one kill")

	Net.leave()
	var back := await until(func() -> bool: return not _floor.net_enemies.shared)
	await wait(0.5)
	check(back and copies().is_empty(), "leaving the game removes the copies")
	var refilled := await until(func() -> bool: return _floor.net_enemies.local_enemies().size() > 0, 5.0)
	check(refilled, "and this game's own camps fill again (%d)" % _floor.net_enemies.local_enemies().size())
