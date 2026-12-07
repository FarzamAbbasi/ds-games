## Conversation panel at the bottom of the screen. Npc.talk() calls start(); a DialogueRunner
## feeds it lines and choices. E / Cross / Space / click continues (or finishes the typewriter),
## choices are buttons (mouse, D-pad + Cross, or keys 1-4). The player can't move while it is
## open; the world keeps running. When the conversation asked for the shop, the merchant's
## ShopMenu opens as it closes. Layout built in code.
class_name DialogueBox
extends CanvasLayer

signal opened
signal closed

const CHARS_PER_SECOND := 55.0
const ACCENT := Color(1, 0.88, 0.62)

var runner := DialogueRunner.new()
var npc: Npc
var floor_node: FloorBase

var _context: GameDialogueContext
var _root: Control
var _speaker: Label
var _text: Label
var _hint: Label
var _choices: VBoxContainer
var _typing := false
var _type_tween: Tween
var _opened_frame := -1


func _ready() -> void:
	layer = 35
	add_to_group("dialogue_box")
	_build()
	_root.visible = false
	runner.line_shown.connect(_on_line)
	runner.choices_shown.connect(_on_choices)
	runner.finished.connect(_on_finished)


func bind(f: FloorBase) -> void:
	floor_node = f


func is_open() -> bool:
	return _root.visible


## Talk to `speaker` (its dialogue and name). Returns false if a conversation is already open.
func start(speaker: Npc) -> bool:
	if is_open() or speaker.dialogue == null:
		return false
	npc = speaker
	_context = GameDialogueContext.new()
	runner.default_speaker = speaker.display_name
	_open()
	var p := _player()
	if p:
		p.camera_rig.frame_conversation(speaker.global_position + Vector3.UP * 1.6)
	runner.start(speaker.dialogue, _context)
	return true


## Show a text with no one to talk to (a lore stone): `title` as the speaker, one line per
## paragraph. Returns false if a conversation is already open.
func read(title: String, paragraphs: PackedStringArray, focus := Vector3.INF) -> bool:
	if is_open() or paragraphs.is_empty():
		return false
	npc = null
	_context = GameDialogueContext.new()
	runner.default_speaker = title
	var src := PackedStringArray(["== start"])
	for p in paragraphs:
		src.append("%s: %s" % [title.replace(":", ""), p])
	var data := DialogueData.new()
	data.lines = "\n".join(src)
	_open()
	var pl := _player()
	if pl and focus != Vector3.INF:
		pl.camera_rig.frame_conversation(focus)
	runner.start(data, _context)
	return true


func _open() -> void:
	_root.visible = true
	_opened_frame = Engine.get_process_frames()
	_set_player_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	EventBus.dialogue_toggled.emit(true)
	opened.emit()


func _player() -> Player:
	return floor_node.player if floor_node else get_tree().get_first_node_in_group("player") as Player


## Continue (or finish the typewriter). Also what the tests call.
func advance() -> void:
	if _typing:
		_finish_typing()
	elif _choices.get_child_count() == 0:
		runner.advance()


func choose(i: int) -> void:
	_clear_choices()
	runner.choose(i)


## Texts of the choices on screen.
func choice_texts() -> PackedStringArray:
	var out := PackedStringArray()
	for b in _choices.get_children():
		out.append((b as Button).text.substr(3))
	return out


func current_text() -> String:
	return _text.text


func current_speaker() -> String:
	return _speaker.text


func _unhandled_input(event: InputEvent) -> void:
	if not is_open() or Engine.get_process_frames() == _opened_frame:
		return
	if _choices.get_child_count() > 0:
		if event is InputEventKey and event.pressed and not event.echo:
			var k := (event as InputEventKey).physical_keycode
			if k >= KEY_1 and k <= KEY_9 and k - KEY_1 < _choices.get_child_count():
				get_viewport().set_input_as_handled()
				choose(k - KEY_1)
		return
	var click: bool = event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	if click or event.is_action_pressed("interact") or event.is_action_pressed("jump") \
			or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		advance()


func _on_line(who: String, text: String) -> void:
	_clear_choices()
	_speaker.text = who
	_speaker.visible = who != ""
	_text.text = text
	_text.visible_ratio = 0.0
	_typing = true
	_hint.visible = false
	if _type_tween:
		_type_tween.kill()
	_type_tween = create_tween()
	_type_tween.tween_property(_text, "visible_ratio", 1.0, maxf(0.05, text.length() / CHARS_PER_SECOND))
	_type_tween.tween_callback(_finish_typing)


func _finish_typing() -> void:
	if _type_tween:
		_type_tween.kill()
	_text.visible_ratio = 1.0
	_typing = false
	_hint.visible = _choices.get_child_count() == 0


func _on_choices(choices: Array) -> void:
	_finish_typing()
	_clear_choices()
	_hint.visible = false
	for c in choices:
		var b := Button.new()
		b.text = "%d. %s" % [int(c["index"]) + 1, c["text"]]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 40)
		b.pressed.connect(choose.bind(int(c["index"])))
		_choices.add_child(b)
	(_choices.get_child(0) as Button).grab_focus()


func _clear_choices() -> void:
	for c in _choices.get_children():
		_choices.remove_child(c)
		c.queue_free()


func _on_finished() -> void:
	_clear_choices()
	_root.visible = false
	EventBus.dialogue_toggled.emit(false)
	closed.emit()
	var shop := _context != null and _context.wants_shop and npc and npc.merchant != null
	if npc:
		npc.end_talk()
	var pl := _player()
	if pl:
		pl.camera_rig.end_conversation()
	if shop and floor_node and floor_node.shop_menu:
		floor_node.shop_menu.open(npc.merchant)
	else:
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		# One short beat later, so the button that closed the talk does not also jump.
		get_tree().create_timer(0.15).timeout.connect(_give_back_control)
	npc = null


## After the closing beat, unless another conversation or the shop has opened since.
func _give_back_control() -> void:
	if not is_open() and not (floor_node and floor_node.shop_menu and floor_node.shop_menu.is_open()):
		_set_player_input(true)


func _set_player_input(on: bool) -> void:
	var p := floor_node.player if floor_node else get_tree().get_first_node_in_group("player") as Player
	if p:
		p.input_enabled = on


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.offset_left = -560.0
	panel.offset_right = 560.0
	panel.offset_top = -330.0
	panel.offset_bottom = -40.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	panel.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)
	_speaker = Label.new()
	_speaker.theme_type_variation = &"HeaderSmall"
	_speaker.add_theme_color_override("font_color", ACCENT)
	_speaker.add_theme_font_size_override("font_size", 24)
	col.add_child(_speaker)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 21)
	_text.custom_minimum_size = Vector2(1060, 70)
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_text)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 6)
	col.add_child(_choices)
	_hint = Label.new()
	_hint.text = "Continue:  %s" % InputHints.label("interact")
	InputHints.device_changed.connect(_on_device_changed)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.add_theme_font_size_override("font_size", 14)
	_hint.add_theme_color_override("font_color", Color(0.75, 0.77, 0.82))
	col.add_child(_hint)


func _on_device_changed(_d: String) -> void:
	_hint.text = "Continue:  %s" % InputHints.label("interact")
