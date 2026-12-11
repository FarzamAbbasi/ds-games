## In-game HUD: character plate with health and stamina, compass, current zone, zone/floor banners,
## target frame, combat overlay (enemy bars, lock-on marker, damage numbers), a "Saved" mark,
## notifications, controls help and FPS, plus the RPG layer: level and XP bar, skill bar with the
## healing-draught slot, a pickup feed for loot and gold, and the level-up banner.
class_name Hud
extends CanvasLayer

const SAFE := Color(0.55, 0.95, 0.65)
const DANGER := Color(1.0, 0.62, 0.45)
const HELP_AUTO_HIDE := 15.0
## Without a lock, the frame shows the last enemy the player hit for this long.
const TARGET_MEMORY := 6.0
const FEED_LINES := 6
const FEED_SECONDS := 4.0
const LEVEL_UP := Color(1.0, 0.82, 0.35)
const QUEST_COLOUR := Color(0.6, 0.82, 1.0)
const TRACKED_QUESTS := 3

@onready var _name: Label = %NameLabel
@onready var _floor: Label = %FloorLabel
@onready var _health_bar: StatBar = %HealthBar
@onready var _health_text: Label = %HealthText
@onready var _stamina_bar: StatBar = %StaminaBar
@onready var _xp_text: Label = %XpText
@onready var _xp_bar: StatBar = %XpBar
@onready var _action_bar: ActionBar = %ActionBar
@onready var _feed: VBoxContainer = %PickupFeed
## The interact prompt above the action bar: the button's icon, then what it does.
var _prompt: PromptRow
@onready var _tracker: VBoxContainer = %QuestTracker
@onready var _compass: Compass = %Compass
@onready var _zone: Label = %ZoneLabel
@onready var _target_frame: Control = %TargetFrame
@onready var _target_name: Label = %TargetName
@onready var _target_bar: StatBar = %TargetBar
@onready var _overlay: CombatOverlay = %CombatOverlay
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
var boss_bar: BossBar
## Small "Saved" mark in the top-right corner, shown after every save.
var saved_mark: Label
var _saved_tween: Tween
## "☀ 14:20 · Rain" in the top-right corner on outdoor floors.
var clock: Label
var _dialogue_open := false


func _ready() -> void:
	_prompt = PromptRow.new(22, Color(1, 0.95, 0.85), 6)
	_prompt.name = "Prompt"
	_prompt.visible = false
	_prompt.alignment = BoxContainer.ALIGNMENT_CENTER
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.offset_left = -300.0
	_prompt.offset_right = 300.0
	_prompt.offset_top = -214.0
	_prompt.offset_bottom = -174.0
	$Root.add_child(_prompt)
	_banner.modulate.a = 0.0
	_toast.modulate.a = 0.0
	_target_frame.visible = false
	EventBus.current_zone_changed.connect(_on_zone_changed)
	EventBus.player_respawned.connect(_on_respawned)
	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.damage_dealt.connect(_on_damage_dealt)
	EventBus.notice.connect(_on_notice)
	EventBus.loot_picked_up.connect(_on_loot_picked_up)
	EventBus.player_leveled_up.connect(_on_leveled_up)
	EventBus.quest_changed.connect(func(_id: String, _what: String) -> void: refresh_tracker())
	EventBus.dialogue_toggled.connect(_on_dialogue_toggled)
	boss_bar = BossBar.new()
	boss_bar.name = "BossBar"
	_compass.get_parent().add_child(boss_bar)
	EventBus.boss_defeated.connect(_on_boss_defeated)
	EventBus.boss_enraged.connect(_on_boss_enraged)
	saved_mark = Label.new()
	saved_mark.name = "SavedMark"
	saved_mark.text = "✦ Saved"
	saved_mark.add_theme_font_size_override("font_size", 16)
	saved_mark.add_theme_color_override("font_color", Color(0.75, 0.9, 1.0))
	saved_mark.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	saved_mark.add_theme_constant_override("outline_size", 4)
	saved_mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	saved_mark.anchor_left = 1.0
	saved_mark.anchor_right = 1.0
	saved_mark.offset_left = -260.0
	saved_mark.offset_right = -24.0
	saved_mark.offset_top = 48.0
	saved_mark.offset_bottom = 72.0
	saved_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	saved_mark.modulate.a = 0.0
	_banner.get_parent().add_child(saved_mark)
	EventBus.game_saved.connect(_on_game_saved)
	clock = Label.new()
	clock.name = "Clock"
	clock.add_theme_font_size_override("font_size", 17)
	clock.add_theme_color_override("font_color", Color(0.95, 0.93, 0.85))
	clock.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	clock.add_theme_constant_override("outline_size", 4)
	clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	clock.anchor_left = 1.0
	clock.anchor_right = 1.0
	clock.offset_left = -260.0
	clock.offset_right = -24.0
	clock.offset_top = 20.0
	clock.offset_bottom = 44.0
	clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock.visible = false
	_banner.get_parent().add_child(clock)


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
	_action_bar.bind(player)
	player.sheet.changed.connect(_on_sheet_changed)
	_on_sheet_changed(true)
	player.sheet.changed.connect(refresh_tracker)
	refresh_tracker()
	if floor_node.floor_data:
		_floor.text = floor_node.floor_data.title()
		show_banner(floor_node.floor_data.title().to_upper(), floor_node.floor_data.subtitle, Color(1, 0.88, 0.62))


