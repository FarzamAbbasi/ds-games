## Everything about the player character that persists: level, XP, attributes, gold, inventory
## and equipment, plus the stats derived from them. Plain data (no nodes), so Milestone 7 can save
## it with to_dict() / from_dict(). The Player node reads its numbers from here.
class_name CharacterSheet
extends RefCounted

## Something changed (stats, XP, gold, inventory or equipment). UI refreshes on this.
signal changed
signal leveled_up(new_level: int)
signal xp_gained(amount: int)
## Equipment changed: the knight model must update what it shows.
signal equipment_changed

const ATTRIBUTES := ["strength", "vitality", "endurance", "agility"]
const ATTRIBUTE_HELP := {
	"strength": "+4% weapon damage and +3 carry weight per point",
	"vitality": "+8 max health per point",
	"endurance": "+5 max stamina per point",
	"agility": "+1.5% attack speed and +4% stamina regeneration per point",
}
const SLOTS := ["weapon", "offhand", "head", "back", "trinket"]
const SLOT_FOR := {
	ItemData.Slot.WEAPON: "weapon", ItemData.Slot.OFFHAND: "offhand", ItemData.Slot.HEAD: "head",
	ItemData.Slot.BACK: "back", ItemData.Slot.TRINKET: "trinket",
}
const INVENTORY_SIZE := 40
const START_ATTRIBUTE := 5
const POINTS_PER_LEVEL := 3
const MAX_LEVEL := 100
## Starting gear for the shield chosen at character creation.
const START_SHIELDS := {"round": "pinewood_buckler", "badge": "crested_kite", "rectangle": "tower_pavise", "spike": "thornback_shield"}

var character_name := "Wanderer"
var level := 1
var xp := 0
var attribute_points := 0
var attributes := {"strength": START_ATTRIBUTE, "vitality": START_ATTRIBUTE, "endurance": START_ATTRIBUTE, "agility": START_ATTRIBUTE}
var gold := 0
## INVENTORY_SIZE entries; null = empty slot.
var inventory: Array = []
## slot name -> ItemInstance or null
var equipment := {}


func _init() -> void:
	inventory.resize(INVENTORY_SIZE)
	for s in SLOTS:
		equipment[s] = null


## A fresh level-1 character with starting gear matching the creation choices.
static func new_character(char_name: String, appearance: Dictionary) -> CharacterSheet:
	var sheet := CharacterSheet.new()
	sheet.character_name = char_name
	var two_handed: bool = appearance.get("weapon", "1h_sword") == "2h_sword"
	sheet._equip_new("weapon", "climbers_greatsword" if two_handed else "travelers_sword")
	var shield: String = appearance.get("shield", "round")
	if not two_handed and START_SHIELDS.has(shield):
		sheet._equip_new("offhand", START_SHIELDS[shield])
	if appearance.get("helmet", true):
		sheet._equip_new("head", "knights_sallet")
	if appearance.get("cape", true):
		sheet._equip_new("back", "wayfarers_cloak")
	var potion := ItemDB.get_item("healing_draught")
	if potion:
		sheet.add_item(ItemInstance.create(potion, 3))
	return sheet


func _equip_new(slot: String, item_id: String) -> void:
	var data := ItemDB.get_item(item_id)
	if data:
		equipment[slot] = ItemInstance.create(data)


# --- Experience ----------------------------------------------------------------------------

static func xp_for_level(lvl: int) -> int:
	return int(round(60.0 * pow(float(lvl), 1.5)))


func xp_to_next() -> int:
	return xp_for_level(level)


## Adds XP and handles level-ups. Returns the number of levels gained.
func add_xp(amount: int) -> int:
	if amount <= 0 or level >= MAX_LEVEL:
		return 0
	xp += amount
	xp_gained.emit(amount)
	var gained := 0
	while level < MAX_LEVEL and xp >= xp_to_next():
		xp -= xp_to_next()
		level += 1
		attribute_points += POINTS_PER_LEVEL
		gained += 1
		leveled_up.emit(level)
	if level >= MAX_LEVEL:
		xp = 0
	changed.emit()
	return gained


## Defeat penalty: lose a fraction of the progress toward the next level (never a level).
func lose_xp_fraction(fraction: float) -> int:
	var lost := int(floor(xp * clampf(fraction, 0.0, 1.0)))
	xp -= lost
	if lost > 0:
		changed.emit()
	return lost


## XP for defeating an enemy of `enemy_level`: reduced for much weaker enemies.
func xp_for_kill(base: int, enemy_level: int) -> int:
	var scale := clampf(1.0 + 0.1 * (enemy_level - level), 0.1, 1.5)
	return maxi(1, int(round(base * scale)))


