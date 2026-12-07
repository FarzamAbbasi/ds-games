## A piece of the world's history, read from a LoreStone and kept in the journal.
class_name LoreEntry
extends Resource

@export var id := ""
## Short (under 30 characters, no colon): it is also the speaker name in the dialogue box.
@export var title := ""
## Where it is found, shown in the journal.
@export var location := ""
## Floor it is found on (the journal counts the current floor's unread entries).
@export var floor_number := 1
## Paragraphs separated by blank lines.
@export_multiline var text := ""


func paragraphs() -> PackedStringArray:
	var out := PackedStringArray()
	for p in text.split("\n\n", false):
		var t := p.strip_edges().replace("\n", " ")
		if t != "":
			out.append(t)
	return out


## World flag set once it has been read.
func read_flag() -> String:
	return "lore:" + id
