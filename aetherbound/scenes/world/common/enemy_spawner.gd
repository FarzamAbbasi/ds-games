## Keeps a group of enemies alive around this point. Spawns `count` enemies on the first physics
## frame (when collision is ready), and after each death waits `respawn_time` seconds and raises a
## replacement out of the ground. Spawn points are placed on the terrain and checked for room.
class_name EnemySpawner
extends Marker3D

## Path, not preload: see the note on FloorBase.PLAYER_SCENE.
const ENEMY_SCENE := "res://scenes/characters/enemies/enemy.tscn"
## Used instead when enemy_data is a BossData.
const BOSS_SCENE := "res://scenes/characters/enemies/boss.tscn"

@export var enemy_data: EnemyData
@export var count := 3
@export var spawn_radius := 6.0
## Seconds before a dead enemy is replaced (0 = never, e.g. in dungeons).
@export var respawn_time := 45.0
## Enemies leave their camp no farther than this (overrides EnemyData.leash_radius when > 0).
@export var leash_radius := 0.0
## Only spawn on IslandTerrain (open floors); off for dungeons, where any floor counts.
@export var terrain_only := true
## A one-time enemy (a boss): when it dies this world flag is set, and while the flag is set
## the spawner stays empty. Empty = an ordinary camp.
@export var unique_flag := ""

var enemies: Array[Enemy] = []
## In a multiplayer client sharing the host's scene, the host's enemies are shown instead and
## this camp stays empty (see NetEnemies).
var suspended := false
## Physics frames left to fill the camp at start (collision of a freshly built level may need a
## frame or two before spawn spots can be found).
var _start_tries := 10


func _ready() -> void:
	add_to_group("enemy_spawner")


## Empty the camp and stop spawning (multiplayer: the host's enemies are shown instead).
func suspend() -> void:
	suspended = true
	set_physics_process(false)
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()


## Fill the camp again, as at the start.
func resume() -> void:
	if not suspended:
		return
	suspended = false
	_start_tries = 10
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if unique_flag != "" and GameState.has_flag(unique_flag):
		set_physics_process(false)
		return
	_start_tries -= 1
	var last := _start_tries <= 0
	while enemies.size() < count:
		if spawn_one(false, last) == null:
			break
	if enemies.size() >= count or last:
		set_physics_process(false)


## Spawn one enemy now. Returns it, or null if no free spot was found.
## `warn`: report a failure (off while the camp is still retrying at start).
func spawn_one(rise: bool, warn := true) -> Enemy:
	if suspended:
		return null
	if enemy_data == null:
		push_error("%s has no enemy_data" % name)
		return null
	var spot: Variant = _find_spot()
	if spot == null:
		if warn:
			push_warning("%s: no free spawn spot" % name)
		return null
	var e := (load(BOSS_SCENE if enemy_data is BossData else ENEMY_SCENE) as PackedScene).instantiate() as Enemy
	e.data = enemy_data
	e.data_path = enemy_data.resource_path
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
	if unique_flag != "":
		GameState.set_flag(unique_flag)
		return
	if respawn_time <= 0.0:
		return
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
		if terrain_only and (collider == null or not (collider.get_parent() is IslandTerrain)):
			continue                               # landed on a roof, rock or tree, not open ground
		var ground: Vector3 = hit["position"]
		probe.transform = Transform3D(Basis(), ground + Vector3.UP * 1.05)
		if space.intersect_shape(probe, 1).is_empty():
			return ground + Vector3.UP * 0.05
	return null
