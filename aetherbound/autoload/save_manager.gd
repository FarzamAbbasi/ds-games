## Save slots on disk: three JSON files in `save_dir` (user://saves/ by default).
##
## A save holds GameState.to_save_dict() (character, quests, world flags, floor, play time,
## stats) plus where the player stands (scene, position, facing) and a short summary for the
## title screen. Writes are atomic: the new file is written next to the old one, the old one is
## kept as `.bak`, and loading falls back to the backup if the main file is damaged.
##
## Autosaves happen on arriving in a scene, starting or finishing a quest, levelling up, beating
## a boss, after a cutscene, and every 5 minutes spent in a safe zone. A rest at a Waystone saves
## manually; leaving through the pause menu or closing the window saves too. Nothing is written while
## `current_slot` is -1 (a scene started straight from the editor, or a test), while the player
## is dead, or while a scene is loading. Hardcore characters lose their slot when they die.
##
## The Memorial (Milestone 13): when a hardcore character falls, a line about them (name, level,
## floor and place, what felled them, kills, bosses, time in the Spire, date) is added to
## `memorial.json` in `save_dir` before their save is erased. It is kept apart from the slots,
## newest first, at most MEMORIAL_MAX names. The title screen shows it.
extends Node

const SLOT_COUNT := 3
const MIN_AUTOSAVE_GAP := 1.5       # seconds between two autosaves
## In a safe zone (towns), also autosave this often (seconds of play since the last save).
const SAFE_ZONE_INTERVAL := 300.0
## Names kept on the Memorial (the oldest are dropped past this).
const MEMORIAL_MAX := 100

var save_dir := "user://saves/"
## Slot the running game saves into; -1 = none (nothing is written).
var current_slot := -1
## Autosaves can be switched off (tests); manual saves still work.
var autosave_enabled := true
## Unix time of the last successful write this session (0 = none).
var last_saved_at := 0.0

var _pending_reason := ""
var _pending_at := 0.0
var _last_write_msec := -100000
var _since_save := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(false)
	EventBus.floor_entered.connect(func(_d: FloorData) -> void: request_autosave("arrived", 0.6))
	EventBus.quest_changed.connect(_on_quest_changed)
	EventBus.player_leveled_up.connect(func(_l: int) -> void: request_autosave("level"))
	EventBus.boss_defeated.connect(func(_b: Node3D) -> void: request_autosave("boss", 1.0))
	EventBus.cutscene_finished.connect(func(_id: String, _s: bool) -> void: request_autosave("story", 0.3))
	EventBus.player_died.connect(_on_player_died)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_and_quit()


## Save (if a game is running) and close the game.
func save_and_quit() -> void:
	if GameState.in_game:
		save_game("quit")
	AudioManager.stop_all()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit()


# --- Paths ---------------------------------------------------------------------------------

func slot_path(slot: int) -> String:
	return save_dir.path_join("slot_%d.json" % (slot + 1))


func _ensure_dir() -> bool:
	if DirAccess.dir_exists_absolute(save_dir):
		return true
	return DirAccess.make_dir_recursive_absolute(save_dir) == OK


# --- Writing -------------------------------------------------------------------------------

## Ask for an autosave `delay` seconds from now. Several requests close together become one.
func request_autosave(reason: String, delay := 0.25) -> void:
	if not autosave_enabled or current_slot < 0:
		return
	var at := Time.get_ticks_msec() / 1000.0 + delay
	if _pending_reason == "" or at > _pending_at:
		_pending_at = at
	_pending_reason = reason


func _process(delta: float) -> void:
	if GameState.in_game and not get_tree().paused:
		_since_save += delta
		if _since_save >= SAFE_ZONE_INTERVAL and _pending_reason == "":
			var f := _floor()
			if f and f.current_zone and f.current_zone.is_safe_zone:
				request_autosave("timer", 0.0)
	if _pending_reason == "":
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < _pending_at or now - _last_write_msec / 1000.0 < MIN_AUTOSAVE_GAP:
		return
	if not can_save():
		if not GameState.in_game:
			_pending_reason = ""          # left the game: drop it
		return
	var reason := _pending_reason
	_pending_reason = ""
	save_game(reason)


## Whether the game is in a state worth writing down right now.
func can_save() -> bool:
	if current_slot < 0 or not GameState.in_game or SceneLoader.is_loading():
		return false
	var f := _floor()
	return f != null and f.player != null and not f.player.is_dead()


