## Multiplayer on the HUD (FloorBase adds it):
## - **Chat** (bottom left): the last lines fade after a while. Enter opens the box, Enter sends,
##   Esc cancels. Commands:
##     /p <text>        party chat            /invite <name>   invite to your party
##     /accept [name]   accept an invitation  /decline [name]  decline it
##     /leave           leave your party      /who             list the players
##     /help            these commands
## - **Party frame** (left): each member's name, level, health and where they are.
## - **Status** (top right, under the clock): hosting or connected, and how many players.
## The player can't move while typing.
class_name SocialHud
extends CanvasLayer

const MAX_LINES := 8
const LINE_LIFE := 12.0
const SAY_COLOUR := Color(0.93, 0.93, 0.9)
const PARTY_COLOUR := Color(0.55, 0.95, 0.75)
const SYSTEM_COLOUR := Color(0.95, 0.8, 0.45)
const HELP_TEXT := "Commands: /p <text> party chat · /invite <name> · /accept · /decline · /leave · /who"

var floor_node: FloorBase
var session: NetSession
## Every chat line shown, oldest first, as plain text ("Bram: hello", "[Party] Bram: hi", ...).
var lines: Array[String] = []
var status_label: Label
var party_box: VBoxContainer
var input: LineEdit

var _chat_list: VBoxContainer
var _chat_panel: PanelContainer
var _typing := false
var _ages: Array[float] = []


func _ready() -> void:
	layer = 11
	_build()


func bind(f: FloorBase, s: NetSession) -> void:
	floor_node = f
	session = s
	s.chat_received.connect(_on_chat)
	s.system_message.connect(_on_system)
	s.invited.connect(_on_invited)
	s.roster_changed.connect(refresh)
	s.party_changed.connect(refresh)
	s.status_changed.connect(_on_status_changed)
	s.peer_state.connect(_on_peer_state)
	refresh()


func is_typing() -> bool:
	return _typing


## Open the chat box for typing (Enter does this).
func open_chat() -> void:
	if _typing:
		return
	_typing = true
	input.visible = true
	input.text = ""
	input.grab_focus()
	if floor_node and floor_node.player:
		floor_node.player.input_enabled = false
	_update_fade()


func close_chat() -> void:
	if not _typing:
		return
	_typing = false
	input.release_focus()
	input.visible = false
	if floor_node and floor_node.player:
		floor_node.player.input_enabled = true
	_update_fade()


## Send a line typed in the box (a command or a message). Tests call it directly.
func submit(text: String) -> void:
	var t := text.strip_edges()
	if t == "":
		return
	if t.begins_with("/"):
		_command(t.substr(1))
		return
	if not session.is_online():
		local("You're not in a multiplayer game. Pause → Multiplayer to host or join.")
		return
	session.say(t, "say")


func _command(raw: String) -> void:
	var parts := raw.split(" ", false, 1)
	var cmd := parts[0].to_lower() if parts.size() > 0 else ""
	var arg := parts[1].strip_edges() if parts.size() > 1 else ""
	if cmd == "help" or cmd == "?":
		local(HELP_TEXT)
		return
	if not session.is_online():
		local("You're not in a multiplayer game. Pause → Multiplayer to host or join.")
		return
	match cmd:
		"p", "party":
			session.say(arg, "party")
		"s", "say":
			session.say(arg, "say")
		"invite":
			var id := session.find_player(arg)
			if id == 0 or id == session.my_id:
				local("There's no other climber called \"%s\" here. /who lists them." % arg)
			else:
				session.invite(id)
		"accept", "decline":
			var from := _invite_from(arg)
			if from == 0:
				local("You have no invitation%s." % ((" from " + arg) if arg != "" else ""))
			else:
				session.answer_invite(from, cmd == "accept")
		"leave":
			if session.my_party() == 0:
				local("You're not in a party.")
			else:
				session.leave_party()
		"who":
			local(who_text())
		_:
			local("Unknown command /%s. %s" % [cmd, HELP_TEXT])


