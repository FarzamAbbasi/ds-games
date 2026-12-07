## One phase of a boss fight. A boss enters a phase when its health falls to `health_threshold`
## (phase 1 uses 1.0). Entering a later phase makes the boss roar (immune for a moment), may raise
## minions, and changes how fast and hard it fights and which special attacks it uses.
class_name BossPhase
extends Resource

@export var phase_name := ""
## Health fraction (0..1) at or below which this phase starts.
@export_range(0.0, 1.0) var health_threshold := 1.0

@export_group("Tempo")
@export var speed_multiplier := 1.0
@export var damage_multiplier := 1.0
## Multiplies EnemyData.attack_cooldown (lower = attacks more often).
@export var cooldown_multiplier := 1.0
## Seconds between special attacks.
@export var special_cooldown := 9.0

## Melee swings in this phase (empty = the EnemyData attacks).
@export var attacks: Array[AttackData] = []

@export_group("Ground slam (circle around the boss)")
@export var slam := true
@export var slam_radius := 4.5
## Warning time before the slam lands.
@export var slam_telegraph := 1.2
## × the boss's base damage.
@export var slam_damage := 1.6

@export_group("Bone nova (circles under the player)")
## Circles per volley (0 = not used in this phase).
@export var nova_count := 0
@export var nova_radius := 2.4
@export var nova_telegraph := 1.1
## Seconds between circles in a volley.
@export var nova_interval := 0.55
@export var nova_damage := 1.1

@export_group("Summons (when the phase starts)")
@export var summon_count := 0
@export var summon_data: EnemyData

@export_group("Look")
## Colour of the boss's aura light in this phase.
@export var aura_colour := Color(0.5, 0.8, 1.0)
