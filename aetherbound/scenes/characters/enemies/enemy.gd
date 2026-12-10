## Generic melee enemy driven by an EnemyData resource.
## AI states: SPAWNING -> IDLE <-> PATROL -> ALERT -> CHASE <-> ATTACK, with HIT / STAGGER
## interruptions, RETURN (gives up, walks home and heals) and DEAD.
## At most MAX_ATTACKERS enemies swing at the player at the same time; the rest circle and wait,
## which keeps group fights readable.
## Targets are "climbers" (group "climber"): the local Player, and on a multiplayer host the
## other players' RemoteClimbers in the same scene. Each climber has can_be_targeted() and
## aim_point(); the enemy picks the nearest one and switches when its target drops out.
class_name Enemy
extends CharacterBody3D

signal died(enemy: Enemy)

enum State { SPAWNING, IDLE, PATROL, ALERT, CHASE, ATTACK, HIT, STAGGER, RETURN, DEAD }

const MAX_ATTACKERS := 2
## Beyond this distance from the player, idle enemies stop thinking (performance).
const SLEEP_DISTANCE := 70.0
const CORPSE_TIME := 5.0

static var _attackers: Array = []
## Multiplayer host: decides whether the host earns a kill that other players took part in
## (set by NetEnemies; takes the Enemy, returns bool). Unset offline.
static var share_credit: Callable

@export var data: EnemyData
## Play the rise-from-the-ground animation on spawn (respawns); initial spawns stand ready.
@export var rise_on_spawn := false

var state := State.IDLE
var home := Vector3.ZERO
var facing := Vector3.FORWARD
var target: Node3D
var model: CharacterModel
## The EnemyData file this enemy comes from (its `data` may be a tweaked copy without a path,
## e.g. with a camp's leash radius). Multiplayer copies are built from it.
var data_path := ""
## Kill credit: the local player hit this enemy / remote players (peer ids) who hit it (host).
var local_hit := false
var remote_hitters := {}
## The host is sharing this enemy with other players (their game shows a NetEnemy copy).
var shared := false
## Seconds since this enemy last took or dealt damage (the HUD shows bars for recent fights).
var since_combat := INF

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _state_t := 0.0
var _wait := 0.0
var _patrol_point := Vector3.ZERO
var _stuck_t := 0.0
var _think_t := 0.0
var _attack_cd := 0.0
var _attack: AttackData
var _attack_len := 1.0
var _poise_damage := 0.0
var _poise_regen_t := 0.0
var _knockback := Vector3.ZERO
var _strafe_dir := 1.0
var _strafe_t := 0.0
## Navmesh path (when the level has one) and when it was last computed.
var _path := PackedVector3Array()
var _path_goal := Vector3.INF
var _path_t := 0.0
var _path_i := 0
var _retarget_t := 0.0

@onready var visual: Node3D = $Visual
@onready var health: HealthComponent = $Health
@onready var hurtbox: Hurtbox = $Hurtbox
@onready var hitbox: Hitbox = $Visual/Hitbox
@onready var _body_shape: CollisionShape3D = $CollisionShape3D
@onready var _hurt_shape: CollisionShape3D = $Hurtbox/Shape


func _ready() -> void:
	assert(data != null, "Enemy needs an EnemyData resource")
	add_to_group("enemy")
	model = data.model_scene.instantiate() as CharacterModel
	visual.add_child(model)
	visual.move_child(model, 0)
	_configure_shapes()
	health.set_max(data.max_health)
	health.died.connect(_on_died)
	home = global_position
	facing = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
	visual.rotation.y = atan2(facing.x, facing.z)
	_wait = randf_range(0.5, 3.0)
	tree_exiting.connect(_release_attack_slot)
	if rise_on_spawn and model.has_clip(data.spawn_clip):
		_enter(State.SPAWNING)
		model.play_once(data.spawn_clip, 0.0)
		AudioManager.play_at.call_deferred("enemy_rise", global_position, -4.0)
		_wait = model.clip_length(data.spawn_clip)
	else:
		_enter(State.IDLE)


func _configure_shapes() -> void:
	var body := CapsuleShape3D.new()
	body.radius = data.body_radius
	body.height = data.body_height
	_body_shape.shape = body
	_body_shape.position.y = data.body_height * 0.5
	var hurt := CapsuleShape3D.new()
	hurt.radius = data.body_radius + 0.08
	hurt.height = data.body_height
	_hurt_shape.shape = hurt
	_hurt_shape.position.y = data.body_height * 0.5


