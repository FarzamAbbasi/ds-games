## Item rarity tiers: names, colours, drop weights, stat multipliers and bonus-stat counts.
class_name Rarity
extends RefCounted

enum Tier { COMMON, UNCOMMON, RARE, EPIC, LEGENDARY, MYTHIC }

const NAMES := ["Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic"]
const COLOURS := [
	Color(0.86, 0.86, 0.86),
	Color(0.45, 0.9, 0.4),
	Color(0.35, 0.62, 1.0),
	Color(0.72, 0.42, 1.0),
	Color(1.0, 0.62, 0.15),
	Color(1.0, 0.25, 0.35),
]
## Relative chance of each tier when an equipment drop is rolled.
const WEIGHTS := [600.0, 250.0, 100.0, 40.0, 9.0, 1.0]
## Base stats of the item are multiplied by this.
const MULTIPLIERS := [1.0, 1.1, 1.25, 1.4, 1.6, 1.85]


static func name_of(tier: int) -> String:
	return NAMES[clampi(tier, 0, NAMES.size() - 1)]


static func colour_of(tier: int) -> Color:
	return COLOURS[clampi(tier, 0, COLOURS.size() - 1)]


static func multiplier_of(tier: int) -> float:
	return MULTIPLIERS[clampi(tier, 0, MULTIPLIERS.size() - 1)]


## Number of random bonus stats an item of this tier gets (Common 0 ... Mythic 5).
static func bonus_count(tier: int) -> int:
	return clampi(tier, 0, 5)


## Weighted random tier. `minimum` raises the floor (e.g. boss drops).
static func roll(rng: RandomNumberGenerator, minimum := 0) -> int:
	var total := 0.0
	for i in range(minimum, WEIGHTS.size()):
		total += WEIGHTS[i]
	var r := rng.randf() * total
	for i in range(minimum, WEIGHTS.size()):
		r -= WEIGHTS[i]
		if r <= 0.0:
			return i
	return WEIGHTS.size() - 1
