## Pause menu → Multiplayer. Host a game or join one by address, see who is playing, invite them
## to your party, answer invitations and leave the party. Built in code; PauseMenu adds it.
## It refreshes itself from the session's signals while open.
class_name MultiplayerPanel
extends PanelContainer

signal closed

var session: NetSession
var status_label: Label
var address_edit: LineEdit
var port_edit: LineEdit
var host_button: Button
var join_button: Button
var leave_button: Button
var leave_party_button: Button
var back_button: Button
var players: VBoxContainer
var invites: VBoxContainer


func _ready() -> void:
	_build()
	visible = false


func bind(s: NetSession) -> void:
	session = s
	s.status_changed.connect(_on_changed)
	s.roster_changed.connect(refresh)
	s.party_changed.connect(refresh)
	s.invited.connect(_on_invited)
	s.system_message.connect(_on_system)


func open() -> void:
	visible = true
	if session is NetSession and session.has_method("local_info"):
		address_edit.text = String(session.get("last_address"))
		port_edit.text = str(session.get("port"))
	refresh()
	(join_button if not session.is_online() else back_button).grab_focus()


func close() -> void:
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		get_viewport().set_input_as_handled()
		close()


func _port() -> int:
	var p := int(port_edit.text) if port_edit.text.is_valid_int() else NetSession.DEFAULT_PORT
	return clampi(p, 1024, 65535)


func _on_host() -> void:
	if session.has_method("host_game"):
		session.call("host_game", _port())
	else:
		session.host(_port(), {"name": GameState.character_name, "level": GameState.character.level,
				"appearance": GameState.character.appearance()})
	refresh()


func _on_join() -> void:
	var address := address_edit.text.strip_edges()
	if address == "":
		status_label.text = "Type the host's address first (for example 192.168.1.20)."
		return
	if session.has_method("join_game"):
		session.call("join_game", address, _port())
	else:
		session.join(address, _port(), {"name": GameState.character_name, "level": GameState.character.level,
				"appearance": GameState.character.appearance()})
	refresh()


func _on_changed(_s: String) -> void:
	refresh()


func _on_system(text: String) -> void:
	if visible:
		status_label.text = text


func _on_invited(_id: int, _n: String) -> void:
	refresh()


## Rebuild everything from the session.
func refresh() -> void:
	if session == null or not is_inside_tree():
		return
	var online := session.is_online()
	match session.status:
		"hosting":
			status_label.text = "Hosting on port %d  ·  %d climber%s" % [_port(), session.roster.size(), "" if session.roster.size() == 1 else "s"]
		"connected":
			status_label.text = "Connected  ·  %d climber%s" % [session.roster.size(), "" if session.roster.size() == 1 else "s"]
		"connecting":
			status_label.text = "Connecting…"
		_:
			status_label.text = "Not connected. Host a game, or join one by address."
	host_button.disabled = session.status != "offline"
	join_button.disabled = session.status != "offline"
	address_edit.editable = session.status == "offline"
	port_edit.editable = session.status == "offline"
	leave_button.disabled = session.status == "offline"
	leave_button.text = "Stop hosting" if session.is_host() else "Leave game"
	leave_party_button.visible = online and session.my_party() != 0
	for c in players.get_children():
		players.remove_child(c)
		c.queue_free()
	for c in invites.get_children():
		invites.remove_child(c)
		c.queue_free()
	if not online:
		return
	var mine := session.party_members()
	for id: int in session.roster:
		var e: Dictionary = session.roster[id]
		var row := HBoxContainer.new()
		row.name = "Player_%d" % id
		var l := Label.new()
		var fl := int(e.get("floor", 0))
		l.text = "%s  ·  Lv %d  ·  %s%s%s" % [e.get("name", "?"), int(e.get("level", 1)), "Floor %d" % fl if fl > 0 else "arriving",
				"  (you)" if id == session.my_id else "", "  (party)" if mine.has(id) and id != session.my_id else ""]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		if id != session.my_id and int(e.get("party", 0)) == 0 and mine.size() < NetSession.MAX_PARTY:
			var b := Button.new()
			b.name = "Invite"
			b.text = "Invite"
			b.pressed.connect(session.invite.bind(id))
			row.add_child(b)
		players.add_child(row)
	for from: int in session.pending_invites:
		var row := HBoxContainer.new()
		row.name = "Invite_%d" % from
		var l := Label.new()
		l.text = "%s invites you to a party." % session.pending_invites[from]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var yes := Button.new()
		yes.name = "Accept"
		yes.text = "Accept"
		yes.pressed.connect(_answer.bind(from, true))
		row.add_child(yes)
		var no := Button.new()
		no.name = "Decline"
		no.text = "Decline"
		no.pressed.connect(_answer.bind(from, false))
		row.add_child(no)
		invites.add_child(row)


func _answer(from: int, accept: bool) -> void:
	session.answer_invite(from, accept)
	refresh()


func _build() -> void:
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -330
	offset_right = 330
	offset_top = -20
	offset_bottom = 20
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "MULTIPLAYER"
	title.theme_type_variation = &"HeaderMedium"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size = Vector2(600, 0)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_color_override("font_color", Color(0.75, 0.9, 1.0))
	box.add_child(status_label)
	var addr := HBoxContainer.new()
	addr.add_theme_constant_override("separation", 8)
	box.add_child(addr)
	var al := Label.new()
	al.text = "Address"
	addr.add_child(al)
	address_edit = LineEdit.new()
	address_edit.text = "127.0.0.1"
	address_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	addr.add_child(address_edit)
	var pl := Label.new()
	pl.text = "Port"
	addr.add_child(pl)
	port_edit = LineEdit.new()
	port_edit.text = str(NetSession.DEFAULT_PORT)
	port_edit.custom_minimum_size = Vector2(90, 0)
	addr.add_child(port_edit)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(buttons)
	host_button = _button(buttons, "HostButton", "Host a game", _on_host)
	join_button = _button(buttons, "JoinButton", "Join", _on_join)
	leave_button = _button(buttons, "LeaveButton", "Leave game", func() -> void:
		session.leave()
		refresh())
	var hint := Label.new()
	hint.text = "Climbers on your network join the host's address. Over the internet the host must forward the UDP port (%d by default). Each climber keeps their own save; enemies are not shared." % NetSession.DEFAULT_PORT
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(600, 0)
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.7, 0.72, 0.78))
	box.add_child(hint)
	players = VBoxContainer.new()
	players.add_theme_constant_override("separation", 4)
	box.add_child(players)
	invites = VBoxContainer.new()
	invites.add_theme_constant_override("separation", 4)
	box.add_child(invites)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override("separation", 8)
	box.add_child(bottom)
	leave_party_button = _button(bottom, "LeavePartyButton", "Leave party", func() -> void:
		session.leave_party())
	back_button = _button(bottom, "BackButton", "Back", close)


func _button(parent: Control, id: String, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = text
	b.custom_minimum_size = Vector2(150, 40)
	b.pressed.connect(action)
	parent.add_child(b)
	return b