## Write the running game to `slot` (default: the current one). Returns true on success.
func save_game(reason := "manual", slot := -2) -> bool:
	if slot == -2:
		slot = current_slot
	if slot < 0 or slot >= SLOT_COUNT or not can_save():
		return false
	if not _ensure_dir():
		push_error("Cannot create the save folder %s" % save_dir)
		return false
	var data := snapshot(reason)
	var text := JSON.stringify(data, "\t")
	var path := slot_path(slot)
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write %s (error %d)" % [tmp, FileAccess.get_open_error()])
		return false
	file.store_string(text)
	file.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path + ".bak")
		DirAccess.rename_absolute(path, path + ".bak")
	if DirAccess.rename_absolute(tmp, path) != OK:
		push_error("Cannot move %s into place" % tmp)
		return false
	_last_write_msec = Time.get_ticks_msec()
	_since_save = 0.0
	last_saved_at = Time.get_unix_time_from_system()
	current_slot = slot
	EventBus.game_saved.emit(slot, reason)
	return true


## The whole save as a Dictionary (also used by tests).
func snapshot(reason := "manual") -> Dictionary:
	var f := _floor()
	var loc := {}
	var place := ""
	if f:
		var xform := f.safe_transform()
		var fwd := -xform.basis.z
		loc = {
			"scene": f.scene_file_path,
			"info": f.floor_data.resource_path if f.floor_data else "",
			"position": [xform.origin.x, xform.origin.y, xform.origin.z],
			"yaw": atan2(-fwd.x, -fwd.z),
		}
		place = f.place_name()
	var game := GameState.to_save_dict()
	return {
		"version": GameState.SAVE_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"reason": reason,
		"summary": {
			"name": GameState.character_name, "level": GameState.character.level,
			"floor": GameState.current_floor, "place": place, "play_time": GameState.play_time,
			"hardcore": GameState.hardcore, "gold": GameState.character.gold,
		},
		"game": game,
		"location": loc,
	}


# --- Reading -------------------------------------------------------------------------------

## The parsed save in `slot`, or {} when there is none or both copies are damaged.
func read_slot(slot: int) -> Dictionary:
	for path: String in [slot_path(slot), slot_path(slot) + ".bak"]:
		var d := _read_file(path)
		if not d.is_empty():
			return d
	return {}


func _read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return {}                      # damaged: the caller tries the backup
	var d := json.data as Dictionary
	if int(d.get("version", 0)) < 1 or int(d.get("version", 0)) > GameState.SAVE_VERSION:
		return {}
	if not (d.get("game") is Dictionary) or not (d.get("summary") is Dictionary):
		return {}
	return d


func has_save(slot: int) -> bool:
	return FileAccess.file_exists(slot_path(slot)) or FileAccess.file_exists(slot_path(slot) + ".bak")


## One line per slot for menus: {} = empty; {"damaged": true} = a file that can't be read;
## otherwise the save's summary plus "saved_at".
func slot_info(slot: int) -> Dictionary:
	if not has_save(slot):
		return {}
	var d := read_slot(slot)
	if d.is_empty():
		return {"damaged": true}
	var info: Dictionary = (d["summary"] as Dictionary).duplicate()
	info["saved_at"] = float(d.get("saved_at", 0.0))
	return info


## Two lines describing a slot for menus.
func describe(slot: int) -> String:
	var info := slot_info(slot)
	if info.is_empty():
		return "Slot %d  ·  Empty" % (slot + 1)
	if info.has("damaged"):
		return "Slot %d  ·  Damaged save (it can't be read)" % (slot + 1)
	var minutes := int(float(info.get("play_time", 0.0)) / 60.0)
	var place := str(info.get("place", ""))
	return "Slot %d  ·  %s  ·  Level %d%s\nFloor %d%s  ·  %dh %02dm played  ·  saved %s" % [
			slot + 1, str(info.get("name", "?")), int(info.get("level", 1)),
			"  ·  HARDCORE" if bool(info.get("hardcore", false)) else "",
			int(info.get("floor", 1)), (", " + place) if place != "" else "", minutes / 60, minutes % 60,
			local_time(float(info.get("saved_at", 0.0)))]


## "2026-12-07 14:05" in the computer's time zone.
static func local_time(unix: float) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d := Time.get_datetime_dict_from_unix_time(int(unix) + bias)
	return "%04d-%02d-%02d %02d:%02d" % [d.year, d.month, d.day, d.hour, d.minute]


## Slot of the most recent readable save, or -1.
func latest_slot() -> int:
	var best := -1
	var best_t := -1.0
	for i in SLOT_COUNT:
		var info := slot_info(i)
		if info.is_empty() or info.has("damaged"):
			continue
		if float(info["saved_at"]) > best_t:
			best_t = float(info["saved_at"])
			best = i
	return best


## First slot with nothing in it, or -1 when all are taken.
func first_free_slot() -> int:
	for i in SLOT_COUNT:
		if not has_save(i):
			return i
	return -1


func delete_slot(slot: int) -> void:
	for suffix: String in ["", ".bak", ".tmp"]:
		var p := slot_path(slot) + suffix
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	if slot == current_slot:
		current_slot = -1


