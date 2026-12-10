## The floor's side of multiplayer (FloorBase adds it to every floor and dungeon):
## - sends the local player's state to the session STATE_HZ times a second while online
## - shows a RemoteClimber for every other player in this same scene, and removes it when they
##   leave the scene or the game
## - applies the host's movement corrections
## - reports this player's kills to the party and counts party members' kills for quests
##   (shared enemies' kills are credited by the host instead, see NetEnemies)
## - on the host, lets enemies fight the other players (RemoteClimber.set_targetable)
class_name NetAvatars
extends Node3D

var floor_node: FloorBase
## The session to use (tests may point it at another one).
var session: NetSession
## peer id -> RemoteClimber
var avatars := {}

## An enemy here hit another player (host only); NetEnemies passes it on.
signal climber_hurt(climber: RemoteClimber, info: DamageInfo)

var _send_t := 0.0
var _teleport_next := true
var _was_online := false


func bind(f: FloorBase, s: NetSession) -> void:
	floor_node = f
	session = s
	s.peer_state.connect(_on_peer_state)
	s.roster_changed.connect(_on_roster_changed)
	s.peer_left.connect(_on_peer_left)
	s.corrected.connect(_on_corrected)
	s.party_kill.connect(_on_party_kill)
	s.status_changed.connect(_on_status_changed)
	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.player_respawned.connect(_on_respawned)
	# Players already here when this scene loaded.
	for id: int in s.states:
		_on_peer_state(id, s.states[id])


func scene_key() -> String:
	return floor_node.scene_key() if floor_node else ""


func _physics_process(delta: float) -> void:
	if session == null or not session.is_online() or floor_node == null or floor_node.player == null:
		_was_online = false
		return
	if not _was_online:
		_was_online = true
		_teleport_next = true
		_send_t = 0.0
	_send_t -= delta
	if _send_t > 0.0:
		return
	_send_t = 1.0 / NetSession.STATE_HZ
	session.send_state(local_state(), _teleport_next)
	_teleport_next = false


## What the local player looks like right now, as the session sends it.
func local_state() -> Dictionary:
	var p := floor_node.player
	var clips := p.model.clip_state()
	return {"scene": scene_key(), "pos": p.global_position, "yaw": p.visual.rotation.y,
			"clip": clips[0], "upper": clips[1], "hp": p.health.current / maxf(p.health.max_health, 1.0),
			"dead": p.is_dead(), "floor": GameState.current_floor, "safe": p.in_safe_zone or p.cinematic}


func _on_peer_state(id: int, state: Dictionary) -> void:
	if id == session.my_id:
		return
	if String(state.get("scene", "")) != scene_key():
		_remove(id)
		return
	var a: RemoteClimber = avatars.get(id)
	if a == null:
		a = RemoteClimber.new(id)
		add_child(a)
		avatars[id] = a
		a.set_info(session.roster.get(id, {}), _in_my_party(id))
		a.hurt.connect(_on_climber_hurt)
	a.set_targetable(session.is_host())
	a.push_state(state)


func _on_roster_changed() -> void:
	for id: int in avatars.keys():
		if not session.roster.has(id) or String((session.roster[id] as Dictionary).get("scene", "")) != scene_key():
			_remove(id)
		else:
			(avatars[id] as RemoteClimber).set_info(session.roster[id], _in_my_party(id))


func _in_my_party(id: int) -> bool:
	return session.party_members().has(id)


func _on_peer_left(id: int, _n: String) -> void:
	_remove(id)


func _on_status_changed(s: String) -> void:
	if s == "offline":
		for id: int in avatars.keys():
			_remove(id)


func _remove(id: int) -> void:
	var a: RemoteClimber = avatars.get(id)
	if a:
		avatars.erase(id)
		a.queue_free()


func _on_corrected(pos: Vector3) -> void:
	if floor_node and floor_node.player:
		var p := floor_node.player
		p.teleport_to(Transform3D(Basis(Vector3.UP, p.visual.rotation.y + PI), pos))
		_teleport_next = true


## The local player was moved, not walked (the next state skips the host's speed check).
func mark_teleport() -> void:
	_teleport_next = true


func _on_respawned(_reason: String) -> void:
	_teleport_next = true


func _on_climber_hurt(climber: RemoteClimber, info: DamageInfo) -> void:
	climber_hurt.emit(climber, info)


func _on_enemy_killed(enemy: Node3D) -> void:
	if session and session.is_online() and enemy is Enemy and not enemy is NetEnemy and not (enemy as Enemy).shared:
		session.report_kill((enemy as Enemy).data.id)


func _on_party_kill(enemy_id: String, from_name: String) -> void:
	GameState.quests.on_kill(enemy_id)
	var data := _enemy_name(enemy_id)
	EventBus.notice.emit("%s defeated a %s (party credit)." % [from_name, data], "info")


func _enemy_name(enemy_id: String) -> String:
	var path := "res://data/enemies/%s.tres" % enemy_id
	if ResourceLoader.exists(path):
		var d := load(path) as EnemyData
		if d:
			return d.display_name
	return enemy_id.replace("_", " ")
