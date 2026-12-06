## Hit points for anything that can be damaged. The owner decides how damage is reduced
## (blocking, immunity); this node only stores the value and announces changes.
class_name HealthComponent
extends Node

signal changed(current: float, maximum: float)
signal damaged(amount: int)
signal died

@export var max_health := 100.0

var current := 100.0


func _ready() -> void:
	current = max_health


func is_dead() -> bool:
	return current <= 0.0


func ratio() -> float:
	return current / max_health if max_health > 0.0 else 0.0


## Removes `amount` (rounded) and returns how much was actually removed.
func damage(amount: float) -> int:
	if is_dead() or amount <= 0.0:
		return 0
	var applied := int(minf(roundf(amount), current))
	current -= applied
	damaged.emit(applied)
	changed.emit(current, max_health)
	if current <= 0.0:
		current = 0.0
		died.emit()
	return applied


func heal(amount: float) -> void:
	if is_dead() or amount <= 0.0:
		return
	current = minf(max_health, current + amount)
	changed.emit(current, max_health)


## Full health, including bringing a dead owner back (respawn).
func restore_full() -> void:
	current = max_health
	changed.emit(current, max_health)


func set_max(value: float, refill := true) -> void:
	max_health = value
	current = value if refill else minf(current, value)
	changed.emit(current, max_health)
