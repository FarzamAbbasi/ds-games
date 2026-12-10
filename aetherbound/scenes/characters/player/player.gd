## Player character controller.
## States: GROUND (idle/walk/run/sprint/strafe), AIR (jump/fall), DODGE (roll with invulnerability),
## ATTACK (light combo / heavy / skill / drinking), BLOCK (guard + parry), HIT (flinch / guard
## break), DEAD. Health and stamina live in child components; hits arrive through the Hurtbox ->
## take_hit(). Numbers (health, stamina, damage, defence, attack speed) come from the
## CharacterSheet in GameState.character, so levels, attributes and gear change them.
class_name Player
extends CharacterBody3D

enum State { GROUND, AIR, DODGE, ATTACK, BLOCK, HIT, DEAD }

## Fraction of damage that gets through a successful block.
const BLOCK_PASS_SHIELD := 0.1
const BLOCK_PASS_WEAPON := 0.3

@export_group("Speeds (m/s)")
@export var walk_speed := 2.3
@export var run_speed := 5.6
@export var sprint_speed := 8.6
@export var strafe_speed := 4.2          # top speed while locked on
@export var block_move_speed := 1.8
@export var acceleration := 12.0
@export var deceleration := 16.0
@export var air_control := 0.3
@export var turn_sharpness := 12.0

@export_group("Jump")
@export var jump_velocity := 7.8
@export var coyote_time := 0.12          # can still jump this long after walking off a ledge
@export var jump_buffer := 0.12          # a jump pressed this long before landing still counts

@export_group("Dodge")
@export var dodge_distance := 5.0
@export var dodge_time := 0.5
@export var dodge_cooldown := 0.2
## Seconds from the start of a roll during which hits miss.
@export var dodge_invulnerability := 0.32
@export var dodge_stamina := 22.0

@export_group("Stamina")
@export var sprint_stamina_per_second := 14.0
## Stamina lost per point of damage absorbed by blocking.
@export var guard_stamina_per_damage := 1.6

@export_group("Combat")
## Blocking within this many seconds of raising the guard parries the hit.
@export var parry_window := 0.2
## Total angle in front of the player that a block covers.
@export var block_angle_deg := 140.0
@export var hit_stun := 0.42
@export var guard_break_stun := 0.9
## Light attacks chain if the next one is pressed within this long after the previous ends.
@export var combo_grace := 0.35
@export var lock_range := 22.0
@export var soft_target_range := 4.0
@export var light_combo_1h: Array[AttackData] = []
@export var heavy_1h: AttackData
@export var light_combo_2h: Array[AttackData] = []
@export var heavy_2h: AttackData
## Skill bar, in slot order (keys 1-4 / Square, Triangle, D-pad left, D-pad right).
@export var skills: Array[SkillData] = []
## Played while drinking a healing draught.
@export var drink_attack: AttackData

@export_group("Encumbrance")
## Movement speed multiplier while carrying more than the carry capacity.
@export var overburdened_speed := 0.75
var state := State.GROUND
var facing := Vector3.FORWARD            # flat direction the character model faces
var is_sprinting := false
var input_enabled := true
## True during cutscenes: no input, and nothing can hurt the player.
var cinematic := false
## Name of whatever hit the player last (the death screen says what felled them).
var last_hit_by := ""
## Footstep sound family ("grass" or "stone"); FloorBase sets it from FloorData.footsteps.
var footstep_surface := "grass"
var _step_dist := 0.0
## True inside a safe zone (towns): enemies cannot hurt the player there.
var in_safe_zone := false
var lock_target: Enemy = null
## Index of the next light attack in the combo.
var combo_index := 0
var current_attack: AttackData
## The character's progression and gear (GameState.character).
var sheet: CharacterSheet
## Seconds until each skill slot is ready again.
var skill_cooldowns: Array[float] = []
## Per-hit damage of the current attack (weapon damage x skill bonus).
var _attack_damage := 0.0
var _attack_speed := 1.0
var _potion_cd := 0.0

var _coyote := 0.0
var _jump_buffered := 0.0
var _dodge_t := 0.0
var _dodge_dir := Vector3.FORWARD
var _dodge_cd := 0.0
var _land_t := 0.0
var _attack_t := 0.0
var _attack_len := 1.0
var _attack_target: Node3D = null
var _queued := ""                        # "light", "heavy" or "dodge" pressed during an attack
var _hit_connected := false
var _combo_t := 0.0
var _block_t := 0.0
var _block_anim_t := 0.0
var _hit_t := 0.0
var _knockback := Vector3.ZERO
var _sprint_locked := false
var _lock_lost_t := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
## The Interactable the interact button would use right now (the HUD shows its prompt).
var focus_interactable: Interactable

