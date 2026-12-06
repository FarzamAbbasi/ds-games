## One concrete item the player owns: which ItemData, how many, its rarity and rolled bonus stats.
## to_dict() / from_dict() keep it save-friendly (Milestone 7 writes these to disk).
class_name ItemInstance
extends RefCounted

## Bonus stats that can be rolled onto equipment, with [min, max] per roll.
const BONUS_POOL := {
	"max_health": [6, 14],
	"max_stamina": [5, 10],
	"strength": [1, 2],
	"vitality": [1, 2],
	"endurance": [1, 2],
	"agility": [1, 2],
	"damage": [1, 3],
	"defense": [1, 3],
}

var item: ItemData
var count := 1
var rarity := Rarity.Tier.COMMON
## stat key -> bonus amount (int)
var bonuses := {}


static func create(data: ItemData, amount := 1, tier := Rarity.Tier.COMMON) -> ItemInstance:
	var inst := ItemInstance.new()
	inst.item = data
	inst.count = clampi(amount, 1, maxi(1, data.max_stack))
	inst.rarity = tier if data.is_equipment() else Rarity.Tier.COMMON
	return inst


## Equipment with a random rarity and random bonus stats.
static func roll(data: ItemData, rng: RandomNumberGenerator, minimum_tier := 0) -> ItemInstance:
	var tier := Rarity.roll(rng, minimum_tier) if data.is_equipment() and data.can_roll_rarity else Rarity.Tier.COMMON
	var inst := create(data, 1, tier)
	var keys := BONUS_POOL.keys()
	for i in Rarity.bonus_count(tier):
		var key: String = keys[rng.randi() % keys.size()]
		var r: Array = BONUS_POOL[key]
		inst.bonuses[key] = int(inst.bonuses.get(key, 0)) + rng.randi_range(r[0], r[1])
	return inst


func display_name() -> String:
	return item.display_name


func colour() -> Color:
	return Rarity.colour_of(rarity)


## Total value of `key`: base stat scaled by rarity, plus rolled bonuses.
func stat(key: String) -> float:
	var base := item.base_stat(key)
	if key in ["damage", "defense", "max_health", "max_stamina"]:
		base *= Rarity.multiplier_of(rarity)
	return snappedf(base, 0.1) + float(bonuses.get(key, 0))


## All non-zero stats, in the fixed STAT_KEYS order: [[key, value], ...]
func stat_lines() -> Array:
	var lines := []
	for key in ItemData.STAT_KEYS:
		var v := stat(key)
		if v != 0.0:
			lines.append([key, v])
	return lines


func total_weight() -> float:
	return item.weight * count


func can_stack_with(other: ItemInstance) -> bool:
	return other != null and other.item == item and item.is_stackable() and rarity == other.rarity


func to_dict() -> Dictionary:
	return {"id": item.id, "count": count, "rarity": rarity, "bonuses": bonuses.duplicate()}


## Rebuilds an item from saved data; returns null if the item id no longer exists.
static func from_dict(d: Dictionary) -> ItemInstance:
	var data := ItemDB.get_item(str(d.get("id", "")))
	if data == null:
		return null
	var inst := create(data, int(d.get("count", 1)), int(d.get("rarity", 0)))
	var b: Dictionary = d.get("bonuses", {})
	for key in b:
		if key in BONUS_POOL:
			inst.bonuses[key] = int(b[key])
	return inst