# --- Attributes and derived stats ----------------------------------------------------------

func spend_point(attribute: String) -> bool:
	if attribute_points <= 0 or not attributes.has(attribute):
		return false
	attributes[attribute] += 1
	attribute_points -= 1
	changed.emit()
	return true


## Sum of `key` over all equipped items.
func gear_stat(key: String) -> float:
	var total := 0.0
	for s in SLOTS:
		var inst: ItemInstance = equipment[s]
		if inst:
			total += inst.stat(key)
	return total


## Attribute including bonuses from gear.
func attribute(name: String) -> int:
	return int(attributes.get(name, 0)) + int(gear_stat(name))


func max_health() -> float:
	return 60.0 + 8.0 * attribute("vitality") + gear_stat("max_health")


func max_stamina() -> float:
	return 75.0 + 5.0 * attribute("endurance") + gear_stat("max_stamina")


## Damage of one hit before the attack's multiplier.
func damage() -> float:
	var weapon: ItemInstance = equipment["weapon"]
	var weapon_damage := weapon.stat("damage") if weapon else 5.0
	var extra := gear_stat("damage") - (weapon.stat("damage") if weapon else 0.0)
	return weapon_damage * (1.0 + 0.04 * (attribute("strength") - START_ATTRIBUTE)) + extra


func defense() -> float:
	return gear_stat("defense")


## Fraction of incoming damage that gets through armour.
func damage_taken_multiplier() -> float:
	return 50.0 / (50.0 + maxf(0.0, defense()))


func attack_speed() -> float:
	return maxf(0.7, 1.0 + 0.015 * (attribute("agility") - START_ATTRIBUTE))


func stamina_regen_multiplier() -> float:
	return maxf(0.5, 1.0 + 0.04 * (attribute("agility") - START_ATTRIBUTE))


func carry_capacity() -> float:
	return 50.0 + 3.0 * attribute("strength")


func carried_weight() -> float:
	var w := 0.0
	for inst in inventory:
		if inst:
			w += (inst as ItemInstance).total_weight()
	for s in SLOTS:
		if equipment[s]:
			w += (equipment[s] as ItemInstance).total_weight()
	return w


## Over capacity: no sprinting, slower movement, dodges cost double.
func is_overburdened() -> bool:
	return carried_weight() > carry_capacity()


# --- Appearance ----------------------------------------------------------------------------

func weapon_kind() -> String:
	var w: ItemInstance = equipment["weapon"]
	return w.item.weapon_kind if w else "1h_sword"


func has_shield() -> bool:
	return equipment["offhand"] != null


## Options for KnightModel.apply_options(), derived from what is equipped.
func appearance() -> Dictionary:
	var offhand: ItemInstance = equipment["offhand"]
	return {
		"helmet": equipment["head"] != null,
		"cape": equipment["back"] != null,
		"shield": offhand.item.model_key if offhand else "none",
		"weapon": weapon_kind(),
	}


## Rarity colour of the weapon, used for the weapon glow (Rare and above).
func weapon_glow() -> Color:
	var w: ItemInstance = equipment["weapon"]
	if w == null or w.rarity < Rarity.Tier.RARE:
		return Color(0, 0, 0, 0)
	return w.colour()


# --- Inventory -----------------------------------------------------------------------------

func free_slots() -> int:
	var n := 0
	for inst in inventory:
		if inst == null:
			n += 1
	return n


func can_add(inst: ItemInstance) -> bool:
	if free_slots() > 0:
		return true
	for other in inventory:
		if other and (other as ItemInstance).can_stack_with(inst) and other.count < other.item.max_stack:
			return true
	return false


## Stacks onto existing piles first, then uses empty slots. Returns false if nothing fit
## (a partly-added stack keeps the remainder in `inst.count`).
func add_item(inst: ItemInstance) -> bool:
	if inst == null:
		return false
	if inst.item.is_stackable():
		for other in inventory:
			if other and (other as ItemInstance).can_stack_with(inst):
				var room: int = other.item.max_stack - other.count
				var moved := mini(room, inst.count)
				other.count += moved
				inst.count -= moved
				if inst.count <= 0:
					changed.emit()
					return true
	var free := inventory.find(null)
	if free < 0:
		changed.emit()
		return false
	inventory[free] = inst
	changed.emit()
	return true


## Takes `amount` from the stack at `index` and returns them as a new instance.
func remove_at(index: int, amount := 1) -> ItemInstance:
	var inst: ItemInstance = inventory[index] if index >= 0 and index < inventory.size() else null
	if inst == null:
		return null
	amount = clampi(amount, 1, inst.count)
	if amount >= inst.count:
		inventory[index] = null
		changed.emit()
		return inst
	inst.count -= amount
	var split := ItemInstance.create(inst.item, amount, inst.rarity)
	split.bonuses = inst.bonuses.duplicate()
	changed.emit()
	return split


