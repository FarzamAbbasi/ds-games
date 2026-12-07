## Content registry (autoload "ItemDB"). At startup it finds every ItemData in data/items/ and every
## QuestData in data/quests/, and looks them up by id. Saves, loot tables built in code, starting
## gear, rewards and quest logic all go through it, so content is referenced by id, never by path.
extends Node

const ITEM_DIR := "res://data/items/"
const QUEST_DIR := "res://data/quests/"

var _items := {}
var _quests := {}


func _ready() -> void:
	_items = _load_dir(ITEM_DIR)
	_quests = _load_dir(QUEST_DIR)


## id -> resource for every .tres in `dir` that has a non-empty `id`.
func _load_dir(dir: String) -> Dictionary:
	var out := {}
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for file in ResourceLoader.list_directory(dir):
		# Exported builds list "x.tres.remap"; ResourceLoader resolves the original name.
		var path := dir + file.trim_suffix(".remap")
		if not path.ends_with(".tres"):
			continue
		var res := load(path)
		var id: String = res.get("id") if res else ""
		if id == "":
			push_warning("ItemDB: %s has no id" % path)
			continue
		if out.has(id):
			push_warning("ItemDB: duplicate id %s in %s" % [id, dir])
		out[id] = res
	return out


func get_item(id: String) -> ItemData:
	return _items.get(id)


func all_items() -> Array:
	return _items.values()


func count() -> int:
	return _items.size()


func get_quest(id: String) -> QuestData:
	return _quests.get(id)


## Every quest, sorted by id (stable order for the journal).
func all_quests() -> Array:
	var ids := _quests.keys()
	ids.sort()
	var out := []
	for id in ids:
		out.append(_quests[id])
	return out
