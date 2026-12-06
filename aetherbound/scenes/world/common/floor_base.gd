## Root script for every floor scene. Spawns the player at the floor's Waystone, adds the HUD and
## pause menu, tracks which zone the player is in, catches players who fall off the island and
## brings defeated players back. Floor-specific logic goes in a script that extends this one
## (override _ready() and call super()).
class_name FloorBase
extends Node3D

## Loaded in _ready() rather than with `const preload`: floors are loaded on a background thread,
## and in Godot 4.7 a const preload inside a thread-loaded script leaks one object at exit.
const PLAYER_SCENE := "res://scenes/characters/player/player.tscn"
const HUD_SCENE := "res://scenes/ui/hud.tscn"
const PAUSE_SCENE := "res://scenes/ui/pause_menu.tscn"

@export var floor_data: FloorData
## Waystone the player arrives at and respawns at.
@export var spawn_waystone: Waystone
## Falling below this height counts as falling off the floor.
@export var kill_height := -45.0
## Seconds between being defeated and waking up at the Waystone.
@export var defeat_respawn_delay := 4.0

var player: Player
var hud: Hud
var pause_menu: PauseMenu
## Highest-priority zone the player is currently inside (null before the first physics frame).
var current_zone: AreaZone

var _zones: Array[AreaZone] = []


func _ready() -> void:
	EventBus.zone_entered.connect(_on_zone_entered)
	EventBus.zone_exited.connect(_on_zone_exited)
	EventBus.player_died.connect(_on_player_died)
	player = (load(PLAYER_SCENE) as PackedScene).instantiate()
	add_child(player)
	respawn_player()
	hud = (load(HUD_SCENE) as PackedScene).instantiate()
	add_child(hud)
	hud.bind(self)
	pause_menu = (load(PAUSE_SCENE) as PackedScene).instantiate()
	add_child(pause_menu)
	GameState.in_game = true
	if floor_data:
		GameState.current_floor = floor_data.floor_number
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	EventBus.floor_entered.emit(floor_data)


func _exit_tree() -> void:
	HitStop.reset()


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
	EventBus.player_respawned.emit("defeated")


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
