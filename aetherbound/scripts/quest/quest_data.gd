## A quest as data (data/quests/*.tres). NPC dialogue offers it (start_quest:<id>) and hands it in
## (complete_quest:<id>); QuestLog tracks progress and pays the rewards.
class_name QuestData
extends Resource

@export var id := ""
@export var title := ""
@export_multiline var description := ""
## npc_id of the NPC who offers it (their "!" marker) and their name for the journal.
@export var giver_npc := ""
@export var giver_name := ""
## npc_id of the NPC who takes it back. Empty: it completes by itself when every objective is done.
@export var turn_in_npc := ""
## Shown in the tracker once every objective is done, e.g. "Return to Captain Brannoc".
@export var turn_in_text := ""
## This quest must be completed first ("" = none).
@export var prerequisite := ""
@export var min_level := 1
@export var objectives: Array[QuestObjective] = []

@export_group("Rewards")
@export var reward_xp := 0
@export var reward_gold := 0
@export var reward_items: Array[ItemData] = []
## Stack size per reward item (missing entries mean 1).
@export var reward_counts: PackedInt32Array = []
## Rarity of reward equipment (Rarity.Tier).
@export var reward_rarity := 0


func reward_count(i: int) -> int:
	return reward_counts[i] if i < reward_counts.size() else 1


## Reward items as fresh ItemInstances.
func reward_instances() -> Array[ItemInstance]:
	var out: Array[ItemInstance] = []
	for i in reward_items.size():
		var data := reward_items[i]
		if data == null:
			continue
		var tier := reward_rarity if data.is_equipment() and data.can_roll_rarity else 0
		out.append(ItemInstance.create(data, reward_count(i), tier))
	return out


func reward_summary() -> String:
	var parts := PackedStringArray()
	if reward_xp > 0:
		parts.append("%d XP" % reward_xp)
	if reward_gold > 0:
		parts.append("%d gold" % reward_gold)
	for inst in reward_instances():
		parts.append(inst.display_name() + (" x%d" % inst.count if inst.count > 1 else ""))
	return ", ".join(parts)
