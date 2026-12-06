## One melee attack: which animation it plays, when it can hit, how hard and how far it reaches.
## Used by the player (combos, heavy attacks) and by enemies. New attacks are new .tres files
## under data/attacks/, not new code.
##
## Times marked "normalized" are fractions of the animation clip (0 = start, 1 = end), so they stay
## correct when `anim_speed` changes. The hit windows were measured from the weapon-tip speed in each
## KayKit clip (see docs/MILESTONES.md, Milestone 2).
class_name AttackData
extends Resource

@export var display_name := ""
@export var animation := ""
@export var anim_speed := 1.0

@export_group("Damage")
## Multiplies the attacker's base damage.
@export var damage_multiplier := 1.0
@export var poise_damage := 10.0
@export var knockback := 1.5
## Heavy attacks break enemy guards.
@export var is_heavy := false
@export var stamina_cost := 12.0
## Freeze-frame length when this attack connects, in seconds.
@export var hit_stop := 0.05

@export_group("Timing (normalized)")
@export_range(0.0, 1.0) var hit_start := 0.3
@export_range(0.0, 1.0) var hit_end := 0.45
## The attack is over (control returns) at this point; the rest of the clip is cut.
@export_range(0.0, 1.0) var recovery_end := 0.7

@export_group("Movement")
## Distance stepped forward between the start of the attack and the end of the hit window.
@export var lunge_distance := 0.8
## Turn toward the target before the hit window opens (makes attacks track a little).
@export var tracking := true

@export_group("Hit shape (metres, in front of the attacker)")
@export var reach := 2.2
@export var width := 2.0
@export var height := 1.6
## Where the box starts along the forward axis (negative = behind the attacker, e.g. spins).
@export var offset := 0.2


## Real-time seconds the full clip takes at `anim_speed`, given the clip length.
func duration(clip_length: float) -> float:
	return clip_length / maxf(anim_speed, 0.01)
