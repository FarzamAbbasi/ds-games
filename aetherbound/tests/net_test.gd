## Milestone 9 test: multiplayer.
## The game's own session (Net) hosts on the loopback address while Floor 1 runs; two more
## NetSession nodes in this same process join as clients "Bram" and "Cora", exactly as other
## machines would over UDP. Checks:
##   - hosting from the pause menu, joining, the roster, unique names, version and junk refusal
##   - remote climbers: appear in the same scene only, move smoothly, show name, level and
##     looks, leave with their player; the host's speed check and corrections
##   - chat: say and party channels, markup stripped, length limit, rate limit, the chat box
##     (Enter, Esc, commands)
##   - parties: invite / accept / decline from chat and the Multiplayer panel, the party frame,
##     shared quest kill credit, leaving and disbanding
##   - leaving: a client quits, the host stops, going to the title screen disconnects
## Run:   godot --headless --path . res://tests/net_test.tscn
##        godot --path . res://tests/net_test.tscn -- --shots=/tmp/n   (window + screenshots)
## Exit code 0 = all checks passed.
extends Node

const FLOOR_1 := "res://scenes/world/floors/floor_001/floor_001.tscn"
const START := {"helmet": true, "cape": true, "shield": "round", "weapon": "1h_sword"}

var _failures := 0
var _shots := ""
var _floor: FloorBase
var _p: Player
var _notices: Array[String] = []
var _port := 0
var _b: NetSession
var _c: NetSession
## Things the client sessions heard, by session name.
var _heard := {}


func _ready() -> void:
	StoryDirector.enabled = false
	SaveManager.save_dir = "user://test_saves/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			_shots = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(_shots)
	get_tree().current_scene = null
	EventBus.notice.connect(_on_notice)
	_port = 25000 + randi() % 4000
	GameState.start_new_game("Wayfarer", START, false)
	_unit_tests()
	await _connect_tests()
	await _avatar_tests()
	await _chat_tests()
	await _party_tests()
	await _leave_tests()
	GameState.in_game = false
	Net.leave()
	print("\n%s: %d check(s) failed" % ["FAILED" if _failures else "ALL PASSED", _failures])
	get_tree().quit(1 if _failures else 0)


func check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		_failures += 1


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait until `cond` is true (or `timeout` seconds pass). Returns whether it became true.
func until(cond: Callable, timeout := 5.0) -> bool:
	var t := 0.0
	while not cond.call() and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()


func shot(shot_name: String) -> void:
	if _shots == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(shot_name + ".png"))
	print("  shot  %s" % shot_name)


func until_loaded(timeout := 30.0) -> void:
	var t := 0.0
	await get_tree().process_frame
	while SceneLoader.is_loading() and t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
	await wait(0.8)
	_floor = get_tree().current_scene as FloorBase
	_p = _floor.player if _floor else null


func _on_notice(text: String, _kind: String) -> void:
	_notices.append(text)


## A client session in this process, called `n`, recording what it hears.
func client(n: String) -> NetSession:
	var s := NetSession.new()
	s.name = "Client_" + n
	get_tree().root.add_child(s)
	_heard[n] = {"chat": [], "system": [], "kills": [], "corrections": []}
	s.chat_received.connect(_on_client_chat.bind(n))
	s.system_message.connect(_on_client_system.bind(n))
	s.party_kill.connect(_on_client_kill.bind(n))
	s.corrected.connect(_on_client_corrected.bind(n))
	return s


func _on_client_chat(_id: int, from: String, text: String, channel: String, n: String) -> void:
	(_heard[n]["chat"] as Array).append("%s|%s|%s" % [channel, from, text])


func _on_client_system(text: String, n: String) -> void:
	(_heard[n]["system"] as Array).append(text)


func _on_client_kill(enemy_id: String, from: String, n: String) -> void:
	(_heard[n]["kills"] as Array).append("%s|%s" % [enemy_id, from])


