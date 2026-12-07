## Every quest the character has started or finished, with objective progress. Plain data
## (to_dict / from_dict) kept in GameState.quests. GameState forwards gameplay events here
## (kills, zones, talks, interactions, pack changes); every change is announced with
## EventBus.quest_changed and short notices for the HUD.
class_name QuestLog
extends RefCounted

enum Status { LOCKED, AVAILABLE, ACTIVE, READY, DONE }

## Character whose pack, level, XP and gold the log reads and pays into.
var sheet: CharacterSheet
## quest id -> {"state": "active" | "done", "progress": Array[int]}
var entries := {}
## Active quest ids in the order they were accepted (the tracker shows them in this order).
var order: Array[String] = []


func _init(character: CharacterSheet = null) -> void:
	sheet = character


# --- Queries -------------------------------------------------------------------------------

func status(id: String) -> Status:
	var q := ItemDB.get_quest(id)
	if q == null:
		return Status.LOCKED
	if entries.has(id):
		if entries[id]["state"] == "done":
			return Status.DONE
		return Status.READY if _all_done(q) else Status.ACTIVE
	if q.prerequisite != "" and status(q.prerequisite) != Status.DONE:
		return Status.LOCKED
	if sheet and sheet.level < q.min_level:
		return Status.LOCKED
	return Status.AVAILABLE


## Why `id` can't be accepted yet ("" if it can).
func lock_reason(id: String) -> String:
	var q := ItemDB.get_quest(id)
	if q == null:
		return "Unknown quest."
	if q.prerequisite != "" and status(q.prerequisite) != Status.DONE:
		var pre := ItemDB.get_quest(q.prerequisite)
		return "First finish \"%s\"." % (pre.title if pre else q.prerequisite)
	if sheet and sheet.level < q.min_level:
		return "Requires level %d." % q.min_level
	return ""


func active_ids() -> Array[String]:
	var out: Array[String] = []
	for id in order:
		if entries.has(id) and entries[id]["state"] == "active":
			out.append(id)
	return out


func done_ids() -> Array[String]:
	var out: Array[String] = []
	for id in entries:
		if entries[id]["state"] == "done":
			out.append(id)
	return out


## Current count for objective `i` (collect objectives read the pack live).
func progress(id: String, i: int) -> int:
	var q := ItemDB.get_quest(id)
	if q == null or not entries.has(id) or i >= q.objectives.size():
		return 0
	var o := q.objectives[i]
	if entries[id]["state"] == "done":
		return o.count
	if o.kind == QuestObjective.Kind.COLLECT:
		return mini(sheet.count_of(o.target), o.count) if sheet else 0
	var p: Array = entries[id]["progress"]
	return mini(int(p[i]) if i < p.size() else 0, o.count)


func objective_done(id: String, i: int) -> bool:
	var q := ItemDB.get_quest(id)
	return q != null and progress(id, i) >= q.objectives[i].count


## "Hollow Thralls 2 / 5" style line for the tracker and journal.
func objective_line(id: String, i: int) -> String:
	var q := ItemDB.get_quest(id)
	var o := q.objectives[i]
	if o.is_counted():
		return "%s  %d / %d" % [o.text, progress(id, i), o.count]
	return o.text


func _all_done(q: QuestData) -> bool:
	for i in q.objectives.size():
		if progress(q.id, i) < q.objectives[i].count:
			return false
	return true


# --- Changes -------------------------------------------------------------------------------

## Accept a quest. Returns "" or the reason it can't be accepted.
func start(id: String) -> String:
	var st := status(id)
	if st != Status.AVAILABLE:
		return lock_reason(id) if st == Status.LOCKED else "You already have that quest."
	var q := ItemDB.get_quest(id)
	var p := []
	p.resize(q.objectives.size())
	p.fill(0)
	entries[id] = {"state": "active", "progress": p}
	order.append(id)
	EventBus.quest_changed.emit(id, "started")
	EventBus.notice.emit("Quest accepted: %s" % q.title, "quest")
	_check_ready(q)            # a collect quest may already be complete
	return ""


