## Character and pack screen (I / Share). Pauses the game while open.
## Left: level, attributes with "+" buttons for unspent points, derived stats, gold and weight.
## Middle: the five equipment slots. Right: the 40-slot pack and a details panel that compares
## the selected item with what is equipped, with Equip / Use / Unequip and Drop buttons.
## Mouse: click selects, double-click or right-click equips / uses. Gamepad: moving the focus
## selects, Cross equips / uses, Triangle drops, Circle or Share closes.
## The layout is built in code; the scene only holds this script.
class_name CharacterMenu
extends CanvasLayer

signal opened
signal closed

const SLOT_LABELS := {"weapon": "Weapon", "offhand": "Off-hand", "head": "Head", "back": "Back", "trinket": "Trinket"}
const ATTRIBUTE_LABELS := {"strength": "Strength", "vitality": "Vitality", "endurance": "Endurance", "agility": "Agility"}
const GOOD := Color(0.5, 0.95, 0.55)
const BAD := Color(1.0, 0.5, 0.45)
const MUTED := Color(0.7, 0.72, 0.78)
const GOLD := Color(1, 0.82, 0.3)
const ACCENT := Color(1, 0.88, 0.62)
const SLOT_SIZE := Vector2(66, 66)
const COLUMNS := 8
## Seconds before an item the player dropped can be picked up again (they must also walk away).
const DROP_PICKUP_DELAY := 2.0

var floor_node: FloorBase
var sheet: CharacterSheet
## Selected pack slot (-1 = none) or equipment slot ("" = none). Only one is set at a time.
var selected_index := -1
var selected_slot := ""

var _root: Control
var _title: Label
var _attr_value := {}            # attribute -> Label
var _attr_button := {}           # attribute -> Button
var _points_label: Label
var _derived: GridContainer
var _equip_buttons := {}         # slot -> Button
var _equip_icons := {}           # slot -> ItemIcon
var _equip_names := {}           # slot -> Label
var _pack_buttons: Array[Button] = []
var _pack_icons: Array[ItemIcon] = []
var _pack_info: Label
var _d_name: Label
var _d_kind: Label
var _d_stats: RichTextLabel
var _d_desc: Label
var _d_primary: Button
var _d_drop: Button
var _message: Label
var _message_tween: Tween
var _last_input_mouse := true


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false


func bind(f: FloorBase) -> void:
	floor_node = f


func is_open() -> bool:
	return _root.visible


func open() -> void:
	if is_open():
		return
	sheet = GameState.character
	if not sheet.changed.is_connected(refresh):
		sheet.changed.connect(refresh)
	get_tree().paused = true
	_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	selected_slot = ""
	selected_index = -1
	refresh()
	_pack_buttons[0].grab_focus()
	_select_pack(0)
	opened.emit()


func close() -> void:
	if not is_open():
		return
	_root.visible = false
	if sheet and sheet.changed.is_connected(refresh):
		sheet.changed.disconnect(refresh)
	get_tree().paused = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		_last_input_mouse = true
	elif event is InputEventJoypadButton or event is InputEventKey:
		_last_input_mouse = false


func _unhandled_input(event: InputEvent) -> void:
	if SceneLoader.is_loading():
		return
	if not is_open():
		# The pause menu owns the tree while it is open.
		if event.is_action_pressed("character_menu") and not get_tree().paused:
			get_viewport().set_input_as_handled()
			open()
		return
	if event.is_action_pressed("character_menu") or event.is_action_pressed("pause") \
			or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
	elif event.is_action_pressed("item_drop"):
		get_viewport().set_input_as_handled()
		drop_selected()


# --- Actions -------------------------------------------------------------------------------

## Equip / use the selected pack item, or unequip the selected equipment slot.
## Returns "" on success or the reason it failed (also shown in the menu).
func primary_action() -> String:
	var err := ""
	if selected_slot != "":
		err = sheet.unequip(selected_slot)
		if err == "":
			_say("Unequipped.", GOOD)
	elif selected_index >= 0 and sheet.inventory[selected_index] != null:
		var inst: ItemInstance = sheet.inventory[selected_index]
		if inst.item.is_equipment():
			err = sheet.equip_from(selected_index)
			if err == "":
				_say("Equipped %s." % inst.display_name(), GOOD)
		elif inst.item.kind == ItemData.Kind.CONSUMABLE:
			err = _use_consumable(selected_index)
		else:
			err = "%s is a crafting material. Crafting opens in a later chapter of the climb." % inst.item.display_name
	else:
		err = "Nothing selected."
	if err != "":
		_say(err, BAD)
	refresh()
	return err


