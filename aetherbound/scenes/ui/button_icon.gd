## A button prompt drawn as an icon, for the device in use (InputHints.icon_spec):
## - keyboard: a key cap with the key's name; mouse: a mouse with the pressed button lit
## - Xbox: coloured A / B / X / Y; PlayStation: cross, circle, square and triangle in their
##   colours; Nintendo: lettered grey buttons; shoulders, triggers, sticks, the d-pad (the pressed
##   arm lit) and the small menu buttons
## Drawn in code (no image files), so it is original and scales to any size. Redraws itself when
## the device changes. Used inside PromptRow.
class_name ButtonIcon
extends Control

const CAP := Color(0.15, 0.16, 0.19, 0.95)
const EDGE := Color(0.86, 0.87, 0.92)
const INK := Color(0.96, 0.96, 0.98)
const DIM := Color(0.42, 0.44, 0.5)
const XBOX := [Color(0.38, 0.72, 0.24), Color(0.86, 0.26, 0.2), Color(0.2, 0.46, 0.9), Color(0.95, 0.74, 0.14)]
const PLAYSTATION := [Color(0.52, 0.66, 1.0), Color(1.0, 0.42, 0.42), Color(0.95, 0.56, 0.85), Color(0.32, 0.86, 0.7)]

var action := ""
## Icon height in pixels (the width follows the button).
var height := 30.0
## Draw for this device instead of the one in use ("" = follow InputHints.device).
var device_override := ""
## What is drawn (InputHints.icon_spec), kept for tests.
var spec := {}


func _init(a := "", h := 30.0) -> void:
	action = a
	height = h
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _ready() -> void:
	InputHints.device_changed.connect(_on_device_changed)
	refit()


func set_action(a: String) -> void:
	if a != action:
		action = a
		refit()


## Read the binding again and resize.
func refit() -> void:
	spec = InputHints.icon_spec(action, device_override)
	custom_minimum_size = Vector2(_width(), height)
	size = custom_minimum_size
	queue_redraw()


func _on_device_changed(_d: String) -> void:
	refit()


func _font() -> Font:
	return get_theme_font("font", "Label")


func _font_size(text: String) -> int:
	return int(height * (0.5 if text.length() <= 2 else 0.4))


func _text_width(text: String) -> float:
	return _font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(text)).x


func _width() -> float:
	var t := String(spec.get("text", ""))
	match String(spec.get("kind", "key")):
		"mouse":
			return height * 0.72
		"face", "stick", "dpad":
			return height
		"shoulder", "trigger":
			return maxf(height * 1.35, _text_width(t) + height * 0.55)
		"menu":
			return maxf(height * 1.2, _text_width(t) + height * 0.5)
	return maxf(height, _text_width(t) + height * 0.55)


func _draw() -> void:
	var w := size.x
	var h := size.y
	var t := String(spec.get("text", ""))
	match String(spec.get("kind", "key")):
		"key":
			_box(Rect2(0, 0, w, h), CAP, EDGE, 5, 2, 4)
			_text(t, Rect2(0, -h * 0.04, w, h), INK)
		"mouse":
			_mouse(w, h, String(spec.get("button", "left")))
		"face":
			_face(w, h, int(spec.get("index", 0)), t)
		"shoulder":
			_box(Rect2(0, h * 0.12, w, h * 0.76), CAP, EDGE, 4, 2, 2, int(h * 0.3))
			_text(t, Rect2(0, h * 0.1, w, h * 0.76), INK)
		"trigger":
			_box(Rect2(0, 0, w, h), CAP, EDGE, 4, 2, 2, int(h * 0.45))
			_text(t, Rect2(0, h * 0.06, w, h), INK)
		"stick":
			var c := Vector2(w, h) * 0.5
			draw_circle(c, h * 0.48, EDGE)
			draw_circle(c, h * 0.42, CAP)
			draw_circle(c, h * 0.27, DIM)
			_text(t, Rect2(0, 0, w, h), INK)
		"dpad":
			_dpad(w, h, String(spec.get("dir", "up")))
		"menu":
			_box(Rect2(0, h * 0.2, w, h * 0.6), CAP, EDGE, int(h * 0.3), 2, 2)
			_text(t, Rect2(0, h * 0.18, w, h * 0.6), INK, 0.8)


