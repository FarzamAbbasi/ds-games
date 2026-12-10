## Boss health bar across the top of the screen while a boss fight is on: the boss's name and
## title, a wide health bar with a notch at each phase threshold, the current phase and the
## enrage countdown (or "ENRAGED"). Built in code by the Hud; driven by the EventBus boss signals.
class_name BossBar
extends Control

const WIDTH := 760.0
const GOLD := Color(1.0, 0.85, 0.55)
const NOTCH := Color(1.0, 0.95, 0.8, 0.9)
const ROMAN := ["I", "II", "III", "IV", "V"]

## The Boss, or a NetEnemy copy of one (multiplayer); both have boss, phase, engaged, enraged,
## current_phase() and enrage_in().
var boss = null
var _name: Label
var _title: Label
var _bar: StatBar
var _notches: Control
var _phase: Label
var _enrage: Label
var _hide_t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -WIDTH * 0.5
	offset_right = WIDTH * 0.5
	offset_top = 112.0
	offset_bottom = 186.0
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(col)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(head)
	_name = _label(24, GOLD)
	head.add_child(_name)
	_title = _label(15, Color(0.85, 0.85, 0.9))
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	head.add_child(_title)
	_enrage = _label(15, Color(1.0, 0.55, 0.4))
	_enrage.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_enrage.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	head.add_child(_enrage)
	_bar = StatBar.new()
	_bar.custom_minimum_size = Vector2(WIDTH, 16)
	_bar.fill_colour = Color(0.75, 0.12, 0.1)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_bar)
	_notches = Control.new()
	_notches.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notches.set_anchors_preset(Control.PRESET_FULL_RECT)
	_notches.draw.connect(_draw_notches)
	_bar.add_child(_notches)
	_phase = _label(15, Color(0.8, 0.85, 1.0))
	col.add_child(_phase)
	visible = false
	EventBus.boss_engaged.connect(_on_engaged)
	EventBus.boss_phase_changed.connect(_on_phase_changed)
	EventBus.boss_reset.connect(_on_ended)
	EventBus.boss_defeated.connect(_on_ended)


func _label(size_px: int, colour: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _on_engaged(b: Node3D) -> void:
	if not (b is Boss or (b is NetEnemy and (b as NetEnemy).boss != null)):
		return
	boss = b
	_hide_t = 0.0
	_name.text = boss.display_name()
	_title.text = "   " + boss.boss.title
	_bar.set_ratio(boss.health.ratio(), true)
	_refresh_phase()
	_notches.queue_redraw()
	visible = true


func _on_phase_changed(_b: Node3D, _i: int) -> void:
	_refresh_phase()


func _on_ended(b: Node3D) -> void:
	if b != boss:
		return
	# Linger a moment so the empty bar (or the reset) is seen.
	_hide_t = 2.0


func _refresh_phase() -> void:
	if boss == null:
		return
	var ph: BossPhase = boss.current_phase()
	_phase.text = "Phase %s  ·  %s" % [ROMAN[mini(boss.phase, ROMAN.size() - 1)], ph.phase_name]


func _draw_notches() -> void:
	if boss == null:
		return
	var w := _notches.size.x
	var h := _notches.size.y
	for i in range(1, boss.boss.phases.size()):
		var x: float = w * boss.boss.phases[i].health_threshold
		_notches.draw_line(Vector2(x, -2), Vector2(x, h + 2), NOTCH, 2.0)


func _process(delta: float) -> void:
	if not visible:
		return
	if _hide_t > 0.0:
		_hide_t -= delta
		if _hide_t <= 0.0:
			visible = false
			boss = null
			return
	if boss == null or not is_instance_valid(boss):
		visible = false
		return
	_bar.set_ratio(boss.health.ratio())
	if boss.enraged:
		_enrage.text = "ENRAGED"
	elif boss.enrage_in() < INF and boss.engaged:
		var t := int(ceil(boss.enrage_in()))
		_enrage.text = "Enrage %d:%02d" % [t / 60, t % 60]
	else:
		_enrage.text = ""
