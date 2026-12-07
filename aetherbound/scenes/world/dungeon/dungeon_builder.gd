## Builds a dungeon from a text layout at runtime, using the KayKit Dungeon pack (CC0) on a 4 m grid.
## Every character is one 4 x 4 m cell (column = +X, row = +Z, cell (0,0) centred at the origin):
##   #  solid rock              .  floor
##   S  entrance: stairs up (SceneDoor back to the surface) and the respawn point
##   e  Hollow Thrall           w  Hollow Sentinel        X  boss (boss_data)
##   c  chest (chest_loot)      g  golden chest (gold_chest_loot)
##   a b d  lever that raises gate A / B / D     A B D  portcullis across the passage
##   Z  arena gate: open, drops while a boss fight is on, rises when the boss dies or resets
##   L  lore stone (the next entry of `lore_entries`, in reading order)
##   P  pillar   K  crates and barrels   T  long table   R  rubble
## Walls go on every edge between floor and rock, with mounted torches (lights) on some of them
## and pillars on the corners. Floors and walls collide on layers 1 (world) and 7 (navmesh source);
## after building, a NavigationRegion3D bakes from layer 7 so enemies path around walls.
class_name DungeonBuilder
extends Node3D

const CELL := 4.0
const DIR := "res://assets/environment/kaykit_dungeon/"
const NAV_LAYER := 64            # layer 7 "navmesh source"

@export_multiline var layout := ""
@export var dungeon_id := "crypt"
@export var thrall_data: EnemyData
@export var sentinel_data: EnemyData
@export var boss_data: EnemyData
## World flag set when the boss dies; while set, the boss does not come back.
@export var boss_flag := ""
@export var chest_loot: LootTable
@export var gold_chest_loot: LootTable
@export_file("*.tscn") var exit_scene := ""
@export var exit_info: FloorData
@export var exit_arrival := ""
@export var entrance_arrival := ""
@export var zone_name := "Dungeon"
@export_multiline var zone_description := ""
## interact_id given to each lever (quest objectives), by lever letter.
@export var lever_interact_ids := {}
@export var torch_every := 3
## The golden chest stays hidden until this world flag is set (e.g. the boss's defeat flag).
@export var gold_chest_flag := ""
## Inscriptions for the L cells, in reading order (left to right, top to bottom).
@export var lore_entries: Array[LoreEntry] = []
@export_group("Entrance")
@export_enum("descent", "ascent", "doorway") var entrance_style := "ascent"
@export var entrance_prompt := "Climb"
@export var entrance_label := "back to the surface"
@export var safe_name := "Crypt Stair"
@export var safe_description := "Daylight still reaches this far."

var rows: PackedStringArray = []
var entrance: SceneDoor
var nav_region: NavigationRegion3D
var spawners: Array[EnemySpawner] = []
var chests: Array[Chest] = []
var levers: Array[Lever] = []
var gates: Array[Gate] = []
var arena_gates: Array[Gate] = []
var lore_stones: Array[LoreStone] = []
## True while a boss fight is on and the arena gates should drop (once the player is clear).
var sealing := false

var _scenes := {}
var _body: StaticBody3D
var _lights := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = hash(dungeon_id)
	build()


func cell_center(col: int, row: int) -> Vector3:
	return Vector3(col * CELL, 0.0, row * CELL)


func cell(col: int, row: int) -> String:
	if row < 0 or row >= rows.size() or col < 0 or col >= rows[row].length():
		return "#"
	return rows[row][col]


func is_floor(col: int, row: int) -> bool:
	return cell(col, row) != "#" and cell(col, row) != " "


