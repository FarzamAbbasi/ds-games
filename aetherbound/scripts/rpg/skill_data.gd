## A combat skill on the skill bar (1-4 / Square, Triangle, D-pad left, D-pad right).
## A skill plays an AttackData (which may or may not hit) and can also heal or restore stamina.
## New skills are new .tres files in data/skills/, not new code.
class_name SkillData
extends Resource

@export var id := ""
@export var display_name := ""
@export_multiline var description := ""
@export var unlock_level := 1
@export var cooldown := 8.0
@export var stamina_cost := 20.0
## Icon shape drawn by the skill bar: thrust, spin, wind, quake.
@export var icon := "thrust"
@export var icon_colour := Color(0.6, 0.85, 1.0)

@export_group("Action")
## Attack used with a one-handed weapon.
@export var attack_1h: AttackData
## Attack used with a two-handed weapon (falls back to attack_1h when empty).
@export var attack_2h: AttackData
## Multiplies the weapon damage of the attack (on top of AttackData.damage_multiplier).
@export var damage_bonus := 1.0

@export_group("Recovery")
## Fraction of max health restored when the skill starts.
@export_range(0.0, 1.0) var heal_fraction := 0.0
## Fraction of max stamina restored when the skill starts.
@export_range(0.0, 1.0) var stamina_fraction := 0.0


func attack_for(weapon_kind: String) -> AttackData:
	if weapon_kind == "2h_sword" and attack_2h:
		return attack_2h
	return attack_1h
