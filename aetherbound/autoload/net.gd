## The game's own multiplayer session (a NetSession). Pause menu → Multiplayer hosts or joins.
## For quick tests, the command line can do it too, once the first floor loads:
##   godot --path . -- --host[=PORT]
##   godot --path . -- --join=ADDRESS[:PORT]
## Going back to the title screen leaves the game.
extends NetSession

## Port used when none is given.
var port := DEFAULT_PORT
## Last address joined (the Multiplayer panel fills it in).
var last_address := "127.0.0.1"

var _auto := ""          # "host" or "join", from the command line
var _auto_address := ""


func _ready() -> void:
	super()
	for arg in OS.get_cmdline_user_args():
		if arg == "--host" or arg.begins_with("--host="):
			_auto = "host"
			if arg.contains("="):
				port = int(arg.get_slice("=", 1))
		elif arg.begins_with("--join="):
			_auto = "join"
			var target := arg.get_slice("=", 1)
			_auto_address = target.get_slice(":", 0)
			if target.contains(":"):
				port = int(target.get_slice(":", 1))
	# Log what happens to the console too (useful for a headless host).
	system_message.connect(_log)
	EventBus.floor_entered.connect(_on_floor_entered)
	SceneLoader.scene_changed.connect(_on_scene_changed)
	GameState.character.leveled_up.connect(_on_leveled_up)


## This player's hello, from the current character.
func local_info() -> Dictionary:
	return {"name": GameState.character_name, "level": GameState.character.level,
			"appearance": GameState.character.appearance()}


func host_game(p := -1) -> Error:
	if p > 0:
		port = p
	return host(port, local_info())


func join_game(address: String, p := -1) -> Error:
	if p > 0:
		port = p
	last_address = address
	return join(address, port, local_info())


func _on_floor_entered(_data: FloorData) -> void:
	if _auto == "host":
		host_game()
	elif _auto == "join":
		join_game(_auto_address)
	_auto = ""
	if is_online():
		send_info(GameState.character.level, GameState.character.appearance())


func _on_scene_changed(scene: Node) -> void:
	if scene and scene.name == "MainMenu" and is_online():
		leave()
		system_message.emit("You left the multiplayer game.")
	# A new game replaces the character sheet; follow the new one.
	if not GameState.character.leveled_up.is_connected(_on_leveled_up):
		GameState.character.leveled_up.connect(_on_leveled_up)


func _log(text: String) -> void:
	print("[net] ", text)


func _on_leveled_up(level: int) -> void:
	if is_online():
		send_info(level, GameState.character.appearance())
