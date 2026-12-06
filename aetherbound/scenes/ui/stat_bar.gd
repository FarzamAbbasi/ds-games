## Thin resource bar (health, stamina) drawn in code: dark frame, a pale "trail" that drains after
## damage so the size of each hit is readable, and the coloured fill on top.
class_name StatBar
extends Control

@export var fill_colour := Color(0.82, 0.2, 0.2)
@export var trail_colour := Color(1.0, 0.85, 0.6, 0.8)
@export var back_colour := Color(0.04, 0.05, 0.09, 0.78)
@export var frame_colour := Color(0.85, 0.72, 0.45, 0.85)
## Seconds the trail waits before catching up.
@export var trail_delay := 0.45

var ratio := 1.0
var _trail := 1.0
var _trail_wait := 0.0
var _flash := 0.0


func set_ratio(value: float, instant := false) -> void:
	value = clampf(value, 0.0, 1.0)
	if instant:
		_trail = value
	elif value < ratio:
		_trail = maxf(_trail, ratio)
		_trail_wait = trail_delay
	else:
		_trail = maxf(_trail, value)
	ratio = value
	queue_redraw()


## Blink the frame (e.g. not enough stamina).
func flash() -> void:
	_flash = 0.5
	queue_redraw()


func _process(delta: float) -> void:
	var dirty := false
	if _trail > ratio:
		if _trail_wait > 0.0:
			_trail_wait -= delta
		else:
			_trail = maxf(ratio, _trail - delta * 0.8)
		dirty = true
	if _flash > 0.0:
		_flash -= delta
		dirty = true
	if dirty:
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, back_colour)
	var inner := r.grow(-2.0)
	if _trail > ratio:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * _trail, inner.size.y)), trail_colour)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * ratio, inner.size.y)), fill_colour)
	# Soft highlight on the upper half of the fill.
	draw_rect(Rect2(inner.position, Vector2(inner.size.x * ratio, inner.size.y * 0.4)), Color(1, 1, 1, 0.12))
	var frame := frame_colour
	if _flash > 0.0 and fmod(_flash, 0.16) > 0.08:
		frame = Color(1.0, 0.3, 0.2)
	draw_rect(r, frame, false, 1.5)
