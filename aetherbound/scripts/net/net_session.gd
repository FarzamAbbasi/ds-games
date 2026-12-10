## One multiplayer connection: hosting or joining a game over ENet (UDP).
##
## The game's own session is the `Net` autoload. Tests add more NetSession nodes, so a host and
## several clients can run in one process. Each session owns its own SceneMultiplayer, rooted at
## this node (`SceneTree.set_multiplayer(mp, get_path())`), so sessions never see each other's RPCs.
##
## The host (peer id 1) is in charge, and is also a player:
## - **Roster:** clients send a hello (protocol version, name, level, appearance). The host
##   checks the version and the player limit, makes the name unique, and sends everyone the roster.
## - **Movement:** clients send their state about 12 times a second (scene, position, yaw,
##   animation, health). The host rejects horizontal speeds a climber can't reach (unless the client
##   marks a respawn or scene change as a teleport), sends the client a correction, and relays
##   accepted states to the players in the same scene.
## - **Chat:** the host strips markup, trims to 200 characters, limits each player to 5 messages
##   per 5 seconds, and routes "say" to everyone and "party" to the party.
## - **Parties:** invite → accept / decline, at most 4 members. Members get each other's kill credit
##   for quests.
## - **Shared enemies** (protocol 2): in the scene the host is in, the host runs every enemy and
##   boss. It sends the players there a snapshot about 10 times a second; their games show
##   NetEnemy copies. A client's hit on a copy goes to the host, which checks it (rate, size,
##   distance) and applies it to the real enemy; an enemy's hit on a client comes back as a "hurt"
##   the client's own player takes (so blocking, parrying and dodging stay local). Boss ground
##   attacks are relayed, and everyone who hit an enemy (and their party there) gets the kill.
##   In scenes the host isn't in, each game runs its own enemies as before. See NetEnemies.
## Clients never decide for other players: every message to another player goes through the host.
class_name NetSession
extends Node

signal status_changed(status: String)
signal roster_changed
## A player's latest accepted state (another player's, in this session's world).
signal peer_state(id: int, state: Dictionary)
signal peer_left(id: int, player_name: String)
signal chat_received(from_id: int, from_name: String, text: String, channel: String)
signal party_changed
signal invited(from_id: int, from_name: String)
## Joins, leaves, refusals and errors, already worded for the player.
signal system_message(text: String)
## The host refused a move: put the local player back here.
signal corrected(position: Vector3)
## A party member in the same scene killed `enemy_id` (counts for this player's quests).
signal party_kill(enemy_id: String, from_name: String)
## Shared enemies (see NetEnemies). Client side: a snapshot of the host's enemies near this
## player, a hit from enemy `net_id`, a boss ground attack, and the credit for a kill.
signal enemies_received(snapshot: Array)
signal hurt_received(net_id: int, d: Array)
signal aoe_received(d: Array)
signal credit_received(net_id: int)
## Host side: player `peer` hit (or parried) shared enemy `net_id`. Already type- and rate-checked.
signal enemy_hit(peer: int, net_id: int, d: Array)
signal enemy_parried(peer: int, net_id: int)

const PROTOCOL := 2
const DEFAULT_PORT := 24680
const MAX_PLAYERS := 8
const MAX_PARTY := 4
const STATE_HZ := 12.0
## Fastest legal horizontal speed (sprint 8.6 m/s, dodge roll 10 m/s), with slack for jitter.
const MAX_SPEED := 14.0
const CHAT_MAX := 200
const CHAT_BURST := 5
const CHAT_WINDOW := 5.0
const NAME_MAX := 20
const HELLO_TIMEOUT := 5.0
## Hits a client may report per second (a fast combo lands about 4).
const HIT_RATE := 10
## The largest single hit a client may report (well above any weapon, skill and critical).
const MAX_HIT := 1500.0

## "offline", "hosting", "connecting" or "connected".
var status := "offline"
var my_id := 0
## id -> {name, level, appearance, scene, floor, party}. Party is the leader's id, or 0.
var roster := {}
## id -> {scene, pos, yaw, clip, upper, hp, dead}: the latest accepted state of each player.
var states := {}
## Invitations waiting for an answer here: from_id -> their name.
var pending_invites := {}
## Sent in the hello. Tests change it to check that the host refuses a mismatch.
var protocol := PROTOCOL
## This player's hello: {name, level, appearance}.
var info := {}

