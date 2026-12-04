## Full-screen fade used by SceneLoader between scenes. Shows the floor title, a lore tip and progress.
class_name LoadingScreen
extends CanvasLayer

const FADE_TIME := 0.35

@onready var _root: Control = $Root
@onready var _title: Label = %Title
@onready var _subtitle: Label = %Subtitle
@onready var _tip: Label = %Tip
@onready var _bar: ProgressBar = %Progress


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.modulate.a = 0.0
	_root.visible = false


## Fade in and fill in the texts for `info` (null = generic transition). Await it.
func show_for(info: FloorData) -> void:
	_title.text = info.title() if info else ""
	_subtitle.text = info.subtitle if info else ""
	_tip.text = info.random_tip() if info else ""
	_bar.value = 0.0
	_bar.visible = info != null
	_root.visible = true
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 1.0, FADE_TIME)
	await tw.finished


func set_progress(value: float) -> void:
	_bar.value = clampf(value, 0.0, 1.0) * 100.0


func hide_screen() -> void:
	var tw := create_tween()
	tw.tween_property(_root, "modulate:a", 0.0, FADE_TIME * 1.6)
	await tw.finished
	_root.visible = false
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
