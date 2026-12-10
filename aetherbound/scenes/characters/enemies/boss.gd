## A boss: an Enemy driven by BossData. It stands dormant until the player comes close, then
## wakes (immune while it rises) and fights in phases:
## - Each phase has its own speed, damage and attack rate, and special attacks: a ground slam
##   (a telegraphed circle around itself) and a bone nova (circles that land under the player).
## - Crossing a phase threshold makes it roar (immune) and may raise minions.
## - After BossData.enrage_time seconds it enrages: harder, faster, more specials.
## - Its swings don't flinch it (only a parry or a broken poise does).
## - If the player dies or leaves the arena it walks home, heals and resets to phase 1.
## - On death it reports EventBus.boss_defeated; GameState sets the defeat flag and unlocks
##   the next floor.
## EventBus.boss_engaged / boss_phase_changed / boss_enraged / boss_reset drive the HUD boss bar.
class_name Boss
extends Enemy

signal phase_changed(index: int)

var boss: BossData
var phase := 0
var engaged := false
var enraged := false
var fight_time := 0.0
## Minions raised in this fight (freed on reset and death).
var adds: Array[Enemy] = []
## "", "awaken", "roar", "slam" or "nova" while a scripted action runs.
var special := ""

var _special_cd := 4.0
var _special_spawned := 0
var _special_next := 0.0
var _special_len := 0.0
var _aoes: Array[AoeTelegraph] = []
var _aura: OmniLight3D
var _eye_mat: StandardMaterial3D
var _base_run := 0.0
var _base_walk := 0.0
var _base_cooldown := 0.0


func _ready() -> void:
	# Each boss tweaks its own copy (tempo changes per phase).
	data = data.duplicate()
	boss = data as BossData
	assert(boss != null and not boss.phases.is_empty(), "Boss needs BossData with phases")
	super()
	add_to_group("boss")
	_base_run = boss.run_speed
	_base_walk = boss.walk_speed
	_base_cooldown = boss.attack_cooldown
	_aura = OmniLight3D.new()
	_aura.omni_range = 7.0
	_aura.light_energy = 1.4
	_aura.shadow_enabled = false
	_aura.position.y = boss.body_height * 0.65
	visual.add_child(_aura)
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_eye_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	for m in model.find_children("*Eyes*", "MeshInstance3D", true, false):
		model.set_base_overlay(m as MeshInstance3D, _eye_mat)
	# Stand guard facing the arena entrance (-Z in dungeon layouts) until woken.
	facing = Vector3.FORWARD
	visual.rotation.y = atan2(facing.x, facing.z)
	_apply_phase_look(0)
	_apply_tempo()


func current_phase() -> BossPhase:
	return boss.phases[phase]


func damage_multiplier() -> float:
	return current_phase().damage_multiplier * (boss.enrage_damage if enraged else 1.0)


## Seconds until it enrages (INF when it never does or already has).
func enrage_in() -> float:
	if boss.enrage_time <= 0.0 or enraged:
		return INF
	return maxf(0.0, boss.enrage_time - fight_time)


func is_immune() -> bool:
	return special == "awaken" or special == "roar" or state == State.RETURN


# --- Main loop additions -------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	super(delta)
	if not engaged or state == State.DEAD:
		return
	fight_time += delta
	_special_cd -= delta
	adds = adds.filter(func(e): return is_instance_valid(e) and not e.is_dead())
	if not enraged and boss.enrage_time > 0.0 and fight_time >= boss.enrage_time:
		_enrage()
	var want := boss.phase_for(health.ratio())
	if want > phase and special != "roar" and state != State.RETURN:
		_enter_phase(want)


func _idle(delta: float) -> void:
	# No patrol: a boss holds its ground, dormant, until someone comes close.
	_slow_to_stop(delta, 10.0)
	facing = Vector3.FORWARD
	var dormant := boss.dormant_clip if model.has_clip(boss.dormant_clip) else data.idle_clip
	model.play(dormant, 0.3)
	_look_for_player(delta)


func _aggro() -> void:
	if engaged or state == State.DEAD:
		return
	engaged = true
	fight_time = 0.0
	_special_cd = 5.0
	_ensure_target()
	EventBus.boss_engaged.emit(self)
	_enter(State.ALERT)
	special = "awaken"
	facing = _flat_dir_to(target.global_position) if target else facing
	if model.has_clip(boss.awaken_clip):
		model.play_once(boss.awaken_clip, 0.1, 1.2)
		_wait = model.clip_length(boss.awaken_clip) / 1.2
	else:
		_wait = 1.0


