## Answers DialogueRunner's conditions and runs its actions against the game: the quest log,
## world flags, the character sheet. "shop" only sets wants_shop; the DialogueBox opens the
## merchant's shop when the conversation ends.
class_name GameDialogueContext
extends RefCounted

var wants_shop := false


func check(cond: String) -> bool:
	var parts := cond.split(":")
	var key := parts[0]
	var arg := parts[1] if parts.size() > 1 else ""
	var quests := GameState.quests
	var sheet := GameState.character
	match key:
		"quest_available":
			return quests.status(arg) == QuestLog.Status.AVAILABLE
		"quest_locked":
			return quests.status(arg) == QuestLog.Status.LOCKED
		"quest_active":
			return quests.status(arg) == QuestLog.Status.ACTIVE
		"quest_ready":
			return quests.status(arg) == QuestLog.Status.READY
		"quest_done":
			return quests.status(arg) == QuestLog.Status.DONE
		"quest_started":
			return quests.status(arg) in [QuestLog.Status.ACTIVE, QuestLog.Status.READY, QuestLog.Status.DONE]
		"flag":
			return GameState.has_flag(arg)
		"has_item":
			return sheet.count_of(arg) >= (int(parts[2]) if parts.size() > 2 else 1)
		"level":
			return sheet.level >= int(arg)
		"gold":
			return sheet.gold >= int(arg)
	push_warning("Dialogue: unknown condition '%s'" % cond)
	return false


## "" on success, otherwise a reason shown to the player.
func run(action: String) -> String:
	var parts := action.split(":")
	var key := parts[0]
	var arg := parts[1] if parts.size() > 1 else ""
	var sheet := GameState.character
	match key:
		"start_quest":
			return GameState.quests.start(arg)
		"complete_quest":
			return GameState.quests.complete(arg)
		"shop":
			wants_shop = true
			return ""
		"set_flag":
			GameState.set_flag(arg)
			return ""
		"clear_flag":
			GameState.set_flag(arg, false)
			return ""
		"give_item":
			var data := ItemDB.get_item(arg)
			if data == null:
				return "(missing item %s)" % arg
			var inst := ItemInstance.create(data, int(parts[2]) if parts.size() > 2 else 1)
			if not sheet.add_item(inst):
				return "Your pack is full."
			EventBus.loot_picked_up.emit(inst, inst.count)
			return ""
		"take_item":
			var n := int(parts[2]) if parts.size() > 2 else 1
			if sheet.count_of(arg) < n:
				return "You don't have that."
			sheet.remove_item_id(arg, n)
			return ""
		"give_gold":
			sheet.gold += int(arg)
			sheet.changed.emit()
			EventBus.loot_picked_up.emit(null, int(arg))
			return ""
		"take_gold":
			if sheet.gold < int(arg):
				return "You don't have enough gold."
			sheet.gold -= int(arg)
			sheet.changed.emit()
			return ""
		"heal":
			var p := (Engine.get_main_loop() as SceneTree).get_first_node_in_group("player") as Player
			if p:
				p.health.restore_full()
				p.stamina.restore_full()
			return ""
	push_warning("Dialogue: unknown action '%s'" % action)
	return ""
