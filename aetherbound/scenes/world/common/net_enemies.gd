## Shared enemies in multiplayer (Milestone 12). FloorBase adds one to every floor and dungeon.
##
## The host runs the enemies of the scene it is in, for everyone there:
## - **Host:** about 10 times a second, each other player in this scene gets a snapshot of the
##   enemies within RANGE of them: [net_id, data path, position, yaw, clip, upper clip, health
##   ratio, flags, boss phase]. A client's hit is checked (the session already checked its type,
##   size and rate; here: the enemy exists and lives, and the player stands within HIT_RANGE of it)
##   and applied to the real enemy, with that player's RemoteClimber as the attacker, so the enemy
##   turns on them. Enemies here fight the other players too (RemoteClimber is a "climber"); their
##   hits go back to that player's game as a hurt. Boss ground attacks are relayed. When a shared
##   enemy dies, everyone who hit it, and their party members in the scene, get the kill (Enemy.
##   share_credit decides it for the host's own player).
## - **Client in the host's scene:** its own enemy camps are emptied (EnemySpawner.suspend) and
##   NetEnemy copies of the host's enemies are shown instead. Hurts are taken by the local player
##   (who blocks, parries and dodges as usual), boss ground attacks are played locally, and kill
##   credit gives XP, loot and quest progress. When the host leaves the scene (or the game), the
##   copies go and the camps fill again.
## - **Client anywhere else:** its own enemies, as before.
class_name NetEnemies
extends Node

const SEND_HZ := 10.0
## Enemies farther than this from a player aren't sent to them.
const RANGE := 110.0
## How far from an enemy's centre a player may stand and still land a hit (reach and lag).
const HIT_RANGE := 7.0
## A copy the host hasn't sent for this long is removed (out of range, or gone).
const STALE := 0.6
const NET_ENEMY_SCENE := "res://scenes/characters/enemies/net_enemy.tscn"

var floor_node: FloorBase
var session: NetSession
var avatars: NetAvatars
## Client: the host's enemies are shown here instead of this game's own.
var shared := false
## Client: net_id -> NetEnemy.
var copies := {}

## Host: how many client hits passed every check and were applied (the test reads it).
var hits_applied := 0

var _ids := {}               # host: net_id -> Enemy
var _next_id := 1
var _send_t := 0.0
var _clock := 0.0
var _data_cache := {}        # client: data path -> EnemyData


func bind(f: FloorBase, s: NetSession, a: NetAvatars) -> void:
	floor_node = f
	session = s
	avatars = a
	s.enemies_received.connect(_on_enemies)
	s.hurt_received.connect(_on_hurt)
	s.aoe_received.connect(_on_aoe)
	s.credit_received.connect(_on_credit)
	s.enemy_hit.connect(_on_enemy_hit)
	s.enemy_parried.connect(_on_enemy_parried)
	a.climber_hurt.connect(_on_climber_hurt)
	EventBus.aoe_spawned.connect(_on_aoe_spawned)
	Enemy.share_credit = _host_earns


func _exit_tree() -> void:
	if Enemy.share_credit.is_valid() and Enemy.share_credit.get_object() == self:
		Enemy.share_credit = Callable()


func scene_key() -> String:
	return floor_node.scene_key() if floor_node else ""


func _physics_process(delta: float) -> void:
	_clock += delta
	if session == null or floor_node == null:
		return
	if session.is_host():
		_host_tick(delta)
		return
	_refresh_mode()
	if shared:
		for id: int in copies.keys():
			var c: NetEnemy = copies[id]
			if not is_instance_valid(c) or _clock - c.last_seen > STALE:
				_drop_copy(id)


# --- Host ----------------------------------------------------------------------------------

## The other players in this scene.
func peers_here() -> Array[int]:
	var out: Array[int] = []
	if not session.is_host():
		return out
	for id: int in session.roster:
		if id != 1 and session.states.has(id) and String((session.roster[id] as Dictionary).get("scene", "")) == scene_key():
			out.append(id)
	return out


## This scene's own enemies (not copies).
func local_enemies() -> Array[Enemy]:
	var out: Array[Enemy] = []
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as Enemy
		if e and not e is NetEnemy and floor_node.is_ancestor_of(e):
			out.append(e)
	return out


