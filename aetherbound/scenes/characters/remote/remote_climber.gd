## Another player, as seen in this game: their knight with their looks, a nameplate, and the
## animation they are playing. Movement is drawn 0.12 s in the past, interpolated between the
## states that arrive (about 12 a second), so it looks smooth despite network jitter.
## No collision. On the multiplayer host it is also a "climber" enemies can fight (see
## set_targetable): it has a hurtbox, and hits on it go to that player's game (NetEnemies).
## Built in code; NetAvatars creates one per player in the same scene.
class_name RemoteClimber
extends Node3D

const KNIGHT_SCENE := "res://scenes/characters/knight/knight_model.tscn"
## How far behind the newest state the drawing runs, in seconds.
const DELAY := 0.12
## A jump longer than this between two states is a teleport (respawn): no interpolation.
const SNAP_DISTANCE := 8.0
const PARTY_COLOUR := Color(0.55, 0.95, 0.75)
const OTHER_COLOUR := Color(0.85, 0.9, 1.0)

## An enemy here hit this player (host only). NetEnemies sends it to their game.
signal hurt(climber: RemoteClimber, info: DamageInfo)

var peer_id := 0
var player_name := ""
var level := 1
var in_party := false
var hp := 1.0
var dead := false
## In a safe zone or a cutscene: enemies leave them alone.
var safe := false
## Drawn movement, in m/s (bosses lead their ground attacks with it).
var velocity := Vector3.ZERO
## Enemies here may fight this player (true on the host).
var targetable := false
var model: KnightModel
var plate: Label3D

var _snaps: Array = []        # [time, position, yaw], oldest first
var _clock := 0.0
var _hurtbox: Hurtbox


func _init(id: int) -> void:
	peer_id = id
	name = "Remote_%d" % id


func _ready() -> void:
	model = (load(KNIGHT_SCENE) as PackedScene).instantiate()
	add_child(model)
	plate = Label3D.new()
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	plate.pixel_size = 0.004          # the same size as NPC nameplates
	plate.font_size = 28
	plate.outline_size = 8
	plate.outline_modulate = Color(0, 0, 0, 0.85)
	plate.position = Vector3(0, 2.15, 0)
	add_child(plate)


## Name, level, looks and party, from the roster.
func set_info(entry: Dictionary, party: bool) -> void:
	player_name = String(entry.get("name", "?"))
	level = int(entry.get("level", 1))
	in_party = party
	var looks: Variant = entry.get("appearance", {})
	if model and looks is Dictionary:
		model.apply_options(looks)
	_update_plate()


func _update_plate() -> void:
	if plate == null:
		return
	plate.text = "%s  ·  Lv %d%s" % [player_name, level, "  (fallen)" if dead else ""]
	plate.modulate = PARTY_COLOUR if in_party else OTHER_COLOUR
	# Party members' names show through walls, so the party can find each other.
	plate.no_depth_test = in_party


## Let enemies in this game fight this player (the host's enemies are the shared ones).
func set_targetable(on: bool) -> void:
	targetable = on
	if on and _hurtbox == null:
		_hurtbox = Hurtbox.new()
		_hurtbox.name = "Hurtbox"
		_hurtbox.team = "player"
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.45
		capsule.height = 1.8
		shape.shape = capsule
		shape.position.y = 0.9
		_hurtbox.add_child(shape)
		add_child(_hurtbox)
		add_to_group("climber")
	elif not on and _hurtbox:
		_hurtbox.queue_free()
		_hurtbox = null
		remove_from_group("climber")


## Enemies' questions about a climber (see Enemy).
func can_be_targeted() -> bool:
	return targetable and not dead and not safe


func is_dead() -> bool:
	return dead


func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.1


func display_name() -> String:
	return player_name


## Called by the hurtbox: an enemy's swing reached this player.
func take_hit(info: DamageInfo) -> void:
	if dead:
		return
	info.final_amount = int(round(info.amount))
	hurt.emit(self, info)


## A new state from the network.
func push_state(s: Dictionary) -> void:
	var pos: Vector3 = s.get("pos", Vector3.ZERO)
	var yaw := float(s.get("yaw", 0.0))
	if _snaps.is_empty() or pos.distance_to(_snaps.back()[1]) > SNAP_DISTANCE:
		_snaps.clear()
		global_position = pos
		if model:
			model.rotation.y = yaw
	_snaps.append([_clock, pos, yaw])
	if _snaps.size() > 20:
		_snaps.pop_front()
	hp = float(s.get("hp", 1.0))
	var was_dead := dead
	dead = bool(s.get("dead", false))
	safe = bool(s.get("safe", false))
	if dead != was_dead:
		_update_plate()
	if model:
		model.apply_clip_state(String(s.get("clip", "")), String(s.get("upper", "")))


func _process(delta: float) -> void:
	_clock += delta
	if _snaps.is_empty():
		return
	var t := _clock - DELAY
	while _snaps.size() > 2 and float(_snaps[1][0]) <= t:
		_snaps.pop_front()
	var a: Array = _snaps[0]
	if _snaps.size() == 1 or t <= float(a[0]):
		_place(a[1], a[2])
		return
	var b: Array = _snaps[1]
	var span := maxf(float(b[0]) - float(a[0]), 0.001)
	var f := clampf((t - float(a[0])) / span, 0.0, 1.0)
	_place((a[1] as Vector3).lerp(b[1], f), lerp_angle(float(a[2]), float(b[2]), f))


func _place(pos: Vector3, yaw: float) -> void:
	var dt := get_process_delta_time()
	if dt > 0.0:
		velocity = velocity.lerp((pos - global_position) / dt, 0.3)
	global_position = pos
	if model:
		model.rotation.y = yaw
