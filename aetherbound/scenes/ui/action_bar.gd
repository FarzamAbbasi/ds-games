## Skill bar at the bottom centre of the HUD: the player's four skills (with cooldown sweeps and
## a veil on skills that are still locked) and the healing-draught slot with how many are left.
## Builds its slots in code from Player.skills, so new skills need no HUD changes.
class_name ActionBar
extends HBoxContainer

const KEYS := ["1", "2", "3", "4"]
const SLOT_SIZE := Vector2(58, 58)

var player: Player
var _skill_icons: Array[ItemIcon] = []
var _potion: ItemIcon


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)


func bind(p: Player) -> void:
	player = p
	for c in get_children():
		c.queue_free()
	_skill_icons.clear()
	for i in mini(player.skills.size(), KEYS.size()):
		var skill := player.skills[i]
		var icon := ItemIcon.new()
		icon.custom_minimum_size = SLOT_SIZE
		icon.glyph = skill.icon
		icon.colour = skill.icon_colour
		icon.key_hint = KEYS[i]
		add_child(icon)
		_skill_icons.append(icon)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(10, 0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(gap)
	_potion = ItemIcon.new()
	_potion.custom_minimum_size = SLOT_SIZE
	_potion.glyph = "potion"
	_potion.colour = Color(0.85, 0.2, 0.25)
	_potion.key_hint = "R"
	_potion.show_zero = true
	add_child(_potion)
	refresh()


func _process(_delta: float) -> void:
	if player and is_instance_valid(player):
		refresh()


func refresh() -> void:
	var sheet := player.sheet
	for i in _skill_icons.size():
		var skill := player.skills[i]
		var icon := _skill_icons[i]
		icon.locked = sheet.level < skill.unlock_level
		icon.locked_text = "Lv %d" % skill.unlock_level
		var left := player.skill_cooldowns[i]
		icon.cooldown = clampf(left / skill.cooldown, 0.0, 1.0) if skill.cooldown > 0.0 and not icon.locked else 0.0
		icon.cooldown_text = str(ceili(left)) if left > 0.0 else ""
		icon.dimmed = not icon.locked and skill.stamina_cost > 0.0 and player.stamina.current < 1.0
		icon.tooltip_text = "%s\n%s" % [skill.display_name, skill.description]
	var best := sheet.best_potion_index()
	var total := sheet.count_of("healing_draught") + sheet.count_of("greater_healing_draught")
	_potion.count = total
	_potion.dimmed = total == 0
	if best >= 0:
		_potion.colour = (sheet.inventory[best] as ItemInstance).item.icon_colour
