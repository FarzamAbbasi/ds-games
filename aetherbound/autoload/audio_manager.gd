## All game audio. Creates the Music, SFX, Ambience and UI buses under Master and applies the
## volume settings. It plays:
##   - sound effects, positional (AudioStreamPlayer3D pool) or flat (AudioStreamPlayer pool);
##     `play("hit")` picks a random variant (hit_1, hit_2, ...) when they exist
##   - music, cross-fading between two players; the track follows the scene (FloorData.music_*),
##     the zone (a safe zone plays the town theme) and boss fights
##   - an ambience loop per scene (FloorData.ambience), with rain on top while it rains
##   - a click on every button press, connected automatically
## Gameplay sounds come from EventBus (hits, blocks, deaths, level-ups, loot, quests, saves,
## bosses) and from direct calls (swings, footsteps, dodges, doors, chests, levers, AoE).
## Every sound is synthesised by tools/make_audio.py (original, no samples).
extends Node

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"
const AMBIENCE_DIR := "res://assets/audio/ambience/"
const BUSES := ["Music", "SFX", "Ambience", "UI"]
const VOICES_3D := 24
const VOICES_2D := 10
const MUSIC_DB := -9.0
const AMBIENCE_DB := -12.0

## Track currently wanted ("" = silence) and the one actually playing.
var music_track := ""
var ambience_track := ""
var weather_track := ""
## Log of the last sounds started (name), newest last; tests read it.
var recent: Array[String] = []

var _streams := {}                  # name -> AudioStream (null when missing)
var _variants := {}                 # base name -> Array[String]
var _pool3d: Array[AudioStreamPlayer3D] = []
var _pool2d: Array[AudioStreamPlayer] = []
var _next3d := 0
var _next2d := 0
var _music: Array[AudioStreamPlayer] = []
var _music_live := 0
var _ambience: AudioStreamPlayer
var _weather: AudioStreamPlayer
var _boss_active := false
var _scene_music := ""              # what the current scene plays outside boss fights
var _town_music := ""
var _wild_music := ""
## False with the Dummy audio driver (headless tests): sounds are chosen and logged but not
## started, since playbacks still queued on the audio thread at exit would be reported as leaks.
var _audible := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_audible = AudioServer.get_driver_name() != "Dummy" and DisplayServer.get_name() != "headless"
	for bus in BUSES:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
	apply_volumes()
	Settings.changed.connect(apply_volumes)
	_index_variants()
	for i in VOICES_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = "SFX"
		p.unit_size = 6.0
		p.max_distance = 60.0
		p.attenuation_filter_cutoff_hz = 9000.0
		add_child(p)
		_pool3d.append(p)
	for i in VOICES_2D:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool2d.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)
		_music.append(m)
	_ambience = AudioStreamPlayer.new()
	_ambience.bus = "Ambience"
	add_child(_ambience)
	_weather = AudioStreamPlayer.new()
	_weather.bus = "Ambience"
	_weather.volume_db = -80.0
	add_child(_weather)
	get_tree().node_added.connect(_on_node_added)
	SceneLoader.scene_changed.connect(func(_s: Node) -> void: _check_title())
	_check_title.call_deferred()
	EventBus.floor_entered.connect(_on_floor_entered)
	EventBus.current_zone_changed.connect(_on_zone_changed)
	EventBus.damage_dealt.connect(_on_damage_dealt)
	EventBus.enemy_killed.connect(func(e: Node3D) -> void: play_at("bones", e.global_position))
	EventBus.player_died.connect(func() -> void:
		play("player_death")
		_duck_music(true))
	EventBus.player_respawned.connect(func(_r: String) -> void: _duck_music(false))
	EventBus.player_leveled_up.connect(func(_l: int) -> void: play("level_up"))
	EventBus.loot_picked_up.connect(func(item: ItemInstance, _n: int) -> void:
		play("pickup_item" if item else "pickup_gold"))
	EventBus.quest_changed.connect(_on_quest_changed)
	EventBus.game_saved.connect(func(_s: int, reason: String) -> void:
		if reason == "waystone":
			play("waystone_rest"))
	EventBus.lore_read.connect(func(_id: String) -> void: play("lore"))
	EventBus.boss_engaged.connect(_on_boss_engaged)
	EventBus.boss_reset.connect(func(_b: Node3D) -> void: _end_boss())
	EventBus.boss_defeated.connect(func(_b: Node3D) -> void: _end_boss())
	EventBus.boss_phase_changed.connect(func(b: Node3D, _i: int) -> void: play_at("boss_roar", b.global_position))


