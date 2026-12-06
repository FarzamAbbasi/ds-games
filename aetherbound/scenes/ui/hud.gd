## In-game HUD: character plate with health and stamina, compass, current zone, zone/floor banners,
## target frame, combat overlay (enemy bars, lock-on marker, damage numbers), defeat screen,
## notifications, controls help and FPS. XP and level arrive with Milestone 3.
class_name Hud
extends CanvasLayer

const SAFE := Color(0.55, 0.95, 0.65)
const DANGER := Color(1.0, 0.62, 0.45)
const HELP_AUTO_HIDE := 15.0
## Without a lock, the frame shows the last enemy the player hit for this long.
const TARGET_MEMORY := 6.0

@onready var _name: Label = %NameLabel
@onready var _floor: Label = %FloorLabel
@onready var _health_bar: StatBar = %HealthBar
@onready var _health_text: Label = %HealthText
@onready var _stamina_bar: StatBar = %StaminaBar
@onready var _compass: Compass = %Compass
@onready var _zone: Label = %ZoneLabel
@onready var _target_frame: Control = %TargetFrame
@onready var _target_name: Label = %TargetName
@onready var _target_bar: StatBar = %TargetBar
@onready var _overlay: CombatOverlay = %CombatOverlay
@onready var _death: Control = %DeathOverlay
@onready var _banner: Control = %Banner
@onready var _banner_title: Label = %BannerTitle
@onready var _banner_sub: Label = %BannerSubtitle
@onready var _toast: Label = %Toast
@onready var _help: Control = %HelpPanel
@onready var _fps: Label = %FpsLabel
@onready var _mouse_hint: Label = %MouseHint

var current_zone: AreaZone
var player: Player
var _banners: Array = []          # pending [title, subtitle, colour] (at most one)
var _banner_busy := false
var _help_timer := HELP_AUTO_HIDE
var _toast_tween: Tween
var _recent_target: Enemy
var _recent_t := INF
var _frame_enemy: Enemy


func _ready() -> void:
	_banner.modulate.a = 0.0
	_toast.modulate.a = 0.0
	_death.modulate.a = 0.0
	_death.visible = false
	_target_frame.visible = false
	EventBus.current_zone_changed.connect(_on_zone_changed)
	EventBus.player_respawned.connect(_on_respawned)
	EventBus.player_died.connect(_on_player_died)
	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.damage_dealt.connect(_on_damage_dealt)


func bind(floor_node: FloorBase) -> void:
	player = floor_node.player
	_name.text = GameState.character_name
	_compass.camera_rig = player.camera_rig
	_compass.player = player
	_overlay.player = player
	player.health.changed.connect(_on_health_changed)
	player.stamina.changed.connect(_on_stamina_changed)
	player.stamina.exhausted.connect(_stamina_bar.flash)
	_on_health_changed(player.health.current, player.health.max_health)
	_health_bar.set_ratio(player.health.ratio(), true)
	_stamina_bar.set_ratio(player.stamina.ratio(), true)
	if floor_node.floor_data:
		_floor.text = floor_node.floor_data.title()
		show_banner(floor_node.floor_data.title().to_upper(), floor_node.floor_data.subtitle, Color(1, 0.88, 0.62))


func _process(delta: float) -> void:
	_fps.visible = Settings.show_fps
	if _fps.visible:
		_fps.text = "%d FPS" % Engine.get_frames_per_second()
	_mouse_hint.visible = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().paused \
			and DisplayServer.get_name() != "headless"
	if _help_timer > 0.0:
		_help_timer -= delta
		if _help_timer <= 0.0:
			_help.visible = false
	_recent_t += delta
	_update_target_frame()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_help"):
		_help.visible = not _help.visible
		_help_timer = 0.0


# --- Player bars ---------------------------------------------------------------------------

func _on_health_changed(current: float, maximum: float) -> void:
	_health_bar.set_ratio(current / maximum if maximum > 0.0 else 0.0)
	_health_text.text = "%d / %d" % [ceili(current), int(maximum)]


func _on_stamina_changed(current: float, maximum: float) -> void:
	_stamina_bar.set_ratio(current / maximum if maximum > 0.0 else 0.0)


# --- Target frame --------------------------------------------------------------------------

## Name, level and health of the locked target, or of the last enemy the player hit.
func target_enemy() -> Enemy:
	if player and player.lock_target and is_instance_valid(player.lock_target):
		return player.lock_target
	if _recent_target and is_instance_valid(_recent_target) and not _recent_target.is_dead() \
			and _recent_t < TARGET_MEMORY:
		return _recent_target
	return null


func _update_target_frame() -> void:
	var e := target_enemy()
	_target_frame.visible = e != null
	if e == null:
		_frame_enemy = null
		return
	_target_name.text = "%s   Lv %d" % [e.display_name(), e.level()]
	_target_bar.set_ratio(e.health.ratio(), e != _frame_enemy)
	_frame_enemy = e


func _on_damage_dealt(target: Node3D, info: DamageInfo) -> void:
	if target is Enemy and info.source is Player:
		_recent_target = target
		_recent_t = 0.0


# --- Zones ---------------------------------------------------------------------------------

func _on_zone_changed(zone: AreaZone, previous: AreaZone) -> void:
	current_zone = zone
	_zone.text = ("%s  ·  Safe Zone" if zone.is_safe_zone else "%s  ·  Danger") % zone.zone_name
	_zone.add_theme_color_override("font_color", SAFE if zone.is_safe_zone else DANGER)
	var sub := zone.description
	if previous and previous.is_safe_zone and not zone.is_safe_zone:
		sub = "You have left the safe zone. Stay alert."
	show_banner(zone.zone_name.to_upper(), sub, SAFE if zone.is_safe_zone else Color(1, 0.88, 0.62))


# --- Banners, toasts, defeat ---------------------------------------------------------------

## Big centred title that fades in and out. While one is showing, only the newest request
## waits behind it, so moving quickly between zones never shows stale names.
func show_banner(title: String, subtitle: String, colour: Color) -> void:
	_banners = [[title, subtitle, colour]]
	if not _banner_busy:
		_next_banner()


func _next_banner() -> void:
	if _banners.is_empty():
		_banner_busy = false
		return
	_banner_busy = true
	var b: Array = _banners.pop_front()
	_banner_title.text = b[0]
	_banner_sub.text = b[1]
	_banner_title.add_theme_color_override("font_color", b[2])
	var tw := create_tween()
	tw.tween_property(_banner, "modulate:a", 1.0, 0.6)
	tw.tween_interval(2.4)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.8)
	tw.finished.connect(_next_banner)


func toast(text: String, seconds := 3.5) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, "modulate:a", 1.0, 0.25)
	_toast_tween.tween_interval(seconds)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)


func _on_enemy_killed(enemy: Node3D) -> void:
	if enemy is Enemy:
		toast("%s defeated" % (enemy as Enemy).display_name(), 2.5)


func _on_player_died() -> void:
	_death.visible = true
	var tw := create_tween()
	tw.tween_interval(0.6)
	tw.tween_property(_death, "modulate:a", 1.0, 1.2)


func _on_respawned(reason: String) -> void:
	if reason == "fell":
		toast("You fell from the edge of the floor. The Waystone pulled you back.")
	elif reason == "defeated":
		var tw := create_tween()
		tw.tween_property(_death, "modulate:a", 0.0, 0.8)
		tw.tween_callback(func(): _death.visible = false)
		toast("You wake at the Waystone. Not everyone in the Spire gets a second chance.", 4.5)
	else:
		toast("You were returned to the Waystone.")
