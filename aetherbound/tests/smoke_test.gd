## Milestone 1 smoke test. Drives the real scenes with simulated input and checks the results.
## Run:   godot --path . res://tests/smoke_test.tscn                    (opens a window)
##        godot --path . res://tests/smoke_test.tscn -- --shots=/tmp/x  (also saves screenshots)
## Exit code 0 = all checks passed. Works headless too (godot --headless ...), minus screenshots.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const MENU := "res://scenes/menus/main_menu.tscn"

var _failures := 0
var _shots := ""
var _floor: FloorBase


func _ready() -> void:
	StoryDirector.enabled = false          # cutscenes have their own test (story_test)
	SaveManager.save_dir = "user://test_saves/"   # never touch real saves
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	await _run()
	print("\n%s: %d check(s) failed" % ["FAILED" if _failures else "ALL PASSED", _failures])
	get_tree().quit(1 if _failures else 0)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		_failures += 1


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func shot(name: String) -> void:
	if _shots == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(name + ".png"))
	print("  shot  %s  (%d fps)" % [name, Engine.get_frames_per_second()])


func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _run() -> void:
	print("== Main menu")
	var menu: Node = load(MENU).instantiate()
	add_child(menu)
	await wait(1.5)
	check(menu.knight.current_clip() == "Idle", "title knight plays Idle")
	await shot("01_title")
	menu.begin_button.pressed.emit()
	menu.weapon_option.select(1)
	menu.weapon_option.item_selected.emit(1)
	check(menu.shield_option.disabled, "greatsword disables the shield choice")
	var two_handed: Node3D = menu.knight.find_child("2H_Sword", true, false)
	check(two_handed.visible, "greatsword appears on the preview knight")
	menu.weapon_option.select(0)
	menu.weapon_option.item_selected.emit(0)
	menu.name_edit.text = "Tester"
	await wait(1.2)
	await shot("02_create")
	var appearance: Dictionary = menu.current_appearance()
	menu.queue_free()
	await get_tree().process_frame

	print("== Floor 1")
	GameState.start_new_game("Tester", appearance)
	var t0 := Time.get_ticks_msec()
	_floor = load(FLOOR_1).instantiate()
	_floor.process_mode = Node.PROCESS_MODE_PAUSABLE     # this test node itself runs while paused
	add_child(_floor)
	print("  floor built in %d ms" % (Time.get_ticks_msec() - t0))
	var p := _floor.player
	await wait(1.0)
	check(p.is_on_floor(), "player stands on the ground at the Waystone")
	check(_floor.hud.get_node("%NameLabel").text == "Tester", "HUD shows the character name")
	check(_floor.hud.current_zone != null and _floor.hud.current_zone.zone_name == "Dawnhollow", "HUD reports the Dawnhollow safe zone")
	await shot("03_spawn")

	print("== Locomotion")
	p.camera_rig.yaw = PI                            # face south, away from the Waystone
	await wait(0.2)
	var start := p.global_position
	Input.action_press("move_forward")
	await wait(1.2)
	var run_speed := flat(p.velocity).length()
	Input.action_release("move_forward")
	check(absf(run_speed - p.run_speed) < 0.6, "runs at about %.1f m/s (got %.2f)" % [p.run_speed, run_speed])
	check(flat(p.global_position - start).length() > 4.0, "moved forward %.1f m" % flat(p.global_position - start).length())
	check(p.model.current_clip() == "Running_A", "plays the run animation (%s)" % p.model.current_clip())
	await wait(0.6)
	check(flat(p.velocity).length() < 0.3, "stops when input is released")
	check(p.model.current_clip() == "Idle", "returns to Idle")

	Input.action_press("move_forward")
	Input.action_press("sprint")
	await wait(1.0)
	var sprint_speed := flat(p.velocity).length()
	check(sprint_speed > p.run_speed + 1.5, "sprint is faster than running (%.2f m/s)" % sprint_speed)
	await shot("04_sprint")
	Input.action_release("sprint")
	Input.action_release("move_forward")
	await wait(0.6)

	Input.action_press("move_forward", 0.35)
	await wait(1.0)
	var walk_speed := flat(p.velocity).length()
	Input.action_release("move_forward")
	check(walk_speed > 0.4 and walk_speed < 3.0, "a light stick tilt walks (%.2f m/s)" % walk_speed)
	await wait(0.5)

	print("== Camera-relative movement")
	p.camera_rig.yaw = PI * 0.5                      # camera now looks toward -X
	Input.action_press("move_forward")
	await wait(0.6)
	var dir := flat(p.velocity).normalized()
	Input.action_release("move_forward")
	check(dir.dot(Vector3(-1, 0, 0)) > 0.95, "'forward' follows the camera (%s)" % dir)
	await wait(0.2)
	check(p.facing.dot(Vector3(-1, 0, 0)) > 0.95, "character turns to face movement")
	await wait(0.5)

	print("== Jump")
	var ground_y := p.global_position.y
	var peak := ground_y
	Input.action_press("jump")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("jump")
	for i in 60:
		await get_tree().physics_frame
		peak = maxf(peak, p.global_position.y)
	check(peak - ground_y > 1.2, "jump rises %.2f m" % (peak - ground_y))
	await wait(1.0)
	check(p.is_on_floor() and p.state == Player.State.GROUND, "lands back on the ground")

	print("== Dodge roll")
	var before := p.global_position
	Input.action_press("move_right")
	await get_tree().physics_frame
	Input.action_press("dodge")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("dodge")
	check(p.state == Player.State.DODGE, "dodge starts a roll")
	await shot("05_dodge")
	await wait(0.6)
	Input.action_release("move_right")
	var rolled := flat(p.global_position - before).length()
	check(rolled > 3.5 and rolled < 7.5, "roll covers %.1f m" % rolled)
	await wait(0.3)
	check(p.state == Player.State.GROUND, "roll ends back in control")

	print("== Zones and landmarks")
	var terrain: IslandTerrain = _floor.get_node("Terrain")
	p.teleport_to(Transform3D(Basis(), Vector3(10, terrain.height_at(10, -110) + 1.0, -110)))
	p.camera_rig.snap_to_target(0.0)
	await wait(1.2)
	check(_floor.hud.current_zone.zone_name == "Warden's Keep", "entering the keep updates the zone (%s)" % _floor.hud.current_zone.zone_name)
	check(not _floor.hud.current_zone.is_safe_zone, "the keep is not a safe zone")
	await shot("06_keep")
	p.teleport_to(Transform3D(Basis(), Vector3(-95, terrain.height_at(-95, -20) + 1.0, -20)))
	p.camera_rig.snap_to_target(deg_to_rad(80.0))
	await wait(1.5)
	await shot("07_ruins")
	p.teleport_to(Transform3D(Basis(), Vector3(70, terrain.height_at(70, 60) + 1.0, 60)))
	p.camera_rig.snap_to_target(deg_to_rad(-120.0))
	await wait(1.5)
	await shot("08_lake")
	check(get_tree().get_nodes_in_group("poi").size() == 4, "four landmarks on the compass")

	print("== Falling off the floor")
	p.teleport_to(Transform3D(Basis(), Vector3(0, terrain.height_at(0, 185) + 2.0, 185)))
	p.camera_rig.snap_to_target(PI)
	await wait(0.8)
	await shot("09_edge")
	p.global_position = Vector3(0, -60, 250)
	await wait(0.3)
	var spawn := _floor.spawn_waystone.spawn_point.global_position
	check(p.global_position.distance_to(spawn) < 1.5, "falling below the floor returns you to the Waystone")
	await wait(1.0)
	check(_floor.hud.current_zone.zone_name == "Dawnhollow", "back in the safe zone after respawn")

	print("== Pause menu")
	_floor.pause_menu.open()
	check(get_tree().paused, "pause menu pauses the game")
	var frozen := p.global_position
	Input.action_press("move_forward")
	await get_tree().create_timer(0.5, true).timeout
	check(p.global_position.distance_to(frozen) < 0.01, "player cannot move while paused")
	await shot("10_pause")
	Input.action_release("move_forward")
	_floor.pause_menu.close()
	check(not get_tree().paused, "resume unpauses")

	print("== Performance")
	p.camera_rig.snap_to_target(0.0)
	await wait(2.0)
	var fps := Engine.get_frames_per_second()
	print("  %d fps at the Waystone (%s)" % [fps, RenderingServer.get_video_adapter_name()])
	if DisplayServer.get_name() != "headless":
		check(fps >= 60, "at least 60 fps")
	await shot("11_town")
