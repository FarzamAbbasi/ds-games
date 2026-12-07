## One hit, travelling from an attacker's Hitbox to a defender's Hurtbox.
## The attacker fills in the raw numbers; the defender writes back what actually happened
## (`result`, `final_amount`) so feedback (damage numbers, hit-stop, sounds) can react to it.
class_name DamageInfo
extends RefCounted

enum Result { HIT, BLOCKED, PARRIED, EVADED, IMMUNE, GUARD_BREAK }

## Raw damage before blocking or bonuses.
var amount := 0.0
## How much this hit wears down the target's poise (stagger resistance).
var poise_damage := 0.0
## Horizontal push applied to the target, in m/s.
var knockback := 0.0
## Heavy hits break an enemy's guard instead of being blocked.
var is_heavy := false
## Can't be blocked or parried, only dodged (boss ground attacks).
var unblockable := false
## Who swung (Player or Enemy). May be freed later, so check is_instance_valid before use.
var source: Node3D
## Flat direction the attacker was facing when the hit landed.
var direction := Vector3.FORWARD
## World position used for damage numbers and effects.
var position := Vector3.ZERO

## Filled in by the defender.
var result := Result.HIT
var final_amount := 0
## True when a bonus applied (hitting a staggered enemy).
var critical := false
var killed := false


func result_text() -> String:
	match result:
		Result.BLOCKED:
			return "Blocked"
		Result.PARRIED:
			return "Parry!"
		Result.EVADED:
			return "Dodged"
		Result.IMMUNE:
			return "Immune"
		Result.GUARD_BREAK:
			return "Guard broken"
	return ""