# --- Queries used by the player and HUD ----------------------------------------------------

func is_targetable() -> bool:
	return state != State.DEAD and state != State.SPAWNING


func is_dead() -> bool:
	return state == State.DEAD


func in_combat() -> bool:
	return state in [State.ALERT, State.CHASE, State.ATTACK, State.HIT, State.STAGGER]


func is_staggered() -> bool:
	return state == State.STAGGER


func display_name() -> String:
	return data.display_name


func level() -> int:
	return data.level


func aim_point() -> Vector3:
	return global_position + Vector3.UP * data.body_height * 0.6


## Where the overhead health bar goes.
func bar_point() -> Vector3:
	return global_position + Vector3.UP * (data.body_height + 0.45)


# --- Main loop -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_retarget_t -= delta
	if _retarget_t <= 0.0 or target == null or not is_instance_valid(target):
		_retarget_t = 0.5
		if target == null or not is_instance_valid(target) or not in_combat():
			target = _nearest_climber(false)
	_state_t += delta
	since_combat += delta
	_attack_cd = maxf(0.0, _attack_cd - delta)
	_regen_poise(delta)
	if _sleeping():
		return
	match state:
		State.SPAWNING:
			_spawning(delta)
		State.IDLE:
			_idle(delta)
		State.PATROL:
			_patrol(delta)
		State.ALERT:
			_alert(delta)
		State.CHASE:
			_chase(delta)
		State.ATTACK:
			_attacking(delta)
		State.HIT, State.STAGGER:
			_recoil(delta)
		State.RETURN:
			_return_home(delta)
		State.DEAD:
			_slow_to_stop(delta, 8.0)
	if not is_on_floor():
		velocity.y -= _gravity * delta
	else:
		velocity.y = minf(velocity.y, 0.0)
	move_and_slide()
	if state != State.DEAD and state != State.HIT and state != State.STAGGER:
		visual.rotation.y = lerp_angle(visual.rotation.y, atan2(facing.x, facing.z), 1.0 - exp(-data.turn_speed * 1.5 * delta))


func _sleeping() -> bool:
	if state != State.IDLE and state != State.PATROL:
		return false
	if not is_on_floor() or target == null:
		return false
	return global_position.distance_squared_to(target.global_position) > SLEEP_DISTANCE * SLEEP_DISTANCE


func _enter(new_state: State) -> void:
	if state == State.ATTACK and new_state != State.ATTACK:
		hitbox.end()
		_release_attack_slot()
	state = new_state
	_state_t = 0.0


# --- Calm states ---------------------------------------------------------------------------

func _spawning(delta: float) -> void:
	_slow_to_stop(delta, 10.0)
	if _state_t >= _wait:
		_enter(State.IDLE)
		_wait = randf_range(0.5, 1.5)


func _idle(delta: float) -> void:
	_slow_to_stop(delta, 10.0)
	model.play(data.idle_clip, 0.3)
	if _look_for_player(delta):
		return
	if _state_t >= _wait:
		var angle := randf() * TAU
		var r := sqrt(randf()) * data.patrol_radius
		_patrol_point = home + Vector3(cos(angle) * r, 0.0, sin(angle) * r)
		_stuck_t = 0.0
		_enter(State.PATROL)


func _patrol(delta: float) -> void:
	if _look_for_player(delta):
		return
	var to := _patrol_point - global_position
	to.y = 0.0
	if to.length() < 0.8 or _state_t > 15.0:
		_wait = randf_range(2.0, 5.0)
		_enter(State.IDLE)
		return
	_steer(_nav_dir(_patrol_point, to.normalized(), delta), data.walk_speed, delta)
	model.play(data.walk_clip, 0.3, 1.0)
	_detect_stuck(delta)


func _detect_stuck(delta: float) -> void:
	if Vector2(velocity.x, velocity.z).length() < 0.3:
		_stuck_t += delta
		if _stuck_t > 1.5:
			_wait = randf_range(1.0, 2.0)
			_enter(State.IDLE)
	else:
		_stuck_t = 0.0