func _on_client_corrected(pos: Vector3, n: String) -> void:
	(_heard[n]["corrections"] as Array).append(pos)


func heard_system(n: String, part: String) -> bool:
	for t: String in _heard[n]["system"]:
		if part in t:
			return true
	return false


func host_heard(part: String) -> bool:
	for t: String in _floor.social_hud.lines:
		if part in t:
			return true
	return false


func state_at(pos: Vector3, scene := "floor_001", clip := "Running_A") -> Dictionary:
	return {"scene": scene, "pos": pos, "yaw": 0.5, "clip": clip, "upper": "", "hp": 0.8, "dead": false, "floor": 1}


# --- Pure helpers --------------------------------------------------------------------------

func _unit_tests() -> void:
	print("== Text and data cleaning")
	check(NetSession.clean_text("  hello [b]all[/b]  ", 200) == "hello all", "markup tags are removed")
	check(NetSession.clean_text("a\nb\tc", 200) == "a b c", "control characters become spaces")
	check(NetSession.clean_text("x".repeat(500), 200).length() == 200, "chat is cut to 200 characters")
	check(NetSession.clean_text("[[[]]]", 20) == "", "stray brackets are removed")
	var s := NetSession.new()
	var h := s._clean_hello({"name": 42, "level": 999, "appearance": {"shield": "<script>", "weapon": "laser", "helmet": "yes"}})
	check(h["name"] == "Climber" and h["level"] == 100, "a bad name becomes Climber and the level is clamped (%s)" % [h])
	check(h["appearance"]["shield"] == "round" and h["appearance"]["weapon"] == "1h_sword" and h["appearance"]["helmet"] == false,
			"unknown gear falls back to safe values")
	s.free()


# --- Hosting and joining -------------------------------------------------------------------

func _connect_tests() -> void:
	print("== Hosting and joining")
	SceneLoader.change_scene(FLOOR_1, null)
	await until_loaded()
	check(_floor != null and _floor.net_avatars != null and _floor.social_hud != null, "the floor has its multiplayer nodes")
	check(not Net.is_online() and not _floor.social_hud.status_label.visible, "offline at first")
	# Host from the pause menu's Multiplayer panel.
	var pause := _floor.pause_menu
	pause.open()
	await frames(2)
	check(pause.multiplayer_button != null and pause.multiplayer_button.get_parent() == pause.get_node("Root/MenuPanel/VBox"),
			"the pause menu has a Multiplayer button")
	pause.multiplayer_button.pressed.emit()
	await frames(2)
	var panel := pause.multiplayer_panel
	check(panel.visible and not panel.host_button.disabled and not panel.join_button.disabled, "the Multiplayer panel opens")
	panel.port_edit.text = str(_port)
	panel.host_button.pressed.emit()
	await frames(2)
	check(Net.is_host() and Net.my_id == 1 and Net.roster.size() == 1, "Host a game: hosting as player 1")
	check(Net.player_name(1) == "Wayfarer", "the host is in the roster under their name")
	check(panel.host_button.disabled and panel.join_button.disabled and panel.leave_button.text == "Stop hosting",
			"the panel shows the hosting state")
	await shot("n01_panel_hosting")
	panel.back_button.pressed.emit()
	pause.close()
	await until(func() -> bool: return _floor.social_hud.status_label.visible)
	check(_floor.social_hud.status_label.visible and "Hosting" in _floor.social_hud.status_label.text, "the HUD shows Hosting")

	_b = client("Bram")
	_c = client("Cora")
	check(_b.join("127.0.0.1", _port, {"name": "Bram", "level": 3, "appearance": {"helmet": false, "cape": true, "shield": "none", "weapon": "2h_sword"}}) == OK,
			"Bram starts joining")
	check(_c.join("127.0.0.1", _port, {"name": "Cora", "level": 5, "appearance": START}) == OK, "Cora starts joining")
	var joined := await until(func() -> bool: return _b.status == "connected" and _c.status == "connected" and Net.roster.size() == 3)
	check(joined, "both clients connect and the host lists 3 climbers")
	check(_b.my_id > 1 and _c.my_id > 1 and _b.my_id != _c.my_id, "each client has its own id")
	await until(func() -> bool: return _b.roster.size() == 3 and _c.roster.size() == 3)
	check(_b.roster.size() == 3 and _b.player_name(1) == "Wayfarer" and _b.player_name(_c.my_id) == "Cora", "clients get the roster")
	check(host_heard("Bram joined the game.") and host_heard("Cora joined the game."), "the host's chat announces the joins")
	check(int(_b.roster[_b.my_id]["level"]) == 3, "Bram's level travels with him")

	print("== Refusals")
	var twin := client("Twin")
	twin.join("127.0.0.1", _port, {"name": "wayfarer", "level": 1, "appearance": START})
	await until(func() -> bool: return twin.status == "connected" and Net.roster.size() == 4)
	check(Net.player_name(twin.my_id) == "wayfarer (2)", "a taken name gets a number (%s)" % Net.player_name(twin.my_id))
	twin.leave()
	await until(func() -> bool: return Net.roster.size() == 3)
	check(Net.roster.size() == 3, "leaving removes them")
	twin.queue_free()
	var old := client("Old")
	old.protocol = 99
	old.join("127.0.0.1", _port, {"name": "Old", "level": 1, "appearance": START})
	await until(func() -> bool: return heard_system("Old", "different version"), 4.0)
	check(heard_system("Old", "different version"), "a client with another version is refused, and told why")
	await until(func() -> bool: return old.status == "offline", 3.0)
	check(old.status == "offline" and Net.find_player("Old") == 0, "it is never added to the roster")
	old.queue_free()
	# Junk from a client is ignored without breaking anything.
	_b.rpc_id(1, "_c_state", ["junk"])
	_b.rpc_id(1, "_c_state", "not an array")
	_b.rpc_id(1, "_c_chat", 12, null)
	_b.rpc_id(1, "_c_invite", "everyone")
	await wait(0.3)
	check(Net.roster.size() == 3 and _b.status == "connected", "malformed messages are ignored")


