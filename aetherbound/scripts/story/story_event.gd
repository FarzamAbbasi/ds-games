## A story beat: when its conditions hold, the StoryDirector plays its cutscene once (and sets
## its flags). Conditions are checked whenever a scene is entered or a world flag changes:
## the current scene, flags that must be set, and flags that must not be.
class_name StoryEvent
extends Resource

@export var id := ""
## FloorBase scene file name (e.g. "floor_001", "crypt"); empty = any scene.
@export var scene_key := ""
@export var requires_flags: PackedStringArray = []
@export var blocks_flags: PackedStringArray = []
## Lower plays first when several are ready at once.
@export var priority := 0
## Seconds to wait after the conditions are met (lets a loading screen fade).
@export var delay := 0.6
@export var cutscene: Cutscene
## Set when the event plays (on top of the cutscene's own flags).
@export var sets_flags: PackedStringArray = []


## The world flag that marks this event as played.
func done_flag() -> String:
	return "story:" + id