func _invite_from(n: String) -> int:
	if session.pending_invites.is_empty():
		return 0
	if n == "":
		return session.pending_invites.keys().back()
	for id: int in session.pending_invites:
		if String(session.pending_invites[id]).to_lower() == n.to_lower():
			return id
	return 0


## "3 climbers: Ana (Lv 4, Floor 1), Bram (Lv 2, Floor 1)…"
func who_text() -> String:
	var parts: Array[String] = []
	for id: int in session.roster:
		var e: Dictionary = session.roster[id]
		var fl := int(e.get("floor", 0))
		parts.append("%s (Lv %d, %s)%s" % [e.get("name", "?"), int(e.get("level", 1)), "Floor %d" % fl if fl > 0 else "arriving",
				" (host)" if id == 1 else ""])
	return "%d climber%s: %s" % [parts.size(), "" if parts.size() == 1 else "s", ", ".join(parts)]


## A line only this player sees.
func local(text: String) -> void:
	_add_line(text, SYSTEM_COLOUR)


func _on_chat(_from_id: int, from_name: String, text: String, channel: String) -> void:
	if channel == "party":
		_add_line("[Party] %s: %s" % [from_name, text], PARTY_COLOUR)
	else:
		_add_line("%s: %s" % [from_name, text], SAY_COLOUR)


func _on_system(text: String) -> void:
	_add_line(text, SYSTEM_COLOUR)


func _on_invited(_from_id: int, from_name: String) -> void:
	_add_line("%s invites you to a party: /accept or /decline (or Pause → Multiplayer)." % from_name, PARTY_COLOUR)
	EventBus.notice.emit("%s invites you to a party." % from_name, "warning")


func _on_status_changed(_s: String) -> void:
	refresh()


func _on_peer_state(id: int, _state: Dictionary) -> void:
	# Keep party health bars fresh without rebuilding the whole frame every packet.
	var row := party_box.get_node_or_null("Member_%d" % id)
	if row:
		var bar := row.get_node("Hp") as ProgressBar
		bar.value = float(session.states[id].get("hp", 1.0)) * 100.0


func _add_line(text: String, colour: Color) -> void:
	lines.append(text)
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(470, 0)
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	_chat_list.add_child(l)
	_ages.append(0.0)
	while _chat_list.get_child_count() > MAX_LINES:
		var old := _chat_list.get_child(0)
		_chat_list.remove_child(old)
		old.queue_free()
		_ages.pop_front()
	_update_fade()


func _process(delta: float) -> void:
	for i in _ages.size():
		_ages[i] += delta
	_update_fade()
	# Follow the main HUD (hidden in cutscenes and on the death screen), unless typing.
	var hud_on := floor_node == null or floor_node.hud == null or floor_node.hud.visible
	_chat_panel.visible = _typing or hud_on
	party_box.visible = hud_on and party_box.get_child_count() > 0
	status_label.visible = hud_on and session != null and session.is_online()
	if party_box.visible and session and floor_node and floor_node.player:
		var mine := party_box.get_node_or_null("Member_%d" % session.my_id)
		if mine:
			(mine.get_node("Hp") as ProgressBar).value = floor_node.player.health.ratio() * 100.0


func _update_fade() -> void:
	for i in _chat_list.get_child_count():
		var l := _chat_list.get_child(i) as Label
		var age: float = _ages[i] if i < _ages.size() else 0.0
		l.modulate.a = 1.0 if _typing else clampf((LINE_LIFE - age) / 2.0, 0.0, 1.0)
	_chat_panel.self_modulate.a = 1.0 if _typing else 0.0


func _unhandled_input(event: InputEvent) -> void:
	if _typing or not event.is_action_pressed("chat"):
		return
	if floor_node and StoryDirector.is_blocked(floor_node):
		return
	get_viewport().set_input_as_handled()
	open_chat()