# --- Remote climbers -----------------------------------------------------------------------

func _avatar_tests() -> void:
	print("== Remote climbers")
	var avatars := _floor.net_avatars
	var base := _p.global_position + Vector3(4, 0, 0)
	_b.send_state(state_at(base), true)
	_c.send_state(state_at(Vector3(5, 1, 5), "crypt"), true)
	var seen := await until(func() -> bool: return avatars.avatars.has(_b.my_id))
	check(seen, "Bram appears on the host's floor")
	await wait(0.3)
	check(not avatars.avatars.has(_c.my_id), "Cora, in the crypt, does not")
	check(Net.roster[_c.my_id]["scene"] == "crypt" and Net.roster[_b.my_id]["scene"] == "floor_001", "the roster knows where everyone is")
	var a: RemoteClimber = avatars.avatars.get(_b.my_id)
	check(a != null and a.plate.text.begins_with("Bram") and "Lv 3" in a.plate.text, "Bram's nameplate (%s)" % (a.plate.text if a else ""))
	check(a != null and a.model.find_child("2H_Sword", true, false).visible and not a.model.find_child("Knight_Helmet", true, false).visible,
			"Bram's looks: greatsword, no helmet")
	check(a != null and a.global_position.distance_to(base) < 0.5, "he stands where he said")
	# Run 5 m/s along +x for a second at 12 states a second; sample the drawn position every frame.
	var xs: Array[float] = []
	var dts: Array[float] = []
	var t := 0.0
	var next_send := 0.0
	var pos := base
	while t < 1.0:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		if t >= next_send:
			pos = base + Vector3(5.0 * t, 0, 0)
			_b.send_state(state_at(pos))
			next_send += 1.0 / NetSession.STATE_HZ
		xs.append(a.global_position.x)
		dts.append(dt)
	await wait(0.4)
	var smooth := true
	for i in range(1, xs.size()):
		# Never backwards, never faster than twice his running speed over that frame.
		smooth = smooth and xs[i] >= xs[i - 1] - 0.01 and xs[i] - xs[i - 1] <= 10.0 * dts[i] + 0.05
	check(smooth, "his movement is drawn smoothly (%d frames)" % xs.size())
	check(a.global_position.distance_to(pos) < 0.5, "and ends where he stopped")
	check(a.model.current_clip() == "Running_A", "his animation plays (%s)" % a.model.current_clip())
	await shot("n02_remote_climber")
	# The host's own state reaches the clients.
	var got_host := await until(func() -> bool: return _b.states.has(1) and (_b.states[1]["pos"] as Vector3).distance_to(_p.global_position) < 1.0)
	check(got_host, "Bram sees the host where the host stands")
	check(_b.states.has(1) and _b.states[1]["scene"] == "floor_001", "with the host's scene")

	print("== Host checks movement")
	var before: Vector3 = Net.states[_b.my_id]["pos"]
	_b.send_state(state_at(before + Vector3(80, 0, 0)))
	var corrected := await until(func() -> bool: return not (_heard["Bram"]["corrections"] as Array).is_empty())
	check(corrected, "running 80 m in one step is refused: Bram is corrected")
	check(corrected and (_heard["Bram"]["corrections"][0] as Vector3).distance_to(before) < 0.01, "back to his last good spot")
	check((Net.states[_b.my_id]["pos"] as Vector3).distance_to(before) < 0.01, "the host keeps the old position")
	_b.send_state(state_at(before + Vector3(30, 0, 30)), true)
	await until(func() -> bool: return (Net.states[_b.my_id]["pos"] as Vector3).distance_to(before + Vector3(30, 0, 30)) < 0.01)
	check((Net.states[_b.my_id]["pos"] as Vector3).distance_to(before + Vector3(30, 0, 30)) < 0.01, "a marked teleport (respawn) is allowed")
	await wait(0.3)
	check(a.global_position.distance_to(before + Vector3(30, 0, 30)) < 0.5, "and the climber snaps there")
	var nan := state_at(Vector3(NAN, 0, 0))
	_b.send_state(nan, true)
	await wait(0.3)
	check((Net.states[_b.my_id]["pos"] as Vector3).is_finite(), "a NaN position is ignored")
	# The host's own correction path: the local player is put back.
	var my_spot := _p.global_position
	Net.corrected.emit(my_spot + Vector3(0, 0.5, 2))
	await frames(2)
	check(_p.global_position.distance_to(my_spot + Vector3(0, 0.5, 2)) < 0.2, "a correction moves the local player")
	_b.send_state(state_at(_p.global_position + Vector3(3, 0, 1)), true)

	print("== Climbers move between scenes")
	_c.send_state(state_at(_p.global_position + Vector3(-3, 0, 2)), true)
	var c_seen := await until(func() -> bool: return avatars.avatars.has(_c.my_id))
	check(c_seen, "Cora arrives on Floor 1 and appears")
	_c.send_state(state_at(Vector3(0, 1, 0), "crypt"), true)
	var c_gone := await until(func() -> bool: return not avatars.avatars.has(_c.my_id))
	check(c_gone, "she goes down to the crypt and disappears")
	_c.send_state(state_at(_p.global_position + Vector3(-3, 0, 2)), true)
	await until(func() -> bool: return avatars.avatars.has(_c.my_id))


