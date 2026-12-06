## Keeps a group of enemies alive around this point. Spawns `count` enemies on the first physics
## frame (when collision is ready), and after each death waits `respawn_time` seconds and raises a
## replacement out of the ground. Spawn points are placed on the terrain and checked for room.
class_name EnemySpawner
extends Marker3D

## Path, not preload: see the note on FloorBase.PLAYER_SCENE.
const ENEMY_SCENE := "res://scenes/characters/enemies/enemy.tscn"

@export var enemy_data: EnemyData
@export var count := 3
@export var spawn_radius := 6.0
@export var respawn_time := 45.0
## Enemies leave their camp no farther than this (overrides EnemyData.leash_radius when > 0).
@export var leash_radius := 0.0

var enemies: Array[Enemy] = []
var _started := false


func _physics_process(_delta: float) -> void:
	if _started:
		return
	_started = true
	set_physics_process(false)
	for i in count:
		spawn_one(false)


## Spawn one enemy now. Returns it, or null if no free spot was found.
func spawn_one(rise: bool) -> Enemy:
	if enemy_data == null:
		push_error("%s has no enemy_data" % name)
		return null
	var spot: Variant = _find_spot()
	if spot == null:
		push_warning("%s: no free spawn spot" % name)
		return null
	var e := (load(ENEMY_SCENE) as PackedScene).instantiate() as Enemy
	e.data = enemy_data
	if leash_radius > 0.0:
		e.data = enemy_data.duplicate()
		e.data.leash_radius = leash_radius
	e.rise_on_spawn = rise
	add_child(e)
	e.global_position = spot
	e.home = spot
	e.died.connect(_on_enemy_died)
	enemies.append(e)
	return e


func _on_enemy_died(e: Enemy) -> void:
	enemies.erase(e)
	await get_tree().create_timer(respawn_time, false).timeout
	if is_inside_tree():
		spawn_one(true)


## Random point within spawn_radius on the ground, with room for a character.
func _find_spot() -> Variant:
	var space := get_world_3d().direct_space_state
	var probe := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.5
	capsule.height = 1.8
	probe.shape = capsule
	probe.collision_mask = 1 | 4                  # world and other enemies
	for attempt in 16:
		var angle := randf() * TAU
		var r := sqrt(randf()) * spawn_radius
		var top := global_position + Vector3(cos(angle) * r, 40.0, sin(angle) * r)
		var ray := PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 120.0, 1)
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			continue
		if (hit["normal"] as Vector3).y < 0.75:
			continue                               # too steep
		var collider := hit["collider"] as Node
		if collider == null or not (collider.get_parent() is IslandTerrain):
			continue                               # landed on a roof, rock or tree, not open ground
		var ground: Vector3 = hit["position"]
		probe.transform = Transform3D(Basis(), ground + Vector3.UP * 1.05)
		if space.intersect_shape(probe, 1).is_empty():
			return ground + Vector3.UP * 0.05
	return null
