## Merchant screen, opened from a conversation ("shop" action). Pauses the game.
## Left: the merchant's goods. Right: the player's pack. Selecting shows the price and stats;
## Buy / Sell (or double-click, right-click, Cross on the selected slot) trades one item.
## Esc / Circle / I closes. Layout built in code; icons come from ItemIcon.
class_name ShopMenu
extends CanvasLayer

signal closed

const GOOD := Color(0.5, 0.95, 0.55)
const BAD := Color(1.0, 0.5, 0.45)
const MUTED := Color(0.7, 0.72, 0.78)
const GOLD := Color(1, 0.82, 0.3)
const ACCENT := Color(1, 0.88, 0.62)
const SLOT := Vector2(64, 64)
const STOCK_COLUMNS := 5
const PACK_COLUMNS := 8

var merchant: MerchantData
var floor_node: FloorBase
var sheet: CharacterSheet
## Selected stock index (-1 = none) or pack slot (-1 = none); only one is set.
var selected_stock := -1
var selected_pack := -1

var _root: Control
var _title: Label
var _gold: Label
var _stock_grid: GridContainer
var _stock_buttons: Array[Button] = []
var _stock_icons: Array[ItemIcon] = []
var _pack_buttons: Array[Button] = []
var _pack_icons: Array[ItemIcon] = []
var _d_name: Label
var _d_info: RichTextLabel
var _action: Button
var _message: Label
var _message_tween: Tween
var _last_input_mouse := true


func _ready() -> void:
	layer = 41
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false


func bind(f: FloorBase) -> void:
	floor_node = f


func is_open() -> bool:
	return _root.visible


func open(m: MerchantData) -> void:
	merchant = m
	sheet = GameState.character
	if not sheet.changed.is_connected(refresh):
		sheet.changed.connect(refresh)
	_build_stock()
	get_tree().paused = true
	_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_player_input(false)
	selected_pack = -1
	selected_stock = 0 if not merchant.stock.is_empty() else -1
	refresh()
	if not _stock_buttons.is_empty():
		_stock_buttons[0].grab_focus()


func close() -> void:
	if not is_open():
		return
	_root.visible = false
	if sheet and sheet.changed.is_connected(refresh):
		sheet.changed.disconnect(refresh)
	get_tree().paused = false
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_tree().create_timer(0.15).timeout.connect(_set_player_input.bind(true))
	closed.emit()


func _set_player_input(on: bool) -> void:
	if floor_node and floor_node.player:
		floor_node.player.input_enabled = on


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		_last_input_mouse = true
	elif event is InputEventJoypadButton or event is InputEventKey:
		_last_input_mouse = false


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel") \
			or event.is_action_pressed("character_menu"):
		get_viewport().set_input_as_handled()
		close()


# --- Trading -------------------------------------------------------------------------------

## Buy one of stock item `index`. Returns "" or the reason it failed.
func buy(index: int) -> String:
	if index < 0 or index >= merchant.stock.size():
		return _fail("Pick something to buy.")
	var data := merchant.stock[index]
	var price := merchant.buy_price(data)
	if sheet.gold < price:
		return _fail("Not enough gold (%d needed)." % price)
	var inst := ItemInstance.create(data, 1)
	if not sheet.can_add(inst):
		return _fail("Your pack is full.")
	sheet.gold -= price
	sheet.add_item(inst)
	_say("Bought %s for %d gold." % [data.display_name, price], GOOD)
	refresh()
	return ""


## Sell one item from pack slot `index` (one of a stack). Returns "" or the reason.
func sell(index: int) -> String:
	var inst: ItemInstance = sheet.inventory[index] if index >= 0 and index < sheet.inventory.size() else null
	if inst == null:
		return _fail("Pick something from your pack to sell.")
	if not merchant.will_buy(inst):
		return _fail("%s doesn't trade in that." % merchant.display_name)
	var price := merchant.sell_price(inst)
	var sold := sheet.remove_at(index, 1)
	sheet.gold += price
	sheet.changed.emit()
	_say("Sold %s for %d gold." % [sold.display_name(), price], GOLD)
	if sheet.inventory[index] == null:
		selected_pack = -1
	refresh()
	return ""