# --- Chat ----------------------------------------------------------------------------------

func _chat_tests() -> void:
	print("== Chat")
	var hud := _floor.social_hud
	_b.say("hello [color=red]all[/color]")
	var got := await until(func() -> bool: return host_heard("Bram: hello all"))
	check(got, "the host's chat shows Bram's line, markup removed")
	await until(func() -> bool: return "say|Bram|hello all" in _heard["Cora"]["chat"])
	check("say|Bram|hello all" in _heard["Cora"]["chat"], "Cora gets it too")
	check("say|Bram|hello all" in _heard["Bram"]["chat"], "and Bram sees his own line")
	hud.submit("Well met, climbers")
	await until(func() -> bool: return "say|Wayfarer|Well met, climbers" in _heard["Bram"]["chat"])
	check("say|Wayfarer|Well met, climbers" in _heard["Bram"]["chat"] and host_heard("Wayfarer: Well met, climbers"),
			"the host's own message reaches everyone")
	_c.say("y".repeat(400))
	await until(func() -> bool: return host_heard("Cora: yyyy"))
	var long_ok := false
	for l: String in hud.lines:
		if l.begins_with("Cora: "):
			long_ok = l.length() == 6 + NetSession.CHAT_MAX
	check(long_ok, "long messages are cut to %d characters" % NetSession.CHAT_MAX)
	await wait(NetSession.CHAT_WINDOW + 0.2)
	var count_before := 0
	for l: String in hud.lines:
		if l.begins_with("Bram: spam"):
			count_before += 1
	for i in 8:
		_b.say("spam %d" % i)
	await until(func() -> bool: return heard_system("Bram", "too quickly"))
	await wait(0.3)
	var spam := 0
	for l: String in hud.lines:
		if l.begins_with("Bram: spam"):
			spam += 1
	check(spam - count_before == NetSession.CHAT_BURST, "only %d of 8 rapid messages get through (%d)" % [NetSession.CHAT_BURST, spam - count_before])
	check(heard_system("Bram", "too quickly"), "and Bram is told to slow down")
	check(hud.lines.size() > 0 and hud._chat_list.get_child_count() <= SocialHud.MAX_LINES, "the box keeps the last %d lines" % SocialHud.MAX_LINES)

	print("== The chat box")
	var ev := InputEventAction.new()
	ev.action = "chat"
	ev.pressed = true
	Input.parse_input_event(ev)
	await until(func() -> bool: return hud.is_typing())
	check(hud.is_typing() and hud.input.visible and not _p.input_enabled, "Enter opens the chat box and holds the player still")
	check(StoryDirector.is_blocked(_floor), "story events wait while typing")
	await shot("n03_chat")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	await until(func() -> bool: return not hud.is_typing())
	esc.pressed = false
	Input.parse_input_event(esc)
	await wait(0.2)
	check(not hud.is_typing() and _p.input_enabled, "Esc closes it and gives control back")
	check(not _floor.pause_menu.is_open(), "without opening the pause menu")
	hud.open_chat()
	hud.input.text = "typed and sent"
	hud.input.text_submitted.emit(hud.input.text)
	await until(func() -> bool: return "say|Wayfarer|typed and sent" in _heard["Cora"]["chat"])
	check("say|Wayfarer|typed and sent" in _heard["Cora"]["chat"] and not hud.is_typing(), "Enter in the box sends the line and closes it")
	hud.submit("/who")
	check(host_heard("3 climbers:") and host_heard("Bram (Lv 3, Floor 1)"), "/who lists the climbers")
	hud.submit("/dance")
	check(host_heard("Unknown command /dance"), "an unknown command shows the help")
	hud.submit("/invite Nobody")
	check(host_heard("no other climber called \"Nobody\""), "inviting someone who isn't there says so")