func _process(delta: float) -> void:
	_fps.visible = Settings.show_fps
	if _fps.visible:
		_fps.text = "%d FPS" % Engine.get_frames_per_second()
	_mouse_hint.visible = Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().paused \
			and DisplayServer.get_name() != "headless" and not _dialogue_open and player != null \
			and not player.is_dead() and player.input_enabled
	_update_clock()
	if _help_timer > 0.0:
		_help_timer -= delta
		if _help_timer <= 0.0:
			_help.visible = false
	_recent_t += delta
	_update_target_frame()
	var it := player.focus_interactable if player else null
	_prompt.visible = it != null
	if it:
		_prompt.set_template("{interact}  " + it.prompt_text().replace("{", "(").replace("}", ")"))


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


## Level, XP text and bar. `instant` skips the bar animation (first bind).
func _on_sheet_changed(instant := false) -> void:
	var sheet := player.sheet
	if sheet.level >= CharacterSheet.MAX_LEVEL:
		_xp_text.text = "Lv %d   (max level)" % sheet.level
		_xp_bar.set_ratio(1.0, true)
		return
	var need := sheet.xp_to_next()
	var points := "   +%d points (I)" % sheet.attribute_points if sheet.attribute_points > 0 else ""
	_xp_text.text = "Lv %d   %d / %d XP%s" % [sheet.level, sheet.xp, need, points]
	_xp_bar.set_ratio(float(sheet.xp) / need if need > 0 else 0.0, instant)


# --- Loot, notices, level-up ---------------------------------------------------------------

## One line in the pickup feed at the right edge; it fades out after a few seconds.
func feed(text: String, colour := Color(1, 1, 1)) -> Label:
	var line := Label.new()
	line.text = text
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_theme_color_override("font_color", colour)
	line.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	line.add_theme_constant_override("outline_size", 5)
	line.add_theme_font_size_override("font_size", 17)
	_feed.add_child(line)
	while _feed.get_child_count() > FEED_LINES:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	var tw := line.create_tween()
	tw.tween_interval(FEED_SECONDS)
	tw.tween_property(line, "modulate:a", 0.0, 0.8)
	tw.tween_callback(line.queue_free)
	return line


func _on_loot_picked_up(item: ItemInstance, amount: int) -> void:
	if item == null:
		feed("+%d gold" % amount, Color(1, 0.82, 0.3))
	elif amount > 1:
		feed("%s  x%d" % [item.display_name(), amount], item.colour())
	else:
		var tier := ("  (%s)" % Rarity.name_of(item.rarity)) if item.item.is_equipment() else ""
		feed(item.display_name() + tier, item.colour())


## kind: "warning" -> centre toast, "xp" -> feed in gold, "quest" -> feed in blue,
## anything else -> feed in white.
func _on_notice(text: String, kind: String) -> void:
	match kind:
		"warning":
			toast(text, 2.5)
		"xp":
			feed(text, Color(0.95, 0.85, 0.55))
		"quest":
			feed(text, QUEST_COLOUR)
		_:
			feed(text)