func _input(event: InputEvent) -> void:
	# Esc while typing cancels the line instead of opening the pause menu.
	if _typing and event is InputEventKey and event.is_pressed() and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close_chat()


func _on_submitted(text: String) -> void:
	close_chat()
	submit(text)


## Rebuild the party frame and the status line from the session.
func refresh() -> void:
	if session == null:
		return
	if session.is_online():
		var n := session.roster.size()
		status_label.text = "%s  ·  %d climber%s" % ["Hosting" if session.is_host() else "Online", n, "" if n == 1 else "s"]
	for c in party_box.get_children():
		party_box.remove_child(c)
		c.queue_free()
	var members := session.party_members()
	if members.is_empty():
		return
	var title := Label.new()
	title.text = "PARTY"
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", PARTY_COLOUR)
	party_box.add_child(title)
	for id in members:
		party_box.add_child(_member_row(id))


## Plain text of the party frame, one line per member (tests read it).
func party_rows() -> Array[String]:
	var out: Array[String] = []
	for c in party_box.get_children():
		if c.name.begins_with("Member_"):
			out.append((c.get_node("Name") as Label).text)
	return out


func _member_row(id: int) -> Control:
	var e: Dictionary = session.roster.get(id, {})
	var row := VBoxContainer.new()
	row.name = "Member_%d" % id
	row.add_theme_constant_override("separation", 2)
	var l := Label.new()
	l.name = "Name"
	var where := "Floor %d" % int(e.get("floor", 0)) if int(e.get("floor", 0)) > 0 else "arriving"
	if floor_node and String(e.get("scene", "")) == floor_node.scene_key():
		where = "here"
	l.text = "%s%s  Lv %d  ·  %s" % ["★ " if id == session.my_party() else "", e.get("name", "?"),
			int(e.get("level", 1)), "you" if id == session.my_id else where]
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.name = "Hp"
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(180, 7)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.75, 0.2, 0.2)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)
	var hp := 1.0
	if id == session.my_id and floor_node and floor_node.player:
		hp = floor_node.player.health.ratio()
	elif session.states.has(id):
		hp = float(session.states[id].get("hp", 1.0))
	bar.value = hp * 100.0
	row.add_child(bar)
	return row


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	# Chat, bottom left.
	_chat_panel = PanelContainer.new()
	_chat_panel.anchor_top = 1.0
	_chat_panel.anchor_bottom = 1.0
	_chat_panel.offset_left = 20
	_chat_panel.offset_right = 520
	_chat_panel.offset_top = -330
	_chat_panel.offset_bottom = -40
	_chat_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_chat_panel)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_END
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_panel.add_child(box)
	_chat_list = VBoxContainer.new()
	_chat_list.alignment = BoxContainer.ALIGNMENT_END
	_chat_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_list.add_theme_constant_override("separation", 2)
	box.add_child(_chat_list)
	input = LineEdit.new()
	input.placeholder_text = "Say something (Enter to send, Esc to cancel, /help)"
	input.max_length = NetSession.CHAT_MAX
	input.visible = false
	input.text_submitted.connect(_on_submitted)
	box.add_child(input)
	# Party frame, left middle (under the quest tracker).
	party_box = VBoxContainer.new()
	party_box.anchor_top = 0.44
	party_box.offset_left = 30
	party_box.offset_top = 0
	party_box.add_theme_constant_override("separation", 6)
	party_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(party_box)
	# Status, top right under the clock and the Saved mark.
	status_label = Label.new()
	status_label.anchor_left = 1.0
	status_label.anchor_right = 1.0
	status_label.offset_left = -320
	status_label.offset_right = -20
	status_label.offset_top = 76
	status_label.offset_bottom = 100
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.add_theme_font_size_override("font_size", 15)
	status_label.add_theme_color_override("font_color", PARTY_COLOUR)
	status_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	status_label.add_theme_constant_override("outline_size", 5)
	status_label.visible = false
	root.add_child(status_label)
