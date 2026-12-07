## Player preferences (controls, camera, video, audio volumes). Saved to user://settings.cfg and applied on startup.
extends Node

signal changed

const PATH := "user://settings.cfg"

var mouse_sensitivity := 0.25      # degrees per pixel of mouse motion
var stick_sensitivity := 160.0     # degrees per second at full right-stick tilt
var invert_y := false
var camera_fov := 70.0
var fullscreen := false
var vsync := true
var show_fps := false
var master_volume := 0.9
var music_volume := 0.7
var sfx_volume := 0.85
var ambience_volume := 0.7


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	apply_video()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_fullscreen"):
		fullscreen = not fullscreen
		apply_video()
		save_settings()
	elif event.is_action_pressed("toggle_fps"):
		show_fps = not show_fps
		save_settings()


func apply_video() -> void:
	# Window mode cannot be changed in headless runs (tests); skip quietly there.
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	mouse_sensitivity = clampf(cfg.get_value("controls", "mouse_sensitivity", mouse_sensitivity), 0.02, 1.0)
	stick_sensitivity = clampf(cfg.get_value("controls", "stick_sensitivity", stick_sensitivity), 40.0, 400.0)
	invert_y = bool(cfg.get_value("controls", "invert_y", invert_y))
	camera_fov = clampf(cfg.get_value("video", "camera_fov", camera_fov), 55.0, 100.0)
	fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
	vsync = bool(cfg.get_value("video", "vsync", vsync))
	show_fps = bool(cfg.get_value("video", "show_fps", show_fps))
	master_volume = clampf(cfg.get_value("audio", "master", master_volume), 0.0, 1.0)
	music_volume = clampf(cfg.get_value("audio", "music", music_volume), 0.0, 1.0)
	sfx_volume = clampf(cfg.get_value("audio", "sfx", sfx_volume), 0.0, 1.0)
	ambience_volume = clampf(cfg.get_value("audio", "ambience", ambience_volume), 0.0, 1.0)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("controls", "stick_sensitivity", stick_sensitivity)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("video", "camera_fov", camera_fov)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("video", "show_fps", show_fps)
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("audio", "ambience", ambience_volume)
	cfg.save(PATH)
	changed.emit()
