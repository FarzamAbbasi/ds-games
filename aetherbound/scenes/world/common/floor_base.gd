## Root script for every floor scene. Spawns the player at the floor's Waystone, adds the HUD and
## pause menu, and catches players who fall off the island. Floor-specific logic goes in a script
## that extends this one (override _ready() and call super()).
class_name FloorBase
extends Node3D

const PLAYER_SCENE := preload("res://scenes/characters/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const PAUSE_SCENE := preload("res://scenes/ui/pause_menu.tscn")

@export var floor_data: FloorData
## Waystone the player arrives at and respawns at.
@export var spawn_waystone: Waystone
## Falling below this height counts as falling off the floor.
@export var kill_height := -45.0

var player: Player
var hud: Hud
var pause_menu: PauseMenu


func _ready() -> void:
	player = PLAYER_SCENE.instantiate()
	add_child(player)
	respawn_player()
	hud = HUD_SCENE.instantiate()
	add_child(hud)
	hud.bind(self)
	pause_menu = PAUSE_SCENE.instantiate()
	add_child(pause_menu)
	GameState.in_game = true
	if floor_data:
		GameState.current_floor = floor_data.floor_number
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	EventBus.floor_entered.emit(floor_data)


func respawn_player() -> void:
	var where := spawn_waystone.spawn_point.global_transform if spawn_waystone else Transform3D(Basis(), Vector3.UP * 20.0)
	player.teleport_to(where)


func _physics_process(_delta: float) -> void:
	if player and player.global_position.y < kill_height:
		respawn_player()
		EventBus.player_respawned.emit("fell")
