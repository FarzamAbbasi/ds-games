## Finds every ItemData in data/items/ at startup and looks items up by id (used by saves, loot
## tables built in code, and starting gear). Registered as the ItemDB autoload.
extends Node

const ITEM_DIR := "res://data/items/"

var _items := {}


func _ready() -> void:
	for file in ResourceLoader.list_directory(ITEM_DIR):
		# Exported builds list "x.tres.remap"; ResourceLoader resolves the original name.
		var path := ITEM_DIR + file.trim_suffix(".remap")
		if not path.ends_with(".tres"):
			continue
		var data := load(path) as ItemData
		if data == null or data.id == "":
			push_warning("ItemDB: %s is not an ItemData with an id" % path)
			continue
		if _items.has(data.id):
			push_warning("ItemDB: duplicate item id %s" % data.id)
		_items[data.id] = data


func get_item(id: String) -> ItemData:
	return _items.get(id)


func all_items() -> Array:
	return _items.values()


func count() -> int:
	return _items.size()
