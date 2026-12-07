## Plays the story. Loads every StoryEvent (data/story/events) and LoreEntry (data/lore), checks
## the events whenever a scene is entered or a world flag changes, and plays each ready one once
## through the current FloorBase's CutscenePlayer, waiting until no dialogue, shop, menu,
## loading screen or other cutscene is in the way.
## Tests that don't want cutscenes set `enabled = false`.
extends Node

const EVENT_DIR := "res://data/story/events/"
const LORE_DIR := "res://data/lore/"

var enabled := true
var events: Array[StoryEvent] = []
var lore := {}                      # id -> LoreEntry
var _ready_at := {}                 # StoryEvent -> msec when it may start


func _ready() -> void:
	for res in _load_dir(EVENT_DIR):
		if res is StoryEvent:
			events.append(res)
	events.sort_custom(func(a: StoryEvent, b: StoryEvent) -> bool:
		return a.priority < b.priority if a.priority != b.priority else a.id < b.id)
	for res in _load_dir(LORE_DIR):
		if res is LoreEntry:
			lore[res.id] = res
	EventBus.floor_entered.connect(func(_d: FloorData) -> void: check())
	EventBus.flag_changed.connect(func(_f: String, _on: bool) -> void: check())


func _load_dir(dir: String) -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		var file := f.trim_suffix(".remap")
		if file.ends_with(".tres"):
			out.append(load(dir + file))
	return out


func get_event(id: String) -> StoryEvent:
	for e in events:
		if e.id == id:
			return e
	return null


## Lore entries sorted by id.
func all_lore() -> Array[LoreEntry]:
	var out: Array[LoreEntry] = []
	for id in lore:
		out.append(lore[id])
	out.sort_custom(func(a: LoreEntry, b: LoreEntry) -> bool: return a.id < b.id)
	return out


func read_lore() -> Array[LoreEntry]:
	return all_lore().filter(func(e: LoreEntry) -> bool: return GameState.has_flag(e.read_flag()))


## Note every event whose conditions now hold (it starts after its delay, when nothing blocks).
func check() -> void:
	for e in events:
		if is_eligible(e) and not _ready_at.has(e):
			_ready_at[e] = Time.get_ticks_msec() + int(e.delay * 1000.0)
	for e in _ready_at.keys():
		if not is_eligible(e):
			_ready_at.erase(e)


func is_eligible(e: StoryEvent) -> bool:
	if GameState.has_flag(e.done_flag()):
		return false
	var f := current_floor()
	if f == null:
		return false
	if e.scene_key != "" and f.scene_key() != e.scene_key:
		return false
	for flag in e.requires_flags:
		if not GameState.has_flag(flag):
			return false
	for flag in e.blocks_flags:
		if GameState.has_flag(flag):
			return false
	return true


func current_floor() -> FloorBase:
	return get_tree().get_first_node_in_group("floor_base") as FloorBase


## Whether anything on screen should stop a cutscene from starting now.
func is_blocked(f: FloorBase) -> bool:
	if SceneLoader.is_loading() or get_tree().paused or f.player == null or f.player.is_dead():
		return true
	if f.dialogue_box and f.dialogue_box.is_open():
		return true
	if f.shop_menu and f.shop_menu.is_open():
		return true
	if f.character_menu and f.character_menu.is_open():
		return true
	if f.waystone_menu and f.waystone_menu.is_open():
		return true
	if f.social_hud and f.social_hud.is_typing():
		return true
	return f.cutscene_player == null or f.cutscene_player.is_playing()


func _process(_delta: float) -> void:
	if not enabled or _ready_at.is_empty():
		return
	var f := current_floor()
	if f == null or is_blocked(f):
		return
	var now := Time.get_ticks_msec()
	for e in events:
		if _ready_at.has(e) and now >= _ready_at[e]:
			_ready_at.erase(e)
			if is_eligible(e):
				play(e)
			return


## Play an event now (also used by tests). Marks it done first, so a skip can't replay it.
func play(e: StoryEvent) -> void:
	var f := current_floor()
	GameState.set_flag(e.done_flag())
	for flag in e.sets_flags:
		GameState.set_flag(flag)
	if e.cutscene and f and f.cutscene_player:
		f.cutscene_player.play(e.cutscene)
