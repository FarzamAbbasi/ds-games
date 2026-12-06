## What an enemy can drop. Each of `rolls` rolls succeeds with `drop_chance` and then picks one
## entry by weight; gold is always dropped in [gold_min, gold_max].
class_name LootTable
extends Resource

@export var items: Array[ItemData] = []
## Relative weights, one per entry in `items`.
@export var weights: PackedFloat32Array = []
## How many items a stack of a stackable entry drops (min, max).
@export var stack_min := 1
@export var stack_max := 2
@export var rolls := 1
@export_range(0.0, 1.0) var drop_chance := 0.5
@export var gold_min := 0
@export var gold_max := 0
## Lowest rarity equipment from this table can roll (e.g. Rare for bosses).
@export var minimum_rarity := 0


## Returns the dropped items; gold is returned separately by roll_gold().
func roll_items(rng: RandomNumberGenerator) -> Array[ItemInstance]:
	var result: Array[ItemInstance] = []
	if items.is_empty():
		return result
	var total := 0.0
	for i in items.size():
		total += _weight(i)
	for r in rolls:
		if rng.randf() > drop_chance:
			continue
		var pick := rng.randf() * total
		for i in items.size():
			pick -= _weight(i)
			if pick <= 0.0:
				var data := items[i]
				if data.is_stackable():
					result.append(ItemInstance.create(data, rng.randi_range(stack_min, stack_max)))
				else:
					result.append(ItemInstance.roll(data, rng, minimum_rarity))
				break
	return result


func roll_gold(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(gold_min, maxi(gold_min, gold_max))


func _weight(i: int) -> float:
	return weights[i] if i < weights.size() else 1.0