# --- Parties -------------------------------------------------------------------------------

func _party_tests() -> void:
	print("== Parties")
	var hud := _floor.social_hud
	check(hud.party_rows().is_empty() and not hud.party_box.visible, "no party frame before a party")
	hud.submit("/invite bram")
	var invited := await until(func() -> bool: return _b.pending_invites.has(1))
	check(invited, "/invite reaches Bram")
	check(host_heard("You invited Bram"), "the host is told the invite went out")
	_b.answer_invite(1, true)
	var formed := await until(func() -> bool: return Net.my_party() == 1 and _b.my_party() == 1)
	check(formed, "Bram accepts: a party led by the host")
	await frames(3)
	var rows := hud.party_rows()
	check(rows.size() == 2 and "Wayfarer" in rows[0] and "Bram" in rows[1], "the party frame lists both (%s)" % [rows])
	check(hud.party_box.visible, "and is shown")
	check("★" in rows[0] and "you" in rows[0] and "here" in rows[1], "leader star, 'you', and 'here' for a member in this scene")
	var a: RemoteClimber = _floor.net_avatars.avatars.get(_b.my_id)
	check(a != null and a.in_party and a.plate.modulate == RemoteClimber.PARTY_COLOUR, "Bram's nameplate turns party green")
	await shot("n04_party")

	hud.submit("/p only for the party")
	await until(func() -> bool: return "party|Wayfarer|only for the party" in _heard["Bram"]["chat"])
	check("party|Wayfarer|only for the party" in _heard["Bram"]["chat"], "party chat reaches Bram")
	await wait(0.3)
	var leak := false
	for l: String in _heard["Cora"]["chat"]:
		leak = leak or "only for the party" in l
	check(not leak, "but not Cora")
	check(host_heard("[Party] Wayfarer: only for the party"), "it is marked [Party]")
	_c.say("hi", "party")
	await until(func() -> bool: return heard_system("Cora", "not in a party"))
	check(heard_system("Cora", "not in a party"), "party chat outside a party is refused")
	_c.invite(_b.my_id)
	await until(func() -> bool: return heard_system("Cora", "already in a party"))
	check(heard_system("Cora", "already in a party"), "you can't invite someone already in a party")

	print("== Shared quest kills")
	GameState.quests.entries["first_steps"] = {"state": "done", "progress": [1, 1]}
	var why := GameState.quests.start("north_road")
	check(why == "" and GameState.quests.status("north_road") == QuestLog.Status.ACTIVE, "the host has a kill quest (%s)" % why)
	var before := GameState.quests.progress("north_road", 0)
	_b.report_kill("skeleton_minion")
	var credited := await until(func() -> bool: return GameState.quests.progress("north_road", 0) == before + 1)
	check(credited, "Bram's Hollow Thrall counts for the host's quest")
	var noted := false
	for n: String in _notices:
		noted = noted or n == "Bram defeated a Hollow Thrall (party credit)."
	check(noted, "with a notice")
	Net.report_kill("skeleton_minion")
	await until(func() -> bool: return not (_heard["Bram"]["kills"] as Array).is_empty())
	check("skeleton_minion|Wayfarer" in _heard["Bram"]["kills"], "the host's kills count for Bram")
	check((_heard["Cora"]["kills"] as Array).is_empty(), "Cora, not in the party, gets no credit")

	print("== A third member, then leaving")
	_b.invite(_c.my_id)
	await until(func() -> bool: return _c.pending_invites.has(_b.my_id))
	check(_c.pending_invites.has(_b.my_id), "a member can invite too")
	_c.answer_invite(_b.my_id, true)
	var three := await until(func() -> bool: return Net.party_members().size() == 3 and _c.my_party() == 1)
	check(three, "Cora joins the host's party")
	_c.send_state(state_at(Vector3(0, 1, 0), "crypt"), true)
	await until(func() -> bool: return Net.roster[_c.my_id]["scene"] == "crypt")
	var cora_kills := (_heard["Cora"]["kills"] as Array).size()
	_b.report_kill("skeleton_minion")
	await wait(0.4)
	check((_heard["Cora"]["kills"] as Array).size() == cora_kills, "kill credit only goes to members in the same scene")
	await frames(3)
	check(hud.party_rows().size() == 3 and "Floor 1" in hud.party_rows()[2], "the frame shows where Cora is (%s)" % [hud.party_rows()])
	_b.leave_party()
	await until(func() -> bool: return Net.party_members().size() == 2)
	var left: Array[int] = [1, _c.my_id]
	check(Net.party_members() == left and _b.my_party() == 0, "Bram leaves the party")
	check(heard_system("Bram", "You left the party."), "and is told")
	hud.submit("/leave")
	await until(func() -> bool: return Net.my_party() == 0 and _c.my_party() == 0)
	check(Net.my_party() == 0 and _c.my_party() == 0, "the host leaves: a party of one disbands")
	check(heard_system("Cora", "disbanded"), "Cora is told it disbanded")
	await frames(3)
	check(hud.party_rows().is_empty(), "the party frame empties")

	print("== The Multiplayer panel")
	var pause := _floor.pause_menu
	pause.open()
	pause.multiplayer_button.pressed.emit()
	await frames(2)
	var panel := pause.multiplayer_panel
	check(panel.players.get_child_count() == 3, "it lists the 3 climbers")
	var row := panel.players.get_node_or_null("Player_%d" % _b.my_id)
	check(row != null and row.get_node_or_null("Invite") != null, "with an Invite button for Bram")
	check(panel.players.get_node("Player_1").get_node_or_null("Invite") == null, "but not for yourself")
	(row.get_node("Invite") as Button).pressed.emit()
	await until(func() -> bool: return _b.pending_invites.has(1))
	_b.answer_invite(1, false)
	await until(func() -> bool: return host_heard("Bram declined your invitation."))
	check(host_heard("Bram declined your invitation."), "Bram declines: the host is told")
	check(Net.my_party() == 0, "no party is formed")
	_c.invite(1)
	await until(func() -> bool: return Net.pending_invites.has(_c.my_id))
	await frames(2)
	var inv := panel.invites.get_node_or_null("Invite_%d" % _c.my_id)
	check(inv != null and inv.get_node_or_null("Accept") != null, "an invitation shows in the panel with Accept")
	await shot("n05_panel_invite")
	(inv.get_node("Accept") as Button).pressed.emit()
	var with_cora := await until(func() -> bool: return Net.my_party() == _c.my_id)
	check(with_cora, "Accept joins Cora's party")
	await frames(2)
	check(panel.leave_party_button.visible, "the panel offers Leave party")
	panel.leave_party_button.pressed.emit()
	await until(func() -> bool: return Net.my_party() == 0)
	check(Net.my_party() == 0, "and it works")
	panel.back_button.pressed.emit()
	pause.close()
	await frames(2)