func _on_leveled_up(new_level: int) -> void:
	show_banner("LEVEL %d" % new_level, "+%d attribute points. Press I (Share) to spend them." %
			CharacterSheet.POINTS_PER_LEVEL, LEVEL_UP)
	_xp_bar.flash()


# --- Quests and conversations --------------------------------------------------------------

## Active quests (up to 3) with their objectives; finished objectives in green, a quest ready to
## hand in shows where to go.
func refresh_tracker() -> void:
	for c in _tracker.get_children():
		_tracker.remove_child(c)
		c.queue_free()
	var quests := GameState.quests
	var shown := 0
	for id in quests.active_ids():
		if shown >= TRACKED_QUESTS:
			break
		shown += 1
		var q := ItemDB.get_quest(id)
		_tracker.add_child(_tracker_line(q.title, 18, Color(1, 0.86, 0.5)))
		if quests.status(id) == QuestLog.Status.READY:
			_tracker.add_child(_tracker_line("  " + (q.turn_in_text if q.turn_in_text != "" else "Return to the quest giver"), 15, Color(0.6, 1, 0.65)))
		else:
			for i in q.objectives.size():
				var done := quests.objective_done(id, i)
				_tracker.add_child(_tracker_line(("  ✓ " if done else "  · ") + quests.objective_line(id, i), 15,
						Color(0.6, 0.9, 0.6) if done else Color(0.92, 0.92, 0.95)))
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 6)
		_tracker.add_child(gap)


func _tracker_line(text: String, size_px: int, colour: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 5)
	return l


## Lines currently in the tracker (tests read this).
func tracker_text() -> String:
	var parts := PackedStringArray()
	for c in _tracker.get_children():
		if c is Label:
			parts.append((c as Label).text)
	return "\n".join(parts)


## Time of day and weather (outdoor floors only).
func _update_clock() -> void:
	var f := get_parent() as FloorBase
	clock.visible = f != null and f.atmosphere != null
	if not clock.visible:
		return
	var h := GameState.time_of_day
	var icon := "☀" if h >= 6.0 and h < 19.0 else "☾"
	var w := GameState.weather
	clock.text = "%s %s%s" % [icon, Atmosphere.clock_text(h), "" if w == "clear" else "  ·  " + w.capitalize()]


func _on_dialogue_toggled(open: bool) -> void:
	_dialogue_open = open
	_action_bar.visible = not open
	_help.visible = _help.visible and not open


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
	if e != null and boss_bar and boss_bar.visible and e == boss_bar.boss:
		e = null                  # the boss bar already shows it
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


func _on_respawned(reason: String) -> void:
	if reason == "fell":
		toast("You fell from the edge of the floor. The Waystone pulled you back.")
	elif reason == "defeated":
		toast("You wake at the Waystone. Not everyone in the Spire gets a second chance.", 4.5)
	else:
		toast("You were returned to the Waystone.")


func _on_game_saved(_slot: int, reason: String) -> void:
	saved_mark.text = "✦ Rested and saved" if reason == "waystone" else "✦ Saved"
	if _saved_tween:
		_saved_tween.kill()
	_saved_tween = create_tween()
	_saved_tween.tween_property(saved_mark, "modulate:a", 1.0, 0.25)
	_saved_tween.tween_interval(1.8)
	_saved_tween.tween_property(saved_mark, "modulate:a", 0.0, 0.6)


func _on_boss_enraged(b: Node3D) -> void:
	show_banner("ENRAGED", "%s will not fall quietly." % (b as Enemy).display_name(), Color(1.0, 0.4, 0.3))


func _on_boss_defeated(b: Node3D) -> void:
	var data := (b as Enemy).data as BossData if b is Enemy else null
	var sub := "%s has fallen." % (b as Enemy).display_name() if b is Enemy else ""
	if data and data.unlocks_floor > 0:
		sub += "  The way to Floor %d is open." % data.unlocks_floor
	show_banner("VICTORY", sub, Color(1.0, 0.85, 0.4))
