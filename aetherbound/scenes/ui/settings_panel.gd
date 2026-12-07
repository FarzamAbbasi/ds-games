## Settings window shared by the title screen and the pause menu. Edits the Settings autoload
## live (so the camera reacts as you drag) and writes user://settings.cfg when closed.
class_name SettingsPanel
extends PanelContainer

signal closed

@onready var _grid: GridContainer = %Grid
@onready var _back: Button = %BackButton

var _first_control: Control


func _ready() -> void:
	_back.pressed.connect(close)
	_slider("Mouse sensitivity", "mouse_sensitivity", 0.02, 1.0, 0.01)
	_slider("Controller look speed", "stick_sensitivity", 40.0, 400.0, 5.0)
	_slider("Field of view", "camera_fov", 55.0, 100.0, 1.0)
	_check("Invert camera Y", "invert_y")
	_check("Fullscreen  (F11)", "fullscreen")
	_check("V-Sync", "vsync")
	_check("Show FPS  (F3)", "show_fps")
	_slider("Master volume", "master_volume", 0.0, 1.0, 0.05)
	_slider("Music", "music_volume", 0.0, 1.0, 0.05)
	_slider("Sound effects", "sfx_volume", 0.0, 1.0, 0.05)
	_slider("Ambience", "ambience_volume", 0.0, 1.0, 0.05)


func open() -> void:
	for row in _grid.get_children():
		if row is HBoxContainer:
			(row.get_meta("slider") as HSlider).set_value_no_signal(Settings.get(row.get_meta("setting")))
		elif row is CheckBox:
			(row as CheckBox).set_pressed_no_signal(Settings.get(row.get_meta("setting")))
	_refresh_value_labels()
	visible = true
	_first_control.grab_focus()


func close() -> void:
	Settings.save_settings()
	Settings.apply_video()
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func _label(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = 260
	_grid.add_child(l)


func _slider(text: String, key: String, lo: float, hi: float, step: float) -> void:
	_label(text)
	var row := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size.x = 260
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var value := Label.new()
	value.custom_minimum_size.x = 60
	s.value_changed.connect(func(v: float) -> void:
		Settings.set(key, v)
		if key.ends_with("_volume"):
			AudioManager.apply_volumes()
		_refresh_value_labels())
	row.add_child(s)
	row.add_child(value)
	_grid.add_child(row)
	row.set_meta("setting", key)
	row.set_meta("slider", s)
	if _first_control == null:
		_first_control = s


func _check(text: String, key: String) -> void:
	_label(text)
	var c := CheckBox.new()
	c.set_meta("setting", key)
	c.toggled.connect(func(on: bool) -> void:
		Settings.set(key, on)
		if key == "fullscreen" or key == "vsync":
			Settings.apply_video())
	_grid.add_child(c)


func _refresh_value_labels() -> void:
	for row in _grid.get_children():
		if row is HBoxContainer:
			var s: HSlider = row.get_meta("slider")
			var value := row.get_child(1) as Label
			var key := str(row.get_meta("setting"))
			if key.ends_with("_volume"):
				value.text = "%d%%" % roundi(s.value * 100.0)
			else:
				value.text = ("%.2f" % s.value) if s.max_value <= 1.0 else str(int(s.value))
