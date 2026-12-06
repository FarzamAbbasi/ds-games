## Everything that makes one enemy type different: stats, senses, attacks, model and animation names.
## One generic Enemy scene reads this, so a new monster is a model scene plus a .tres in data/enemies/.
class_name EnemyData
extends Resource

@export var id := ""
@export var display_name := "Enemy"
@export var level := 1
## A CharacterModel scene (e.g. scenes/characters/enemies/skeleton/skeleton_warrior_model.tscn).
@export var model_scene: PackedScene

@export_group("Stats")
@export var max_health := 60.0
@export var base_damage := 10.0
## Accumulated poise damage needed to stagger (interrupts attacks).
@export var poise := 30.0
@export var stagger_time := 1.1
## Chance (0-1) to raise a guard against a light hit from the front while not attacking.
@export_range(0.0, 1.0) var block_chance := 0.0
## Experience for a kill at equal level (scaled by the level difference, see CharacterSheet).
@export var xp_reward := 10
## What it drops when it dies (null = nothing).
@export var loot_table: LootTable
## Physics capsule.
@export var body_radius := 0.4
@export var body_height := 1.8

@export_group("Movement")
@export var walk_speed := 1.4
@export var run_speed := 4.4
@export var turn_speed := 7.0

@export_group("Senses")
## Notices the player inside this radius (front cone, or anywhere within 5 m).
@export var detection_radius := 13.0
## Gives up when the player gets this far away.
@export var lose_radius := 28.0
## Gives up when dragged this far from its spawn point.
@export var leash_radius := 32.0
## Wanders this far from its spawn point while idle.
@export var patrol_radius := 7.0

@export_group("Combat")
@export var attacks: Array[AttackData] = []
## Distance at which it starts swinging.
@export var attack_range := 2.0
## Seconds between attacks (randomised ±25 %).
@export var attack_cooldown := 1.8

@export_group("Animations")
@export var idle_clip := "Idle"
@export var combat_idle_clip := "Idle_Combat"
@export var walk_clip := "Walking_D_Skeletons"
@export var run_clip := "Running_A"
@export var strafe_left_clip := "Running_Strafe_Left"
@export var strafe_right_clip := "Running_Strafe_Right"
@export var alert_clip := "Taunt"
@export var hit_clip := "Hit_A"
@export var stagger_clip := "Hit_B"
@export var block_clip := "Block_Hit"
@export var spawn_clip := "Spawn_Ground_Skeletons"
@export var death_clips: PackedStringArray = ["Death_A", "Death_B"]