func _use_consumable(index: int) -> String:
	var player := floor_node.player if floor_node else null
	if player == null:
		return "You can't use that here."
	var err := player.drink_potion(index)
	if err == "":
		_say("You drink it. Warmth spreads through you.", GOOD)
	return err


## Drop the whole selected pack stack on the ground in front of the player.
func drop_selected() -> String:
	if selected_index < 0 or sheet.inventory[selected_index] == null:
		var err := "Select an item in your pack to drop." if selected_slot == "" else "Unequip it first."
		_say(err, BAD)
		return err
	if floor_node == null or floor_node.player == null:
		return "Nothing to drop onto."
	var inst: ItemInstance = sheet.inventory[selected_index]
	sheet.remove_at(selected_index, inst.count)
	var p := floor_node.player
	var drop := floor_node.spawn_drop(inst, 0, p.global_position + Vector3.UP * 0.8, DROP_PICKUP_DELAY)
	drop.wait_for_leave = true
	_say("Dropped %s." % inst.display_name(), MUTED)
	refresh()
	return ""


func spend(attribute: String) -> void:
	if sheet.spend_point(attribute):
		_say("%s increased." % ATTRIBUTE_LABELS[attribute], GOOD)


# --- Selection -----------------------------------------------------------------------------

func _select_pack(index: int) -> void:
	selected_index = index
	selected_slot = ""
	_update_selection()


func _select_slot(slot: String) -> void:
	selected_slot = slot
	selected_index = -1
	_update_selection()


func _on_pressed_pack(index: int) -> void:
	var again := selected_index == index
	_select_pack(index)
	if again and not _last_input_mouse:
		primary_action()


func _on_pressed_slot(slot: String) -> void:
	var again := selected_slot == slot
	_select_slot(slot)
	if again and not _last_input_mouse:
		primary_action()


func _on_slot_gui_input(event: InputEvent, select: Callable) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT:
		primary_action()
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		select.call()
		primary_action()


func _update_selection() -> void:
	for i in _pack_icons.size():
		_pack_icons[i].selected = i == selected_index
	for slot in _equip_icons:
		(_equip_icons[slot] as ItemIcon).selected = slot == selected_slot
	_show_details()


# --- Refresh -------------------------------------------------------------------------------

func refresh() -> void:
	if sheet == null:
		return
	_title.text = "%s   ·   Level %d   ·   %d / %d XP" % [sheet.character_name, sheet.level, sheet.xp, sheet.xp_to_next()]
	for a in CharacterSheet.ATTRIBUTES:
		var base: int = sheet.attributes[a]
		var total := sheet.attribute(a)
		var bonus := total - base
		(_attr_value[a] as Label).text = str(total) + ("  (%+d)" % bonus if bonus != 0 else "")
		(_attr_button[a] as Button).disabled = sheet.attribute_points <= 0
	_points_label.text = "Unspent points: %d" % sheet.attribute_points
	_points_label.add_theme_color_override("font_color", GOLD if sheet.attribute_points > 0 else MUTED)
	_fill_derived()
	for slot in CharacterSheet.SLOTS:
		var inst: ItemInstance = sheet.equipment[slot]
		(_equip_icons[slot] as ItemIcon).show_item(inst)
		var lbl: Label = _equip_names[slot]
		lbl.text = "%s\n%s" % [SLOT_LABELS[slot], inst.display_name() if inst else "(empty)"]
		lbl.add_theme_color_override("font_color", inst.colour() if inst else MUTED)
	for i in _pack_icons.size():
		var inst: ItemInstance = sheet.inventory[i]
		_pack_icons[i].show_item(inst)
		_pack_icons[i].dimmed = inst != null and inst.item.is_equipment() and sheet.level < inst.item.required_level
		_pack_buttons[i].tooltip_text = inst.display_name() if inst else ""
	var weight := sheet.carried_weight()
	_pack_info.text = "Pack %d / %d     Weight %.1f / %.0f%s     Gold %d" % [
			CharacterSheet.INVENTORY_SIZE - sheet.free_slots(), CharacterSheet.INVENTORY_SIZE,
			weight, sheet.carry_capacity(), "  OVERBURDENED" if sheet.is_overburdened() else "", sheet.gold]
	_pack_info.add_theme_color_override("font_color", BAD if sheet.is_overburdened() else ACCENT)
	_update_selection()