func build() -> void:
	rows = PackedStringArray()
	for line in layout.split("\n"):
		if line.strip_edges() != "":
			rows.append(line.strip_edges())
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Navigation"
	add_child(nav_region)
	_body = StaticBody3D.new()
	_body.name = "Structure"
	_body.collision_layer = 1 | NAV_LAYER
	_body.collision_mask = 0
	nav_region.add_child(_body)
	var chest_n := 0
	for r in rows.size():
		for c in rows[r].length():
			if not is_floor(c, r):
				continue
			var ch := cell(c, r)
			var p := cell_center(c, r)
			_floor_tile(p)
			_walls_around(c, r)
			match ch:
				"S":
					_entrance(c, r)
				"e":
					_spawner(thrall_data, p, "Thrall_%d_%d" % [c, r], "")
				"w":
					_spawner(sentinel_data, p, "Sentinel_%d_%d" % [c, r], "")
				"X":
					_spawner(boss_data, p, "Boss", boss_flag)
				"c", "g":
					chest_n += 1
					_chest(p, ch == "g", chest_n, c, r)
				"P":
					_prop("pillar", p, 0.0, Vector3(1.5, 4.0, 1.5))
				"K":
					_prop("crates_stacked", p + Vector3(-0.6, 0, -0.4), 0.3, Vector3(2.0, 2.1, 2.1))
					_prop("barrel_large", p + Vector3(1.0, 0, 1.0), 0.0, Vector3(1.6, 2.0, 1.6))
				"T":
					_prop("table_long_decorated_A", p, PI * 0.5, Vector3(4.0, 1.0, 2.0))
				"R":
					_prop("rubble_half", p, 0.0, Vector3(3.6, 1.2, 2.6))
				"L":
					_lore_stone(c, r)
			if ch in ["a", "b", "d"]:
				_lever(c, r, ch)
			if ch in ["A", "B", "C", "D", "Z"]:
				_gate(c, r, ch)
	_corner_posts()
	_zone()
	_bake()
	if not arena_gates.is_empty():
		EventBus.boss_engaged.connect(_seal_arena)
		EventBus.boss_reset.connect(_open_arena)
		EventBus.boss_defeated.connect(_open_arena)


func _physics_process(_delta: float) -> void:
	if not sealing:
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var all_closed := true
	for g in arena_gates:
		if g.is_open and (player == null or player.global_position.distance_to(g.global_position) > 2.5):
			g.close()
		all_closed = all_closed and not g.is_open
	if all_closed:
		sealing = false


func _seal_arena(_b: Node3D) -> void:
	sealing = true


func _open_arena(_b: Node3D) -> void:
	sealing = false
	for g in arena_gates:
		g.open()


# --- Pieces --------------------------------------------------------------------------------

func _scene(piece: String) -> PackedScene:
	if not _scenes.has(piece):
		_scenes[piece] = load(DIR + piece + ".glb")
	return _scenes[piece]


func _place(piece: String, pos: Vector3, yaw := 0.0) -> Node3D:
	var n: Node3D = _scene(piece).instantiate()
	n.position = pos
	n.rotation.y = yaw
	add_child(n)
	return n


func _box(size: Vector3, pos: Vector3, yaw := 0.0) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = pos
	cs.rotation.y = yaw
	_body.add_child(cs)


func _floor_tile(p: Vector3) -> void:
	var roll := _rng.randf()
	_place("floor_dirt_large" if roll < 0.18 else "floor_tile_large", p, (_rng.randi() % 4) * PI * 0.5)
	_box(Vector3(CELL, 0.4, CELL), p + Vector3(0.0, -0.2, 0.0))