var _mp: SceneMultiplayer
var _peer: ENetMultiplayerPeer
var _clock := 0.0
# Host only.
var _invites := {}          # target id -> {from id: true}
var _chat_times := {}       # id -> Array of times
var _last_state := {}       # id -> [time, position]
var _waiting_hello := {}    # id -> time connected
var _hit_times := {}        # id -> Array of times


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_mp = SceneMultiplayer.new()
	# Clients may only call the RPCs marked any_peer; objects are never decoded.
	_mp.allow_object_decoding = false
	get_tree().set_multiplayer(_mp, get_path())
	_mp.peer_connected.connect(_on_peer_connected)
	_mp.peer_disconnected.connect(_on_peer_disconnected)
	_mp.connected_to_server.connect(_on_connected)
	_mp.connection_failed.connect(_on_connection_failed)
	_mp.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	leave()
	# Unregister this session's multiplayer so it is freed with the node.
	get_tree().set_multiplayer(null, get_path())


func _process(delta: float) -> void:
	_clock += delta
	if is_host():
		for id: int in _waiting_hello.keys():
			if _clock - float(_waiting_hello[id]) > HELLO_TIMEOUT:
				_waiting_hello.erase(id)
				_peer.disconnect_peer(id)


# --- Queries -------------------------------------------------------------------------------

func is_online() -> bool:
	return status == "hosting" or status == "connected"


func is_host() -> bool:
	return status == "hosting"


func player_name(id: int) -> String:
	return String((roster.get(id, {}) as Dictionary).get("name", "?"))


## The id of the player called `n` (any case), or 0.
func find_player(n: String) -> int:
	for id: int in roster:
		if player_name(id).to_lower() == n.strip_edges().to_lower():
			return id
	return 0


## Party leader id of this player (0 = not in a party).
func my_party() -> int:
	return int((roster.get(my_id, {}) as Dictionary).get("party", 0))


## Everyone in this player's party, this player included, leader first. Empty if not in one.
func party_members() -> Array[int]:
	var out: Array[int] = []
	var p := my_party()
	if p == 0:
		return out
	for id: int in _members(p):
		out.append(id)
	return out


## Everyone in player `id`'s party, `id` included (empty if not in one). Host and clients.
func party_of(id: int) -> Array[int]:
	return _members(int((roster.get(id, {}) as Dictionary).get("party", 0)))


func _members(party: int) -> Array[int]:
	var out: Array[int] = []
	if party == 0:
		return out
	if roster.has(party):
		out.append(party)
	for id: int in roster:
		if id != party and int((roster[id] as Dictionary).get("party", 0)) == party:
			out.append(id)
	return out


# --- Connecting ----------------------------------------------------------------------------

## Start a game others can join. `player` is this player's {name, level, appearance}.
func host(port: int, player: Dictionary) -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		_peer = null
		system_message.emit("Couldn't host on port %d (is it in use?)." % port)
		return err
	_mp.multiplayer_peer = _peer
	my_id = 1
	var entry := _clean_hello(player)
	entry["scene"] = ""
	entry["floor"] = 0
	entry["party"] = 0
	info = player.duplicate()
	roster = {1: entry}
	_set_status("hosting")
	system_message.emit("Hosting on port %d. Others can join your address." % port)
	roster_changed.emit()
	return OK


## Join the game hosted at `address`.
func join(address: String, port: int, player: Dictionary) -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(address.strip_edges(), port)
	if err != OK:
		_peer = null
		system_message.emit("Couldn't reach %s." % address)
		return err
	_mp.multiplayer_peer = _peer
	info = player.duplicate()
	_set_status("connecting")
	system_message.emit("Connecting to %s:%d…" % [address, port])
	return OK