## Take `amount` of item `item_id` out of the pack (from any stacks). Returns how many were taken.
func remove_item_id(item_id: String, amount: int) -> int:
	var taken := 0
	for i in inventory.size():
		var inst: ItemInstance = inventory[i]
		if taken >= amount or inst == null or inst.item.id != item_id:
			continue
		var n := mini(inst.count, amount - taken)
		remove_at(i, n)
		taken += n
	return taken


func count_of(item_id: String) -> int:
	var n := 0
	for inst in inventory:
		if inst and (inst as ItemInstance).item.id == item_id:
			n += inst.count
	return n


## Index of the strongest healing consumable, or -1.
func best_potion_index() -> int:
	var best := -1
	var best_heal := 0.0
	for i in inventory.size():
		var inst: ItemInstance = inventory[i]
		if inst and inst.item.kind == ItemData.Kind.CONSUMABLE and inst.item.heal_amount > best_heal:
			best_heal = inst.item.heal_amount
			best = i
	return best


# --- Equipment -----------------------------------------------------------------------------

## Reason the item at `index` cannot be equipped, or "" if it can.
func equip_error(index: int) -> String:
	var inst: ItemInstance = inventory[index] if index >= 0 and index < inventory.size() else null
	if inst == null:
		return "Nothing there."
	if not inst.item.is_equipment():
		return "That can't be equipped."
	if inst.item.required_level > level:
		return "Requires level %d." % inst.item.required_level
	if inst.item.slot == ItemData.Slot.OFFHAND and weapon_kind() == "2h_sword":
		return "A two-handed weapon leaves no hand free for a shield."
	return ""


## Equip the item at inventory `index`, swapping out whatever was in that slot.
## A two-handed weapon also moves the shield to the inventory. Returns "" or an error.
func equip_from(index: int) -> String:
	var err := equip_error(index)
	if err != "":
		return err
	var inst: ItemInstance = inventory[index]
	var slot: String = SLOT_FOR[inst.item.slot]
	if inst.item.weapon_kind == "2h_sword" and equipment["offhand"] != null:
		if free_slots() < 1:
			return "No room in your pack for the shield."
		inventory[inventory.find(null)] = equipment["offhand"]
		equipment["offhand"] = null
	inventory[index] = equipment[slot]
	equipment[slot] = inst
	equipment_changed.emit()
	changed.emit()
	return ""


## Move the item in `slot` to the inventory. The weapon cannot be removed, only swapped.
func unequip(slot: String) -> String:
	if equipment.get(slot) == null:
		return "Nothing equipped there."
	if slot == "weapon":
		return "You can't fight bare-handed in the Spire. Equip another weapon instead."
	var free := inventory.find(null)
	if free < 0:
		return "Your pack is full."
	inventory[free] = equipment[slot]
	equipment[slot] = null
	equipment_changed.emit()
	changed.emit()
	return ""


# --- Saving --------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var inv := []
	for inst in inventory:
		inv.append((inst as ItemInstance).to_dict() if inst else null)
	var eq := {}
	for s in SLOTS:
		eq[s] = (equipment[s] as ItemInstance).to_dict() if equipment[s] else null
	return {
		"name": character_name, "level": level, "xp": xp, "attribute_points": attribute_points,
		"attributes": attributes.duplicate(), "gold": gold, "inventory": inv, "equipment": eq,
	}


static func from_dict(d: Dictionary) -> CharacterSheet:
	var sheet := CharacterSheet.new()
	sheet.character_name = str(d.get("name", "Wanderer"))
	sheet.level = clampi(int(d.get("level", 1)), 1, MAX_LEVEL)
	sheet.xp = maxi(0, int(d.get("xp", 0)))
	sheet.attribute_points = maxi(0, int(d.get("attribute_points", 0)))
	sheet.gold = maxi(0, int(d.get("gold", 0)))
	var attrs: Dictionary = d.get("attributes", {})
	for a in ATTRIBUTES:
		sheet.attributes[a] = maxi(1, int(attrs.get(a, START_ATTRIBUTE)))
	var inv: Array = d.get("inventory", [])
	for i in mini(inv.size(), INVENTORY_SIZE):
		if inv[i] is Dictionary:
			sheet.inventory[i] = ItemInstance.from_dict(inv[i])
	var eq: Dictionary = d.get("equipment", {})
	for s in SLOTS:
		if eq.get(s) is Dictionary:
			sheet.equipment[s] = ItemInstance.from_dict(eq[s])
	return sheet