func _box(r: Rect2, fill: Color, edge: Color, radius: int, border: int, bottom: int, top_radius := -1) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = edge
	sb.set_border_width_all(border)
	sb.border_width_bottom = bottom
	sb.set_corner_radius_all(radius)
	if top_radius >= 0:
		sb.corner_radius_top_left = top_radius
		sb.corner_radius_top_right = top_radius
	sb.anti_aliasing = true
	draw_style_box(sb, r)


func _text(t: String, r: Rect2, colour: Color, scale := 1.0) -> void:
	var font := _font()
	var fs := int(_font_size(t) * scale)
	var asc := font.get_ascent(fs)
	var desc := font.get_descent(fs)
	var y := r.position.y + (r.size.y + asc - desc) * 0.5
	draw_string(font, Vector2(r.position.x, y), t, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fs, colour)


func _mouse(w: float, h: float, which: String) -> void:
	_box(Rect2(0, 0, w, h), CAP, EDGE, int(w * 0.45), 2, 2)
	var split := h * 0.44
	var lit := Color(1.0, 0.82, 0.45)
	if which == "left":
		draw_rect(Rect2(w * 0.12, h * 0.1, w * 0.36, split - h * 0.12), lit)
	elif which == "right":
		draw_rect(Rect2(w * 0.52, h * 0.1, w * 0.36, split - h * 0.12), lit)
	draw_line(Vector2(w * 0.5, 2), Vector2(w * 0.5, split), EDGE, 1.5)
	draw_line(Vector2(2, split), Vector2(w - 2, split), EDGE, 1.5)
	draw_rect(Rect2(w * 0.42, h * 0.16, w * 0.16, h * 0.18), lit if which == "middle" else EDGE)


func _face(w: float, h: float, index: int, t: String) -> void:
	var c := Vector2(w, h) * 0.5
	var r := h * 0.48
	match String(spec.get("family", "xbox")):
		"playstation":
			var col: Color = PLAYSTATION[clampi(index, 0, 3)]
			draw_circle(c, r, Color(0.1, 0.1, 0.12, 0.95))
			draw_arc(c, r - 1, 0, TAU, 32, Color(0.6, 0.62, 0.68), 1.5, true)
			var s := r * 0.42
			var lw := maxf(2.0, h * 0.08)
			match index:
				0:
					draw_line(c + Vector2(-s, -s), c + Vector2(s, s), col, lw, true)
					draw_line(c + Vector2(-s, s), c + Vector2(s, -s), col, lw, true)
				1:
					draw_arc(c, s, 0, TAU, 32, col, lw, true)
				2:
					draw_rect(Rect2(c - Vector2(s, s) * 0.9, Vector2(s, s) * 1.8), col, false, lw)
				_:
					var pts := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, s * 0.75), c + Vector2(-s, s * 0.75), c + Vector2(0, -s)])
					draw_polyline(pts, col, lw, true)
		"nintendo":
			draw_circle(c, r, Color(0.78, 0.8, 0.84))
			draw_circle(c, r * 0.86, Color(0.2, 0.21, 0.24))
			_text(t, Rect2(0, 0, w, h), INK)
		_:
			var col: Color = XBOX[clampi(index, 0, 3)]
			draw_circle(c, r, col.darkened(0.25))
			draw_circle(c, r * 0.84, col)
			_text(t, Rect2(0, 0, w, h), Color(0.06, 0.06, 0.08))


func _dpad(w: float, h: float, dir: String) -> void:
	var arm := h * 0.34
	var c := Vector2(w, h) * 0.5
	var rects := {"up": Rect2(c.x - arm * 0.5, 0, arm, h * 0.5), "down": Rect2(c.x - arm * 0.5, h * 0.5, arm, h * 0.5),
			"left": Rect2(0, c.y - arm * 0.5, w * 0.5, arm), "right": Rect2(w * 0.5, c.y - arm * 0.5, w * 0.5, arm)}
	for k: String in rects:
		draw_rect(rects[k], EDGE if k == dir else DIM)
	draw_rect(Rect2(c - Vector2(arm, arm) * 0.5, Vector2(arm, arm)), DIM.darkened(0.2))