## Close the connection (as host this ends the game for everyone).
func leave() -> void:
	if _peer:
		_peer.close()
		_peer = null
	_mp.multiplayer_peer = null
	var was_online := status != "offline"
	my_id = 0
	roster.clear()
	states.clear()
	pending_invites.clear()
	_invites.clear()
	_chat_times.clear()
	_last_state.clear()
	_waiting_hello.clear()
	_hit_times.clear()
	if was_online:
		_set_status("offline")
		roster_changed.emit()
		party_changed.emit()


func _set_status(s: String) -> void:
	status = s
	status_changed.emit(s)


func _on_connected() -> void:
	my_id = _mp.get_unique_id()
	rpc_id(1, "_c_hello", {"protocol": protocol, "name": info.get("name", ""), "level": info.get("level", 1),
			"appearance": info.get("appearance", {})})


func _on_connection_failed() -> void:
	leave()
	system_message.emit("Couldn't connect to the host.")


func _on_server_disconnected() -> void:
	leave()
	system_message.emit("The host closed the game.")


func _on_peer_connected(id: int) -> void:
	if is_host():
		_waiting_hello[id] = _clock


func _on_peer_disconnected(id: int) -> void:
	_waiting_hello.erase(id)
	if not is_host() or not roster.has(id):
		return
	var n := player_name(id)
	var party := int((roster[id] as Dictionary).get("party", 0))
	roster.erase(id)
	states.erase(id)
	_last_state.erase(id)
	_chat_times.erase(id)
	_hit_times.erase(id)
	_invites.erase(id)
	for t: int in _invites:
		(_invites[t] as Dictionary).erase(id)
	if party != 0:
		_reform_party(party, id)
	_broadcast_roster()
	_announce("%s left the game." % n)
	peer_left.emit(id, n)


# --- Sending (local player) ----------------------------------------------------------------

## The local player's state (see `states`). `teleport` = a respawn, load or scene change.
func send_state(state: Dictionary, teleport := false) -> void:
	if not is_online():
		return
	var a := [String(state.get("scene", "")), state.get("pos", Vector3.ZERO), float(state.get("yaw", 0.0)),
			String(state.get("clip", "")), String(state.get("upper", "")), float(state.get("hp", 1.0)),
			bool(state.get("dead", false)), int(state.get("floor", 0)), teleport, bool(state.get("safe", false))]
	if is_host():
		_accept_state(1, a)
	else:
		rpc_id(1, "_c_state", a)


## Level or looks changed.
func send_info(level: int, appearance: Dictionary) -> void:
	info["level"] = level
	info["appearance"] = appearance.duplicate()
	if is_host():
		_apply_info(1, {"level": level, "appearance": appearance})
	elif is_online():
		rpc_id(1, "_c_info", {"level": level, "appearance": appearance})


## Send a chat line to everyone ("say") or the party ("party").
func say(text: String, channel := "say") -> void:
	if not is_online():
		return
	if is_host():
		_route_chat(1, text, channel)
	else:
		rpc_id(1, "_c_chat", text, channel)


func invite(target: int) -> void:
	if is_host():
		_handle_invite(1, target)
	elif is_online():
		rpc_id(1, "_c_invite", target)


func answer_invite(from: int, accept: bool) -> void:
	pending_invites.erase(from)
	if is_host():
		_handle_answer(1, from, accept)
	elif is_online():
		rpc_id(1, "_c_answer", from, accept)


func leave_party() -> void:
	if is_host():
		_handle_leave_party(1)
	elif is_online():
		rpc_id(1, "_c_leave_party")


## The local player killed `enemy_id`: the party members in the same scene get the credit.
func report_kill(enemy_id: String) -> void:
	if my_party() == 0:
		return
	if is_host():
		_handle_kill(1, enemy_id)
	elif is_online():
		rpc_id(1, "_c_kill", enemy_id)


# --- Shared enemies ------------------------------------------------------------------------

## Host: the snapshot of shared enemies for player `peer`.
func send_enemies(peer: int, snapshot: Array) -> void:
	if is_host() and peer != 1 and roster.has(peer):
		rpc_id(peer, "_s_enemies", snapshot)


## Client: the local player hit shared enemy `net_id`. d = [amount, poise, knockback, heavy, direction].
func send_hit(net_id: int, d: Array) -> void:
	if status == "connected":
		rpc_id(1, "_c_hit", net_id, d)


