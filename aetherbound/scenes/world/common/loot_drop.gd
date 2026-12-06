## An item or a pile of gold lying in the world. Pops out of a defeated enemy, glows in its rarity
## colour (Uncommon and better also send up a light beam), drifts to the player when they come
## close and goes into the pack automatically. Built entirely in code; create with LootDrop.make().
class_name LootDrop
extends Node3D

const MAGNET_RADIUS := 2.6
const PICKUP_RADIUS := 0.9
const LIFETIME := 180.0
const GOLD_COLOUR := Color(1.0, 0.8, 0.25)

var item: ItemInstance
var gold := 0
## Seconds before it can be picked up (items the player drops wait longer).
var pickup_delay := 0.5
## Set on items the player dropped: no pickup until the player has walked out of magnet range.
var wait_for_leave := false

var _age := 0.0
var _player: Player
var _pop_from := Vector3.ZERO
var _pop_to := Vector3.ZERO
var _pop_t := 1.0
var _full_warned := 0.0
var _gem: Node3D


## A drop of `inst` (or `gold_amount` gold when inst is null) that arcs from `from` to `to`.
static func make(inst: ItemInstance, gold_amount: int, from: Vector3, to: Vector3) -> LootDrop:
	var d := LootDrop.new()
	d.item = inst
	d.gold = gold_amount
	d._pop_from = from
	d._pop_to = to
	d._pop_t = 0.0
	return d


func colour() -> Color:
	if item == null:
		return GOLD_COLOUR
	return item.colour() if item.item.is_equipment() else item.item.icon_colour


func _ready() -> void:
	add_to_group("loot")
	if _pop_t < 1.0:
		global_position = _pop_from
	_build_visuals()


func _build_visuals() -> void:
	var c := colour()
	_gem = Node3D.new()
	_gem.position.y = 0.45
	add_child(_gem)
	if item == null:
		var coin := CylinderMesh.new()
		coin.top_radius = 0.13
		coin.bottom_radius = 0.13
		coin.height = 0.04
		for i in 3:
			var mi := MeshInstance3D.new()
			mi.mesh = coin
			mi.material_override = _emissive(c, 0.6)
			mi.position = Vector3(randf_range(-0.08, 0.08), -0.25 + i * 0.05, randf_range(-0.08, 0.08))
			_gem.add_child(mi)
	else:
		var gem := SphereMesh.new()
		gem.radius = 0.16
		gem.height = 0.42
		gem.radial_segments = 4
		gem.rings = 2
		var mi := MeshInstance3D.new()
		mi.mesh = gem
		mi.material_override = _emissive(c, 1.4)
		_gem.add_child(mi)
	var tier := item.rarity if item else 0
	if item and item.item.is_equipment() and tier >= Rarity.Tier.UNCOMMON:
		var beam := CylinderMesh.new()
		beam.top_radius = 0.03
		beam.bottom_radius = 0.09
		beam.height = 1.5 + tier * 0.8
		var bm := StandardMaterial3D.new()
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		bm.albedo_color = Color(c, 0.35)
		var beam_mi := MeshInstance3D.new()
		beam_mi.mesh = beam
		beam_mi.material_override = bm
		beam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam_mi.position.y = beam.height * 0.5
		add_child(beam_mi)
	var light := OmniLight3D.new()
	light.light_color = c
	light.light_energy = 0.8 + tier * 0.3
	light.omni_range = 2.5
	light.position.y = 0.6
	add_child(light)


func _emissive(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.metallic = 0.4
	m.roughness = 0.3
	return m


func _physics_process(delta: float) -> void:
	_age += delta
	if _age > LIFETIME:
		queue_free()
		return
	_full_warned = maxf(0.0, _full_warned - delta)
	if _pop_t < 1.0:
		_pop_t = minf(1.0, _pop_t + delta / 0.55)
		var p := _pop_from.lerp(_pop_to, _pop_t)
		p.y += sin(_pop_t * PI) * 1.4
		global_position = p
	_gem.rotation.y += delta * 2.0
	_gem.position.y = 0.45 + sin(_age * 3.0) * 0.06
	if _pop_t < 1.0:
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group("player") as Player
		if _player == null:
			return
	var target := _player.global_position + Vector3.UP * 0.5
	var d := global_position.distance_to(target)
	# Checked before the pickup delay, so walking away during the delay also counts.
	if wait_for_leave and d > MAGNET_RADIUS + 0.4:
		wait_for_leave = false
	if wait_for_leave or _age < pickup_delay or _player.is_dead():
		return
	if d < PICKUP_RADIUS:
		_try_pickup()
	elif d < MAGNET_RADIUS and (item == null or _player.sheet.can_add(item)):
		global_position = global_position.move_toward(target, delta * (3.0 + (MAGNET_RADIUS - d) * 4.0))


func _try_pickup() -> void:
	var sheet := _player.sheet
	if item == null:
		sheet.gold += gold
		sheet.changed.emit()
		EventBus.loot_picked_up.emit(null, gold)
		queue_free()
		return
	var name_before := item.display_name()
	var count_before := item.count
	if sheet.add_item(item):
		EventBus.loot_picked_up.emit(item, count_before)
		queue_free()
	elif _full_warned <= 0.0:
		_full_warned = 4.0
		EventBus.notice.emit("Your pack is full: %s stays on the ground." % name_before, "warning")