func _fill_derived() -> void:
	for c in _derived.get_children():
		_derived.remove_child(c)
		c.queue_free()
	var rows := [
		["Health", "%d" % sheet.max_health()],
		["Stamina", "%d" % sheet.max_stamina()],
		["Damage", "%.1f" % sheet.damage()],
		["Defense", "%d   (takes %d%% damage)" % [sheet.defense(), roundi(sheet.damage_taken_multiplier() * 100.0)]],
		["Attack speed", "%d%%" % roundi(sheet.attack_speed() * 100.0)],
		["Stamina regen", "%d%%" % roundi(sheet.stamina_regen_multiplier() * 100.0)],
		["Carry weight", "%.1f / %.0f" % [sheet.carried_weight(), sheet.carry_capacity()]],
		["Gold", str(sheet.gold)],
	]
	for r in rows:
		_derived.add_child(_label(r[0], 16, MUTED))
		_derived.add_child(_label(r[1], 16, Color(1, 1, 1)))


func _selected_item() -> ItemInstance:
	if selected_slot != "":
		return sheet.equipment[selected_slot]
	if selected_index >= 0:
		return sheet.inventory[selected_index]
	return null


func _show_details() -> void:
	if sheet == null:
		return
	var inst := _selected_item()
	_d_primary.visible = inst != null
	_d_drop.visible = inst != null and selected_index >= 0
	if inst == null:
		_d_name.text = "Empty" if selected_slot == "" else "%s slot" % SLOT_LABELS[selected_slot]
		_d_name.add_theme_color_override("font_color", MUTED)
		_d_kind.text = ""
		_d_stats.text = ""
		_d_desc.text = "Defeated foes drop gear, draughts and gold. Walk over them to pick them up."
		return
	var data := inst.item
	_d_name.text = inst.display_name() + ("  x%d" % inst.count if inst.count > 1 else "")
	_d_name.add_theme_color_override("font_color", inst.colour())
	if data.is_equipment():
		_d_kind.text = "%s  ·  %s" % [Rarity.name_of(inst.rarity), ItemData.slot_name(data.slot)]
	else:
		_d_kind.text = "Consumable" if data.kind == ItemData.Kind.CONSUMABLE else "Material"
	_d_stats.text = _stats_bbcode(inst)
	_d_desc.text = data.description
	if selected_slot != "":
		_d_primary.text = "Unequip"
		_d_primary.disabled = selected_slot == "weapon"
	elif data.is_equipment():
		_d_primary.text = "Equip"
		_d_primary.disabled = sheet.equip_error(selected_index) != ""
	elif data.kind == ItemData.Kind.CONSUMABLE:
		_d_primary.text = "Use"
		_d_primary.disabled = false
	else:
		_d_primary.text = "Use"
		_d_primary.disabled = true


