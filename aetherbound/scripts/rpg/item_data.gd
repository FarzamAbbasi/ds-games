## Definition of one kind of item (a sword, a potion, a bone shard). Shared by every copy; the
## per-copy parts (rarity, bonus stats, stack count) live in ItemInstance.
## Items are .tres files in data/items/ and are found by `id` through the ItemDB autoload.
class_name ItemData
extends Resource

enum Slot { NONE, WEAPON, OFFHAND, HEAD, BACK, TRINKET }
enum Kind { EQUIPMENT, CONSUMABLE, MATERIAL }

## Stats an item can carry. Equipment adds them to the character; see CharacterSheet.
const STAT_KEYS := ["damage", "defense", "max_health", "max_stamina", "strength", "vitality", "endurance", "agility"]
const STAT_LABELS := {
	"damage": "Damage", "defense": "Defence", "max_health": "Max health", "max_stamina": "Max stamina",
	"strength": "Strength", "vitality": "Vitality", "endurance": "Endurance", "agility": "Agility",
}

@export var id := ""
@export var display_name := ""
@export_multiline var description := ""
@export var kind := Kind.EQUIPMENT
@export var slot := Slot.NONE
## Icon shape drawn by ItemIcon: sword, greatsword, shield, helmet, cape, charm, potion, bone, dust.
@export var icon := "sword"
@export var icon_colour := Color(0.8, 0.8, 0.85)
@export var weight := 1.0
## Sell value in gold (merchants arrive in Milestone 4).
@export var value := 1
@export var required_level := 1
@export var max_stack := 1

@export_group("Equipment")
## Weapons: "1h_sword" or "2h_sword" (picks the mesh and the attack set).
@export var weapon_kind := ""
## Shields: key of KnightModel.SHIELDS ("round", "badge", "rectangle", "spike").
@export var model_key := ""
## Can this item drop with a rolled rarity (equipment) or always Common (starting gear)?
@export var can_roll_rarity := true

@export_group("Stats")
@export var damage := 0.0
@export var defense := 0.0
@export var max_health := 0.0
@export var max_stamina := 0.0
@export var strength := 0
@export var vitality := 0
@export var endurance := 0
@export var agility := 0

@export_group("Consumable")
@export var heal_amount := 0.0
@export var stamina_restore := 0.0


func is_equipment() -> bool:
	return kind == Kind.EQUIPMENT and slot != Slot.NONE


func is_stackable() -> bool:
	return max_stack > 1


func base_stat(key: String) -> float:
	return float(get(key)) if key in STAT_KEYS else 0.0


static func slot_name(s: Slot) -> String:
	match s:
		Slot.WEAPON:
			return "Weapon"
		Slot.OFFHAND:
			return "Off-hand"
		Slot.HEAD:
			return "Head"
		Slot.BACK:
			return "Back"
		Slot.TRINKET:
			return "Trinket"
	return ""
