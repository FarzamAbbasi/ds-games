## A townsperson the player can talk to. Shows a floating name and a quest marker:
##   "!" gold   has a quest for you          "?" gold   you can hand a quest in here
##   "?" grey   you are on one of their quests
## Talking turns them toward the player, reports EventBus.npc_talked (quest TALK objectives)
## and opens the floor's DialogueBox with their DialogueData. A MerchantData makes them a trader
## (the dialogue's "shop" action opens the ShopMenu).
class_name Npc
extends Interactable

@export var npc_id := ""
@export var display_name := "Villager"
## Small line under the name, e.g. "Trader".
@export var title := ""
@export var dialogue: DialogueData
@export var merchant: MerchantData
@export var model_scene: PackedScene
@export var idle_clip := "Idle"
## Played once when a conversation starts.
@export var greet_clip := "Interact"

var model: CharacterModel
var talking := false

var _home_yaw := 0.0
var _turn_to := 0.0
var _marker_t := 0.0
var _snapped := false

@onready var _name_label: Label3D = $NameLabel
@onready var _marker: Label3D = $Marker
@onready var _visual: Node3D = $Visual


func _ready() -> void:
	super()
	prompt = "Talk to"
	label = display_name
	if model_scene:
		model = model_scene.instantiate() as CharacterModel
		_visual.add_child(model)
	_home_yaw = _visual.rotation.y
	_turn_to = _home_yaw
	_name_label.text = display_name + ("\n" + title if title != "" else "")
	_refresh_marker()


func _physics_process(_delta: float) -> void:
	if not _snapped:
		_snapped = true
		snap_to_ground()


func _process(delta: float) -> void:
	_visual.rotation.y = lerp_angle(_visual.rotation.y, _turn_to, 1.0 - exp(-6.0 * delta))
	if model and not talking and model.current_clip() != idle_clip and not _greeting():
		model.play(idle_clip, 0.3)
	_marker_t -= delta
	if _marker_t <= 0.0:
		_marker_t = 0.5
		_refresh_marker()
	_marker.position.y = 2.55 + sin(Time.get_ticks_msec() * 0.003) * 0.06


func can_interact(_player: Player) -> bool:
	return enabled and not talking and dialogue != null


func _on_interact(player: Player) -> void:
	talk(player)


## Start a conversation (also used by tests). Returns false if none could start.
func talk(player: Player) -> bool:
	var box := get_tree().get_first_node_in_group("dialogue_box") as DialogueBox
	if box == null or box.is_open():
		return false
	talking = true
	var to := player.global_position - global_position
	_turn_to = atan2(to.x, to.z)
	if model and model.has_clip(greet_clip):
		model.play_once(greet_clip, 0.15)
	EventBus.npc_talked.emit(npc_id)
	if not box.start(self):
		talking = false
		return false
	return true


## Called by the DialogueBox when the conversation ends.
func end_talk() -> void:
	talking = false
	_turn_to = _home_yaw
	_refresh_marker()


func _greeting() -> bool:
	return model.current_clip() == greet_clip and model.is_playing()


## "!", "?" or nothing, from the quests this NPC gives and takes.
func marker_text() -> String:
	var quests := GameState.quests
	var waiting := false
	var offer := false
	for q in ItemDB.all_quests():
		var st := quests.status(q.id)
		if q.turn_in_npc == npc_id and st == QuestLog.Status.READY:
			return "?"
		if q.giver_npc == npc_id and st == QuestLog.Status.AVAILABLE:
			offer = true
		if (q.turn_in_npc == npc_id or q.giver_npc == npc_id) and st == QuestLog.Status.ACTIVE:
			waiting = true
	if offer:
		return "!"
	return "·?" if waiting else ""


func _refresh_marker() -> void:
	var m := marker_text()
	_marker.visible = m != ""
	_marker.text = m.trim_prefix("·")
	_marker.modulate = Color(0.7, 0.72, 0.78) if m.begins_with("·") else Color(1.0, 0.82, 0.25)
