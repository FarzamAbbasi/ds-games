## A treasure chest (KayKit chest model, lid swings open). Opening it rolls its LootTable and
## throws the items and gold out in front of it as LootDrops. It stays open for good: the
## world flag "chest:<scene>:<chest_id>" remembers it.
class_name Chest
extends Interactable

const MODEL := "res://assets/environment/kaykit_dungeon/chest.glb"
const MODEL_GOLD := "res://assets/environment/kaykit_dungeon/chest_gold.glb"

@export var chest_id := ""
@export var loot_table: LootTable
@export var golden := false
## Hidden until this world flag is set (a reward chest that appears when a boss dies).
@export var requires_flag := ""

var opened := false
var _lid: Node3D
var _body: StaticBody3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	super()
	prompt = "Open"
	label = "Chest"
	radius = 2.3
	focus_height = 0.7
	_rng.randomize()
	var model: Node3D = (load(MODEL_GOLD if golden else MODEL) as PackedScene).instantiate()
	add_child(model)
	_lid = model.find_child("chest_lid", true, false) as Node3D
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 64
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.6, 1.1, 1.3)
	shape.shape = box
	shape.position.y = 0.55
	body.add_child(shape)
	add_child(body)
	if GameState.has_flag(flag()):
		opened = true
		if _lid:
			_lid.rotation.x = -1.9
	_body = body
	if requires_flag != "" and not GameState.has_flag(requires_flag):
		_set_present(false)
		EventBus.boss_defeated.connect(_on_boss_defeated)


## Whether the chest is in the world yet (see requires_flag).
func is_present() -> bool:
	return visible


func _set_present(on: bool) -> void:
	visible = on
	enabled = on
	_body.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


func _on_boss_defeated(_b: Node3D) -> void:
	_appear.call_deferred()


func _appear() -> void:
	if visible or not GameState.has_flag(requires_flag):
		return
	_set_present(true)
	scale = Vector3.ONE * 0.01
	create_tween().tween_property(self, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.85, 0.4)
	glow.light_energy = 3.0
	glow.omni_range = 5.0
	glow.position.y = 1.2
	add_child(glow)
	create_tween().tween_property(glow, "light_energy", 0.8, 2.0)


func flag() -> String:
	return "chest:%s:%s" % [scene_key(), chest_id]


func can_interact(_player: Player) -> bool:
	return enabled and not opened


func _on_interact(_player: Player) -> void:
	open()


func open() -> void:
	if opened:
		return
	opened = true
	GameState.set_flag(flag())
	AudioManager.play_at("chest_open", global_position + Vector3.UP * 0.6)
	if _lid:
		var tw := create_tween()
		tw.tween_property(_lid, "rotation:x", -1.9, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var floor_node := _floor()
	if loot_table == null or floor_node == null:
		return
	var origin := global_position + global_transform.basis.z * 0.9 + Vector3.UP * 1.0
	var items := loot_table.roll_items(_rng)
	for inst in items:
		floor_node.spawn_drop(inst, 0, origin, 0.6)
	var gold := loot_table.roll_gold(_rng)
	if gold > 0:
		floor_node.spawn_drop(null, gold, origin, 0.6)
	if items.is_empty() and gold == 0:
		EventBus.notice.emit("The chest is empty.", "info")


func _floor() -> FloorBase:
	var n: Node = get_parent()
	while n and not (n is FloorBase):
		n = n.get_parent()
	return n as FloorBase
