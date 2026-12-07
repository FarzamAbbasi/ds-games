## A conversation written as plain text (data/dialogue/*.tres), parsed once into nodes.
##
## Format (one entry per line; blank lines and lines starting with # are ignored):
##   == node_name                          starts a node; conversations begin at "start"
##   Speaker: Text of the line.            a line of dialogue (the player presses to continue)
##   * Choice text -> node {action; ...}   a choice; consecutive * lines form one menu
##   -> node                               jump to another node ("end" ends the conversation)
##   {action; action}                      run actions
## Any entry may start with [condition, condition] and is skipped unless all of them hold.
## Text may use $name (the character's name).
##
## Conditions (prefix ! to negate): quest_available:id, quest_locked:id, quest_active:id,
##   quest_ready:id, quest_done:id, quest_started:id (accepted, finished or not), flag:name,
##   has_item:id:count, level:n, gold:n
## Actions: start_quest:id, complete_quest:id, shop, set_flag:name, clear_flag:name,
##   give_item:id:count, take_item:id:count, give_gold:n, take_gold:n, heal
## See DialogueRunner for how it plays and GameDialogueContext for what the words do.
class_name DialogueData
extends Resource

@export var id := ""
@export_multiline var lines := ""

var _nodes := {}
var _parsed := false
var _errors := PackedStringArray()


## node name -> Array of entries {type: "line"|"choice"|"goto"|"do", conds, speaker, text, target, actions}
func nodes() -> Dictionary:
	if not _parsed:
		_parse()
	return _nodes


## Problems found while parsing (unknown targets, bad lines). Empty when the script is valid.
func errors() -> PackedStringArray:
	nodes()
	return _errors


func _parse() -> void:
	_parsed = true
	_nodes = {}
	_errors = PackedStringArray()
	var current := ""
	var n := 0
	for raw in lines.split("\n"):
		n += 1
		var line := raw.strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		if line.begins_with("=="):
			current = line.trim_prefix("==").strip_edges()
			if _nodes.has(current):
				_errors.append("line %d: node '%s' defined twice" % [n, current])
			_nodes[current] = []
			continue
		if current == "":
			_errors.append("line %d: text before the first == node" % n)
			continue
		var entry := {"conds": PackedStringArray(), "speaker": "", "text": "", "target": "", "actions": PackedStringArray()}
		if line.begins_with("["):
			var close := line.find("]")
			if close < 0:
				_errors.append("line %d: missing ]" % n)
				continue
			for c in line.substr(1, close - 1).split(",", false):
				entry["conds"].append(c.strip_edges())
			line = line.substr(close + 1).strip_edges()
		if line.begins_with("*"):
			entry["type"] = "choice"
			line = _take_actions(line.substr(1).strip_edges(), entry)
			var arrow := line.find("->")
			if arrow >= 0:
				entry["target"] = line.substr(arrow + 2).strip_edges()
				line = line.substr(0, arrow).strip_edges()
			else:
				entry["target"] = "end"
			entry["text"] = line
		elif line.begins_with("->"):
			entry["type"] = "goto"
			entry["target"] = line.substr(2).strip_edges()
		elif line.begins_with("{"):
			entry["type"] = "do"
			_take_actions(line, entry)
		else:
			entry["type"] = "line"
			var colon := line.find(":")
			if colon > 0 and colon < 32:
				entry["speaker"] = line.substr(0, colon).strip_edges()
				entry["text"] = line.substr(colon + 1).strip_edges()
			else:
				entry["text"] = line
		_nodes[current].append(entry)
	for node_name in _nodes:
		for e in _nodes[node_name]:
			var t: String = e["target"]
			if t != "" and t != "end" and not _nodes.has(t):
				_errors.append("node '%s': unknown target '%s'" % [node_name, t])
	if not _nodes.has("start"):
		_errors.append("no 'start' node")


## Strip a trailing {a; b} from `line` into entry.actions; returns the rest of the line.
func _take_actions(line: String, entry: Dictionary) -> String:
	var open := line.rfind("{")
	if open < 0 or not line.ends_with("}"):
		return line
	for a in line.substr(open + 1, line.length() - open - 2).split(";", false):
		entry["actions"].append(a.strip_edges())
	return line.substr(0, open).strip_edges()