## Checks a few times per second whether the player is visible and in range.
func _look_for_player(delta: float) -> bool:
	_think_t -= delta
	if _think_t > 0.0:
		return false
	_think_t = 0.25
	if not _ensure_target():
		return false
	var to := target.global_position - global_position
	var d := to.length()
	if d > data.detection_radius:
		return false
	to.y = 0.0
	var in_front := facing.dot(to.normalized()) > cos(deg_to_rad(70.0))
	if d > 5.0 and not in_front:
		return false
	if not _line_of_sight(target.call("aim_point")):
		return false
	_aggro()
	return true


func _can_engage() -> bool:
	return _engageable(target)


static func _engageable(t: Node3D) -> bool:
	return t != null and is_instance_valid(t) and t.has_method("can_be_targeted") and bool(t.call("can_be_targeted"))


## Keep the current target if it can still be fought, else switch to the nearest climber who can.
func _ensure_target() -> bool:
	if _can_engage():
		return true
	var t := _nearest_climber(true)
	if t:
		target = t
	return t != null


## The nearest climber (only those that can be fought, if `fightable`), or null.
func _nearest_climber(fightable: bool) -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("climber"):
		var c := n as Node3D
		if c == null or (fightable and not _engageable(c)):
			continue
		var d := global_position.distance_squared_to(c.global_position)
		if d < best_d:
			best_d = d
			best = c
	return best


func _aggro() -> void:
	if state in [State.ALERT, State.CHASE, State.ATTACK, State.HIT, State.STAGGER, State.DEAD]:
		return
	_enter(State.ALERT)
	facing = _flat_dir_to(target.global_position)
	if model.has_clip(data.alert_clip):
		model.play_once(data.alert_clip, 0.15, 1.3)
		_wait = model.clip_length(data.alert_clip) / 1.3 * 0.8
	else:
		_wait = 0.3


# --- Combat states -------------------------------------------------------------------------

func _alert(delta: float) -> void:
	_slow_to_stop(delta, 10.0)
	facing = _flat_dir_to(target.global_position)
	if _state_t >= _wait:
		_enter(State.CHASE)


func _should_give_up() -> bool:
	if not _ensure_target():
		return true
	if global_position.distance_to(home) > data.leash_radius:
		return true
	return global_position.distance_to(target.global_position) > data.lose_radius


func _chase(delta: float) -> void:
	if _should_give_up():
		_give_up()
		return
	since_combat = 0.0
	var to := target.global_position - global_position
	to.y = 0.0
	var d := to.length()
	var dir := to / maxf(d, 0.01)
	facing = dir
	if d <= data.attack_range:
		if _attack_cd <= 0.0 and _take_attack_slot():
			_start_attack()
			return
		_circle(dir, d, delta)
		return
	_steer(_nav_dir(target.global_position, dir, delta), data.run_speed, delta)
	model.play(data.run_clip, 0.2, 1.0)


## In range but waiting for a turn: side-step around the player, keeping a little distance.
func _circle(dir: Vector3, d: float, delta: float) -> void:
	_strafe_t -= delta
	if _strafe_t <= 0.0:
		_strafe_t = randf_range(1.2, 2.5)
		_strafe_dir = -_strafe_dir if randf() < 0.6 else _strafe_dir
	var right := dir.cross(Vector3.UP)
	var back := -dir if d < data.attack_range * 0.7 else Vector3.ZERO
	var move := (right * _strafe_dir + back).normalized()
	_steer(move, data.walk_speed * 1.1, delta)
	if model.has_clip(data.strafe_left_clip):
		model.play(data.strafe_right_clip if _strafe_dir > 0.0 else data.strafe_left_clip, 0.25, 0.6)
	else:
		model.play(data.combat_idle_clip, 0.25)


func _start_attack() -> void:
	_attack = data.attacks[randi() % data.attacks.size()]
	_attack_len = maxf(model.clip_length(_attack.animation), 0.05)
	_enter(State.ATTACK)
	model.play_once(_attack.animation, 0.1, _attack.anim_speed)
	hitbox.begin(self, _attack, data.base_damage)
	AudioManager.play_at("swing_heavy" if _attack.is_heavy else "swing_light", global_position + Vector3.UP, -5.0, 0.85)