# --- Leaving -------------------------------------------------------------------------------

func _leave_tests() -> void:
	print("== Leaving")
	var avatars := _floor.net_avatars
	_c.send_state(state_at(_p.global_position + Vector3(-3, 0, 2)), true)
	await until(func() -> bool: return avatars.avatars.has(_c.my_id))
	_c.leave()
	var gone := await until(func() -> bool: return Net.roster.size() == 2 and not avatars.avatars.has(_c.my_id))
	check(gone, "Cora quits: she leaves the roster and the world")
	check(host_heard("Cora left the game."), "the host's chat says so")
	await until(func() -> bool: return heard_system("Bram", "Cora left the game."))
	check(heard_system("Bram", "Cora left the game.") and _b.roster.size() == 2, "Bram hears it and drops her too")
	Net.leave()
	var closed := await until(func() -> bool: return _b.status == "offline")
	check(closed and heard_system("Bram", "The host closed the game."), "the host stops: Bram is told the game closed")
	check(avatars.avatars.is_empty(), "remote climbers are cleared")
	await until(func() -> bool: return not _floor.social_hud.status_label.visible)
	check(not _floor.social_hud.status_label.visible, "the HUD status hides")
	_b.queue_free()
	_c.queue_free()

	print("== Back to the title")
	Net.host_game(_port)
	var b2 := client("Bram2")
	b2.join("127.0.0.1", _port, {"name": "Bram", "level": 3, "appearance": START})
	await until(func() -> bool: return b2.status == "connected")
	check(b2.status == "connected", "a new game is hosted and joined")
	GameState.return_to_title()
	await until_loaded()
	check(not Net.is_online(), "returning to the title leaves the game")
	var told := await until(func() -> bool: return heard_system("Bram2", "The host closed the game."))
	check(told, "and the client is told")
	b2.queue_free()