## Hand in a finished quest: take collected items, pay the rewards. Returns "" or the reason.
func complete(id: String) -> String:
	var q := ItemDB.get_quest(id)
	if q == null:
		return "Unknown quest."
	if status(id) != Status.READY:
		return "That task isn't finished yet."
	var rewards := q.reward_instances()
	var needed := 0
	for inst in rewards:
		if not sheet.can_add(inst):
			needed += 1
	if needed > sheet.free_slots():
		return "Make room in your pack for the reward first."
	for o in q.objectives:
		if o.kind == QuestObjective.Kind.COLLECT:
			sheet.remove_item_id(o.target, o.count)
	entries[id]["state"] = "done"
	order.erase(id)
	sheet.gold += q.reward_gold
	for inst in rewards:
		sheet.add_item(inst)
	sheet.changed.emit()
	EventBus.quest_changed.emit(id, "completed")
	EventBus.notice.emit("Quest complete: %s" % q.title, "quest")
	if q.reward_summary() != "":
		EventBus.notice.emit("Reward: %s" % q.reward_summary(), "info")
	if q.reward_xp > 0:
		EventBus.notice.emit("+%d XP" % q.reward_xp, "xp")
		sheet.add_xp(q.reward_xp)
	return ""


# --- Events (forwarded by GameState) -------------------------------------------------------

func on_kill(enemy_id: String) -> void:
	_advance(QuestObjective.Kind.KILL, enemy_id)


func on_zone(zone_name: String) -> void:
	_advance(QuestObjective.Kind.REACH, zone_name)


func on_talk(npc_id: String) -> void:
	_advance(QuestObjective.Kind.TALK, npc_id)


func on_interact(interact_id: String) -> void:
	_advance(QuestObjective.Kind.INTERACT, interact_id)


## The pack changed: collect objectives may have become (in)complete.
func on_inventory() -> void:
	for id in active_ids():
		var q := ItemDB.get_quest(id)
		for o in q.objectives:
			if o.kind == QuestObjective.Kind.COLLECT:
				EventBus.quest_changed.emit(id, "progress")
				_check_ready(q)
				break


func _advance(kind: QuestObjective.Kind, target: String) -> void:
	if target == "":
		return
	for id in active_ids():
		var q := ItemDB.get_quest(id)
		var changed := false
		for i in q.objectives.size():
			var o := q.objectives[i]
			if o.kind != kind or o.target != target or objective_done(id, i):
				continue
			entries[id]["progress"][i] = int(entries[id]["progress"][i]) + 1
			changed = true
			if o.is_counted():
				EventBus.notice.emit(objective_line(id, i), "quest")
			elif objective_done(id, i):
				EventBus.notice.emit("Done: %s" % o.text, "quest")
		if changed:
			EventBus.quest_changed.emit(id, "progress")
			_check_ready(q)


var _announced_ready := {}


func _check_ready(q: QuestData) -> void:
	if status(q.id) != Status.READY:
		_announced_ready.erase(q.id)
		return
	if q.turn_in_npc == "":
		complete(q.id)
		return
	if not _announced_ready.has(q.id):
		_announced_ready[q.id] = true
		EventBus.quest_changed.emit(q.id, "ready")
		EventBus.notice.emit("%s: %s" % [q.title, q.turn_in_text if q.turn_in_text != "" else "Return to the quest giver"], "quest")


# --- Saving --------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"entries": entries.duplicate(true), "order": Array(order)}


static func from_dict(d: Dictionary, character: CharacterSheet) -> QuestLog:
	var ql := QuestLog.new(character)
	var e: Dictionary = d.get("entries", {})
	for id in e:
		if ItemDB.get_quest(str(id)) == null or not (e[id] is Dictionary):
			continue
		var st := str(e[id].get("state", "active"))
		var prog: Array = []
		for v in e[id].get("progress", []):
			prog.append(maxi(0, int(v)))
		var q := ItemDB.get_quest(str(id))
		prog.resize(q.objectives.size())
		for i in prog.size():
			prog[i] = 0 if prog[i] == null else prog[i]
		ql.entries[str(id)] = {"state": "done" if st == "done" else "active", "progress": prog}
	for id in d.get("order", []):
		if ql.entries.has(str(id)) and ql.entries[str(id)]["state"] == "active":
			ql.order.append(str(id))
	return ql