## A wall on each edge of floor cell (c, r) that borders rock, facing into the room.
func _walls_around(c: int, r: int) -> void:
	var p := cell_center(c, r)
	# [neighbour offset, inward normal]
	for side in [[Vector2i(0, -1), Vector3(0, 0, 1)], [Vector2i(0, 1), Vector3(0, 0, -1)],
			[Vector2i(-1, 0), Vector3(1, 0, 0)], [Vector2i(1, 0), Vector3(-1, 0, 0)]]:
		var off: Vector2i = side[0]
		if is_floor(c + off.x, r + off.y):
			continue
		var inward: Vector3 = side[1]
		var pos := p - inward * CELL * 0.5
		var yaw := atan2(inward.x, inward.z)
		var roll := _rng.randf()
		var piece := "wall"
		if roll < 0.12:
			piece = "wall_cracked"
		elif roll < 0.2:
			piece = "wall_shelves"
		elif roll < 0.26:
			piece = "wall_arched"
		_place(piece, pos, yaw)
		_box(Vector3(CELL, CELL, 1.0), pos + Vector3(0, CELL * 0.5, 0), yaw)
		if (c * 7 + r * 3 + off.x + off.y * 2) % torch_every == 0:
			_torch(pos + inward * 0.5 + Vector3.UP * 2.5, yaw)


func _torch(pos: Vector3, yaw: float) -> void:
	_place("torch_mounted", pos, yaw)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.62, 0.3)
	light.light_energy = 1.8
	light.omni_range = 9.0
	light.omni_attenuation = 1.2
	light.shadow_enabled = false
	light.position = pos + Vector3(sin(yaw), 0, cos(yaw)) * 0.5 + Vector3.UP * 0.4
	add_child(light)
	_lights += 1


## Pillars on grid corners where walls meet at an angle (hides the seams between wall pieces).
func _corner_posts() -> void:
	for r in rows.size() + 1:
		for c in (rows[0].length() if rows.size() > 0 else 0) + 1:
			# The four cells around vertex (c, r): top-left, top-right, bottom-left, bottom-right.
			var tl := is_floor(c - 1, r - 1)
			var tr := is_floor(c, r - 1)
			var bl := is_floor(c - 1, r)
			var br := is_floor(c, r)
			var n := int(tl) + int(tr) + int(bl) + int(br)
			var diagonal := n == 2 and tl == br
			if n == 1 or n == 3 or diagonal:
				var pos := Vector3((c - 0.5) * CELL, 0.0, (r - 0.5) * CELL)
				_place("pillar", pos)
				_box(Vector3(1.5, CELL, 1.5), pos + Vector3(0, CELL * 0.5, 0))


func _prop(piece: String, pos: Vector3, yaw: float, collider: Vector3) -> void:
	_place(piece, pos, yaw)
	_box(collider, pos + Vector3(0, collider.y * 0.5, 0), yaw)


## Side of a cell that is a wall, pointing into the cell (for things that stand against walls).
func _wall_normal(c: int, r: int) -> Vector3:
	for side in [[Vector2i(0, -1), Vector3(0, 0, 1)], [Vector2i(0, 1), Vector3(0, 0, -1)],
			[Vector2i(-1, 0), Vector3(1, 0, 0)], [Vector2i(1, 0), Vector3(-1, 0, 0)]]:
		var off: Vector2i = side[0]
		if not is_floor(c + off.x, r + off.y):
			return side[1]
	return Vector3(0, 0, 1)


# --- Gameplay objects ----------------------------------------------------------------------

func _entrance(c: int, r: int) -> void:
	var n := _wall_normal(c, r)
	entrance = SceneDoor.new()
	entrance.name = "Entrance"
	entrance.style = entrance_style
	entrance.prompt = entrance_prompt
	entrance.label = entrance_label
	entrance.target_scene = exit_scene
	entrance.target_info = exit_info
	entrance.target_arrival = exit_arrival
	entrance.arrival_id = entrance_arrival
	entrance.position = cell_center(c, r) - n * 1.4
	entrance.rotation.y = atan2(n.x, n.z)
	add_child(entrance)
	entrance.add_to_group("respawn")


func _spawner(data: EnemyData, p: Vector3, spawner_name: String, flag: String) -> void:
	if data == null:
		return
	var s := EnemySpawner.new()
	s.name = spawner_name
	s.enemy_data = data
	s.count = 1
	s.spawn_radius = 1.0
	s.respawn_time = 0.0
	s.leash_radius = 22.0
	s.terrain_only = false
	s.unique_flag = flag
	s.position = p
	add_child(s)
	spawners.append(s)


