## Pause menu (Esc / Options). Pauses the scene tree; this node keeps running (PROCESS_MODE_ALWAYS).
class_name PauseMenu
extends CanvasLayer

@onready var _root: Control = $Root
@onready var _info: Label = %InfoLabel
@onready var _resume: Button = %ResumeButton
@onready var _settings_button: Button = %SettingsButton
@onready var _title_button: Button = %TitleButton
@onready var _quit: Button = %QuitButton
@onready var _menu: Control = %MenuPanel
@onready var _settings: SettingsPanel = %SettingsPanel

var multiplayer_button: Button
var multiplayer_panel: MultiplayerPanel


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.visible = false
	_resume.pressed.connect(close)
	_settings_button.pressed.connect(_open_settings)
	_title_button.pressed.connect(_to_title)
	_quit.pressed.connect(func() -> void: SaveManager.save_and_quit())
	_settings.closed.connect(_on_settings_closed)
	# Multiplayer (Milestone 9): a button under Settings and its panel.
	multiplayer_button = Button.new()
	multiplayer_button.name = "MultiplayerButton"
	multiplayer_button.text = "Multiplayer"
	multiplayer_button.custom_minimum_size = _settings_button.custom_minimum_size
	_settings_button.add_sibling(multiplayer_button)
	multiplayer_button.pressed.connect(_open_multiplayer)
	_menu.offset_top -= 30
	_menu.offset_bottom += 30
	multiplayer_panel = MultiplayerPanel.new()
	multiplayer_panel.name = "MultiplayerPanel"
	_root.add_child(multiplayer_panel)
	multiplayer_panel.bind(Net)
	multiplayer_panel.closed.connect(_on_multiplayer_closed)


func is_open() -> bool:
	return _root.visible


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause") or SceneLoader.is_loading():
		return
	if multiplayer_panel.visible:
		return   # the panel closes itself
	get_viewport().set_input_as_handled()
	if is_open():
		close()
	else:
		open()


func open() -> void:
	get_tree().paused = true
	_root.visible = true
	_menu.visible = true
	_settings.visible = false
	multiplayer_panel.visible = false
	var minutes := int(GameState.play_time / 60.0)
	_info.text = "%s%s  ·  Floor %d  ·  Played %dh %02dm\n%s" % [GameState.character_name,
			"  ·  Hardcore" if GameState.hardcore else "", GameState.current_floor, minutes / 60, minutes % 60,
			saved_text()]
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_resume.grab_focus()
	EventBus.pause_changed.emit(true)


func close() -> void:
	_root.visible = false
	get_tree().paused = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	EventBus.pause_changed.emit(false)


func _open_settings() -> void:
	_menu.visible = false
	_settings.open()


func _open_multiplayer() -> void:
	_menu.visible = false
	multiplayer_panel.open()


func _on_multiplayer_closed() -> void:
	_menu.visible = true
	multiplayer_button.grab_focus()


func _on_settings_closed() -> void:
	_menu.visible = true
	_settings_button.grab_focus()


## "Saved 2 min ago" / "Not saved yet" / "No save slot" for the info line.
func saved_text() -> String:
	if SaveManager.current_slot < 0:
		return "No save slot (started from the editor)"
	if SaveManager.last_saved_at <= 0.0:
		return "Slot %d  ·  not saved yet this session" % (SaveManager.current_slot + 1)
	var ago := int(Time.get_unix_time_from_system() - SaveManager.last_saved_at)
	var when := "just now" if ago < 60 else ("%d min ago" % (ago / 60) if ago < 3600 else "%d h ago" % (ago / 3600))
	return "Slot %d  ·  saved %s" % [SaveManager.current_slot + 1, when]


func _to_title() -> void:
	_root.visible = false
	get_tree().paused = false
	SaveManager.save_game("quit")
	GameState.return_to_title()