## Stop everything and drop the streams. Call before quitting (SaveManager does), then let a
## frame pass, so the audio thread releases its playbacks before the engine shuts down.
func stop_all() -> void:
	for p in get_children():
		if p is AudioStreamPlayer or p is AudioStreamPlayer3D:
			p.stop()
			p.stream = null
	_streams.clear()
	music_track = ""
	ambience_track = ""
	weather_track = ""


func _exit_tree() -> void:
	stop_all()


# --- Volumes -------------------------------------------------------------------------------

func apply_volumes() -> void:
	_set_bus("Master", Settings.master_volume)
	_set_bus("Music", Settings.music_volume)
	_set_bus("SFX", Settings.sfx_volume)
	_set_bus("UI", Settings.sfx_volume)
	_set_bus("Ambience", Settings.ambience_volume)


func _set_bus(bus: String, linear: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i == -1:
		return
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(i, linear <= 0.001)


# --- Streams -------------------------------------------------------------------------------

func _index_variants() -> void:
	var dir := DirAccess.open(SFX_DIR)
	if dir == null:
		return
	for f in dir.get_files():
		f = f.trim_suffix(".remap").trim_suffix(".import")
		if not f.ends_with(".ogg"):
			continue
		var n := f.get_basename()
		var base := n
		var parts := n.rsplit("_", true, 1)
		if parts.size() == 2 and parts[1].is_valid_int():
			base = parts[0]
		if not _variants.has(base):
			_variants[base] = [] as Array[String]
		if not (_variants[base] as Array[String]).has(n):
			(_variants[base] as Array[String]).append(n)


## Whether a sound (or a family of variants) exists.
func has_sound(sound: String) -> bool:
	return _variants.has(sound)


func _stream(path: String) -> AudioStream:
	if _streams.has(path):
		return _streams[path]
	var s: AudioStream = load(path) as AudioStream if ResourceLoader.exists(path) else null
	_streams[path] = s
	return s


func _sfx_stream(sound: String) -> AudioStream:
	var names: Array = _variants.get(sound, [])
	if names.is_empty():
		return null
	return _stream(SFX_DIR + str(names[randi() % names.size()]) + ".ogg")


# --- Sound effects -------------------------------------------------------------------------

## Play a flat (non-positional) sound: UI, the player's own feedback, music stings.
func play(sound: String, volume_db := 0.0, pitch := 1.0, bus := "SFX") -> void:
	var s := _sfx_stream(sound)
	if s == null:
		return
	var p := _pool2d[_next2d]
	_next2d = (_next2d + 1) % _pool2d.size()
	p.stream = s
	p.bus = bus
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.97, 1.03)
	if _audible:
		p.play()
	_log(sound)


## Play a sound in the world at `pos`.
func play_at(sound: String, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	var s := _sfx_stream(sound)
	if s == null or not is_inside_tree():
		return
	var p := _pool3d[_next3d]
	_next3d = (_next3d + 1) % _pool3d.size()
	p.stream = s
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.94, 1.06)
	if _audible:
		p.play()
	_log(sound)


func _log(sound: String) -> void:
	recent.append(sound)
	if recent.size() > 64:
		recent = recent.slice(recent.size() - 64)


# --- Music and ambience --------------------------------------------------------------------

## Cross-fade to `track` (a file in assets/audio/music, without .ogg). "" fades to silence.
func play_music(track: String, fade := 2.0) -> void:
	if track == music_track:
		return
	music_track = track
	var old := _music[_music_live]
	_music_live = 1 - _music_live
	var nu := _music[_music_live]
	var tw := create_tween().set_parallel(true)
	tw.tween_property(old, "volume_db", -80.0, fade)
	if track != "":
		var s := _stream(MUSIC_DIR + track + ".ogg")
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		nu.stream = s
		nu.volume_db = -40.0
		if _audible:
			nu.play()
		tw.tween_property(nu, "volume_db", MUSIC_DB, fade)
	tw.chain().tween_callback(old.stop)