func _aggro_from_hit(info: DamageInfo) -> void:
	if not engaged:
		_aggro()
	else:
		super(info)


func _alert(delta: float) -> void:
	if engaged and _should_give_up():
		special = ""
		_give_up()
		return
	super(delta)
	if state != State.ALERT and (special == "awaken" or special == "roar"):
		special = ""


func _should_give_up() -> bool:
	if not _ensure_target():
		return true
	return target.global_position.distance_to(home) > boss.arena_radius


func _give_up() -> void:
	if engaged:
		_reset_fight()
	super()


func _take_attack_slot() -> bool:
	return true                 # a boss never waits for a turn


# --- Attacks -------------------------------------------------------------------------------

func _chase(delta: float) -> void:
	if engaged and _special_cd <= 0.0 and _can_engage() and not _should_give_up() and _try_special():
		return
	super(delta)


func _start_attack() -> void:
	var pool: Array[AttackData] = current_phase().attacks if not current_phase().attacks.is_empty() else data.attacks
	_attack = pool[randi() % pool.size()]
	_attack_len = maxf(model.clip_length(_attack.animation), 0.05)
	_enter(State.ATTACK)
	model.play_once(_attack.animation, 0.1, _attack.anim_speed)
	hitbox.begin(self, _attack, data.base_damage * damage_multiplier())


func _attacking(delta: float) -> void:
	match special:
		"slam":
			_slamming(delta)
		"nova":
			_casting(delta)
		_:
			super(delta)


func _try_special() -> bool:
	var ph := current_phase()
	var d := global_position.distance_to(target.global_position)
	var can_slam := ph.slam and d < ph.slam_radius + 1.5
	var can_nova := ph.nova_count > 0
	if not can_slam and not can_nova:
		return false
	if can_slam and (not can_nova or randf() < 0.55):
		_begin_slam(ph)
	else:
		_begin_nova(ph)
	_special_cd = ph.special_cooldown * (0.65 if enraged else 1.0)
	return true


## Leap and smash: a circle around the boss fills, then bursts as the axe lands.
func _begin_slam(ph: BossPhase) -> void:
	_enter(State.ATTACK)
	special = "slam"
	var clip_len := model.clip_length(boss.slam_clip)
	# The axe lands a little past halfway through the clip: time it to the telegraph.
	var speed := clip_len * 0.55 / ph.slam_telegraph if clip_len > 0.0 else 1.0
	model.play_once(boss.slam_clip, 0.1, speed)
	_special_len = ph.slam_telegraph + 0.7
	_spawn_aoe(global_position, ph.slam_radius, ph.slam_telegraph, ph.slam_damage)


func _slamming(delta: float) -> void:
	_slow_to_stop(delta, 14.0)
	if _state_t >= _special_len or not _can_engage():
		_end_special()


## Raise the dead: circles land under the player one after another.
func _begin_nova(ph: BossPhase) -> void:
	_enter(State.ATTACK)
	special = "nova"
	_special_spawned = 0
	_special_next = 0.35
	_special_len = 0.35 + ph.nova_interval * (ph.nova_count - 1) + ph.nova_telegraph + 0.4
	if model.has_clip(boss.cast_clip):
		model.play_once(boss.cast_clip, 0.15, 0.9)


func _casting(delta: float) -> void:
	_slow_to_stop(delta, 14.0)
	var ph := current_phase()
	if target:
		facing = _flat_dir_to(target.global_position)
	if _special_spawned < ph.nova_count and _state_t >= _special_next and target:
		var tv: Variant = target.get("velocity")
		var v: Vector3 = tv if tv is Vector3 else Vector3.ZERO
		var lead := Vector3(v.x, 0.0, v.z) * 0.35
		_spawn_aoe(target.global_position + lead, ph.nova_radius, ph.nova_telegraph, ph.nova_damage)
		_special_spawned += 1
		_special_next += ph.nova_interval
	if _state_t >= _special_len or not _can_engage():
		_end_special()


func _end_special() -> void:
	special = ""
	_attack_cd = data.attack_cooldown * 0.5
	_enter(State.CHASE)