## Load `slot` and travel to where it was saved. Returns false if it can't be read.
func load_game(slot: int) -> bool:
	var d := read_slot(slot)
	if d.is_empty() or SceneLoader.is_loading():
		return false
	GameState.load_save_dict(d["game"])
	current_slot = slot
	_pending_reason = ""
	var loc: Dictionary = d.get("location", {}) if d.get("location") is Dictionary else {}
	var scene := str(loc.get("scene", ""))
	var info: FloorData = null
	var info_path := str(loc.get("info", ""))
	if info_path != "" and ResourceLoader.exists(info_path):
		info = load(info_path) as FloorData
	var pos: Variant = loc.get("position")
	if scene != "" and ResourceLoader.exists(scene) and pos is Array and (pos as Array).size() == 3:
		var p := pos as Array
		GameState.pending_transform = Transform3D(Basis(Vector3.UP, float(loc.get("yaw", 0.0))),
				Vector3(float(p[0]), float(p[1]), float(p[2])))
		SceneLoader.change_scene(scene, info)
		return true
	# No usable location (an old or hand-edited file): start at the saved floor's Waystone.
	GameState.pending_transform = null
	return GameState.enter_floor(GameState.current_floor) or GameState.enter_floor(1)


# --- Events --------------------------------------------------------------------------------

func _on_quest_changed(_id: String, what: String) -> void:
	if what == "started" or what == "completed":
		request_autosave("quest")


func _on_player_died() -> void:
	_pending_reason = ""
	if GameState.hardcore:
		var f := _floor()
		record_fallen(f.player.last_hit_by if f and f.player else "")
	# One life: the save goes the moment they fall, so quitting can't undo it.
	if GameState.hardcore and current_slot >= 0:
		delete_slot(current_slot)


# --- The Memorial ----------------------------------------------------------------------------

func memorial_path() -> String:
	return save_dir.path_join("memorial.json")


## Everyone on the Memorial, newest first. Entries that don't look right are skipped.
func memorial() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not FileAccess.file_exists(memorial_path()):
		return out
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(memorial_path())) != OK or not json.data is Array:
		return out                  # damaged: read as empty (the next name starts a new list)
	var parsed: Array = json.data
	for e: Variant in parsed:
		if e is Dictionary and (e as Dictionary).get("name") is String:
			out.append(_clean_entry(e))
	return out


static func _clean_entry(e: Dictionary) -> Dictionary:
	var num := func(k: String) -> float: return float(e[k]) if e.get(k) is float or e.get(k) is int else 0.0
	var txt := func(k: String) -> String: return String(e[k]).left(60) if e.get(k) is String else ""
	return {"name": String(e["name"]).left(40), "level": int(num.call("level")), "floor": int(num.call("floor")),
			"floor_name": txt.call("floor_name"), "place": txt.call("place"), "cause": txt.call("cause"),
			"kills": int(num.call("kills")), "bosses": int(num.call("bosses")), "play_time": num.call("play_time"),
			"time": num.call("time")}


## Put the current (hardcore) character on the Memorial. Returns the entry.
func record_fallen(cause: String) -> Dictionary:
	var info := GameState.floor_data(GameState.current_floor)
	var f := _floor()
	var entry := {
		"name": GameState.character_name, "level": GameState.character.level, "floor": GameState.current_floor,
		"floor_name": info.display_name if info else "", "cause": cause,
		"place": f.current_zone.zone_name if f and f.current_zone else "",
		"kills": int(GameState.stats.get("kills", 0)), "bosses": int(GameState.stats.get("bosses", 0)),
		"play_time": GameState.play_time, "time": Time.get_unix_time_from_system(),
	}
	var all := memorial()
	all.push_front(_clean_entry(entry))
	if all.size() > MEMORIAL_MAX:
		all.resize(MEMORIAL_MAX)
	if not _ensure_dir():
		push_error("Cannot create the save folder %s" % save_dir)
		return entry
	var tmp := memorial_path() + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write the Memorial")
		return entry
	file.store_string(JSON.stringify(all, "  "))
	file.close()
	DirAccess.rename_absolute(tmp, memorial_path())
	return entry


## One Memorial line for the title screen.
static func memorial_line(e: Dictionary) -> String:
	var minutes := int(float(e.get("play_time", 0.0)) / 60.0)
	var where := "Floor %d" % int(e.get("floor", 1))
	if String(e.get("floor_name", "")) != "":
		where += " · " + String(e["floor_name"])
	if String(e.get("place", "")) != "" and String(e["place"]) != String(e.get("floor_name", "")):
		where += ", " + String(e["place"])
	var cause := String(e.get("cause", ""))
	return "%s  ·  Level %d  ·  %s\n%s  ·  %d foes, %d bosses  ·  %dh %02dm  ·  %s" % [
			String(e.get("name", "?")), int(e.get("level", 1)), where,
			("Felled by " + cause) if cause != "" else "Lost to the Spire",
			int(e.get("kills", 0)), int(e.get("bosses", 0)), minutes / 60, minutes % 60,
			local_time(float(e.get("time", 0.0)))]


func _floor() -> FloorBase:
	return get_tree().get_first_node_in_group("floor_base") as FloorBase