func act() -> String:
	if selected_stock >= 0:
		return buy(selected_stock)
	return sell(selected_pack)


func _fail(text: String) -> String:
	_say(text, BAD)
	return text


func _say(text: String, colour: Color) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color", colour)
	_message.modulate.a = 1.0
	if _message_tween:
		_message_tween.kill()
	_message_tween = create_tween()
	_message_tween.tween_interval(2.5)
	_message_tween.tween_property(_message, "modulate:a", 0.0, 0.6)


# --- Selection and refresh -----------------------------------------------------------------

func _select_stock(i: int) -> void:
	selected_stock = i
	selected_pack = -1
	_show_details()


func _select_pack(i: int) -> void:
	selected_pack = i
	selected_stock = -1
	_show_details()


func _pressed(select: Callable, already: bool) -> void:
	select.call()
	if already and not _last_input_mouse:
		act()


func _on_gui_input(event: InputEvent, select: Callable) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if (mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT) or mb.button_index == MOUSE_BUTTON_RIGHT:
		select.call()
		act()


func refresh() -> void:
	if sheet == null or merchant == null:
		return
	_title.text = merchant.display_name
	_gold.text = "Gold  %d" % sheet.gold
	for i in _stock_icons.size():
		var data := merchant.stock[i]
		_stock_icons[i].show_item(ItemInstance.create(data, 1))
		_stock_icons[i].dimmed = sheet.gold < merchant.buy_price(data)
		_stock_icons[i].selected = i == selected_stock
	for i in _pack_icons.size():
		var inst: ItemInstance = sheet.inventory[i]
		_pack_icons[i].show_item(inst)
		_pack_icons[i].dimmed = inst != null and not merchant.will_buy(inst)
		_pack_icons[i].selected = i == selected_pack
	_show_details()


func _show_details() -> void:
	for i in _stock_icons.size():
		_stock_icons[i].selected = i == selected_stock
	for i in _pack_icons.size():
		_pack_icons[i].selected = i == selected_pack
	var inst: ItemInstance = null
	var price_line := ""
	if selected_stock >= 0:
		var data := merchant.stock[selected_stock]
		inst = ItemInstance.create(data, 1)
		var price := merchant.buy_price(data)
		price_line = "[color=#%s]Price: %d gold[/color]" % [(GOLD if sheet.gold >= price else BAD).to_html(false), price]
		_action.text = "Buy"
	elif selected_pack >= 0:
		inst = sheet.inventory[selected_pack]
		if inst:
			price_line = ("[color=#%s]Sells for %d gold each[/color]" % [GOLD.to_html(false), merchant.sell_price(inst)]) \
					if merchant.will_buy(inst) else "[color=#%s]Not bought here[/color]" % BAD.to_html(false)
		_action.text = "Sell one"
	_action.visible = inst != null
	if inst == null:
		_d_name.text = "Select an item"
		_d_name.add_theme_color_override("font_color", MUTED)
		_d_info.text = ""
		return
	_d_name.text = inst.display_name() + ("  x%d" % inst.count if inst.count > 1 else "")
	_d_name.add_theme_color_override("font_color", inst.colour())
	var lines := PackedStringArray([price_line])
	if inst.item.is_equipment():
		lines.append("%s  ·  %s" % [Rarity.name_of(inst.rarity), ItemData.slot_name(inst.item.slot)])
		for l in inst.stat_lines():
			lines.append("%s  %s" % [ItemData.STAT_LABELS[l[0]], _num(l[1])])
		if inst.item.required_level > 1:
			lines.append("[color=#%s]Requires level %d[/color]" % [(GOOD if sheet.level >= inst.item.required_level else BAD).to_html(false),
					inst.item.required_level])
	elif inst.item.heal_amount > 0.0:
		lines.append("Restores %d health" % inst.item.heal_amount)
	lines.append("[color=#%s]%s[/color]" % [MUTED.to_html(false), inst.item.description])
	_d_info.text = "\n".join(lines)