@onready var visual: Node3D = $Visual
@onready var model: KnightModel = $Visual/KnightModel
@onready var camera_rig: CameraRig = $CameraRig
@onready var health: HealthComponent = $Health
@onready var stamina: StaminaComponent = $Stamina
@onready var hitbox: Hitbox = $Visual/Hitbox
@onready var hurtbox: Hurtbox = $Hurtbox


func _ready() -> void:
	add_to_group("climber")
	sheet = GameState.character
	skill_cooldowns.resize(skills.size())
	skill_cooldowns.fill(0.0)
	_apply_sheet(true)
	sheet.changed.connect(_apply_sheet)
	sheet.equipment_changed.connect(_refresh_model)
	_refresh_model()
	EventBus.player_leveled_up.connect(_on_leveled_up)
	EventBus.current_zone_changed.connect(_on_zone_changed)
	hitbox.hit_landed.connect(_on_hit_landed)
	health.died.connect(_on_died)
	camera_rig.target_switch_requested.connect(_switch_target)


# --- Queries -------------------------------------------------------------------------------

func uses_greatsword() -> bool:
	return sheet.weapon_kind() == "2h_sword"


func has_shield() -> bool:
	return sheet.has_shield()


## Push the sheet's derived stats into the components. `refill` fills health and stamina.
func _apply_sheet(refill := false) -> void:
	health.set_max(sheet.max_health(), refill)
	stamina.max_stamina = sheet.max_stamina()
	stamina.current = stamina.max_stamina if refill else minf(stamina.current, stamina.max_stamina)
	stamina.regen_per_second = 32.0 * sheet.stamina_regen_multiplier()
	stamina.changed.emit(stamina.current, stamina.max_stamina)


func _refresh_model() -> void:
	model.apply_options(sheet.appearance())
	model.set_weapon_glow(sheet.weapon_glow())


func _on_leveled_up(_level: int) -> void:
	_apply_sheet(true)
	model.flash(Color(1.0, 0.85, 0.4), 0.6)


func is_dead() -> bool:
	return state == State.DEAD


## Can enemies pick a fight with this player? (Not while dead, in a safe zone or in a cutscene.)
func can_be_targeted() -> bool:
	return not is_dead() and not in_safe_zone and not cinematic


func is_invulnerable() -> bool:
	return state == State.DODGE and _dodge_t < dodge_invulnerability


func light_combo() -> Array[AttackData]:
	return light_combo_2h if uses_greatsword() else light_combo_1h


func heavy_attack() -> AttackData:
	return heavy_2h if uses_greatsword() else heavy_1h


## Point enemies aim at and the HUD measures from.
func aim_point() -> Vector3:
	return global_position + Vector3.UP * 1.1


# --- Spawning ------------------------------------------------------------------------------

## Place the player at `xform` (a spawn marker) and reset motion and camera.
func teleport_to(xform: Transform3D) -> void:
	global_position = xform.origin
	velocity = Vector3.ZERO
	_knockback = Vector3.ZERO
	var fwd := -xform.basis.z
	fwd.y = 0.0
	facing = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	visual.rotation.y = atan2(facing.x, facing.z)
	if state != State.DEAD:
		if state == State.BLOCK:
			_end_block()
		hitbox.end()
		state = State.GROUND
	_dodge_t = 0.0
	camera_rig.snap_to_target(atan2(-facing.x, -facing.z))


## Bring the player back after defeat (FloorBase calls this, then moves them to the Waystone).
func revive() -> void:
	health.restore_full()
	stamina.restore_full()
	stamina.regen_multiplier = 1.0
	state = State.GROUND
	_hit_t = 0.0
	hurtbox.set_active(true)
	model.play_once("Idle", 0.0)


# --- Main loop -----------------------------------------------------------------------------

func _move_input() -> Vector2:
	if not input_enabled or state == State.DEAD:
		return Vector2.ZERO
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")


## True on the frame `action` was pressed, ignoring the click that captures the mouse.
func _pressed(action: String) -> bool:
	if not input_enabled or state == State.DEAD or not Input.is_action_just_pressed(action):
		return false
	return not (action == "attack_light" and camera_rig.just_captured_mouse())