func _attacking(delta: float) -> void:
	var a := _attack
	var k := _state_t * a.anim_speed / _attack_len
	if a.tracking and k < a.hit_start * 0.8 and target:
		var want := _flat_dir_to(target.global_position)
		facing = facing.slerp(want, 1.0 - exp(-data.turn_speed * delta)).normalized()
	var lunge_time := a.hit_end * _attack_len / a.anim_speed
	var close := target != null and global_position.distance_to(target.global_position) < 1.3
	if _state_t < lunge_time and not close:
		var u := _state_t / lunge_time
		var speed := a.lunge_distance / lunge_time * 2.0 * (1.0 - u)
		velocity.x = facing.x * speed
		velocity.z = facing.z * speed
	else:
		_slow_to_stop(delta, 12.0)
	if k >= a.hit_start and k <= a.hit_end:
		if hitbox.scan() > 0:
			since_combat = 0.0
	elif k > a.hit_end and hitbox.active:
		hitbox.end()
	if k >= a.recovery_end:
		_attack_cd = data.attack_cooldown * randf_range(0.75, 1.25)
		_enter(State.CHASE)


func _recoil(delta: float) -> void:
	velocity.x = _knockback.x
	velocity.z = _knockback.z
	_knockback = _knockback.lerp(Vector3.ZERO, 1.0 - exp(-7.0 * delta))
	if _state_t >= _wait:
		if _can_engage():
			_enter(State.CHASE)
		else:
			_give_up()


func _give_up() -> void:
	_enter(State.RETURN)


func _return_home(delta: float) -> void:
	health.heal(data.max_health * 0.25 * delta)
	var to := home - global_position
	to.y = 0.0
	if to.length() < 1.0 or _state_t > 20.0:
		health.restore_full()
		_wait = randf_range(1.0, 3.0)
		_enter(State.IDLE)
		return
	_steer(_nav_dir(home, to.normalized(), delta), data.run_speed, delta)
	model.play(data.run_clip, 0.2)


# --- Being hit -----------------------------------------------------------------------------

## Called by the Hurtbox when the player's swing connects.
func take_hit(info: DamageInfo) -> void:
	if state == State.DEAD:
		return
	if state == State.SPAWNING or state == State.RETURN:
		info.result = DamageInfo.Result.IMMUNE
		EventBus.damage_dealt.emit(self, info)
		return
	since_combat = 0.0
	if info.source is Player:
		local_hit = true
	var attacker_in_front := true
	if is_instance_valid(info.source):
		attacker_in_front = facing.dot(_flat_dir_to(info.source.global_position)) > 0.3
	var amount := info.amount
	if state == State.STAGGER:
		amount *= 1.5                      # punish an opening
		info.critical = true
	elif _can_block() and attacker_in_front and randf() < data.block_chance:
		if info.is_heavy:
			info.result = DamageInfo.Result.GUARD_BREAK
			amount *= 0.6
		else:
			info.result = DamageInfo.Result.BLOCKED
			info.final_amount = health.damage(amount * 0.2)
			facing = _flat_dir_to(info.source.global_position) if is_instance_valid(info.source) else facing
			model.play_once(data.block_clip, 0.05, 1.3)
			_knockback = info.direction * info.knockback * 0.3
			_enter(State.HIT)
			_wait = 0.45
			_aggro_from_hit(info)
			EventBus.damage_dealt.emit(self, info)
			return
	info.final_amount = health.damage(amount)
	info.killed = health.is_dead()
	model.flash(Color(1.0, 0.95, 0.85), 0.16)
	EventBus.damage_dealt.emit(self, info)
	if info.killed:
		return
	_aggro_from_hit(info)
	_poise_damage += info.poise_damage
	_poise_regen_t = 2.5
	if info.result == DamageInfo.Result.GUARD_BREAK or _poise_damage >= data.poise:
		_poise_damage = 0.0
		_stagger(data.stagger_time, info)
	elif state != State.ATTACK and state != State.STAGGER:
		_knockback = info.direction * info.knockback
		_enter(State.HIT)
		_wait = 0.35
		model.play_once(data.hit_clip, 0.05, 1.4)


func _can_block() -> bool:
	return data.block_chance > 0.0 and state in [State.IDLE, State.PATROL, State.ALERT, State.CHASE, State.HIT]


func _aggro_from_hit(info: DamageInfo) -> void:
	if _engageable(info.source) and (target == null or state in [State.IDLE, State.PATROL, State.ALERT] or not _can_engage()):
		target = info.source
	if state in [State.IDLE, State.PATROL, State.ALERT]:
		_enter(State.CHASE)


