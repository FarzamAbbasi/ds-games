## A telegraphed area attack on the ground: a red ring appears at once and a disc fills it over
## `delay` seconds, then it bursts. A player inside the circle when it bursts takes an
## unblockable heavy hit (a dodge's invulnerability still avoids it). Built in code.
class_name AoeTelegraph
extends Node3D

signal detonated(hit_player: bool)

var radius := 3.0
var delay := 1.0
var damage := 20.0
var poise := 40.0
var source: Node3D
var colour := Color(1.0, 0.25, 0.15)
var exploded := false

var _t := 0.0
var _fill: MeshInstance3D
var _ring: MeshInstance3D
var _fill_mat: StandardMaterial3D


## Create one at `pos` (snapped to the ground below it) and add it to `parent`.
static func spawn(parent: Node, pos: Vector3, r: float, wait: float, amount: float, who: Node3D) -> AoeTelegraph:
	var a := AoeTelegraph.new()
	a.radius = r
	a.delay = wait
	a.damage = amount
	a.source = who
	parent.add_child(a)
	a.global_position = a._ground(pos)
	AudioManager.play_at("aoe_warn", a.global_position, -12.0)
	return a


func _ready() -> void:
	add_to_group("aoe")
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(colour.r, colour.g, colour.b, 0.85)
	ring_mat.no_depth_test = false
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.12
	torus.outer_radius = radius
	torus.rings = 48
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.material_override = ring_mat
	_ring.scale.y = 0.15
	_ring.position.y = 0.06
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	_fill_mat = StandardMaterial3D.new()
	_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mat.albedo_color = Color(colour.r, colour.g, colour.b, 0.3)
	_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = 0.02
	disc.radial_segments = 48
	_fill = MeshInstance3D.new()
	_fill.mesh = disc
	_fill.material_override = _fill_mat
	_fill.position.y = 0.05
	_fill.scale = Vector3(0.01, 1.0, 0.01)
	_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fill)


func _physics_process(delta: float) -> void:
	if exploded:
		return
	_t += delta
	var k := clampf(_t / maxf(delay, 0.01), 0.0, 1.0)
	_fill.scale = Vector3(k, 1.0, k)
	_fill_mat.albedo_color.a = 0.25 + 0.3 * k
	if _t >= delay:
		_explode()


## Whether `point` is inside the circle (flat distance, and roughly at ground level).
func covers(point: Vector3) -> bool:
	var d := point - global_position
	return absf(d.y) < 2.5 and Vector2(d.x, d.z).length() <= radius + 0.3


func _explode() -> void:
	exploded = true
	AudioManager.play_at("slam", global_position, -2.0 if radius > 3.5 else -7.0, 1.0 if radius > 3.5 else 1.35)
	Effects.dust(get_parent(), global_position, radius * 0.5)
	var hit := false
	var player := get_tree().get_first_node_in_group("player") as Player
	if player and not player.is_dead() and covers(player.global_position):
		var info := DamageInfo.new()
		info.amount = damage
		info.poise_damage = poise
		info.knockback = 6.0
		info.is_heavy = true
		info.unblockable = true
		info.source = source if is_instance_valid(source) else null
		var out := player.global_position - global_position
		out.y = 0.0
		info.direction = out.normalized() if out.length() > 0.1 else Vector3.FORWARD
		info.position = player.global_position + Vector3.UP
		player.take_hit(info)
		hit = info.result == DamageInfo.Result.HIT
	detonated.emit(hit)
	# Burst: the disc flashes bright and fades as it widens.
	_ring.visible = false
	_fill_mat.albedo_color = Color(1.0, 0.75, 0.4, 0.8)
	var tw := create_tween().set_parallel()
	tw.tween_property(_fill, "scale", Vector3(1.25, 1.0, 1.25), 0.35)
	tw.tween_property(_fill_mat, "albedo_color:a", 0.0, 0.35)
	tw.chain().tween_callback(queue_free)


func _ground(pos: Vector3) -> Vector3:
	if not is_inside_tree():
		return pos
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 3.0, pos + Vector3.DOWN * 10.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else pos
