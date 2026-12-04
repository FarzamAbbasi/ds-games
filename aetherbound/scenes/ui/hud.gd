## In-game HUD (Milestone 1): character plate, compass, current zone, zone/floor banners,
## notifications, controls help and FPS. Health/stamina/XP bars arrive with their systems
## in Milestones 2-3; nothing is shown before it actually works.
class_name Hud
extends CanvasLayer

const SAFE := Color(0.55, 0.95, 0.65)
const DANGER := Color(1.0, 0.62, 0.45)
const HELP_AUTO_HIDE := 15.0

@onready var _name: Label = %NameLabel
@onready var _floor: Label = %FloorLabel
@onready var _compass: Compass = %Compass
@onready var _zone: Label = %ZoneLabel
@onready var _banner: Control = %Banner
@onready var _banner_title: Label = %BannerTitle
@onready var _banner_sub: Label = %BannerSubtitle
@onready var _toast: Label = %Toast
@onready var _help: Control = %HelpPanel
@onready var _fps: Label = %FpsLabel
@onready var _mouse_hint: Label = %MouseHint

var current_zone: AreaZone
var _zones: Array[AreaZone] = []
var _banners: Array = []          # pending [title, subtitle, colour] (at most one)
var _banner_busy := false
var _help_timer := HELP_AUTO_HIDE
var _toast_tween: Tween


func _ready() -> void:
	_banner.modulate.a = 0.0
	_toast.modulate.a = 0.0
	EventBus.zone_entered.connect(_on_zone_entered)
	EventBus.zone_exited.connect(_on_zone_exited)
	EventBus.player_respawned.connect(_on_respawned)


func bind(floor_node: FloorBase) -> void:
	_name.text = GameState.character_name
	_compass.camera_rig = floor_node.player.camera_rig
	_compass.player = floor_node.player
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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_help"):
		_help.visible = not _help.visible
		_help_timer = 0.0


func _on_zone_entered(zone: AreaZone) -> void:
	if not _zones.has(zone):
		_zones.append(zone)
	_refresh_zone(null)


func _on_zone_exited(zone: AreaZone) -> void:
	_zones.erase(zone)
	_refresh_zone(zone)


func _refresh_zone(left: AreaZone) -> void:
	var top: AreaZone = null
	for z in _zones:
		if top == null or z.zone_priority > top.zone_priority:
			top = z
	if top == current_zone or top == null:
		return
	current_zone = top
	_zone.text = ("%s  ·  Safe Zone" if top.is_safe_zone else "%s  ·  Danger") % top.zone_name
	_zone.add_theme_color_override("font_color", SAFE if top.is_safe_zone else DANGER)
	var sub := top.description
	if left and left.is_safe_zone and not top.is_safe_zone:
		sub = "You have left the safe zone. Stay alert."
	show_banner(top.zone_name.to_upper(), sub, SAFE if top.is_safe_zone else Color(1, 0.88, 0.62))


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


func _on_respawned(reason: String) -> void:
	if reason == "fell":
		toast("You fell from the edge of the floor. The Waystone pulled you back.")
	else:
		toast("You were returned to the Waystone.")