## Stat lines of `inst`; for a pack item, each line also shows the change against what is equipped.
func _stats_bbcode(inst: ItemInstance) -> String:
	var data := inst.item
	var out := PackedStringArray()
	if data.is_equipment():
		var equipped: ItemInstance = null
		if selected_index >= 0:
			equipped = sheet.equipment[CharacterSheet.SLOT_FOR[data.slot]]
		for key in ItemData.STAT_KEYS:
			var v := inst.stat(key)
			var old := equipped.stat(key) if equipped else 0.0
			if v == 0.0 and old == 0.0:
				continue
			var line := "%s  %s" % [ItemData.STAT_LABELS[key], _num(v)]
			if selected_index >= 0 and not is_equal_approx(v, old):
				var diff := v - old
				line += "   [color=#%s](%s%s)[/color]" % [(GOOD if diff > 0 else BAD).to_html(false),
						"+" if diff > 0 else "", _num(diff)]
			out.append(line)
		if selected_index >= 0 and equipped:
			out.append("[color=#%s]Replaces %s[/color]" % [MUTED.to_html(false), equipped.display_name()])
		if data.weapon_kind == "2h_sword":
			out.append("[color=#%s]Two-handed: no shield while equipped[/color]" % MUTED.to_html(false))
		if data.required_level > 1:
			var c := GOOD if sheet.level >= data.required_level else BAD
			out.append("[color=#%s]Requires level %d[/color]" % [c.to_html(false), data.required_level])
		if selected_index >= 0:
			var err := sheet.equip_error(selected_index)
			if err != "" and data.required_level <= sheet.level:
				out.append("[color=#%s]%s[/color]" % [BAD.to_html(false), err])
	else:
		if data.heal_amount > 0.0:
			out.append("Restores %d health" % data.heal_amount)
		if data.stamina_restore > 0.0:
			out.append("Restores %d stamina" % data.stamina_restore)
	out.append("[color=#%s]Weight %.1f   ·   Value %d gold[/color]" % [MUTED.to_html(false), inst.total_weight(),
			data.value * inst.count])
	return "\n".join(out)


func _num(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v


func _say(text: String, colour: Color) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color", colour)
	_message.modulate.a = 1.0
	if _message_tween:
		_message_tween.kill()
	_message_tween = create_tween()
	_message_tween.tween_interval(3.0)
	_message_tween.tween_property(_message, "modulate:a", 0.0, 0.6)


# --- Layout --------------------------------------------------------------------------------

func _label(text: String, font_size := 16, colour := Color(1, 1, 1)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", colour)
	return l


func _header(text: String) -> Label:
	var l := _label(text, 20, ACCENT)
	l.theme_type_variation = &"HeaderSmall"
	return l


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.04, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -840.0
	panel.offset_top = -430.0
	panel.offset_right = 840.0
	panel.offset_bottom = 430.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_root.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	panel.add_child(margin)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 14)
	margin.add_child(outer)

	var top := HBoxContainer.new()
	outer.add_child(top)
	_title = _label("", 26, ACCENT)
	_title.theme_type_variation = &"HeaderMedium"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title)
	top.add_child(_label("Close: I / Esc  ·  Share / Circle", 15, MUTED))

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 28)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)
	body.add_child(_build_stats())
	body.add_child(VSeparator.new())
	body.add_child(_build_equipment())
	body.add_child(VSeparator.new())
	body.add_child(_build_pack())
	body.add_child(VSeparator.new())
	body.add_child(_build_details())

	_message = _label("", 17, MUTED)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(_message)
	_wire_focus()


