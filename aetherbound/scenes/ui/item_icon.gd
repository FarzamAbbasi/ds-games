## A square icon drawn entirely with vector shapes (no image files): items in the pack, equipment
## slots, skills and the potion slot. It can also show a rarity border, a stack count, a cooldown
## sweep, a "locked" veil and a key hint.
## Glyphs: sword, greatsword, shield, helmet, cape, charm, potion, bone, dust, gold,
## thrust, spin, wind, quake, and "" for an empty slot.
class_name ItemIcon
extends Control

const BACKGROUND := Color(0.07, 0.08, 0.1, 0.82)
const EMPTY_BORDER := Color(0.4, 0.42, 0.48, 0.6)

@export var glyph := "":
	set(v):
		glyph = v
		queue_redraw()
@export var colour := Color(0.85, 0.85, 0.9):
	set(v):
		colour = v
		queue_redraw()
## Border colour (rarity). Alpha 0 uses the default grey.
@export var border := Color(0, 0, 0, 0):
	set(v):
		border = v
		queue_redraw()
## Stack size drawn bottom-right when above 1 (or always when show_zero is on).
@export var count := 0:
	set(v):
		count = v
		queue_redraw()
@export var show_zero := false
## 0..1 share of the cooldown left, drawn as a dark sweep.
@export var cooldown := 0.0:
	set(v):
		if not is_equal_approx(v, cooldown):
			cooldown = v
			queue_redraw()
@export var cooldown_text := ""
@export var locked := false:
	set(v):
		locked = v
		queue_redraw()
@export var locked_text := ""
## Small label top-left (key binding).
@export var key_hint := "":
	set(v):
		key_hint = v
		queue_redraw()
@export var selected := false:
	set(v):
		selected = v
		queue_redraw()
## Faded (e.g. an item the player cannot equip yet).
@export var dimmed := false:
	set(v):
		dimmed = v
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(56, 56)


## Show an item instance (or an empty slot when null).
func show_item(inst: ItemInstance) -> void:
	if inst == null:
		glyph = ""
		border = Color(0, 0, 0, 0)
		count = 0
		tooltip_text = ""
		return
	glyph = inst.item.icon
	colour = inst.item.icon_colour
	border = inst.colour() if inst.item.is_equipment() else Color(0, 0, 0, 0)
	count = inst.count if inst.item.is_stackable() else 0


func _draw() -> void:
	var s := size
	var r := Rect2(Vector2.ZERO, s)
	draw_rect(r, BACKGROUND)
	var c := colour
	if dimmed:
		c = c.darkened(0.5)
	var u := minf(s.x, s.y)
	var o := (s - Vector2(u, u)) * 0.5
	_draw_glyph(glyph, o, u, c)
	if cooldown > 0.0:
		_draw_sweep(r, cooldown)
		if cooldown_text != "":
			_text(cooldown_text, s * 0.5 + Vector2(0, 7), 18, Color(1, 1, 1), HORIZONTAL_ALIGNMENT_CENTER, s.x)
	if locked:
		draw_rect(r, Color(0, 0, 0, 0.62))
		_draw_lock(s * 0.5 + Vector2(0, -6), u * 0.2)
		if locked_text != "":
			_text(locked_text, Vector2(s.x * 0.5, s.y - 5), 12, Color(0.95, 0.85, 0.6), HORIZONTAL_ALIGNMENT_CENTER, s.x)
	var bc := border if border.a > 0.0 else EMPTY_BORDER
	draw_rect(r, bc, false, 3.0 if border.a > 0.0 else 1.5)
	if selected:
		draw_rect(r.grow(-4), Color(1, 0.92, 0.6), false, 2.0)
	if count > 1 or (show_zero and count >= 0 and glyph != ""):
		_text(str(count), Vector2(s.x - 4, s.y - 4), 15, Color(1, 1, 1), HORIZONTAL_ALIGNMENT_RIGHT, s.x)
	if key_hint != "":
		_text(key_hint, Vector2(4, 15), 13, Color(1, 0.9, 0.65), HORIZONTAL_ALIGNMENT_LEFT, s.x)


func _text(t: String, pos: Vector2, font_size: int, c: Color, align: HorizontalAlignment, width: float) -> void:
	var font := get_theme_default_font()
	var x := pos.x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		x -= width * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		x -= width
	draw_string_outline(font, Vector2(x, pos.y), t, align, width, font_size, 4, Color(0, 0, 0, 0.9))
	draw_string(font, Vector2(x, pos.y), t, align, width, font_size, c)


func _draw_sweep(r: Rect2, ratio: float) -> void:
	var centre := r.get_center()
	var radius := r.size.length()
	var pts := PackedVector2Array([centre])
	var steps := 24
	for i in steps + 1:
		var a := -PI * 0.5 + TAU * ratio * float(i) / steps
		var p := centre + Vector2(cos(a), sin(a)) * radius
		pts.append(Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y)))
	draw_colored_polygon(pts, Color(0, 0, 0, 0.6))


func _draw_lock(c: Vector2, k: float) -> void:
	var col := Color(0.95, 0.85, 0.6)
	draw_arc(c + Vector2(0, -k * 0.4), k * 0.55, PI, TAU, 12, col, 2.5)
	draw_rect(Rect2(c + Vector2(-k * 0.8, -k * 0.4), Vector2(k * 1.6, k * 1.2)), col)


