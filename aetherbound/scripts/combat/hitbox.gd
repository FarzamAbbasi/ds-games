## The damaging area of a melee swing. Placed under the character's Visual node, so its +Z axis is
## the direction the character faces. While a swing's hit window is open the owner calls scan() every
## physics frame; it queries the physics space directly with a box shaped by the AttackData (no
## one-frame delay, unlike toggling an Area3D) and hits each Hurtbox at most once per swing.
class_name Hitbox
extends Node3D

## Emitted once per Hurtbox hit, after the defender has processed it (info.result is filled in).
signal hit_landed(hurtbox: Hurtbox, info: DamageInfo)

@export var team := "player"

var active := false
var _data: AttackData
var _attacker: Node3D
var _base_damage := 0.0
var _already_hit: Array[Hurtbox] = []
var _shape := BoxShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


func _ready() -> void:
	_query.shape = _shape
	_query.collide_with_areas = true
	_query.collide_with_bodies = false
	_query.collision_mask = 1 << 5        # layer 6: hurtboxes


## Open a new swing. Every Hurtbox may be hit once until begin() is called again.
func begin(attacker: Node3D, data: AttackData, base_damage: float) -> void:
	active = true
	_data = data
	_attacker = attacker
	_base_damage = base_damage
	_already_hit.clear()


func end() -> void:
	active = false


## World transform of the damage box for the current attack.
func box_transform() -> Transform3D:
	var centre := Vector3(0.0, _data.height * 0.5 + 0.15, _data.offset + _data.reach * 0.5)
	return global_transform * Transform3D(Basis(), centre)


## Check for hurtboxes inside the box. Returns how many new ones were hit this call.
func scan() -> int:
	if not active or _data == null:
		return 0
	_shape.size = Vector3(_data.width, _data.height, _data.reach)
	_query.transform = box_transform()
	var results := get_world_3d().direct_space_state.intersect_shape(_query, 16)
	var hits := 0
	for r in results:
		var hb := r["collider"] as Hurtbox
		if hb == null or hb.team == team or _already_hit.has(hb) or not hb.is_active():
			continue
		_already_hit.append(hb)
		var info := _make_info(hb)
		hb.receive(info)
		hits += 1
		hit_landed.emit(hb, info)
	return hits


func _make_info(target: Hurtbox) -> DamageInfo:
	var info := DamageInfo.new()
	info.amount = _base_damage * _data.damage_multiplier * randf_range(0.92, 1.08)
	info.poise_damage = _data.poise_damage
	info.knockback = _data.knockback
	info.is_heavy = _data.is_heavy
	info.source = _attacker
	var fwd := global_transform.basis.z
	fwd.y = 0.0
	info.direction = fwd.normalized()
	info.position = target.global_position + Vector3.UP * 0.4
	return info