## Client: the local player parried shared enemy `net_id`.
func send_parry(net_id: int) -> void:
	if status == "connected":
		rpc_id(1, "_c_parry", net_id)


## Host: shared enemy `net_id` hit player `peer`. d = [amount, poise, knockback, heavy, unblockable, direction].
func send_hurt(peer: int, net_id: int, d: Array) -> void:
	if is_host() and roster.has(peer) and peer != 1:
		rpc_id(peer, "_s_hurt", net_id, d)


## Host: a boss ground attack for player `peer`. d = [position, radius, delay, damage, net_id of the boss].
func send_aoe(peer: int, d: Array) -> void:
	if is_host() and roster.has(peer) and peer != 1:
		rpc_id(peer, "_s_aoe", d)


## Host: player `peer` earned the kill of shared enemy `net_id`.
func send_credit(peer: int, net_id: int) -> void:
	if is_host() and roster.has(peer) and peer != 1:
		rpc_id(peer, "_s_credit", net_id)


## The host's scene key ("" if unknown).
func host_scene() -> String:
	return String((roster.get(1, {}) as Dictionary).get("scene", ""))


# --- Client → host -------------------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _c_hello(d: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if not is_host() or roster.has(id) or not d is Dictionary:
		return
	_waiting_hello.erase(id)
	if int((d as Dictionary).get("protocol", -1)) != PROTOCOL:
		rpc_id(id, "_s_rejected", "That game runs a different version (protocol %d, yours %s)." % [PROTOCOL,
				str((d as Dictionary).get("protocol", "?"))])
		_drop_later(id)
		return
	if roster.size() >= MAX_PLAYERS:
		rpc_id(id, "_s_rejected", "That game is full (%d players)." % MAX_PLAYERS)
		_drop_later(id)
		return
	var entry := _clean_hello(d)
	entry["name"] = _unique_name(String(entry["name"]))
	entry["scene"] = ""
	entry["floor"] = 0
	entry["party"] = 0
	roster[id] = entry
	rpc_id(id, "_s_welcome", id, PROTOCOL)
	_broadcast_roster()
	for other: int in states:
		rpc_id(id, "_s_state", other, _state_array(states[other]))
	_announce("%s joined the game." % entry["name"])


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _c_state(a: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if is_host() and roster.has(id):
		_accept_state(id, a)


@rpc("any_peer", "call_remote", "reliable")
func _c_info(d: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if is_host() and roster.has(id) and d is Dictionary:
		_apply_info(id, d)


@rpc("any_peer", "call_remote", "reliable")
func _c_chat(text: Variant, channel: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if is_host() and roster.has(id) and text is String and channel is String:
		_route_chat(id, text, channel)


@rpc("any_peer", "call_remote", "reliable")
func _c_invite(target: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if is_host() and roster.has(id) and target is int:
		_handle_invite(id, target)


@rpc("any_peer", "call_remote", "reliable")
func _c_answer(from: Variant, accept: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if is_host() and roster.has(id) and from is int and accept is bool:
		_handle_answer(id, from, accept)


@rpc("any_peer", "call_remote", "reliable")
func _c_leave_party() -> void:
	var id := _mp.get_remote_sender_id()
	if is_host() and roster.has(id):
		_handle_leave_party(id)


@rpc("any_peer", "call_remote", "reliable")
func _c_kill(enemy_id: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if is_host() and roster.has(id) and enemy_id is String:
		_handle_kill(id, enemy_id)


@rpc("any_peer", "call_remote", "reliable")
func _c_hit(net_id: Variant, d: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if not is_host() or not roster.has(id) or not net_id is int or not d is Array or (d as Array).size() != 5:
		return
	var a := d as Array
	if not (a[0] is float and a[1] is float and a[2] is float and a[3] is bool and a[4] is Vector3):
		return
	if not is_finite(a[0]) or not is_finite(a[1]) or not is_finite(a[2]) or not (a[4] as Vector3).is_finite():
		return
	if float(a[0]) <= 0.0 or float(a[0]) > MAX_HIT or float(a[1]) < 0.0 or float(a[1]) > MAX_HIT or absf(a[2]) > 30.0:
		return
	var times: Array = _hit_times.get(id, [])
	times = times.filter(func(t: float) -> bool: return _clock - t < 1.0)
	if times.size() >= HIT_RATE:
		_hit_times[id] = times
		return
	times.append(_clock)
	_hit_times[id] = times
	enemy_hit.emit(id, net_id, a)


@rpc("any_peer", "call_remote", "reliable")
func _c_parry(net_id: Variant) -> void:
	var id := _mp.get_remote_sender_id()
	if is_host() and roster.has(id) and net_id is int:
		enemy_parried.emit(id, net_id)


# --- Host → clients ------------------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _s_welcome(id: int, _protocol: int) -> void:
	my_id = id
	_set_status("connected")
	system_message.emit("Joined the game.")


@rpc("authority", "call_remote", "reliable")
func _s_rejected(reason: String) -> void:
	system_message.emit(reason)
	leave()


@rpc("authority", "call_remote", "reliable")
func _s_roster(r: Dictionary) -> void:
	var before := my_party()
	var gone := []
	for id: int in roster:
		if not r.has(id):
			gone.append(id)
	roster = r
	for id: int in gone:
		states.erase(id)
		pending_invites.erase(id)
	roster_changed.emit()
	if my_party() != before:
		party_changed.emit()
	for id: int in gone:
		peer_left.emit(id, "")


@rpc("authority", "call_remote", "unreliable_ordered")
func _s_state(id: int, a: Array) -> void:
	var s := _state_dict(a)
	states[id] = s
	peer_state.emit(id, s)


@rpc("authority", "call_remote", "reliable")
func _s_chat(from_id: int, from_name: String, text: String, channel: String) -> void:
	chat_received.emit(from_id, from_name, text, channel)


@rpc("authority", "call_remote", "reliable")
func _s_system(text: String) -> void:
	system_message.emit(text)


@rpc("authority", "call_remote", "reliable")
func _s_invited(from_id: int, from_name: String) -> void:
	pending_invites[from_id] = from_name
	invited.emit(from_id, from_name)


@rpc("authority", "call_remote", "reliable")
func _s_correct(pos: Vector3) -> void:
	corrected.emit(pos)


@rpc("authority", "call_remote", "reliable")
func _s_kill(enemy_id: String, from_name: String) -> void:
	party_kill.emit(enemy_id, from_name)


@rpc("authority", "call_remote", "unreliable_ordered")
func _s_enemies(snapshot: Array) -> void:
	enemies_received.emit(snapshot)


@rpc("authority", "call_remote", "reliable")
func _s_hurt(net_id: int, d: Array) -> void:
	hurt_received.emit(net_id, d)


@rpc("authority", "call_remote", "reliable")
func _s_aoe(d: Array) -> void:
	aoe_received.emit(d)


@rpc("authority", "call_remote", "reliable")
func _s_credit(net_id: int) -> void:
	credit_received.emit(net_id)


# --- Host logic ----------------------------------------------------------------------------

## A hello / info dictionary from anyone, reduced to safe values.
func _clean_hello(d: Dictionary) -> Dictionary:
	var n := clean_text(String(d.get("name", "")) if d.get("name") is String else "", NAME_MAX)
	if n == "":
		n = "Climber"
	var a := {}
	var raw: Variant = d.get("appearance", {})
	if raw is Dictionary:
		a = _clean_appearance(raw)
	return {"name": n, "level": clampi(int(d.get("level", 1)) if d.get("level") is int else 1, 1, 100), "appearance": a}


func _clean_appearance(raw: Dictionary) -> Dictionary:
	var shields := ["none", "round", "badge", "rectangle", "spike"]
	var shield := String(raw.get("shield", "round")) if raw.get("shield") is String else "round"
	var weapon := String(raw.get("weapon", "1h_sword")) if raw.get("weapon") is String else "1h_sword"
	return {
		"helmet": raw.get("helmet", true) is bool and bool(raw.get("helmet", true)),
		"cape": raw.get("cape", true) is bool and bool(raw.get("cape", true)),
		"shield": shield if shield in shields else "round",
		"weapon": weapon if weapon in ["1h_sword", "2h_sword"] else "1h_sword",
	}


## Remove markup and control characters, collapse spaces, cut to `max_len`.
static func clean_text(t: String, max_len: int) -> String:
	var tags := RegEx.create_from_string("\\[[^\\[\\]]{0,32}\\]")
	t = tags.sub(t, "", true)
	var out := ""
	for i in t.length():
		var c := t.unicode_at(i)
		if c < 32 or c == 127 or c == 0x5B or c == 0x5D:   # control characters and [ ]
			out += " " if c < 32 else ""
		else:
			out += String.chr(c)
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.strip_edges().left(max_len)


func _unique_name(n: String) -> String:
	var candidate := n
	var k := 2
	while find_player(candidate) != 0:
		candidate = "%s (%d)" % [n, k]
		k += 1
	return candidate


func _drop_later(id: int) -> void:
	# Give the refusal a moment to arrive before the connection closes.
	await get_tree().create_timer(0.3, true).timeout
	if _peer and _mp.get_peers().has(id):
		_peer.disconnect_peer(id)


func _apply_info(id: int, d: Dictionary) -> void:
	var e: Dictionary = roster[id]
	if d.get("level") is int:
		e["level"] = clampi(int(d["level"]), 1, 100)
	if d.get("appearance") is Dictionary:
		e["appearance"] = _clean_appearance(d["appearance"])
	_broadcast_roster()


## Check a state from player `id` (the host's own included) and pass it on.
func _accept_state(id: int, a: Variant) -> void:
	if not a is Array or (a as Array).size() != 10:
		return
	var arr := a as Array
	if not (arr[0] is String and arr[1] is Vector3 and arr[2] is float and arr[3] is String and arr[4] is String
			and arr[5] is float and arr[6] is bool and arr[7] is int and arr[8] is bool and arr[9] is bool):
		return
	var s := _state_dict(arr)
	var pos: Vector3 = s["pos"]
	if not pos.is_finite():
		return
	var e: Dictionary = roster[id]
	var scene_changed := String(e.get("scene", "")) != String(s["scene"])
	var last: Array = _last_state.get(id, [])
	if not last.is_empty() and not scene_changed and not bool(arr[8]):
		var dt := maxf(_clock - float(last[0]), 1.0 / 60.0)
		var flat := Vector2(pos.x - (last[1] as Vector3).x, pos.z - (last[1] as Vector3).z).length()
		# Allow a burst of one missed packet's worth of travel on top of the speed limit.
		if flat > MAX_SPEED * dt + 1.5:
			if id == 1:
				corrected.emit(last[1])
			else:
				rpc_id(id, "_s_correct", last[1])
			return
	_last_state[id] = [_clock, pos]
	states[id] = s
	if scene_changed or int(e.get("floor", 0)) != int(s["floor"]):
		e["scene"] = s["scene"]
		e["floor"] = s["floor"]
		_broadcast_roster()
	var out := _state_array(s)
	for other: int in roster:
		if other == id or String((roster[other] as Dictionary).get("scene", "")) != String(s["scene"]):
			continue
		if other == 1:
			peer_state.emit(id, s)
		else:
			rpc_id(other, "_s_state", id, out)


func _state_dict(a: Array) -> Dictionary:
	return {"scene": a[0], "pos": a[1], "yaw": a[2], "clip": a[3], "upper": a[4], "hp": clampf(a[5], 0.0, 1.0),
			"dead": a[6], "floor": a[7], "safe": a[9] if a.size() > 9 else false}


func _state_array(s: Dictionary) -> Array:
	return [s["scene"], s["pos"], s["yaw"], s["clip"], s["upper"], s["hp"], s["dead"], s["floor"], false, s["safe"]]


func _route_chat(id: int, raw: String, channel: String) -> void:
	var text := clean_text(raw, CHAT_MAX)
	if text == "" or not channel in ["say", "party"]:
		return
	var times: Array = _chat_times.get(id, [])
	times = times.filter(func(t: float) -> bool: return _clock - t < CHAT_WINDOW)
	if times.size() >= CHAT_BURST:
		_tell(id, "You're sending messages too quickly. Wait a moment.")
		_chat_times[id] = times
		return
	times.append(_clock)
	_chat_times[id] = times
	var to: Array[int] = []
	if channel == "party":
		var p := int((roster[id] as Dictionary).get("party", 0))
		if p == 0:
			_tell(id, "You're not in a party. Invite someone with /invite <name>.")
			return
		to = _members(p)
	else:
		for other: int in roster:
			to.append(other)
	var n := player_name(id)
	for other in to:
		if other == 1:
			chat_received.emit(id, n, text, channel)
		else:
			rpc_id(other, "_s_chat", id, n, text, channel)


func _handle_invite(from: int, target: int) -> void:
	if target == from or not roster.has(target):
		_tell(from, "There's no one by that name here.")
		return
	var fp := int((roster[from] as Dictionary).get("party", 0))
	if int((roster[target] as Dictionary).get("party", 0)) != 0:
		_tell(from, "%s is already in a party." % player_name(target))
		return
	if fp != 0 and _members(fp).size() >= MAX_PARTY:
		_tell(from, "Your party is full (%d)." % MAX_PARTY)
		return
	if not _invites.has(target):
		_invites[target] = {}
	(_invites[target] as Dictionary)[from] = true
	_tell(from, "You invited %s to your party." % player_name(target))
	if target == 1:
		pending_invites[from] = player_name(from)
		invited.emit(from, player_name(from))
	else:
		rpc_id(target, "_s_invited", from, player_name(from))


func _handle_answer(target: int, from: int, accept: bool) -> void:
	var offers: Dictionary = _invites.get(target, {})
	if not offers.has(from) or not roster.has(from):
		_tell(target, "That invitation has expired.")
		return
	offers.erase(from)
	if not accept:
		_tell(from, "%s declined your invitation." % player_name(target))
		return
	if int((roster[target] as Dictionary).get("party", 0)) != 0:
		return
	var party := int((roster[from] as Dictionary).get("party", 0))
	if party == 0:
		party = from
		(roster[from] as Dictionary)["party"] = from
	if _members(party).size() >= MAX_PARTY:
		_tell(target, "That party is full.")
		return
	(roster[target] as Dictionary)["party"] = party
	_invites.erase(target)
	_broadcast_roster()
	for m in _members(party):
		_tell(m, "%s joined the party." % player_name(target))


func _handle_leave_party(id: int) -> void:
	var party := int((roster[id] as Dictionary).get("party", 0))
	if party == 0:
		return
	(roster[id] as Dictionary)["party"] = 0
	_tell(id, "You left the party.")
	_reform_party(party, id)
	_broadcast_roster()


## After `gone` left party `party`: tell the others, hand on the lead, and drop a party of one.
func _reform_party(party: int, gone: int) -> void:
	var rest: Array[int] = []
	for id: int in roster:
		if id != gone and int((roster[id] as Dictionary).get("party", 0)) == party:
			rest.append(id)
	if rest.size() <= 1:
		for id in rest:
			(roster[id] as Dictionary)["party"] = 0
			_tell(id, "Your party has disbanded.")
		return
	var leader := rest[0] if party == gone or not roster.has(party) else party
	for id in rest:
		(roster[id] as Dictionary)["party"] = leader
		_tell(id, "%s left the party." % (player_name(gone) if roster.has(gone) else "A member"))


func _handle_kill(from: int, enemy_id: String) -> void:
	var party := int((roster[from] as Dictionary).get("party", 0))
	if party == 0 or enemy_id.length() > 64:
		return
	var scene := String((roster[from] as Dictionary).get("scene", ""))
	for m in _members(party):
		if m == from or String((roster[m] as Dictionary).get("scene", "")) != scene:
			continue
		if m == 1:
			party_kill.emit(enemy_id, player_name(from))
		else:
			rpc_id(m, "_s_kill", enemy_id, player_name(from))


func _broadcast_roster() -> void:
	for id: int in roster:
		if id != 1:
			rpc_id(id, "_s_roster", roster)
	roster_changed.emit()
	party_changed.emit()


func _announce(text: String) -> void:
	for id: int in roster:
		_tell(id, text)


func _tell(id: int, text: String) -> void:
	if id == 1:
		system_message.emit(text)
	else:
		rpc_id(id, "_s_system", text)
