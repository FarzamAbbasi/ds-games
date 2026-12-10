## A multiplayer client's copy of an enemy the host runs (see NetEnemies).
## It has no AI. It is drawn where the host's snapshots put it, 0.12 s in the past and
## interpolated, with the host's animation and health. Everything else in this game treats it as
## an ordinary Enemy: lock-on, health bars, the boss bar (for a boss), damage numbers.
## - The local player's hits on it go to the host (`take_hit`), which applies them to the real
##   enemy; a parry does the same (`on_parried`).
## - It dies when the host says so. The XP, loot and quest credit come only with the host's
##   credit message (`credit`): everyone who hit it, and their party in the scene, earns the kill.
class_name NetEnemy
extends Enemy

## How far behind the newest snapshot the drawing runs, in seconds.
const DELAY := 0.12
## A jump longer than this between snapshots is a respawn or teleport: no interpolation.
const SNAP_DISTANCE := 8.0
## Snapshot flags.
const FLAG_DEAD := 1
const FLAG_ENGAGED := 2
const FLAG_ENRAGED := 4
const FLAG_FIGHTING := 8

var net_id := 0
var session: NetSession
## When the host last sent this enemy (NetEnemies drops copies it stops sending).
var last_seen := 0.0
## Boss copies: what the boss bar shows.
var boss: BossData
var phase := 0
var engaged := false
var enraged := false
var credited := false

var _snaps: Array = []        # [time, position, yaw], oldest first
var _clock := 0.0


func _ready() -> void:
	super()
	boss = data as BossData


# --- What the boss bar asks a boss ---------------------------------------------------------

func current_phase() -> BossPhase:
	if boss == null or boss.phases.is_empty():
		return null
	return boss.phases[clampi(phase, 0, boss.phases.size() - 1)]


func enrage_in() -> float:
	return INF


# --- From the host -------------------------------------------------------------------------

## One snapshot entry: [net_id, data path, position, yaw, clip, upper clip, health ratio, flags, phase].
func push(e: Array) -> void:
	var pos: Vector3 = e[2]
	var yaw := float(e[3])
	if _snaps.is_empty() or pos.distance_to(_snaps.back()[1]) > SNAP_DISTANCE:
		_snaps.clear()
		global_position = pos
		visual.rotation.y = yaw
	_snaps.append([_clock, pos, yaw])
	if _snaps.size() > 20:
		_snaps.pop_front()
	var ratio := clampf(float(e[6]), 0.0, 1.0)
	if not is_equal_approx(health.current, ratio * health.max_health):
		health.current = ratio * health.max_health
		health.changed.emit(health.current, health.max_health)
	var flags := int(e[7])
	if flags & FLAG_FIGHTING or ratio < 1.0:
		since_combat = 0.0
	if flags & FLAG_DEAD:
		remote_die()
	elif state != State.DEAD:
		model.apply_clip_state(String(e[4]), String(e[5]))
	if boss and state != State.DEAD:
		var was := engaged
		engaged = flags & FLAG_ENGAGED != 0
		enraged = flags & FLAG_ENRAGED != 0
		if int(e[8]) != phase:
			phase = int(e[8])
			if engaged:
				EventBus.boss_phase_changed.emit(self, phase)
		if engaged and not was:
			EventBus.boss_engaged.emit(self)
		elif was and not engaged:
			EventBus.boss_reset.emit(self)


## The host's enemy died.
func remote_die() -> void:
	if state == State.DEAD:
		return
	_enter(State.DEAD)
	collision_layer = 0
	hurtbox.set_active(false)
	health.current = 0.0
	health.changed.emit(0.0, health.max_health)
	var clips := data.death_clips
	model.play_once(clips[randi() % clips.size()] if not clips.is_empty() else "Death_A", 0.08)
	if boss:
		engaged = false
		# The host's credit (if this player earned it) normally follows at once; without one,
		# end the boss fight here so the bar and the music stop.
		await get_tree().create_timer(1.5, false).timeout
		if is_inside_tree() and not credited:
			EventBus.boss_reset.emit(self)


## The host says this player earned the kill: XP, loot and quest credit, as for a local kill.
func credit() -> void:
	if credited:
		return
	credited = true
	remote_die()
	died.emit(self)
	EventBus.enemy_killed.emit(self)
	if boss:
		EventBus.boss_defeated.emit(self)


# --- Local player ---------------------------------------------------------------------------

## The local player's swing reached this copy: tell the host. The damage number shows the raw
## amount (the host decides about blocks).
func take_hit(info: DamageInfo) -> void:
	if state == State.DEAD:
		return
	since_combat = 0.0
	local_hit = true
	if session:
		session.send_hit(net_id, [info.amount, info.poise_damage, info.knockback, info.is_heavy, info.direction])
	info.final_amount = int(round(info.amount))
	model.flash(Color(1.0, 0.95, 0.85), 0.16)
	EventBus.damage_dealt.emit(self, info)


## The local player parried this enemy's swing.
func on_parried() -> void:
	if state == State.DEAD:
		return
	if session:
		session.send_parry(net_id)
	model.flash(Color(1.0, 0.85, 0.4), 0.3)


func _on_died() -> void:
	pass                         # death comes from the host (remote_die / credit)


# --- Drawing --------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_clock += delta
	if _snaps.is_empty():
		return
	var t := _clock - DELAY
	while _snaps.size() > 2 and float(_snaps[1][0]) <= t:
		_snaps.pop_front()
	var a: Array = _snaps[0]
	if _snaps.size() == 1 or t <= float(a[0]):
		_place(a[1], a[2])
		return
	var b: Array = _snaps[1]
	var span := maxf(float(b[0]) - float(a[0]), 0.001)
	var f := clampf((t - float(a[0])) / span, 0.0, 1.0)
	_place((a[1] as Vector3).lerp(b[1], f), lerp_angle(float(a[2]), float(b[2]), f))


func _place(pos: Vector3, yaw: float) -> void:
	var dt := get_physics_process_delta_time()
	if dt > 0.0:
		velocity = (pos - global_position) / dt
	global_position = pos
	visual.rotation.y = yaw
	facing = Vector3(sin(yaw), 0.0, cos(yaw))