func _num(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v


# --- Layout --------------------------------------------------------------------------------

func _label(text: String, font_size := 16, colour := Color(1, 1, 1)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", colour)
	return l


func _slot_button(select: Callable, already: Callable) -> Array:
	var b := Button.new()
	b.custom_minimum_size = SLOT
	b.flat = true
	var icon := ItemIcon.new()
	icon.set_anchors_preset(Control.PRESET_FULL_RECT)
	b.add_child(icon)
	b.pressed.connect(func() -> void: _pressed(select, already.call()))
	b.focus_entered.connect(select)
	b.gui_input.connect(_on_gui_input.bind(select))
	return [b, icon]


func _build_stock() -> void:
	for b in _stock_buttons:
		b.queue_free()
	_stock_buttons.clear()
	_stock_icons.clear()
	for i in merchant.stock.size():
		var pair := _slot_button(_select_stock.bind(i), func() -> bool: return selected_stock == i)
		_stock_grid.add_child(pair[0])
		_stock_buttons.append(pair[0])
		_stock_icons.append(pair[1])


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
	panel.offset_left = -760.0
	panel.offset_right = 760.0
	panel.offset_top = -400.0
	panel.offset_bottom = 400.0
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
	_title = _label("", 28, ACCENT)
	_title.theme_type_variation = &"HeaderMedium"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title)
	_gold = _label("", 22, GOLD)
	top.add_child(_gold)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 28)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)

	var left := VBoxContainer.new()
	left.add_child(_label("For sale", 20, ACCENT))
	_stock_grid = GridContainer.new()
	_stock_grid.columns = STOCK_COLUMNS
	_stock_grid.add_theme_constant_override("h_separation", 6)
	_stock_grid.add_theme_constant_override("v_separation", 6)
	left.add_child(_stock_grid)
	body.add_child(left)
	body.add_child(VSeparator.new())

	var mid := VBoxContainer.new()
	mid.add_child(_label("Your pack", 20, ACCENT))
	var pack := GridContainer.new()
	pack.columns = PACK_COLUMNS
	pack.add_theme_constant_override("h_separation", 6)
	pack.add_theme_constant_override("v_separation", 6)
	mid.add_child(pack)
	for i in CharacterSheet.INVENTORY_SIZE:
		var pair := _slot_button(_select_pack.bind(i), func() -> bool: return selected_pack == i)
		pack.add_child(pair[0])
		_pack_buttons.append(pair[0])
		_pack_icons.append(pair[1])
	body.add_child(mid)
	body.add_child(VSeparator.new())

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(360, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	_d_name = _label("", 22)
	_d_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_d_name)
	_d_info = RichTextLabel.new()
	_d_info.bbcode_enabled = true
	_d_info.fit_content = true
	_d_info.scroll_active = false
	_d_info.add_theme_font_size_override("normal_font_size", 17)
	right.add_child(_d_info)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	_action = Button.new()
	_action.custom_minimum_size = Vector2(180, 46)
	_action.pressed.connect(func() -> void: act())
	right.add_child(_action)
	body.add_child(right)

	var bottom := HBoxContainer.new()
	outer.add_child(bottom)
	_message = _label("", 17, MUTED)
	_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_message)
	var close_b := Button.new()
	close_b.text = "Leave (%s)" % InputHints.label("ui_cancel")
	close_b.name = "LeaveButton"
	InputHints.device_changed.connect(_on_device_changed)
	close_b.pressed.connect(close)
	bottom.add_child(close_b)


func _on_device_changed(_d: String) -> void:
	var b := find_child("LeaveButton", true, false) as Button
	if b:
		b.text = "Leave (%s)" % InputHints.label("ui_cancel")