func _chest(p: Vector3, golden: bool, n: int, c: int, r: int) -> void:
	var ch := Chest.new()
	ch.name = "Chest%d" % n
	ch.chest_id = str(n)
	ch.golden = golden
	ch.loot_table = gold_chest_loot if golden else chest_loot
	ch.requires_flag = gold_chest_flag if golden else ""
	var normal := _wall_normal(c, r)
	ch.position = p - normal * 1.0
	ch.rotation.y = atan2(normal.x, normal.z)
	add_child(ch)
	chests.append(ch)


func _lore_stone(c: int, r: int) -> void:
	if lore_stones.size() >= lore_entries.size():
		push_warning("%s: more L cells than lore_entries" % dungeon_id)
		return
	var ls := LoreStone.new()
	ls.name = "Lore_%d_%d" % [c, r]
	ls.entry = lore_entries[lore_stones.size()]
	var normal := _wall_normal(c, r)
	ls.position = cell_center(c, r) - normal * 1.2
	ls.rotation.y = atan2(normal.x, normal.z)
	add_child(ls)
	lore_stones.append(ls)


func _lever(c: int, r: int, letter: String) -> void:
	var lv := Lever.new()
	lv.name = "Lever_" + letter
	lv.lever_id = letter
	lv.gate_id = letter.to_upper()
	lv.interact_id = lever_interact_ids.get(letter, "")
	var normal := _wall_normal(c, r)
	lv.position = cell_center(c, r) - normal * 1.3
	lv.rotation.y = atan2(normal.x, normal.z)
	add_child(lv)
	levers.append(lv)


func _gate(c: int, r: int, letter: String) -> void:
	var g := Gate.new()
	g.name = "Gate_" + letter
	g.gate_id = letter
	g.starts_open = letter == "Z"
	g.position = cell_center(c, r)
	# Bars span across the passage: along X when the walls are left and right.
	if is_floor(c - 1, r) and is_floor(c + 1, r):
		g.rotation.y = PI * 0.5
	add_child(g)
	if letter == "Z":
		arena_gates.append(g)
	else:
		gates.append(g)


func _zone() -> void:
	var w := (rows[0].length() if rows.size() > 0 else 1) * CELL
	var h := rows.size() * CELL
	var zone := AreaZone.new()
	zone.name = "Zone"
	zone.zone_name = zone_name
	zone.description = zone_description
	zone.zone_priority = 2
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(w, 30.0, h)
	cs.shape = box
	zone.position = Vector3(w * 0.5 - CELL * 0.5, 5.0, h * 0.5 - CELL * 0.5)
	zone.add_child(cs)
	add_child(zone)
	if entrance:
		# The landing at the foot of the stairs is safe: enemies won't follow and the player
		# recovers there after a defeat.
		var safe := AreaZone.new()
		safe.name = "SafeLanding"
		safe.zone_name = safe_name
		safe.description = safe_description
		safe.is_safe_zone = true
		safe.zone_priority = 3
		var scs := CollisionShape3D.new()
		var sbox := BoxShape3D.new()
		sbox.size = Vector3(CELL * 2.5, 30.0, CELL * 2.5)
		scs.shape = sbox
		safe.position = entrance.position + Vector3.UP * 5.0
		safe.add_child(scs)
		add_child(safe)


func _bake() -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = NAV_LAYER
	nm.agent_radius = 0.5
	nm.agent_height = 2.0
	nm.agent_max_climb = 0.5
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nav_region.navigation_mesh = nm
	nav_region.bake_navigation_mesh(false)


## Number of torch lights placed (tests check the crypt is lit but not absurdly so).
func light_count() -> int:
	return _lights
