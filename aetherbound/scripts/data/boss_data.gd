## A boss: an EnemyData with a title, phases, an enrage timer and what its defeat changes in the
## world. Spawned by an EnemySpawner like any enemy (which picks the Boss scene for BossData).
class_name BossData
extends EnemyData

## Shown under the name on the boss bar, e.g. "Warden of the First Gate".
@export var title := ""
## In order: phases[0] has threshold 1.0, later ones lower thresholds.
@export var phases: Array[BossPhase] = []
## Seconds of fighting before the boss enrages (0 = never).
@export var enrage_time := 240.0
@export var enrage_damage := 1.5
@export var enrage_speed := 1.3
## The boss gives up and resets when the player is farther than this from its home.
@export var arena_radius := 22.0

@export_group("Defeat")
## World flag set when it dies (also keeps a unique spawner empty).
@export var defeat_flag := ""
## Floor number unlocked by its defeat (0 = none).
@export var unlocks_floor := 0

@export_group("Animations")
@export var dormant_clip := "Skeleton_Inactive_Standing_Pose"
@export var awaken_clip := "Skeletons_Awaken_Standing"
@export var roar_clip := "Taunt_Longer"
@export var slam_clip := "1H_Melee_Attack_Jump_Chop"
@export var cast_clip := "Spellcast_Summon"


## The phase for a health fraction.
func phase_for(health_ratio: float) -> int:
	var index := 0
	for i in phases.size():
		if health_ratio <= phases[i].health_threshold + 0.0001:
			index = i
	return index
