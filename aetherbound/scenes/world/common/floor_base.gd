## Root script for every floor scene. Spawns the player at the floor's Waystone, adds the HUD,
## pause menu and character menu, tracks which zone the player is in, catches players who fall
## off the island, brings defeated players back (with a small XP penalty) and hands out kill
## rewards: XP, loot and gold dropped as LootDrops. Floor-specific logic goes in a script that
## extends this one (override _ready() and call super()).
class_name FloorBase
extends Node3D

## Loaded in _ready() rather than with `const preload`: floors are loaded on a background thread,
## and in Godot 4.7 a const preload inside a thread-loaded script leaks one object at exit.
const PLAYER_SCENE := "res://scenes/characters/player/player.tscn"
const HUD_SCENE := "res://scenes/ui/hud.tscn"
const PAUSE_SCENE := "res://scenes/ui/pause_menu.tscn"
const CHARACTER_MENU_SCENE := "res://scenes/ui/character_menu.tscn"

@export var floor_data: FloorData
## Waystone the player arrives at and respawns at.
@export var spawn_waystone: Waystone
## Falling below this height counts as falling off the floor.
@export var kill_height := -45.0
## Seconds between being defeated and waking up at the Waystone.
@export var defeat_respawn_delay := 4.0
## Fraction of the progress toward the next level lost on defeat (normal mode).
@export var defeat_xp_penalty := 0.1

var player: Player
var hud: Hud
var pause_menu: PauseMenu
var character_menu: CharacterMenu
## Highest-priority zone the player is currently inside (null before the first physics frame).
var current_zone: AreaZone

var _zones: Array[AreaZone] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	EventBus.zone_entered.connect(_on_zone_entered)
	EventBus.zone_exited.connect(_on_zone_exited)
	EventBus.player_died.connect(_on_player_died)
	EventBus.enemy_killed.connect(_on_enemy_killed)
	GameState.character.leveled_up.connect(_on_leveled_up)
	_rng.randomize()
	player = (load(PLAYER_SCENE) as PackedScene).instantiate()
	add_child(player)
	respawn_player()
	hud = (load(HUD_SCENE) as PackedScene).instantiate()
	add_child(hud)
	hud.bind(self)
	pause_menu = (load(PAUSE_SCENE) as PackedScene).instantiate()
	add_child(pause_menu)
	# Added after the pause menu so it sees Esc first and can close itself without pausing.
	character_menu = (load(CHARACTER_MENU_SCENE) as PackedScene).instantiate()
	add_child(character_menu)
	character_menu.bind(self)
	GameState.in_game = true
	if floor_data:
		GameState.current_floor = floor_data.floor_number
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	EventBus.floor_entered.emit(floor_data)


func _exit_tree() -> void:
	HitStop.reset()
	# The character sheet outlives the floor: do not leave a connection to this node behind.
	if GameState.character.leveled_up.is_connected(_on_leveled_up):
		GameState.character.leveled_up.disconnect(_on_leveled_up)


func respawn_player() -> void:
	var where := spawn_waystone.spawn_point.global_transform if spawn_waystone else Transform3D(Basis(), Vector3.UP * 20.0)
	player.teleport_to(where)


func _physics_process(_delta: float) -> void:
	if player and player.global_position.y < kill_height:
		respawn_player()
		EventBus.player_respawned.emit("fell")


func _on_player_died() -> void:
	await get_tree().create_timer(defeat_respawn_delay, false).timeout
	if not is_instance_valid(player):
		return
	player.revive()
	respawn_player()
	var lost := GameState.character.lose_xp_fraction(defeat_xp_penalty)
	EventBus.player_respawned.emit("defeated")
	if lost > 0:
		EventBus.notice.emit("Lost %d XP." % lost, "warning")


# --- Rewards -------------------------------------------------------------------------------

func _on_enemy_killed(enemy: Node3D) -> void:
	var e := enemy as Enemy
	if e == null:
		return
	var sheet := GameState.character
	var xp := sheet.xp_for_kill(e.data.xp_reward, e.data.level)
	EventBus.notice.emit("+%d XP" % xp, "xp")
	sheet.add_xp(xp)
	var table := e.data.loot_table
	if table == null:
		return
	var origin := e.global_position + Vector3.UP * 0.8
	for inst in table.roll_items(_rng):
		spawn_drop(inst, 0, origin)
	var gold := table.roll_gold(_rng)
	if gold > 0:
		spawn_drop(null, gold, origin)


## Put an item (or gold, when inst is null) on the ground near `origin`.
func spawn_drop(inst: ItemInstance, gold: int, origin: Vector3, delay := 0.5) -> LootDrop:
	var angle := _rng.randf() * TAU
	var to := origin + Vector3(cos(angle), 0.0, sin(angle)) * _rng.randf_range(0.8, 1.8)
	to.y = _ground_height(to, origin.y)
	var d := LootDrop.make(inst, gold, origin, to)
	d.pickup_delay = delay
	add_child(d)
	return d


func _ground_height(at: Vector3, fallback: float) -> float:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 4.0, at + Vector3.DOWN * 20.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return (hit["position"] as Vector3).y if not hit.is_empty() else fallback - 0.8


func _on_leveled_up(new_level: int) -> void:
	EventBus.player_leveled_up.emit(new_level)


func _on_zone_entered(zone: AreaZone) -> void:
	if not _zones.has(zone):
		_zones.append(zone)
	_refresh_zone()


func _on_zone_exited(zone: AreaZone) -> void:
	_zones.erase(zone)
	_refresh_zone()


func _refresh_zone() -> void:
	var top: AreaZone = null
	for z in _zones:
		if is_instance_valid(z) and (top == null or z.zone_priority > top.zone_priority):
			top = z
	if top == current_zone or top == null:
		return
	var previous := current_zone
	current_zone = top
	EventBus.current_zone_changed.emit(top, previous)
