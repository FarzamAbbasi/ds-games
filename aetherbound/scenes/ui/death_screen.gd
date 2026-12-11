## The death screen. It fades in when the player falls and says what felled them and what it
## cost. After a short wait it offers a choice:
##   normal:   Rise at <Waystone / the entrance> · Return to <town> (from a dungeon) ·
##             Load the last save · Return to the title
##   hardcore: the run's summary, the news that its save is gone, and Return to the title.
## Choosing raises EventBus.death_choice_made(choice), which FloorBase acts on.
## Built in code; FloorBase adds it.
class_name DeathScreen
extends CanvasLayer

const RED := Color(0.92, 0.32, 0.26)

var floor_node: FloorBase
## Choices currently offered, in button order ("here", "town", "load", "title").
var choices: PackedStringArray = []

var _root: Control
var _shade: ColorRect
var _title: Label
var _cause: Label
var _cost: Label
var _summary: Label
var _buttons: VBoxContainer
var _open := false
var _tween: Tween


func _ready() -> void:
	layer = 30
	_build()
	_root.visible = false


func bind(f: FloorBase) -> void:
	floor_node = f


func is_open() -> bool:
	return _open


## Whether the choice buttons are showing (they appear `delay` seconds after death).
func has_choices() -> bool:
	return _open and _buttons.visible and _buttons.get_child_count() > 0


## Show the screen. `lost_xp` is the XP penalty already taken; `cause` names the killer.
func show_death(lost_xp: int, cause: String, delay: float) -> void:
	_open = true
	_root.visible = true
	if floor_node and floor_node.hud:
		floor_node.hud.visible = false      # its banners and bars would sit on top of the title
	_root.modulate.a = 0.0
	_buttons.visible = false
	for c in _buttons.get_children():
		c.queue_free()
	choices = []
	var hc := GameState.hardcore
	_title.text = "YOUR CLIMB IS OVER" if hc else "YOU HAVE FALLEN"
	_cause.text = "Felled by %s." % cause if cause != "" else "The Spire claims another climber."
	if hc:
		var minutes := int(GameState.play_time / 60.0)
		_cost.text = "Hardcore: one life. This save has been erased, and your name is carved on the Memorial."
		_summary.text = "%s  ·  Level %d  ·  Floor %d  ·  %d foes defeated  ·  %dh %02dm in the Spire" % [
				GameState.character_name, GameState.character.level, GameState.current_floor,
				int(GameState.stats.get("kills", 0)), minutes / 60, minutes % 60]
	else:
		_cost.text = ("Lost %d XP toward level %d." % [lost_xp, GameState.character.level + 1]) if lost_xp > 0 \
				else "Nothing was lost this time."
		_summary.text = "Your gear, gold and quests are safe."
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_interval(0.6)
	_tween.tween_property(_root, "modulate:a", 1.0, 1.2)
	_tween.tween_interval(maxf(0.0, delay - 1.8))
	_tween.tween_callback(_offer_choices)


func _offer_choices() -> void:
	if not _open:
		return
	if GameState.hardcore:
		_add("title", "Return to the title")
	else:
		_add("here", "Rise at %s" % (floor_node.respawn_name() if floor_node else "the Waystone"))
		if floor_node and floor_node.is_side_area():
			var main := GameState.floor_data(GameState.current_floor)
			_add("town", "Return to %s" % (main.display_name if main and main.display_name != "" else "the floor"))
		if SaveManager.current_slot >= 0 and SaveManager.has_save(SaveManager.current_slot):
			_add("load", "Load the last save")
		_add("title", "Return to the title")
	_buttons.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	(_buttons.get_child(0) as Button).grab_focus()


func _add(id: String, text: String) -> void:
	var b := Button.new()
	b.name = id.capitalize()
	b.text = text
	b.custom_minimum_size = Vector2(360, 44)
	b.pressed.connect(choose.bind(id))
	_buttons.add_child(b)
	choices.append(id)


## Pick a choice by id (buttons call this; tests may too). Ignored if it isn't offered.
func choose(id: String) -> void:
	if not has_choices() or not choices.has(id):
		return
	_open = false
	_buttons.visible = false
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_root, "modulate:a", 0.0, 0.6)
	_tween.tween_callback(func() -> void: _root.visible = false)
	if floor_node and floor_node.hud:
		floor_node.hud.visible = true
	if (id == "here" or id == "town") and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	EventBus.death_choice_made.emit(id)


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_shade = ColorRect.new()
	_shade.color = Color(0.08, 0.0, 0.0, 0.62)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_shade)
	var box := VBoxContainer.new()
	box.anchor_left = 0.1
	box.anchor_right = 0.9
	box.anchor_top = 0.26
	box.anchor_bottom = 0.92
	box.add_theme_constant_override("separation", 10)
	_root.add_child(box)
	_title = _label(64, RED)
	_title.theme_type_variation = &"HeaderLarge"
	box.add_child(_title)
	_cause = _label(22, Color(0.95, 0.88, 0.82))
	box.add_child(_cause)
	_cost = _label(18, Color(1.0, 0.78, 0.55))
	box.add_child(_cost)
	_summary = _label(16, Color(0.8, 0.8, 0.85))
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_summary)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 24)
	box.add_child(gap)
	_buttons = VBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_BEGIN
	_buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_buttons.add_theme_constant_override("separation", 10)
	box.add_child(_buttons)


func _label(size_px: int, colour: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