func _build_stats() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(340, 0)
	col.add_theme_constant_override("separation", 8)
	col.add_child(_header("Attributes"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	col.add_child(grid)
	for a in CharacterSheet.ATTRIBUTES:
		var name_label := _label(ATTRIBUTE_LABELS[a], 18)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.tooltip_text = CharacterSheet.ATTRIBUTE_HELP[a]
		name_label.mouse_filter = Control.MOUSE_FILTER_PASS
		grid.add_child(name_label)
		var value := _label("", 18, Color(1, 1, 1))
		value.custom_minimum_size = Vector2(90, 0)
		grid.add_child(value)
		_attr_value[a] = value
		var plus := Button.new()
		plus.text = "+"
		plus.custom_minimum_size = Vector2(40, 34)
		plus.tooltip_text = CharacterSheet.ATTRIBUTE_HELP[a]
		plus.pressed.connect(spend.bind(a))
		grid.add_child(plus)
		_attr_button[a] = plus
	_points_label = _label("", 16, MUTED)
	col.add_child(_points_label)
	var help := _label("STR: damage, carry weight.  VIT: health.\nEND: stamina.  AGI: attack speed, stamina regen.", 13, MUTED)
	col.add_child(help)
	col.add_child(HSeparator.new())
	col.add_child(_header("Combat"))
	_derived = GridContainer.new()
	_derived.columns = 2
	_derived.add_theme_constant_override("h_separation", 18)
	_derived.add_theme_constant_override("v_separation", 4)
	col.add_child(_derived)
	return col


func _build_equipment() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(270, 0)
	col.add_theme_constant_override("separation", 10)
	col.add_child(_header("Equipment"))
	for slot in CharacterSheet.SLOTS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(270, SLOT_SIZE.y + 8)
		var row := HBoxContainer.new()
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.add_theme_constant_override("separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		var icon := ItemIcon.new()
		icon.custom_minimum_size = SLOT_SIZE
		icon.position = Vector2(4, 4)
		row.add_child(icon)
		var lbl := _label("", 15)
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(lbl)
		b.pressed.connect(_on_pressed_slot.bind(slot))
		b.focus_entered.connect(_select_slot.bind(slot))
		b.gui_input.connect(_on_slot_gui_input.bind(_select_slot.bind(slot)))
		col.add_child(b)
		_equip_buttons[slot] = b
		_equip_icons[slot] = icon
		_equip_names[slot] = lbl
	return col


func _build_pack() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.add_child(_header("Pack"))
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	col.add_child(grid)
	for i in CharacterSheet.INVENTORY_SIZE:
		var b := Button.new()
		b.custom_minimum_size = SLOT_SIZE
		b.flat = true
		var icon := ItemIcon.new()
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(icon)
		b.pressed.connect(_on_pressed_pack.bind(i))
		b.focus_entered.connect(_select_pack.bind(i))
		b.gui_input.connect(_on_slot_gui_input.bind(_select_pack.bind(i)))
		grid.add_child(b)
		_pack_buttons.append(b)
		_pack_icons.append(icon)
	_pack_info = _label("", 16, ACCENT)
	col.add_child(_pack_info)
	return col


func _build_details() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(380, 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	col.add_child(_header("Details"))
	_d_name = _label("", 22)
	_d_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_d_name)
	_d_kind = _label("", 15, MUTED)
	col.add_child(_d_kind)
	_d_stats = RichTextLabel.new()
	_d_stats.bbcode_enabled = true
	_d_stats.fit_content = true
	_d_stats.scroll_active = false
	_d_stats.add_theme_font_size_override("normal_font_size", 17)
	col.add_child(_d_stats)
	_d_desc = _label("", 15, Color(0.86, 0.84, 0.8))
	_d_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_d_desc.custom_minimum_size = Vector2(360, 0)
	col.add_child(_d_desc)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	col.add_child(buttons)
	_d_primary = Button.new()
	_d_primary.text = "Equip"
	_d_primary.custom_minimum_size = Vector2(150, 44)
	_d_primary.pressed.connect(func() -> void: primary_action())
	buttons.add_child(_d_primary)
	_d_drop = Button.new()
	_d_drop.text = "Drop (Del / X)"
	_d_drop.custom_minimum_size = Vector2(170, 44)
	_d_drop.pressed.connect(func() -> void: drop_selected())
	buttons.add_child(_d_drop)
	return col


## Gamepad focus: the equipment column leads right into the pack, the pack's left edge back to
## the equipment, the attribute buttons sit left of the equipment.
func _wire_focus() -> void:
	var slots := CharacterSheet.SLOTS
	for i in slots.size():
		var b: Button = _equip_buttons[slots[i]]
		var row := mini(i, CharacterSheet.INVENTORY_SIZE / COLUMNS - 1)
		b.focus_neighbor_right = b.get_path_to(_pack_buttons[row * COLUMNS])
		var attr: Button = _attr_button[CharacterSheet.ATTRIBUTES[mini(i, CharacterSheet.ATTRIBUTES.size() - 1)]]
		b.focus_neighbor_left = b.get_path_to(attr)
	for i in CharacterSheet.ATTRIBUTES.size():
		var attr: Button = _attr_button[CharacterSheet.ATTRIBUTES[i]]
		attr.focus_neighbor_right = attr.get_path_to(_equip_buttons[slots[i]])
	for row in CharacterSheet.INVENTORY_SIZE / COLUMNS:
		var first := _pack_buttons[row * COLUMNS]
		first.focus_neighbor_left = first.get_path_to(_equip_buttons[slots[mini(row, slots.size() - 1)]])
		var last := _pack_buttons[row * COLUMNS + COLUMNS - 1]
		last.focus_neighbor_right = last.get_path_to(_d_primary)
	_d_primary.focus_neighbor_left = _d_primary.get_path_to(_pack_buttons[COLUMNS - 1])
