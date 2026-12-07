## What a merchant sells and how they price things (data/merchants/*.tres).
## Buying costs ItemData.value x buy_multiplier (stock never runs out). Selling pays
## value x rarity multiplier x sell_ratio per item.
class_name MerchantData
extends Resource

@export var id := ""
@export var display_name := "Merchant"
@export var stock: Array[ItemData] = []
@export var buy_multiplier := 1.0
@export_range(0.0, 1.0) var sell_ratio := 0.4
## Item kinds this merchant buys (all of them by default).
@export var buys_equipment := true
@export var buys_consumables := true
@export var buys_materials := true


func buy_price(data: ItemData) -> int:
	return maxi(1, int(ceil(data.value * buy_multiplier)))


## Price paid for ONE of `inst` (a whole stack sells for count x this).
func sell_price(inst: ItemInstance) -> int:
	return maxi(1, int(floor(inst.item.value * Rarity.multiplier_of(inst.rarity) * sell_ratio)))


func will_buy(inst: ItemInstance) -> bool:
	match inst.item.kind:
		ItemData.Kind.EQUIPMENT:
			return buys_equipment
		ItemData.Kind.CONSUMABLE:
			return buys_consumables
		_:
			return buys_materials
