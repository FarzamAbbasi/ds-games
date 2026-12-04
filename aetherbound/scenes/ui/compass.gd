## MMO-style compass strip: cardinal letters scroll with the camera heading, landmarks
## (PointOfInterest nodes) appear as diamonds with their distance.
class_name Compass
extends Control

const FIELD_DEG := 180.0                 # degrees visible across the strip
const GOLD := Color(1.0, 0.86, 0.58)
const DIM := Color(0.85, 0.85, 0.9, 0.55)

var camera_rig: CameraRig
var player: Node3D


func _process(_delta: float) -> void:
	queue_redraw()


## Heading in degrees clockwise from north (north is -Z in world space).
func heading_deg() -> float:
	return rad_to_deg(-camera_rig.yaw) if camera_rig else 0.0


func _x_for(bearing: float) -> float:
	var rel := wrapf(bearing - heading_deg(), -180.0, 180.0)
	return size.x * 0.5 + rel / (FIELD_DEG * 0.5) * size.x * 0.5


func _draw() -> void:
	var font := get_theme_default_font()
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.03, 0.06, 0.45))
	draw_line(Vector2(0, h), Vector2(w, h), Color(GOLD, 0.5), 1.0)
	var names := {0: "N", 45: "NE", 90: "E", 135: "SE", 180: "S", 225: "SW", 270: "W", 315: "NW"}
	for deg in range(0, 360, 15):
		var x := _x_for(deg)
		if x < 8.0 or x > w - 8.0:
			continue
		var fade := 1.0 - absf(x - w * 0.5) / (w * 0.5)
		if names.has(deg):
			var big: bool = (deg % 90) == 0
			var txt: String = names[deg]
			var fs := 20 if big else 14
			var col := GOLD if deg == 0 else Color(0.95, 0.93, 0.88)
			col.a = fade
			var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, Vector2(x - tw * 0.5, h * 0.5 + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		else:
			draw_line(Vector2(x, h * 0.62), Vector2(x, h - 2), Color(DIM, DIM.a * fade), 1.0)
	if player:
		for poi in get_tree().get_nodes_in_group("poi"):
			var p := poi as PointOfInterest
			var d := p.global_position - player.global_position
			if Vector2(d.x, d.z).length() < 20.0:
				continue                    # you are already there
			var bearing := rad_to_deg(atan2(d.x, -d.z))
			var x := _x_for(bearing)
			if x < 10.0 or x > w - 10.0:
				continue
			var c := p.colour
			draw_colored_polygon(PackedVector2Array([Vector2(x, h + 3), Vector2(x + 6, h + 9),
					Vector2(x, h + 15), Vector2(x - 6, h + 9)]), c)
			var label := "%s  %dm" % [p.label, int(Vector2(d.x, d.z).length())]
			var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			draw_string(font, Vector2(x - lw * 0.5, h + 30), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(c, 0.9))
	draw_line(Vector2(w * 0.5, 0), Vector2(w * 0.5, 6), GOLD, 2.0)
