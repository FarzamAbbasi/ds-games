## "Rest at <Waystone>": the interact point every Waystone carries.
## - Before a second floor is unlocked, using it rests at once: health and stamina are restored
##   and the game is saved to the current slot (Milestone 7).
## - Once the climber has opened more floors (GameState.highest_floor_unlocked > 1), it opens the
##   floor's WaystoneMenu instead: Rest and save, travel to another unlocked floor, or leave.
## Resting is refused while an enemy within 25 m is fighting the player. With no save slot (a
## scene started straight from the editor) resting still heals, and says it couldn't save.
class_name WaystoneRest
extends Interactable

var waystone: Waystone


func _ready() -> void:
	super()
	prompt = "Rest at"
	radius = 3.8
	focus_height = 1.4


func can_interact(player: Player) -> bool:
	return enabled and not player.is_dead()


func prompt_text() -> String:
	if GameState.highest_floor_unlocked > 1:
		return "Use %s" % label
	return super()


func _on_interact(player: Player) -> void:
	var f := _floor()
	if GameState.highest_floor_unlocked > 1 and f and f.waystone_menu:
		f.waystone_menu.open(self)
		return
	rest(player)


## Rest here. Returns true if the player rested (whether or not the save could be written).
func rest(player: Player) -> bool:
	for e in get_tree().get_nodes_in_group("enemy"):
		if e is Enemy and (e as Enemy).in_combat() and e.global_position.distance_to(player.global_position) < 25.0:
			EventBus.notice.emit("You can't rest with enemies nearby.", "warning")
			return false
	player.health.restore_full()
	player.stamina.restore_full()
	if SaveManager.save_game("waystone"):
		EventBus.notice.emit("You rest at the %s. Your progress is saved." % label, "info")
	elif SaveManager.current_slot < 0:
		EventBus.notice.emit("You rest at the %s. (No save slot: start from the title screen to save.)" % label, "info")
	else:
		EventBus.notice.emit("You rest at the %s, but the game could not be saved." % label, "warning")
	return true


func _floor() -> FloorBase:
	var n: Node = self
	while n:
		if n is FloorBase:
			return n
		n = n.get_parent()
	return null