func _stagger(seconds: float, info: DamageInfo = null) -> void:
	_enter(State.STAGGER)
	_wait = seconds
	_knockback = info.direction * info.knockback * 1.3 if info else -facing * 2.0
	var clip_len := model.clip_length(data.stagger_clip)
	model.play_once(data.stagger_clip, 0.05, clip_len / maxf(seconds, 0.1) if clip_len > 0.0 else 1.0)


## The player blocked this enemy's swing at the last moment: a long stagger.
func on_parried() -> void:
	if state == State.DEAD:
		return
	_stagger(data.stagger_time * 1.4)
	model.flash(Color(1.0, 0.85, 0.4), 0.3)


func _regen_poise(delta: float) -> void:
	if _poise_regen_t > 0.0:
		_poise_regen_t -= delta
	elif _poise_damage > 0.0:
		_poise_damage = maxf(0.0, _poise_damage - data.poise * 0.5 * delta)


func _on_died() -> void:
	_enter(State.DEAD)
	collision_layer = 0
	collision_mask = 1
	hurtbox.set_active(false)
	var clips := data.death_clips
	model.play_once(clips[randi() % clips.size()] if not clips.is_empty() else "Death_A", 0.08)
	died.emit(self)
	if credit_local():
		EventBus.enemy_killed.emit(self)
	await get_tree().create_timer(CORPSE_TIME, false).timeout
	var tw := create_tween()
	tw.tween_property(visual, "position:y", -1.6, 1.5)
	tw.tween_callback(queue_free)


## Does this game earn the kill (XP, loot, quest credit)? Always, unless other players fought it
## on the host and the host's player didn't (then their party decides, see NetEnemies).
func credit_local() -> bool:
	if remote_hitters.is_empty() or local_hit:
		return true
	return share_credit.is_valid() and bool(share_credit.call(self))


# --- Helpers -------------------------------------------------------------------------------

func _take_attack_slot() -> bool:
	_attackers = _attackers.filter(func(e): return is_instance_valid(e) and e.state == State.ATTACK)
	if _attackers.size() >= MAX_ATTACKERS:
		return false
	_attackers.append(self)
	return true


func _release_attack_slot() -> void:
	_attackers.erase(self)


## Move toward `dir` at `speed`, pushed apart from nearby enemies so groups do not stack.
func _steer(dir: Vector3, speed: float, delta: float) -> void:
	var push := Vector3.ZERO
	for n in get_tree().get_nodes_in_group("enemy"):
		var other := n as Enemy
		if other == self or other.is_dead():
			continue
		var away := global_position - other.global_position
		away.y = 0.0
		var d := away.length()
		if d < 1.4 and d > 0.01:
			push += away / d * (1.4 - d)
	var want := (dir * speed + push * 2.5)
	var h := Vector3(velocity.x, 0.0, velocity.z).lerp(want, 1.0 - exp(-8.0 * delta))
	velocity.x = h.x
	velocity.z = h.z
	if dir.length() > 0.1 and state != State.CHASE:
		facing = dir.normalized()


## Direction to walk toward `goal`: along the navmesh path when this level has one (dungeons),
## else `straight` (open floors). The path is recomputed a few times per second.
func _nav_dir(goal: Vector3, straight: Vector3, delta: float) -> Vector3:
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_regions(map).is_empty() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return straight
	_path_t -= delta
	if _path_t <= 0.0 or goal.distance_to(_path_goal) > 1.5:
		_path_t = 0.4
		_path_goal = goal
		_path = NavigationServer3D.map_get_path(map, global_position, goal, true)
		_path_i = 0
	while _path_i < _path.size():
		var to := _path[_path_i] - global_position
		to.y = 0.0
		if to.length() > 0.6:
			return to.normalized()
		_path_i += 1
	return straight


func _slow_to_stop(delta: float, rate: float) -> void:
	var h := Vector3(velocity.x, 0.0, velocity.z).lerp(Vector3.ZERO, 1.0 - exp(-rate * delta))
	velocity.x = h.x
	velocity.z = h.z


func _line_of_sight(point: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(aim_point(), point, 1)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _flat_dir_to(point: Vector3) -> Vector3:
	var d := point - global_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.05 else facing
