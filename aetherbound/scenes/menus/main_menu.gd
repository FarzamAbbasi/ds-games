## Title screen: 3D vignette of the knight on a floating island, main buttons,
## character creation (name + appearance, previewed live), settings and credits.
extends Node3D

const SHIELD_KEYS := ["round", "badge", "rectangle", "spike", "none"]
const SHIELD_NAMES := ["Round shield", "Crested shield", "Tower shield", "Spiked shield", "No shield"]
const WEAPON_KEYS := ["1h_sword", "2h_sword"]
const WEAPON_NAMES := ["Arming sword", "Greatsword"]

@onready var knight: KnightModel = $KnightModel
@onready var pivot: Node3D = $CameraPivot
@onready var main_buttons: Control = %MainButtons
@onready var begin_button: Button = %BeginButton
@onready var settings_button: Button = %SettingsButton
@onready var credits_button: Button = %CreditsButton
@onready var quit_button: Button = %QuitButton
@onready var create_panel: Control = %CreatePanel
@onready var name_edit: LineEdit = %NameEdit
@onready var helmet_check: CheckBox = %HelmetCheck
@onready var cape_check: CheckBox = %CapeCheck
@onready var shield_option: OptionButton = %ShieldOption
@onready var weapon_option: OptionButton = %WeaponOption
@onready var enter_button: Button = %EnterButton
@onready var create_back: Button = %CreateBackButton
@onready var credits_panel: Control = %CreditsPanel
@onready var credits_back: Button = %CreditsBackButton
@onready var settings_panel: SettingsPanel = %SettingsPanel

var _t := 0.0


func _ready() -> void:
	GameState.in_game = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for n in SHIELD_NAMES:
		shield_option.add_item(n)
	for n in WEAPON_NAMES:
		weapon_option.add_item(n)
	_load_appearance_controls(GameState.appearance)
	name_edit.text = GameState.character_name if GameState.character_name != "Wanderer" else ""

	begin_button.pressed.connect(_show_panel.bind(create_panel))
	settings_button.pressed.connect(_open_settings)
	credits_button.pressed.connect(_show_panel.bind(credits_panel))
	quit_button.pressed.connect(func() -> void: get_tree().quit())
	create_back.pressed.connect(_show_main)
	credits_back.pressed.connect(_show_main)
	settings_panel.closed.connect(_show_main)
	enter_button.pressed.connect(_begin_adventure)
	name_edit.text_submitted.connect(func(_text: String) -> void: _begin_adventure())
	for c in [helmet_check, cape_check]:
		c.toggled.connect(func(_on: bool) -> void: _preview())
	for o in [shield_option, weapon_option]:
		o.item_selected.connect(func(_i: int) -> void: _preview())
	_show_main()
	knight.play("Idle")


func _process(delta: float) -> void:
	_t += delta
	pivot.rotation.y = sin(_t * 0.12) * 0.35
	knight.position.y = sin(_t * 0.8) * 0.04


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not main_buttons.visible and not settings_panel.visible:
		_show_main()


func _show_main() -> void:
	main_buttons.visible = true
	create_panel.visible = false
	credits_panel.visible = false
	settings_panel.visible = false
	begin_button.grab_focus()


func _show_panel(panel: Control) -> void:
	main_buttons.visible = false
	panel.visible = true
	if panel == create_panel:
		name_edit.grab_focus()
		knight.play_once("Cheer", 0.2)
		get_tree().create_timer(knight.clip_length("Cheer")).timeout.connect(func() -> void:
			if is_instance_valid(knight):
				knight.play("Idle"))
	else:
		credits_back.grab_focus()


func _open_settings() -> void:
	main_buttons.visible = false
	settings_panel.open()


func current_appearance() -> Dictionary:
	return {
		"helmet": helmet_check.button_pressed,
		"cape": cape_check.button_pressed,
		"shield": SHIELD_KEYS[shield_option.selected],
		"weapon": WEAPON_KEYS[weapon_option.selected],
	}


func _load_appearance_controls(a: Dictionary) -> void:
	helmet_check.set_pressed_no_signal(a.get("helmet", true))
	cape_check.set_pressed_no_signal(a.get("cape", true))
	shield_option.select(maxi(0, SHIELD_KEYS.find(a.get("shield", "round"))))
	weapon_option.select(maxi(0, WEAPON_KEYS.find(a.get("weapon", "1h_sword"))))
	knight.apply_options(a)


func _preview() -> void:
	var a := current_appearance()
	shield_option.disabled = a.weapon == "2h_sword"     # greatswords are two-handed
	knight.apply_options(a)


func _begin_adventure() -> void:
	if SceneLoader.is_loading():
		return
	GameState.start_new_game(name_edit.text, current_appearance())
	GameState.enter_floor(1)