func _host_tick(delta: float) -> void:
	var peers := peers_here()
	if peers.is_empty():
		return
	_send_t -= delta
	if _send_t > 0.0:
		return
	_send_t = 1.0 / SEND_HZ
	var entries := []
	for e in local_enemies():
		entries.append([e, entry(e)])
	for p in peers:
		var at: Vector3 = (session.states[p] as Dictionary).get("pos", Vector3.ZERO)
		var snap := []
		for pair: Array in entries:
			if (pair[0] as Enemy).global_position.distance_to(at) <= RANGE:
				snap.append(pair[1])
		session.send_enemies(p, snap)


## The snapshot entry for enemy `e` (see the top of this file).
func entry(e: Enemy) -> Array:
	var clips := e.model.clip_state()
	var flags := 0
	var phase := 0
	if e.is_dead():
		flags |= NetEnemy.FLAG_DEAD
	if e.in_combat():
		flags |= NetEnemy.FLAG_FIGHTING
	if e is Boss:
		var b := e as Boss
		phase = b.phase
		if b.engaged:
			flags |= NetEnemy.FLAG_ENGAGED
		if b.enraged:
			flags |= NetEnemy.FLAG_ENRAGED
	return [net_id(e), e.data_path if e.data_path != "" else e.data.resource_path, e.global_position, e.visual.rotation.y, clips[0], clips[1],
			e.health.ratio(), flags, phase]


## Enemy `e`'s id in this game's shared world (given the first time it is shared).
func net_id(e: Enemy) -> int:
	if e.has_meta("net_id"):
		return int(e.get_meta("net_id"))
	var id := _next_id
	_next_id += 1
	e.set_meta("net_id", id)
	e.shared = true
	_ids[id] = e
	e.died.connect(_on_shared_died)
	e.tree_exiting.connect(_forget.bind(id))
	return id


func _forget(id: int) -> void:
	_ids.erase(id)


func enemy_by_id(id: int) -> Enemy:
	var e: Enemy = _ids.get(id)
	return e if e and is_instance_valid(e) else null


func _on_enemy_hit(peer: int, id: int, d: Array) -> void:
	var e := enemy_by_id(id)
	if e == null or e.is_dead() or not peers_here().has(peer) or not _within_reach(peer, e):
		return
	var info := DamageInfo.new()
	info.amount = float(d[0])
	info.poise_damage = float(d[1])
	info.knockback = float(d[2])
	info.is_heavy = bool(d[3])
	var dir: Vector3 = d[4]
	dir.y = 0.0
	info.direction = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	info.source = avatars.avatars.get(peer)
	info.position = e.aim_point()
	e.remote_hitters[peer] = true
	hits_applied += 1
	e.take_hit(info)


func _on_enemy_parried(peer: int, id: int) -> void:
	var e := enemy_by_id(id)
	if e and not e.is_dead() and peers_here().has(peer) and _within_reach(peer, e):
		e.on_parried()


func _within_reach(peer: int, e: Enemy) -> bool:
	var at: Vector3 = (session.states[peer] as Dictionary).get("pos", Vector3.INF)
	return at.is_finite() and at.distance_to(e.global_position) <= HIT_RANGE + e.data.body_radius


## An enemy here hit another player: send it to their game.
func _on_climber_hurt(climber: RemoteClimber, info: DamageInfo) -> void:
	if not session.is_host():
		return
	var id := 0
	if info.source is Enemy and (info.source as Enemy).has_meta("net_id"):
		id = int(info.source.get_meta("net_id"))
	session.send_hurt(climber.peer_id, id, [info.amount, info.poise_damage, info.knockback, info.is_heavy,
			info.unblockable, info.direction])


func _on_aoe_spawned(a: Node3D) -> void:
	if session == null or not session.is_host() or not floor_node.is_ancestor_of(a):
		return
	var aoe := a as AoeTelegraph
	var id := net_id(aoe.source) if aoe.source is Enemy else 0
	for p in peers_here():
		session.send_aoe(p, [aoe.global_position, aoe.radius, aoe.delay, aoe.damage, id])


## Who earns the kill of shared enemy `e`: everyone who hit it, and their party members here.
func earners(e: Enemy) -> Array[int]:
	var here := peers_here()
	here.append(1)
	var out: Array[int] = []
	var hitters: Array = e.remote_hitters.keys()
	if e.local_hit:
		hitters.append(1)
	for h: int in hitters:
		var group: Array[int] = session.party_of(h)
		if group.is_empty():
			group.append(h)
		for m in group:
			if here.has(m) and not out.has(m):
				out.append(m)
	return out


