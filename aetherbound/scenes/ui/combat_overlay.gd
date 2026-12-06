## Screen-space combat feedback drawn over the 3D view: health bars above enemies that are
## fighting or hurt, the lock-on marker, and floating damage numbers.
## Everything is projected from world positions each frame, so it needs no nodes per enemy.
class_name CombatOverlay
extends Control

const BAR_SIZE := Vector2(86, 7)
const BAR_RANGE := 32.0
const NUMBER_LIFE := 1.1

var player: Player

var _numbers: Array[Dictionary] = []
var _font: Font
var _spin := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()
	EventBus.damage_dealt.connect(_on_damage_dealt)


func _process(delta: float) -> void:
	_spin += delta
	for n in _numbers:
		n["t"] += delta
	_numbers = _numbers.filter(func(n): return n["t"] < NUMBER_LIFE)
	queue_redraw()


func _on_damage_dealt(target: Node3D, info: DamageInfo) -> void:
	var on_player := target is Player
	var text := ""
	var colour := Color.WHITE
	var big := false
	match info.result:
		DamageInfo.Result.HIT:
			text = ("-%d" if on_player else "%d") % info.final_amount
			if info.critical:
				text += "!"
				big = true
			colour = Color(1.0, 0.36, 0.3) if on_player else (Color(1.0, 0.85, 0.35) if info.critical else Color(1, 1, 1))
		DamageInfo.Result.BLOCKED:
			text = "Blocked" + (("  %d" % info.final_amount) if info.final_amount > 0 else "")
			colour = Color(0.65, 0.8, 1.0) if on_player else Color(0.75, 0.75, 0.8)
		DamageInfo.Result.PARRIED:
			text = "Parry!"
			colour = Color(1.0, 0.85, 0.35)
			big = true
		DamageInfo.Result.EVADED:
			text = "Dodged"
			colour = Color(0.55, 0.95, 1.0)
		DamageInfo.Result.IMMUNE:
			text = "Protected" if on_player else "Immune"
			colour = Color(0.6, 0.95, 0.65) if on_player else Color(0.7, 0.7, 0.75)
		DamageInfo.Result.GUARD_BREAK:
			text = "Guard broken  %d" % info.final_amount
			colour = Color(1.0, 0.6, 0.3)
			big = true
	_numbers.append({
		"pos": info.position + Vector3.UP * 0.9,
		"text": text,
		"colour": colour,
		"size": 30 if big else 22,
		"t": 0.0,
		"drift": randf_range(-24.0, 24.0),
	})


func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_draw_enemy_bars(cam)
	_draw_lock_marker(cam)
	_draw_numbers(cam)


func _draw_enemy_bars(cam: Camera3D) -> void:
	if player == null:
		return
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as Enemy
		if e == null or e.is_dead() or not e.is_targetable():
			continue
		var hurt := e.health.current < e.health.max_health
		if not (e.in_combat() or e.since_combat < 8.0 or hurt or e == player.lock_target):
			continue
		var p := e.bar_point()
		if p.distance_to(cam.global_position) > BAR_RANGE or not cam.is_position_in_frustum(p):
			continue
		var s := cam.unproject_position(p)
		var r := Rect2(s - Vector2(BAR_SIZE.x * 0.5, 0.0), BAR_SIZE)
		draw_rect(r.grow(1.5), Color(0.02, 0.02, 0.05, 0.75))
		draw_rect(Rect2(r.position, Vector2(r.size.x * e.health.ratio(), r.size.y)), Color(0.85, 0.22, 0.2))
		if e.is_staggered():
			draw_rect(r.grow(2.5), Color(1.0, 0.85, 0.35, 0.9), false, 1.5)
		var label := "Lv %d" % e.level()
		draw_string(_font, r.position + Vector2(0.0, -4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.9, 0.85, 0.7, 0.9))


func _draw_lock_marker(cam: Camera3D) -> void:
	if player == null or player.lock_target == null or not is_instance_valid(player.lock_target):
		return
	var p := player.lock_target.aim_point()
	if not cam.is_position_in_frustum(p):
		return
	var c := cam.unproject_position(p)
	var radius := 15.0 + sin(_spin * 5.0) * 1.5
	var gold := Color(1.0, 0.85, 0.45, 0.95)
	for i in 4:
		var a := _spin * 1.4 + i * TAU / 4.0
		var dir := Vector2(cos(a), sin(a))
		var tip := c + dir * radius
		var side := Vector2(-dir.y, dir.x) * 5.0
		draw_colored_polygon(PackedVector2Array([tip, tip + dir * 9.0 + side, tip + dir * 9.0 - side]), gold)
	draw_circle(c, 2.5, gold)


func _draw_numbers(cam: Camera3D) -> void:
	for n in _numbers:
		var p: Vector3 = n["pos"]
		if not cam.is_position_in_frustum(p):
			continue
		var k: float = n["t"] / NUMBER_LIFE
		var s := cam.unproject_position(p) + Vector2(n["drift"] * k, -70.0 * k)
		var colour: Color = n["colour"]
		colour.a = 1.0 - k * k
		var size: int = n["size"]
		var text: String = n["text"]
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var at := s - Vector2(w * 0.5, 0.0)
		draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0, 0, 0, colour.a * 0.8))
		draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, colour)