## Glyph in a u x u square at offset o.
func _draw_glyph(g: String, o: Vector2, u: float, c: Color) -> void:
	var p := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * u
	var dark := c.darkened(0.45)
	match g:
		"sword", "greatsword":
			var big := g == "greatsword"
			var tip: Vector2 = p.call(0.8, 0.2) if not big else p.call(0.84, 0.14)
			var guard: Vector2 = p.call(0.36, 0.64) if not big else p.call(0.32, 0.68)
			draw_line(guard, tip, c, u * (0.09 if not big else 0.13))
			draw_line(p.call(0.24, 0.52), p.call(0.48, 0.76), Color(0.8, 0.66, 0.35), u * 0.06)
			draw_line(guard, p.call(0.2, 0.8) if not big else p.call(0.14, 0.86), Color(0.45, 0.3, 0.2), u * 0.07)
		"shield":
			var pts := PackedVector2Array([p.call(0.22, 0.2), p.call(0.78, 0.2), p.call(0.76, 0.52),
					p.call(0.5, 0.84), p.call(0.24, 0.52)])
			draw_colored_polygon(pts, dark)
			pts.append(pts[0])
			draw_polyline(pts, c, u * 0.05)
			draw_line(p.call(0.5, 0.24), p.call(0.5, 0.76), c, u * 0.04)
		"helmet":
			draw_circle(p.call(0.5, 0.52), u * 0.27, dark)
			draw_arc(p.call(0.5, 0.52), u * 0.27, PI, TAU, 16, c, u * 0.05)
			draw_rect(Rect2(p.call(0.23, 0.52), Vector2(u * 0.54, u * 0.2)), dark)
			draw_line(p.call(0.3, 0.56), p.call(0.7, 0.56), c, u * 0.04)
			draw_line(p.call(0.5, 0.26), p.call(0.5, 0.72), c, u * 0.03)
		"cape":
			var pts := PackedVector2Array([p.call(0.36, 0.2), p.call(0.64, 0.2), p.call(0.8, 0.82),
					p.call(0.5, 0.74), p.call(0.2, 0.82)])
			draw_colored_polygon(pts, c.darkened(0.2))
			draw_line(p.call(0.36, 0.22), p.call(0.64, 0.22), Color(0.85, 0.7, 0.35), u * 0.05)
		"charm":
			draw_arc(p.call(0.5, 0.3), u * 0.16, PI * 0.15, PI * 0.85, 10, Color(0.75, 0.7, 0.55), u * 0.03)
			var pts := PackedVector2Array([p.call(0.5, 0.38), p.call(0.68, 0.58), p.call(0.5, 0.82), p.call(0.32, 0.58)])
			draw_colored_polygon(pts, c)
			draw_line(p.call(0.5, 0.42), p.call(0.5, 0.78), c.lightened(0.4), u * 0.03)
		"potion":
			draw_circle(p.call(0.5, 0.62), u * 0.22, c)
			draw_rect(Rect2(p.call(0.43, 0.22), Vector2(u * 0.14, u * 0.22)), Color(0.8, 0.85, 0.9, 0.8))
			draw_rect(Rect2(p.call(0.41, 0.16), Vector2(u * 0.18, u * 0.08)), Color(0.55, 0.4, 0.25))
			draw_circle(p.call(0.43, 0.56), u * 0.05, Color(1, 1, 1, 0.5))
		"bone":
			draw_line(p.call(0.3, 0.7), p.call(0.7, 0.3), c, u * 0.09)
			for e in [p.call(0.27, 0.66), p.call(0.34, 0.73), p.call(0.66, 0.27), p.call(0.73, 0.34)]:
				draw_circle(e, u * 0.07, c)
		"dust":
			for d in [[0.38, 0.56, 0.1], [0.58, 0.5, 0.12], [0.48, 0.7, 0.09], [0.66, 0.68, 0.07], [0.32, 0.74, 0.06]]:
				draw_circle(p.call(d[0], d[1]), u * d[2], c)
		"gold":
			for i in 3:
				draw_circle(p.call(0.5, 0.66 - i * 0.12), u * 0.2, c.darkened(0.15 * (2 - i)))
				draw_arc(p.call(0.5, 0.66 - i * 0.12), u * 0.2, 0, TAU, 16, c.darkened(0.4), 1.5)
		"thrust":
			draw_line(p.call(0.16, 0.5), p.call(0.72, 0.5), c, u * 0.08)
			draw_colored_polygon(PackedVector2Array([p.call(0.7, 0.36), p.call(0.88, 0.5), p.call(0.7, 0.64)]), c)
			for y in [0.3, 0.7]:
				draw_line(p.call(0.14, y), p.call(0.4, y), Color(c, 0.5), u * 0.03)
		"spin":
			draw_arc(p.call(0.5, 0.5), u * 0.3, 0.3, TAU - 0.6, 24, c, u * 0.07)
			draw_colored_polygon(PackedVector2Array([p.call(0.78, 0.32), p.call(0.84, 0.54), p.call(0.66, 0.46)]), c)
			draw_circle(p.call(0.5, 0.5), u * 0.08, Color(1, 0.6, 0.25))
		"wind":
			for i in 3:
				var y := 0.32 + i * 0.18
				draw_arc(p.call(0.62, y - 0.06), u * 0.08, -PI * 0.5, PI * 0.9, 10, c, u * 0.04)
				draw_line(p.call(0.18 + i * 0.06, y + 0.02), p.call(0.62, y + 0.02), c, u * 0.04)
		"quake":
			draw_line(p.call(0.12, 0.66), p.call(0.88, 0.66), c.darkened(0.3), u * 0.06)
			draw_polyline(PackedVector2Array([p.call(0.5, 0.18), p.call(0.42, 0.38), p.call(0.56, 0.48),
					p.call(0.44, 0.66)]), c, u * 0.06)
			for x in [0.24, 0.76]:
				draw_line(p.call(x, 0.6), p.call(x + (0.08 if x > 0.5 else -0.08), 0.42), c, u * 0.04)
		"":
			pass
		_:
			draw_circle(p.call(0.5, 0.5), u * 0.22, c)