## Enemy.share_credit: does the host's own player earn this kill?
func _host_earns(e: Enemy) -> bool:
	return session != null and session.is_host() and earners(e).has(1)


func _on_shared_died(e: Enemy) -> void:
	if not session.is_host():
		return
	var id := int(e.get_meta("net_id"))
	for p in earners(e):
		if p != 1:
			session.send_credit(p, id)


# --- Client --------------------------------------------------------------------------------

func _refresh_mode() -> void:
	var want := session.status == "connected" and scene_key() != "" and session.host_scene() == scene_key()
	if want and not shared:
		_begin_shared()
	elif shared and not want:
		_end_shared()


func _begin_shared() -> void:
	shared = true
	for n in get_tree().get_nodes_in_group("enemy_spawner"):
		if floor_node.is_ancestor_of(n):
			(n as EnemySpawner).suspend()
	for e in local_enemies():
		e.queue_free()
	EventBus.notice.emit("The host's enemies are shared here.", "info")


func _end_shared() -> void:
	shared = false
	for id: int in copies.keys():
		_drop_copy(id)
	for n in get_tree().get_nodes_in_group("enemy_spawner"):
		if floor_node.is_ancestor_of(n):
			(n as EnemySpawner).resume()


func _drop_copy(id: int) -> void:
	var c: NetEnemy = copies.get(id)
	copies.erase(id)
	if c and is_instance_valid(c):
		c.queue_free()


func _on_enemies(snapshot: Array) -> void:
	if session.is_host():
		return
	_refresh_mode()
	if not shared:
		return
	for raw in snapshot:
		if not _valid_entry(raw):
			continue
		var e := raw as Array
		var id := int(e[0])
		var c: NetEnemy = copies.get(id)
		if c == null or not is_instance_valid(c):
			var data := _data(String(e[1]))
			if data == null:
				continue
			c = (load(NET_ENEMY_SCENE) as PackedScene).instantiate() as NetEnemy
			c.data = data
			c.net_id = id
			c.session = session
			c.name = "Net_%d" % id
			add_child(c)
			copies[id] = c
		c.last_seen = _clock
		c.push(e)


static func _valid_entry(raw: Variant) -> bool:
	if not raw is Array or (raw as Array).size() != 9:
		return false
	var e := raw as Array
	return e[0] is int and e[1] is String and e[2] is Vector3 and (e[2] as Vector3).is_finite() and e[3] is float \
			and e[4] is String and e[5] is String and e[6] is float and e[7] is int and e[8] is int


## Only enemy and boss data from this game's own files.
func _data(path: String) -> EnemyData:
	if _data_cache.has(path):
		return _data_cache[path]
	var d: EnemyData = null
	if path.begins_with("res://data/") and path.ends_with(".tres") and ResourceLoader.exists(path):
		d = load(path) as EnemyData
	_data_cache[path] = d
	return d


func _on_hurt(id: int, d: Array) -> void:
	var p := floor_node.player if floor_node else null
	if not shared or p == null or d.size() != 6:
		return
	if not (d[0] is float and d[1] is float and d[2] is float and d[3] is bool and d[4] is bool and d[5] is Vector3):
		return
	var info := DamageInfo.new()
	info.amount = clampf(d[0], 0.0, 5000.0)
	info.poise_damage = clampf(d[1], 0.0, 5000.0)
	info.knockback = clampf(d[2], 0.0, 30.0)
	info.is_heavy = d[3]
	info.unblockable = d[4]
	var dir: Vector3 = d[5]
	info.direction = dir.normalized() if dir.is_finite() and dir.length() > 0.01 else Vector3.FORWARD
	var src: NetEnemy = copies.get(id)
	info.source = src if src and is_instance_valid(src) else null
	info.position = p.global_position + Vector3.UP
	p.take_hit(info)


func _on_aoe(d: Array) -> void:
	if not shared or d.size() != 5 or not (d[0] is Vector3 and d[1] is float and d[2] is float and d[3] is float and d[4] is int):
		return
	if not (d[0] as Vector3).is_finite():
		return
	var src: NetEnemy = copies.get(d[4])
	AoeTelegraph.spawn(floor_node, d[0], clampf(d[1], 0.5, 12.0), clampf(d[2], 0.2, 5.0), clampf(d[3], 0.0, 5000.0),
			src if src and is_instance_valid(src) else null)


func _on_credit(id: int) -> void:
	var c: NetEnemy = copies.get(id)
	if shared and c and is_instance_valid(c):
		c.credit()