func _physics_process(delta: float) -> void:
	var input := _move_input()
	var wish := camera_rig.direction_from_input(input)
	_coyote = coyote_time if is_on_floor() else maxf(0.0, _coyote - delta)
	_jump_buffered = maxf(0.0, _jump_buffered - delta)
	_dodge_cd = maxf(0.0, _dodge_cd - delta)
	_potion_cd = maxf(0.0, _potion_cd - delta)
	for i in skill_cooldowns.size():
		skill_cooldowns[i] = maxf(0.0, skill_cooldowns[i] - delta)
	_land_t = maxf(0.0, _land_t - delta)
	_block_anim_t = maxf(0.0, _block_anim_t - delta)
	if _combo_t > 0.0:
		_combo_t -= delta
		if _combo_t <= 0.0:
			combo_index = 0
	_update_interaction()
	# Cross is both jump and interact: with something in reach, it interacts instead.
	var interacted := false
	if focus_interactable and _pressed("interact"):
		interacted = focus_interactable.interact(self)
	if _pressed("jump") and not interacted and not (focus_interactable and Input.is_action_just_pressed("interact")):
		_jump_buffered = jump_buffer
	if _pressed("lock_target"):
		toggle_lock()
	_update_lock(delta)

	match state:
		State.GROUND, State.AIR:
			_locomotion(delta, wish, input.length())
		State.DODGE:
			_dodging(delta)
		State.ATTACK:
			_attacking(delta, wish)
		State.BLOCK:
			_blocking(delta, wish)
		State.HIT:
			_staggered(delta)
		State.DEAD:
			_slow_to_stop(delta, 6.0)

	if not is_on_floor():
		velocity.y -= _gravity * delta
	var was_airborne := state == State.AIR
	move_and_slide()

	if state == State.AIR and is_on_floor() and velocity.y <= 0.0:
		state = State.GROUND
		if was_airborne:
			_land_t = 0.22
			model.play_once("Jump_Land", 0.05)
			AudioManager.play_at("land", global_position, -6.0)
			Effects.dust(get_parent(), global_position, 0.8)
	elif state == State.GROUND and not is_on_floor() and _coyote <= 0.0:
		state = State.AIR
	_footsteps(delta)
	_face(delta)
	_animate()


