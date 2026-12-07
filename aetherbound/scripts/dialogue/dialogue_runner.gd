## Plays a DialogueData step by step. The UI (DialogueBox) listens to its signals and calls
## advance() after a line and choose(i) on a menu. Conditions and actions are answered by a
## context object with check(condition) -> bool and run(action) -> String ("" = success).
class_name DialogueRunner
extends RefCounted

signal line_shown(speaker: String, text: String)
## choices: Array of {"text": String, "index": int}
signal choices_shown(choices: Array)
signal finished

var data: DialogueData
var context: Object
var running := false
## Speaker used for lines written without "Name:".
var default_speaker := ""

var _node := ""
var _index := 0
var _menu: Array = []          # visible choice entries of the open menu
var _ending := false           # an action failed: its reason is on screen, the next advance ends


func start(dialogue: DialogueData, ctx: Object, node := "start") -> void:
	data = dialogue
	context = ctx
	running = true
	_ending = false
	for e in data.errors():
		push_warning("Dialogue %s: %s" % [data.id, e])
	_goto(node)


## Continue after a line.
func advance() -> void:
	if not running or not _menu.is_empty():
		return
	if _ending:
		stop()
		return
	_step()


func choose(i: int) -> void:
	if not running or i < 0 or i >= _menu.size():
		return
	var e: Dictionary = _menu[i]
	_menu = []
	if not _run_actions(e["actions"]):
		return
	_goto(e["target"])


func stop() -> void:
	if running:
		running = false
		_menu = []
		finished.emit()


func _goto(node: String) -> void:
	if node == "end" or node == "" or not data.nodes().has(node):
		stop()
		return
	_node = node
	_index = 0
	_step()


## Run entries until something needs the player (a line or a menu), or the node ends.
func _step() -> void:
	var entries: Array = data.nodes()[_node]
	while running and _index < entries.size():
		var e: Dictionary = entries[_index]
		_index += 1
		if not _conds_hold(e["conds"]):
			continue
		match e["type"]:
			"line":
				var who: String = e["speaker"] if e["speaker"] != "" else default_speaker
				line_shown.emit(_fill(who), _fill(e["text"]))
				return
			"do":
				if not _run_actions(e["actions"]):
					return
			"goto":
				_goto(e["target"])
				return
			"choice":
				_menu = []
				_index -= 1
				while _index < entries.size() and entries[_index]["type"] == "choice":
					if _conds_hold(entries[_index]["conds"]):
						_menu.append(entries[_index])
					_index += 1
				if _menu.is_empty():
					continue
				var shown := []
				for i in _menu.size():
					shown.append({"text": _fill(_menu[i]["text"]), "index": i})
				choices_shown.emit(shown)
				return
	if running:
		stop()


func _conds_hold(conds: PackedStringArray) -> bool:
	for c in conds:
		var negate := c.begins_with("!")
		var ok: bool = context.check(c.trim_prefix("!"))
		if ok == negate:
			return false
	return true


## False if an action failed: its reason is shown as a line and the conversation ends there.
func _run_actions(actions: PackedStringArray) -> bool:
	for a in actions:
		var err: String = context.run(a)
		if err != "":
			_menu = []
			_ending = true
			line_shown.emit("", err)
			return false
	return true


func _fill(text: String) -> String:
	return text.replace("$name", GameState.character_name)
