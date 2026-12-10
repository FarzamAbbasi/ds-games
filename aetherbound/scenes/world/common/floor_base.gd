## Root script for every floor scene (and dungeon). Spawns the player at the floor's Waystone (or
## at the SceneDoor they travelled through), adds the HUD, pause menu, character menu, dialogue
## box and shop menu, tracks which zone the player is in, catches players who fall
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
const DIALOGUE_BOX_SCRIPT := "res://scenes/ui/dialogue_box.gd"
const SHOP_MENU_SCRIPT := "res://scenes/ui/shop_menu.gd"
const CUTSCENE_PLAYER_SCRIPT := "res://scenes/ui/cutscene_player.gd"
const DEATH_SCREEN_SCRIPT := "res://scenes/ui/death_screen.gd"
const WAYSTONE_MENU_SCRIPT := "res://scenes/ui/waystone_menu.gd"

@export var floor_data: FloorData
## Waystone the player arrives at and respawns at. Without one (dungeons), the first node in
## group "respawn" is used (DungeonBuilder puts its entrance there).
@export var spawn_waystone: Waystone
## Falling below this height counts as falling off the floor.
@export var kill_height := -45.0
## Seconds between being defeated and the death screen offering its choices.
@export var defeat_respawn_delay := 4.0
## Fraction of the progress toward the next level lost on defeat (normal mode).
@export var defeat_xp_penalty := 0.1

var player: Player
var hud: Hud
var pause_menu: PauseMenu
var character_menu: CharacterMenu
var dialogue_box: DialogueBox
var shop_menu: ShopMenu
var cutscene_player: CutscenePlayer
var death_screen: DeathScreen
var waystone_menu: WaystoneMenu
## Day / night and weather; only on outdoor floors (FloorData.outdoors).
var atmosphere: Atmosphere
## Multiplayer: other players in this scene, and the chat / party HUD (Milestone 9).
var net_avatars: NetAvatars
var net_enemies: NetEnemies
var social_hud: SocialHud
## Highest-priority zone the player is currently inside (null before the first physics frame).
var current_zone: AreaZone

var _zones: Array[AreaZone] = []
## Last place the player stood on solid ground, alive and outside any cutscene (saves use it).
var _safe_pos := Vector3.ZERO
var _has_safe := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("floor_base")
	EventBus.zone_entered.connect(_on_zone_entered)
	EventBus.zone_exited.connect(_on_zone_exited)
	EventBus.player_died.connect(_on_player_died)
	EventBus.enemy_killed.connect(_on_enemy_killed)
	GameState.character.leveled_up.connect(_on_leveled_up)
	_rng.randomize()
	player = (load(PLAYER_SCENE) as PackedScene).instantiate()
	if floor_data:
		player.footstep_surface = floor_data.footsteps
	add_child(player)
	if not _arrive():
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
	dialogue_box = (load(DIALOGUE_BOX_SCRIPT) as GDScript).new()
	add_child(dialogue_box)
	dialogue_box.bind(self)
	shop_menu = (load(SHOP_MENU_SCRIPT) as GDScript).new()
	add_child(shop_menu)
	shop_menu.bind(self)
	cutscene_player = (load(CUTSCENE_PLAYER_SCRIPT) as GDScript).new()
	add_child(cutscene_player)
	cutscene_player.bind(self)
	death_screen = (load(DEATH_SCREEN_SCRIPT) as GDScript).new()
	add_child(death_screen)
	death_screen.bind(self)
	EventBus.death_choice_made.connect(_on_death_choice)
	waystone_menu = (load(WAYSTONE_MENU_SCRIPT) as GDScript).new()
	add_child(waystone_menu)
	waystone_menu.bind(self)
	social_hud = SocialHud.new()
	social_hud.name = "SocialHud"
	add_child(social_hud)
	social_hud.bind(self, Net)
	net_avatars = NetAvatars.new()
	net_avatars.name = "NetAvatars"
	add_child(net_avatars)
	net_avatars.bind(self, Net)
	net_enemies = NetEnemies.new()
	net_enemies.name = "NetEnemies"
	add_child(net_enemies)
	net_enemies.bind(self, Net, net_avatars)
	if floor_data and floor_data.outdoors:
		atmosphere = Atmosphere.new()
		atmosphere.name = "Atmosphere"
		add_child(atmosphere)
		atmosphere.bind(self)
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