## A footstep sound every stride while walking or running on the ground.
func _footsteps(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	if not is_on_floor() or speed < 1.0 or not (state == State.GROUND or state == State.BLOCK):
		_step_dist = 0.0
		return
	_step_dist += speed * delta
	var stride := 2.3 if is_sprinting else 1.6
	if _step_dist >= stride:
		_step_dist -= stride
		AudioManager.play_at("step_" + footstep_surface, global_position, -12.0 if speed < 4.0 else -8.0)


# --- Interaction ---------------------------------------------------------------------------

## Pick the closest usable Interactable in reach, preferring the ones the player faces.
func _update_interaction() -> void:
	focus_interactable = null
	if not input_enabled or state != State.GROUND:
		return
	var best_score := INF
	for n in get_tree().get_nodes_in_group("interactable"):
		var it := n as Interactable
		if it == null or not it.is_visible_in_tree() or not it.can_interact(self):
			continue
		var to := it.focus_point() - global_position
		if absf(to.y) > 2.5:
			continue
		to.y = 0.0
		var d := to.length()
		if d > it.radius:
			continue
		var score := d - (facing.dot(to / d) if d > 0.05 else 1.0) * 0.8
		if score < best_score:
			best_score = score
			focus_interactable = it


# --- Locomotion ----------------------------------------------------------------------------

func _locomotion(delta: float, wish: Vector3, amount: float) -> void:
	var walking := Input.is_action_pressed("walk") or amount < 0.55
	if _sprint_locked and stamina.ratio() > 0.3:
		_sprint_locked = false
	var heavy := sheet.is_overburdened()
	is_sprinting = input_enabled and Input.is_action_pressed("sprint") and amount > 0.5 \
			and state == State.GROUND and not _sprint_locked and not heavy
	var locked := lock_target != null and not is_sprinting
	var speed := walk_speed if walking else (sprint_speed if is_sprinting else run_speed)
	if locked:
		speed = minf(speed, strafe_speed)
	if heavy:
		speed *= overburdened_speed
	var target := wish.normalized() * speed * minf(1.0, amount / 0.55 if walking else 1.0)
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var rate := (acceleration if target.length() > horizontal.length() else deceleration)
	if state == State.AIR:
		rate *= air_control
	horizontal = horizontal.lerp(target, 1.0 - exp(-rate * delta))
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if locked:
		facing = _flat_dir_to(lock_target.global_position, facing)
	elif wish.length() > 0.1:
		facing = wish.normalized()
	if is_sprinting and horizontal.length() > 1.0:
		stamina.drain(sprint_stamina_per_second * delta)
		if stamina.is_empty():
			_sprint_locked = true
	camera_rig.sprint_fov_kick = 1.0 if is_sprinting else 0.0

	if state != State.GROUND:
		return
	if _jump_buffered > 0.0 and (is_on_floor() or _coyote > 0.0):
		_jump_buffered = 0.0
		_coyote = 0.0
		velocity.y = jump_velocity
		state = State.AIR
		model.play_once("Jump_Start", 0.08, 1.4)
	elif _pressed("dodge"):
		_try_dodge(wish)
	elif _pressed("attack_light"):
		_start_attack(false, wish)
	elif _pressed("attack_heavy"):
		_start_attack(true, wish)
	elif _pressed("use_potion"):
		drink_potion()
	elif _skill_pressed() >= 0:
		use_skill(_skill_pressed(), wish)
	elif input_enabled and Input.is_action_pressed("block") and is_on_floor():
		_start_block()


func _slow_to_stop(delta: float, rate: float) -> void:
	var h := Vector3(velocity.x, 0.0, velocity.z).lerp(Vector3.ZERO, 1.0 - exp(-rate * delta))
	velocity.x = h.x
	velocity.z = h.z


# --- Dodge ---------------------------------------------------------------------------------

func _try_dodge(wish: Vector3) -> bool:
	if _dodge_cd > 0.0 or not is_on_floor():
		return false
	if not stamina.try_spend(dodge_stamina * (2.0 if sheet.is_overburdened() else 1.0)):
		return false
	_start_dodge(wish)
	AudioManager.play_at("dodge", global_position, -4.0)
	Effects.dust(get_parent(), global_position, 1.0)
	return true


func _start_dodge(wish: Vector3) -> void:
	hitbox.end()
	state = State.DODGE
	_dodge_t = 0.0
	_dodge_dir = wish.normalized() if wish.length() > 0.1 else facing
	is_sprinting = false
	camera_rig.sprint_fov_kick = 0.0
	var clip := "Dodge_Forward"
	if lock_target:
		# Keep facing the target and roll in the requested direction.
		facing = _flat_dir_to(lock_target.global_position, facing)
		var right := facing.cross(Vector3.UP)
		var f := _dodge_dir.dot(facing)
		var s := _dodge_dir.dot(right)
		if absf(s) > absf(f):
			clip = "Dodge_Right" if s > 0.0 else "Dodge_Left"
		elif f < 0.0:
			clip = "Dodge_Backward"
	else:
		facing = _dodge_dir
	visual.rotation.y = atan2(facing.x, facing.z)
	model.play_once(clip, 0.05, model.clip_length(clip) / dodge_time)


func _dodging(delta: float) -> void:
	_dodge_t += delta
	var k := clampf(_dodge_t / dodge_time, 0.0, 1.0)
	# Burst of speed that eases out; the integral over the roll equals dodge_distance.
	var speed := dodge_distance / dodge_time * 2.0 * (1.0 - k)
	velocity.x = _dodge_dir.x * speed
	velocity.z = _dodge_dir.z * speed
	if k >= 1.0:
		state = State.GROUND if is_on_floor() else State.AIR
		_dodge_cd = dodge_cooldown


# --- Attacks -------------------------------------------------------------------------------

func _start_attack(heavy: bool, wish: Vector3) -> bool:
	var combo := light_combo()
	if (not heavy and combo.is_empty()) or (heavy and heavy_attack() == null):
		return false
	var data: AttackData = heavy_attack() if heavy else combo[combo_index % combo.size()]
	if not stamina.try_spend(data.stamina_cost):
		return false
	combo_index = 0 if heavy else (combo_index + 1) % combo.size()
	_combo_t = 0.0
	_begin_attack(data, sheet.damage(), wish)
	return true


## Play `data` as an attack. Stamina has already been paid by the caller.
func _begin_attack(data: AttackData, damage: float, wish: Vector3) -> void:
	is_sprinting = false
	camera_rig.sprint_fov_kick = 0.0
	state = State.ATTACK
	current_attack = data
	_attack_t = 0.0
	_attack_len = maxf(model.clip_length(data.animation), 0.05)
	_attack_speed = data.anim_speed * sheet.attack_speed()
	_attack_damage = damage
	_queued = ""
	_hit_connected = false
	if data.tracking or data.damage_multiplier > 0.0:
		_aim_attack(wish)
	model.play_once(data.animation, 0.06, _attack_speed)
	hitbox.begin(self, data, damage)
	if damage > 0.0:
		AudioManager.play_at("swing_heavy" if data.is_heavy else "swing_light", global_position + Vector3.UP, -3.0)


# --- Skills and consumables ----------------------------------------------------------------

## Index of the skill key pressed this frame, or -1.
func _skill_pressed() -> int:
	for i in mini(skills.size(), 4):
		if _pressed("skill_%d" % (i + 1)):
			return i
	return -1


## Why skill `index` cannot be used right now, or "" if it can.
func skill_error(index: int) -> String:
	if index < 0 or index >= skills.size() or skills[index] == null:
		return "No skill in that slot."
	var skill := skills[index]
	if sheet.level < skill.unlock_level:
		return "%s unlocks at level %d." % [skill.display_name, skill.unlock_level]
	if skill_cooldowns[index] > 0.0:
		return "%s is not ready (%.0f s)." % [skill.display_name, ceilf(skill_cooldowns[index])]
	if skill.stamina_cost > 0.0 and stamina.is_empty():
		return "Not enough stamina."
	return ""


## Use skill slot `index`. Returns "" on success or the reason it failed (also shown on the HUD).
func use_skill(index: int, wish := Vector3.ZERO) -> String:
	var err := skill_error(index)
	if err == "" and not (state == State.GROUND or state == State.BLOCK):
		err = "You can't do that right now."
	if err != "":
		EventBus.notice.emit(err, "warning")
		return err
	var skill := skills[index]
	if skill.stamina_cost > 0.0 and not stamina.try_spend(skill.stamina_cost):
		EventBus.notice.emit("Not enough stamina.", "warning")
		return "Not enough stamina."
	if state == State.BLOCK:
		_end_block()
	skill_cooldowns[index] = skill.cooldown
	combo_index = 0
	AudioManager.play_at("skill", global_position + Vector3.UP, -2.0)
	Effects.burst(get_parent(), global_position + Vector3.UP, skill.icon_colour, 24)
	if skill.heal_fraction > 0.0:
		health.heal(health.max_health * skill.heal_fraction)
	if skill.stamina_fraction > 0.0:
		stamina.current = minf(stamina.max_stamina, stamina.current + stamina.max_stamina * skill.stamina_fraction)
		stamina.changed.emit(stamina.current, stamina.max_stamina)
	var attack := skill.attack_for(sheet.weapon_kind())
	if attack:
		_begin_attack(attack, sheet.damage() * skill.damage_bonus, wish)
	if skill.heal_fraction > 0.0 or skill.stamina_fraction > 0.0:
		model.flash(skill.icon_colour, 0.5)
	return ""


## Drink a healing draught: the one in pack slot `index`, or the strongest one when -1.
## Returns "" or the reason it failed (also shown on the HUD).
func drink_potion(index := -1) -> String:
	if index < 0:
		index = sheet.best_potion_index()
	var err := ""
	if index < 0:
		err = "You have no healing draughts."
	elif sheet.inventory[index] == null or (sheet.inventory[index] as ItemInstance).item.heal_amount <= 0.0:
		err = "That can't be drunk."
	elif _potion_cd > 0.0 or not (state == State.GROUND or state == State.BLOCK):
		err = "You can't drink right now."
	elif health.current >= health.max_health:
		err = "You are already at full health."
	if err != "":
		EventBus.notice.emit(err, "warning")
		return err
	var potion := sheet.remove_at(index, 1)
	if state == State.BLOCK:
		_end_block()
	health.heal(potion.item.heal_amount)
	_potion_cd = 1.0
	AudioManager.play_at("drink", global_position + Vector3.UP, -2.0)
	if drink_attack:
		_begin_attack(drink_attack, 0.0, Vector3.ZERO)
	model.flash(Color(0.4, 1.0, 0.5), 0.4)
	return ""


## Face the locked target, else the nearest enemy in the direction the player is pushing (soft
## lock, mostly for controllers), else the input direction.
func _aim_attack(wish: Vector3) -> void:
	_attack_target = lock_target
	var look := wish.normalized() if wish.length() > 0.1 else facing
	if _attack_target == null:
		_attack_target = _soft_target(look)
	if _attack_target:
		facing = _flat_dir_to(_attack_target.global_position, facing)
	else:
		facing = look
	visual.rotation.y = atan2(facing.x, facing.z)


func _soft_target(look: Vector3) -> Enemy:
	var best: Enemy = null
	var best_score := INF
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as Enemy
		if e == null or not e.is_targetable():
			continue
		var to := e.global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d > soft_target_range or d < 0.01:
			continue
		var angle := look.angle_to(to / d)
		if angle > deg_to_rad(60.0):
			continue
		var score := d + angle * 2.0
		if score < best_score:
			best_score = score
			best = e
	return best


func _attacking(delta: float, wish: Vector3) -> void:
	var a := current_attack
	_attack_t += delta
	var k := _attack_t * _attack_speed / _attack_len
	if k > 0.1:
		if _pressed("attack_light"):
			_queued = "light"
		elif _pressed("attack_heavy"):
			_queued = "heavy"
		elif _pressed("dodge"):
			_queued = "dodge"

	# Turn toward the target during the wind-up, then commit.
	if a.tracking and k < a.hit_start and is_instance_valid(_attack_target):
		var want := _flat_dir_to(_attack_target.global_position, facing)
		facing = facing.slerp(want, 1.0 - exp(-10.0 * delta)).normalized()

	# Step forward until the hit window closes; stop short of the target instead of pushing it.
	var lunge_time := minf(a.hit_end, a.recovery_end) * _attack_len / _attack_speed
	var close := is_instance_valid(_attack_target) and \
			global_position.distance_to(_attack_target.global_position) < 1.5
	if _attack_t < lunge_time and not close and a.lunge_distance > 0.0:
		var u := _attack_t / lunge_time
		var speed := a.lunge_distance / lunge_time * 2.0 * (1.0 - u)
		velocity.x = facing.x * speed
		velocity.z = facing.z * speed
	else:
		_slow_to_stop(delta, 14.0)

	if k >= a.hit_start and k <= a.hit_end:
		hitbox.scan()
	elif k > a.hit_end and hitbox.active:
		hitbox.end()

	if k >= a.hit_end and _queued != "":
		var next := _queued
		_queued = ""
		hitbox.end()
		if next == "dodge":
			state = State.GROUND
			if not _try_dodge(wish):
				state = State.ATTACK
			else:
				return
		elif _start_attack(next == "heavy", wish):
			return

	if k >= a.recovery_end:
		hitbox.end()
		state = State.GROUND
		_combo_t = combo_grace


func _on_hit_landed(_hurtbox: Hurtbox, info: DamageInfo) -> void:
	if _hit_connected:
		return
	_hit_connected = true
	var blocked := info.result == DamageInfo.Result.BLOCKED
	HitStop.apply(get_tree(), 0.03 if blocked else current_attack.hit_stop)
	camera_rig.shake(0.1 if blocked else (0.3 if current_attack.is_heavy else 0.16))


# --- Blocking ------------------------------------------------------------------------------

func _start_block() -> void:
	state = State.BLOCK
	_block_t = 0.0
	is_sprinting = false
	camera_rig.sprint_fov_kick = 0.0
	stamina.regen_multiplier = 0.35
	model.play_once("Block", 0.08, 2.0)
	_block_anim_t = 0.18


func _end_block() -> void:
	stamina.regen_multiplier = 1.0
	if state == State.BLOCK:
		state = State.GROUND


func _blocking(delta: float, wish: Vector3) -> void:
	_block_t += delta
	var target := wish.normalized() * block_move_speed * minf(1.0, wish.length())
	var h := Vector3(velocity.x, 0.0, velocity.z).lerp(target, 1.0 - exp(-acceleration * delta))
	velocity.x = h.x
	velocity.z = h.z
	if lock_target:
		facing = _flat_dir_to(lock_target.global_position, facing)
	else:
		facing = camera_rig.direction_from_input(Vector2(0.0, -1.0)).normalized()
	if not input_enabled or not Input.is_action_pressed("block"):
		_end_block()
	elif _pressed("attack_light"):
		_end_block()
		_start_attack(false, wish)
	elif _pressed("attack_heavy"):
		_end_block()
		_start_attack(true, wish)
	elif _pressed("dodge"):
		_end_block()
		_try_dodge(wish)


# --- Taking damage -------------------------------------------------------------------------

## Called by the Hurtbox when an enemy's swing connects.
func take_hit(info: DamageInfo) -> void:
	if state == State.DEAD:
		return
	if is_instance_valid(info.source) and info.source.has_method("display_name"):
		last_hit_by = info.source.display_name()
	if in_safe_zone or cinematic:
		info.result = DamageInfo.Result.IMMUNE
		_report(info)
		return
	if is_invulnerable():
		info.result = DamageInfo.Result.EVADED
		_report(info)
		return
	info.amount *= sheet.damage_taken_multiplier()          # armour
	var to_attacker := -info.direction
	if is_instance_valid(info.source):
		to_attacker = _flat_dir_to(info.source.global_position, to_attacker)
	var guarded := state == State.BLOCK and not info.unblockable \
			and facing.dot(to_attacker) > cos(deg_to_rad(block_angle_deg * 0.5))
	if guarded:
		_guard(info)
		return
	info.final_amount = health.damage(info.amount)
	info.killed = health.is_dead()
	_report(info)
	model.flash(Color(1.0, 0.3, 0.25), 0.22)
	camera_rig.shake(0.3)
	if not info.killed:
		_knockback = info.direction * info.knockback
		_enter_hit(hit_stun, "Hit_A")


func _guard(info: DamageInfo) -> void:
	if _block_t <= parry_window:
		info.result = DamageInfo.Result.PARRIED
		if is_instance_valid(info.source) and info.source.has_method("on_parried"):
			info.source.on_parried()
		model.play_once("Block_Hit", 0.05, 1.4)
		_block_anim_t = 0.35
		HitStop.apply(get_tree(), 0.12)
		camera_rig.shake(0.3)
		_report(info)
		return
	var cost := info.amount * guard_stamina_per_damage * (1.6 if info.is_heavy else 1.0)
	if stamina.current >= cost:
		stamina.drain(cost)
		info.result = DamageInfo.Result.BLOCKED
		info.final_amount = health.damage(info.amount * (BLOCK_PASS_SHIELD if has_shield() else BLOCK_PASS_WEAPON))
		info.killed = health.is_dead()
		model.play_once("Block_Hit", 0.05, 1.3)
		_block_anim_t = 0.4
		_knockback = info.direction * info.knockback * 0.5
		velocity.x = _knockback.x
		velocity.z = _knockback.z
		camera_rig.shake(0.15)
		_report(info)
		return
	# Not enough stamina to hold the guard: it breaks and the player is left open.
	stamina.drain(stamina.current)
	_end_block()
	info.result = DamageInfo.Result.GUARD_BREAK
	info.final_amount = health.damage(info.amount * 0.5)
	info.killed = health.is_dead()
	_report(info)
	if not info.killed:
		_knockback = info.direction * info.knockback
		_enter_hit(guard_break_stun, "Hit_B")


func _report(info: DamageInfo) -> void:
	EventBus.damage_dealt.emit(self, info)


func _enter_hit(seconds: float, clip: String) -> void:
	hitbox.end()
	if state == State.BLOCK:
		_end_block()
	state = State.HIT
	_hit_t = seconds
	_queued = ""
	model.play_once(clip, 0.05, model.clip_length(clip) / maxf(seconds + 0.15, 0.1))


func _staggered(delta: float) -> void:
	_hit_t -= delta
	velocity.x = _knockback.x
	velocity.z = _knockback.z
	_knockback = _knockback.lerp(Vector3.ZERO, 1.0 - exp(-8.0 * delta))
	if _hit_t <= 0.0:
		state = State.GROUND


func _on_died() -> void:
	hitbox.end()
	stamina.regen_multiplier = 1.0
	state = State.DEAD
	is_sprinting = false
	camera_rig.sprint_fov_kick = 0.0
	_set_lock(null)
	hurtbox.set_active(false)
	model.play_once("Death_A", 0.1)
	EventBus.player_died.emit()


func _on_zone_changed(zone: AreaZone, _previous: AreaZone) -> void:
	in_safe_zone = zone != null and zone.is_safe_zone


# --- Lock-on -------------------------------------------------------------------------------

## Lock on to the best visible enemy, or release the lock. With nothing to lock on to, the
## camera swings behind the player instead.
func toggle_lock() -> void:
	if lock_target:
		_set_lock(null)
		return
	var candidates := lock_candidates()
	if candidates.is_empty():
		camera_rig.recenter(atan2(-facing.x, -facing.z))
		return
	_set_lock(candidates[0])


## Visible, living enemies within lock_range, best first (closest to the screen centre, then nearest).
func lock_candidates() -> Array[Enemy]:
	var cam := camera_rig.camera()
	var fwd := -cam.global_transform.basis.z
	var scored := []
	for n in get_tree().get_nodes_in_group("enemy"):
		var e := n as Enemy
		if e == null or not e.is_targetable():
			continue
		var p := e.aim_point()
		var d := global_position.distance_to(p)
		if d > lock_range or not cam.is_position_in_frustum(p) or not _line_of_sight(p):
			continue
		scored.append([fwd.angle_to((p - cam.global_position).normalized()) * 8.0 + d * 0.15, e])
	scored.sort_custom(func(a, b): return a[0] < b[0])
	var result: Array[Enemy] = []
	for s in scored:
		result.append(s[1])
	return result


func _set_lock(target: Enemy) -> void:
	if target == lock_target:
		return
	lock_target = target
	_lock_lost_t = 0.0
	camera_rig.lock_target = target
	EventBus.lock_target_changed.emit(target)


func _update_lock(delta: float) -> void:
	if lock_target == null:
		return
	var valid := is_instance_valid(lock_target) and lock_target.is_targetable() \
			and global_position.distance_to(lock_target.global_position) < lock_range * 1.3
	if valid and not _line_of_sight(lock_target.aim_point()):
		_lock_lost_t += delta
		valid = _lock_lost_t < 1.5
	else:
		_lock_lost_t = 0.0
	if not valid:
		# Target died or got away: move to the next one if there is one.
		lock_target = null
		var next := lock_candidates()
		_set_lock(next[0] if not next.is_empty() else null)
		if next.is_empty():
			camera_rig.lock_target = null
			EventBus.lock_target_changed.emit(null)


## Flick the camera stick / mouse sideways while locked to switch to the next enemy on that side.
func _switch_target(direction: int) -> void:
	if lock_target == null:
		return
	var cam := camera_rig.camera()
	var current_x := cam.unproject_position(lock_target.aim_point()).x
	var best: Enemy = null
	var best_dx := INF
	for e in lock_candidates():
		if e == lock_target:
			continue
		var dx := (cam.unproject_position(e.aim_point()).x - current_x) * direction
		if dx > 0.0 and dx < best_dx:
			best_dx = dx
			best = e
	if best:
		_set_lock(best)


func _line_of_sight(point: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.5, point, 1)
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _flat_dir_to(point: Vector3, fallback: Vector3) -> Vector3:
	var d := point - global_position
	d.y = 0.0
	return d.normalized() if d.length() > 0.05 else fallback


# --- Presentation --------------------------------------------------------------------------

func _face(delta: float) -> void:
	if state == State.DODGE or state == State.DEAD or state == State.HIT:
		return
	var goal := atan2(facing.x, facing.z)            # the KayKit model faces +Z
	var sharp := turn_sharpness * (1.6 if state == State.ATTACK else 1.0)
	visual.rotation.y = lerp_angle(visual.rotation.y, goal, 1.0 - exp(-sharp * delta))


func _animate() -> void:
	match state:
		State.DODGE, State.ATTACK, State.HIT, State.DEAD:
			return
		State.BLOCK:
			if _block_anim_t > 0.0:
				return
			var bv := Vector3(velocity.x, 0.0, velocity.z)
			if bv.length() < 0.4:
				model.play("Blocking", 0.12)
				return
			# Moving with the guard up: the legs walk while the arms hold the guard.
			var right := facing.cross(Vector3.UP)
			var f := bv.dot(facing)
			var s := bv.dot(right)
			var legs := "Walking_A"
			var rate := clampf(bv.length() / 1.6, 0.6, 1.4)
			if absf(s) > absf(f):
				legs = "Running_Strafe_Right" if s > 0.0 else "Running_Strafe_Left"
				rate *= 0.55
			elif f < 0.0:
				legs = "Walking_Backwards"
			model.play_layered(legs, "Blocking", rate)
		State.AIR:
			if model.current_clip() != "Jump_Start" or velocity.y < 1.0:
				model.play("Jump_Idle", 0.25)
		State.GROUND:
			if _land_t > 0.0:
				return
			var v := Vector3(velocity.x, 0.0, velocity.z)
			var h := v.length()
			if h < 0.35:
				model.play("Idle", 0.25)
				return
			if lock_target and not is_sprinting:
				var right := facing.cross(Vector3.UP)
				var f := v.dot(facing)
				var s := v.dot(right)
				if absf(s) > absf(f):
					model.play("Running_Strafe_Right" if s > 0.0 else "Running_Strafe_Left", 0.2, clampf(h / 4.0, 0.6, 1.3))
					return
				if f < 0.0:
					model.play("Walking_Backwards", 0.2, clampf(h / 2.0, 0.8, 1.6))
					return
			if h < 3.0:
				model.play("Walking_A", 0.25, clampf(h / 2.0, 0.6, 1.5))
			elif is_sprinting:
				model.play("Running_B", 0.2, clampf(h / 7.5, 0.9, 1.4))
			else:
				model.play("Running_A", 0.2, clampf(h / 5.6, 0.8, 1.3))