func _spawn_aoe(pos: Vector3, r: float, wait: float, mult: float) -> void:
	var a := AoeTelegraph.spawn(get_parent(), pos, r, wait, data.base_damage * mult * damage_multiplier(), self)
	a.colour = Color(1.0, 0.15, 0.1) if enraged else Color(1.0, 0.35, 0.15)
	_aoes.append(a)
	a.tree_exiting.connect(func(): _aoes.erase(a))
	EventBus.aoe_spawned.emit(a)


# --- Phases --------------------------------------------------------------------------------

func _enter_phase(index: int) -> void:
	phase = index
	var ph := current_phase()
	_apply_tempo()
	_apply_phase_look(index)
	_enter(State.ALERT)
	special = "roar"
	_special_cd = 3.0
	if model.has_clip(boss.roar_clip):
		model.play_once(boss.roar_clip, 0.1, 1.1)
		_wait = minf(model.clip_length(boss.roar_clip) / 1.1, 2.4)
	else:
		_wait = 1.5
	model.flash(ph.aura_colour, 0.6)
	for i in ph.summon_count:
		_summon(ph.summon_data, i, ph.summon_count)
	phase_changed.emit(index)
	EventBus.boss_phase_changed.emit(self, index)
	EventBus.notice.emit("%s: %s" % [data.display_name, ph.phase_name], "warning")


func _summon(minion: EnemyData, i: int, n: int) -> void:
	if minion == null:
		return
	var e := (load(EnemySpawner.ENEMY_SCENE) as PackedScene).instantiate() as Enemy
	e.data = minion.duplicate() as EnemyData
	e.data.detection_radius = 30.0
	e.data.leash_radius = boss.arena_radius + 4.0
	e.data.loot_table = null                  # raised bones carry nothing
	e.data.xp_reward = int(minion.xp_reward * 0.5)
	e.rise_on_spawn = true
	var angle := TAU * float(i) / float(n) + 0.6
	var pos := global_position + Vector3(cos(angle), 0.0, sin(angle)) * 4.0
	get_parent().add_child(e)
	e.global_position = pos
	e.home = home
	if target:
		e.facing = (target.global_position - pos).normalized()
	adds.append(e)


func _enrage() -> void:
	enraged = true
	_apply_tempo()
	_aura.light_color = Color(1.0, 0.15, 0.1)
	_aura.light_energy = 2.6
	_eye_mat.albedo_color = Color(1.0, 0.2, 0.1)
	model.flash(Color(1.0, 0.2, 0.1), 0.8)
	EventBus.boss_enraged.emit(self)
	EventBus.notice.emit("%s is enraged!" % data.display_name, "warning")


func _apply_tempo() -> void:
	var ph := current_phase()
	var fast := boss.enrage_speed if enraged else 1.0
	data.run_speed = _base_run * ph.speed_multiplier * fast
	data.walk_speed = _base_walk * ph.speed_multiplier * fast
	data.attack_cooldown = _base_cooldown * ph.cooldown_multiplier * (0.75 if enraged else 1.0)


func _apply_phase_look(index: int) -> void:
	var c := boss.phases[index].aura_colour
	if _aura and not enraged:
		_aura.light_color = c
	if _eye_mat and not enraged:
		_eye_mat.albedo_color = c


# --- Hits, reset, death --------------------------------------------------------------------

func take_hit(info: DamageInfo) -> void:
	if state != State.DEAD and is_immune():
		info.result = DamageInfo.Result.IMMUNE
		EventBus.damage_dealt.emit(self, info)
		return
	var before := state
	super(info)
	# Bosses don't flinch from ordinary hits: keep fighting (the flash still shows the hit).
	if state == State.HIT and info.result == DamageInfo.Result.HIT and before in [State.CHASE, State.ALERT]:
		_enter(State.CHASE)


func on_parried() -> void:
	if special != "":
		return                  # specials can't be parried
	super()


func _reset_fight() -> void:
	engaged = false
	enraged = false
	fight_time = 0.0
	phase = 0
	special = ""
	_apply_tempo()
	_apply_phase_look(0)
	_clear_fight()
	EventBus.boss_reset.emit(self)


func _clear_fight() -> void:
	for a in _aoes.duplicate():
		if is_instance_valid(a):
			a.queue_free()
	_aoes.clear()
	for e in adds:
		if is_instance_valid(e) and not e.is_dead():
			e.queue_free()
	adds.clear()


func _on_died() -> void:
	engaged = false
	special = ""
	_clear_fight()
	_aura.light_energy = 0.4
	EventBus.boss_defeated.emit(self)
	super()
