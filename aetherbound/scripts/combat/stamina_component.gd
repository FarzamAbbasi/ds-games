## Stamina for attacking, dodging, blocking and sprinting.
## Actions are allowed while any stamina is left and may overdraw it to zero (so the last swing
## always comes out); after spending, regeneration waits `regen_delay` seconds.
class_name StaminaComponent
extends Node

signal changed(current: float, maximum: float)
## An action was refused because stamina is empty (the HUD flashes the bar).
signal exhausted

@export var max_stamina := 100.0
@export var regen_per_second := 32.0
@export var regen_delay := 0.7

var current := 100.0
## Scales regeneration (blocking regenerates more slowly).
var regen_multiplier := 1.0
var _delay := 0.0


func _ready() -> void:
	current = max_stamina


func ratio() -> float:
	return current / max_stamina if max_stamina > 0.0 else 0.0


func is_empty() -> bool:
	return current <= 0.5


## One-off cost (attack, dodge). Returns false, and emits `exhausted`, when nothing is left.
func try_spend(cost: float) -> bool:
	if is_empty():
		exhausted.emit()
		return false
	_take(cost)
	return true


## Continuous cost (sprinting), called every frame with cost * delta.
func drain(amount: float) -> void:
	if amount > 0.0:
		_take(amount)


func restore_full() -> void:
	current = max_stamina
	_delay = 0.0
	changed.emit(current, max_stamina)


func _take(amount: float) -> void:
	current = maxf(0.0, current - amount)
	_delay = regen_delay
	changed.emit(current, max_stamina)


func _physics_process(delta: float) -> void:
	if _delay > 0.0:
		_delay -= delta
		return
	if current < max_stamina:
		current = minf(max_stamina, current + regen_per_second * regen_multiplier * delta)
		changed.emit(current, max_stamina)
