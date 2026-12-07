## One step of a quest. Progress is counted by QuestLog from EventBus events:
## KILL      an enemy whose EnemyData.id == target died
## COLLECT   the pack holds `count` of item `target` (recounted whenever the pack changes; the
##           items are taken when the quest is handed in)
## REACH     the player entered the zone whose AreaZone.zone_name == target
## TALK      the player spoke to the NPC whose npc_id == target
## INTERACT  the player used an Interactable whose interact_id == target
class_name QuestObjective
extends Resource

enum Kind { KILL, COLLECT, REACH, TALK, INTERACT }

@export var kind := Kind.KILL
@export var target := ""
@export var count := 1
## Shown in the tracker and journal, e.g. "Destroy Hollow Thralls on the north road".
@export var text := ""


func is_counted() -> bool:
	return count > 1