func play_ambience(track: String) -> void:
	if track == ambience_track:
		return
	ambience_track = track
	if track == "":
		_ambience.stop()
		return
	var s := _stream(AMBIENCE_DIR + track + ".ogg")
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	_ambience.stream = s
	_ambience.volume_db = AMBIENCE_DB
	if _audible:
		_ambience.play()


## Weather layer over the ambience ("rain" or ""), faded in and out.
func set_weather_sound(track: String) -> void:
	if track == weather_track:
		return
	weather_track = track
	var tw := create_tween()
	if track == "":
		tw.tween_property(_weather, "volume_db", -80.0, 3.0)
		tw.tween_callback(_weather.stop)
		return
	var s := _stream(AMBIENCE_DIR + track + ".ogg")
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	_weather.stream = s
	_weather.volume_db = -50.0
	if _audible:
		_weather.play()
	tw.tween_property(_weather, "volume_db", AMBIENCE_DB + 2.0, 3.0)


func _duck_music(on: bool) -> void:
	var tw := create_tween()
	tw.tween_property(_music[_music_live], "volume_db", MUSIC_DB - (14.0 if on else 0.0), 1.0)


func _on_floor_entered(data: FloorData) -> void:
	_boss_active = false
	_town_music = data.music_town if data else ""
	_wild_music = data.music_wild if data else ""
	_scene_music = _wild_music
	var f := get_tree().get_first_node_in_group("floor_base") as FloorBase
	if f and f.current_zone and f.current_zone.is_safe_zone and _town_music != "":
		_scene_music = _town_music
	play_music(_scene_music, 2.5)
	play_ambience(data.ambience if data else "")
	set_weather_sound("")


func _on_zone_changed(zone: AreaZone, _previous: AreaZone) -> void:
	if zone == null or _boss_active:
		return
	var want := _town_music if zone.is_safe_zone and _town_music != "" else _wild_music
	if want != "" and want != _scene_music:
		_scene_music = want
		play_music(want, 3.0)


func _on_boss_engaged(b: Node3D) -> void:
	_boss_active = true
	play_at("boss_roar", b.global_position, 2.0)
	play_music("boss", 1.0)


func _end_boss() -> void:
	_boss_active = false
	play_music(_scene_music, 3.0)


## On the title screen, play the title theme (and nothing from the last floor).
func _check_title() -> void:
	var scene := get_tree().current_scene
	if scene and scene.name == "MainMenu" and music_track != "title":
		play_music("title", 1.5)
		play_ambience("")
		set_weather_sound("")


# --- Event sounds --------------------------------------------------------------------------

func _on_damage_dealt(target: Node3D, info: DamageInfo) -> void:
	if not is_instance_valid(target):
		return
	var at := info.position if info.position != Vector3.ZERO else target.global_position + Vector3.UP
	match info.result:
		DamageInfo.Result.HIT:
			if target is Player:
				play_at("player_hurt", at)
			play_at("hit_crit" if info.critical else "hit", at, 0.0, 0.85 if info.is_heavy else 1.0)
		DamageInfo.Result.BLOCKED:
			play_at("block", at)
		DamageInfo.Result.PARRIED:
			play_at("parry", at, 2.0)
		DamageInfo.Result.GUARD_BREAK:
			play_at("guard_break", at, 2.0)


func _on_quest_changed(_id: String, what: String) -> void:
	if what == "started":
		play("quest_start", -4.0)
	elif what == "completed":
		play("quest_done", -2.0)


func _on_node_added(n: Node) -> void:
	if n is BaseButton:
		var b := n as BaseButton
		b.pressed.connect(func() -> void: play("ui_click", -6.0, 1.0, "UI"))
		b.focus_entered.connect(func() -> void:
			if b.is_visible_in_tree():
				play("ui_hover", -14.0, 1.0, "UI"))