## This scene's name for world flags and story events ("floor_001", "crypt", ...).
func scene_key() -> String:
	return scene_file_path.get_file().get_basename() if scene_file_path != "" else String(name)


func respawn_player() -> void:
	player.teleport_to(respawn_transform())


func respawn_transform() -> Transform3D:
	if spawn_waystone:
		return spawn_waystone.spawn_point.global_transform
	var door := get_tree().get_first_node_in_group("respawn") as SceneDoor
	if door and is_ancestor_of(door):
		return door.arrival.global_transform
	return Transform3D(Basis(), Vector3.UP * 20.0)


## Coming through a SceneDoor: appear at the door whose arrival_id matches. Loading a save:
## appear exactly where it was made. False if neither applies.
func _arrive() -> bool:
	if GameState.pending_transform is Transform3D:
		var xf: Transform3D = GameState.pending_transform
		GameState.pending_transform = null
		GameState.pending_arrival = ""
		player.teleport_to(xf)
		return true
	var id := GameState.pending_arrival
	GameState.pending_arrival = ""
	if id == "":
		return false
	for n in get_tree().get_nodes_in_group("arrival"):
		var door := n as SceneDoor
		if door and door.arrival_id == id and is_ancestor_of(door):
			player.teleport_to(door.arrival.global_transform)
			return true
	push_warning("No SceneDoor with arrival_id %s" % id)
	return false


func _physics_process(_delta: float) -> void:
	if player == null:
		return
	if player.global_position.y < kill_height:
		respawn_player()
		EventBus.player_respawned.emit("fell")
	elif player.is_on_floor() and not player.is_dead() and not player.cinematic:
		_safe_pos = player.global_position
		_has_safe = true


## Where a save made now should put the player back: their last footing, or the respawn point.
func safe_transform() -> Transform3D:
	if _has_safe and not player.is_dead():
		# A transform that looks down the player's facing (-Z forward, as teleport_to expects).
		var f := player.facing if player.facing.length() > 0.01 else Vector3.FORWARD
		return Transform3D(Basis.looking_at(f, Vector3.UP), _safe_pos + Vector3.UP * 0.1)
	return respawn_transform()


## Name of where the player is, for save slots: the current zone, else the scene's title.
func place_name() -> String:
	if current_zone and current_zone.zone_name != "":
		return current_zone.zone_name
	return floor_data.display_name if floor_data else String(name)


## What the player wakes at after "Rise here": the Waystone's name or the dungeon entrance.
func respawn_name() -> String:
	if spawn_waystone:
		return spawn_waystone.waystone_name
	return "the entrance"


## Whether this scene is a side area (dungeon) of its floor rather than the floor itself.
func is_side_area() -> bool:
	var main := GameState.floor_data(GameState.current_floor)
	return main != null and main.scene_path != scene_file_path and spawn_waystone == null


## Defeat. Normal mode: lose part of the progress to the next level now (so quitting can't dodge
## it); the death screen then offers where to wake. Hardcore: the save is already gone
## (SaveManager), and the death screen only offers the title.
func _on_player_died() -> void:
	var lost := 0
	if not GameState.hardcore:
		lost = GameState.character.lose_xp_fraction(defeat_xp_penalty)
		if lost > 0:
			EventBus.notice.emit("Lost %d XP." % lost, "warning")
	death_screen.show_death(lost, player.last_hit_by, defeat_respawn_delay)


func _on_death_choice(choice: String) -> void:
	match choice:
		"here":
			player.revive()
			respawn_player()
			EventBus.player_respawned.emit("defeated")
		"town":
			player.revive()
			var main := GameState.floor_data(GameState.current_floor)
			GameState.travel(main.scene_path, main, "")
		"load":
			if not SaveManager.load_game(SaveManager.current_slot):
				player.revive()
				respawn_player()
				EventBus.player_respawned.emit("defeated")
		"title":
			GameState.return_to_title()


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
