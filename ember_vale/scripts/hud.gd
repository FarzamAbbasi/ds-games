## On-screen HUD: status panel, boost gauge, target markers, toasts and the intro/pause/win overlays.
extends Control

const GOLD := Color(1.0, 0.78, 0.42)
const CYAN := Color(0.55, 0.9, 1.0)
const WHITE := Color(0.95, 0.93, 0.9)
const DIM := Color(0.75, 0.72, 0.68)

var main          # main.gd (untyped to avoid a preload cycle)
var intro := 9.0
var _toasts: Array = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS


func toast(msg: String) -> void:
	_toasts.append([msg, 3.0])


func _process(dt: float) -> void:
	size = get_viewport_rect().size
	intro -= dt
	for t in _toasts:
		t[1] -= dt
	_toasts = _toasts.filter(func(t): return t[1] > 0.0)
	queue_redraw()


func _text(s: String, pos: Vector2, fsize: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var f := get_theme_default_font()
	draw_string(f, pos + Vector2(2, 2), s, align, width, fsize, Color(0, 0, 0, col.a * 0.7))
	draw_string(f, pos, s, align, width, fsize, col)


func _centered(s: String, y: float, fsize: int, col: Color) -> void:
	_text(s, Vector2(0, y), fsize, col, HORIZONTAL_ALIGNMENT_CENTER, size.x)


static func clock(t: float) -> String:
	return "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]


func _draw() -> void:
	size = get_viewport_rect().size
	if main == null or main.player == null or size.x < 200.0:
		return
	var w := size.x
	var h := size.y

	if not main.won:
		_markers()

	# Status panel.
	draw_rect(Rect2(24, 20, 310, 96), Color(0.02, 0.02, 0.04, 0.42))
	draw_rect(Rect2(24, 20, 4, 96), GOLD)
	_text("EMBER VALE", Vector2(42, 48), 20, GOLD)
	_text("Beacons lit   %d / %d" % [main.lit, main.beacons.size()], Vector2(42, 76), 18, WHITE)
	_text("Shards carried   %d" % main.carried, Vector2(42, 102), 18, CYAN if main.carried > 0 else DIM)
	_text(clock(main.elapsed), Vector2(w - 224, 52), 26, WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 200)
	if main.best > 0.0:
		_text("best " + clock(main.best), Vector2(w - 224, 78), 15, DIM, HORIZONTAL_ALIGNMENT_RIGHT, 200)

	# Boost gauge.
	var bw := 260.0
	var bx := (w - bw) * 0.5
	draw_rect(Rect2(bx, h - 42, bw, 8), Color(0, 0, 0, 0.45))
	var boost_col := Color(1.0, 0.55, 0.25) if main.player.boosting else GOLD
	draw_rect(Rect2(bx, h - 42, bw * main.player.boost, 8), boost_col)
	_text("BOOST", Vector2(bx, h - 50), 13, DIM)

	# Toasts.
	var y := h * 0.72
	for t in _toasts:
		var a := clampf(t[1] / 0.6, 0.0, 1.0)
		_centered(t[0], y, 24, Color(GOLD.r, GOLD.g, GOLD.b, a))
		y += 32

	if intro > 0.0 and not main.won and not main.get_tree().paused:
		var a := clampf(intro / 1.5, 0.0, 1.0)
		draw_rect(Rect2(0, h * 0.3, w, 190), Color(0, 0, 0, 0.35 * a))
		_centered("EMBER VALE", h * 0.3 + 62, 46, Color(GOLD.r, GOLD.g, GOLD.b, a))
		_centered("Gather the light shards and carry them to the dark beacons.", h * 0.3 + 104, 20, Color(WHITE.r, WHITE.g, WHITE.b, a))
		_centered("Each beacon needs 3 shards. Relight all five to wake the vale.", h * 0.3 + 132, 20, Color(WHITE.r, WHITE.g, WHITE.b, a))
		_centered("Left stick fly  ·  Right stick look  ·  Cross rise  ·  Circle / L2 descend  ·  R2 boost  ·  Options pause", h * 0.3 + 170, 15, Color(DIM.r, DIM.g, DIM.b, a))

	if main.won:
		draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0.38))
		_centered("THE VALE IS AWAKE", h * 0.4, 52, GOLD)
		_centered("All beacons relit in " + clock(main.elapsed), h * 0.4 + 52, 24, WHITE)
		if main.best > 0.0:
			_centered("Best time " + clock(main.best), h * 0.4 + 86, 18, DIM)
		_centered("Cross: fly again     Circle: quit", h * 0.4 + 140, 20, WHITE)
	elif main.get_tree().paused:
		draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0.5))
		_centered("PAUSED", h * 0.42, 48, GOLD)
		_centered("Cross / Options: resume     Circle: quit to menu", h * 0.42 + 50, 20, WHITE)
		_centered("Left stick fly  ·  Right stick look  ·  Cross rise  ·  Circle / L2 descend  ·  R2 boost", h * 0.42 + 84, 16, DIM)
		_centered("Keyboard: WASD fly  ·  arrows / right-drag look  ·  Space rise  ·  Ctrl descend  ·  Shift boost", h * 0.42 + 108, 16, DIM)


func _markers() -> void:
	var cam: Camera3D = main.player.camera
	var me: Vector3 = main.player.global_position
	for b in main.beacons:
		if not b.lit:
			var need: int = main.SHARDS_PER_BEACON - b.fill
			_marker(cam, b.pos, GOLD, "%dm  ·  needs %d" % [int(me.distance_to(b.pos)), need], 10.0)
	# Only the three nearest shards, so the screen is not cluttered.
	var open: Array = main.shards.filter(func(s): return not s.taken)
	open.sort_custom(func(a, b): return me.distance_squared_to(a.node.global_position) < me.distance_squared_to(b.node.global_position))
	for s in open.slice(0, 3):
		var p: Vector3 = s.node.global_position
		_marker(cam, p, CYAN, "%dm" % int(me.distance_to(p)), 7.0)


func _marker(cam: Camera3D, world: Vector3, col: Color, label: String, r: float) -> void:
	var behind := cam.is_position_behind(world)
	var sp := cam.unproject_position(world)
	var m := 48.0
	var inner := Rect2(m, m, size.x - 2 * m, size.y - 2 * m)
	if behind or not inner.has_point(sp):
		var c := size * 0.5
		var d := sp - c
		if behind:
			d = -d
		if d.length() < 0.01:
			d = Vector2(0, 1)
		var t := minf(absf(inner.size.x * 0.5 / d.x) if d.x != 0.0 else INF, absf(inner.size.y * 0.5 / d.y) if d.y != 0.0 else INF)
		sp = c + d * t
		col.a = 0.7
	draw_colored_polygon(PackedVector2Array([sp + Vector2(0, -r), sp + Vector2(r, 0), sp + Vector2(0, r), sp + Vector2(-r, 0)]), col)
	_text(label, sp + Vector2(-80, r + 18), 14, col, HORIZONTAL_ALIGNMENT_CENTER, 160)
