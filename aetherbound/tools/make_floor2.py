#!/usr/bin/env python3
"""Milestone 8: Floor 2 (Ironvein Highlands) content: scene, enemies, items, loot, merchant,
quests, dialogue, lore, story event and FloorData."""
import os, math

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def w(rel, text):
    path = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text.lstrip("\n"))
    print("wrote", rel)


def yaw_basis(deg):
    r = math.radians(deg)
    c, s = math.cos(r), math.sin(r)
    return f"{c:.4f}, 0, {-s:.4f}, 0, 1, 0, {s:.4f}, 0, {c:.4f}"


def xf(x, y, z, yaw=0.0, scale=1.0):
    r = math.radians(yaw)
    c, s = math.cos(r) * scale, math.sin(r) * scale
    return f"Transform3D({c:.4f}, 0, {-s:.4f}, 0, {scale}, 0, {s:.4f}, 0, {c:.4f}, {x}, {y}, {z})"


# --- Models ----------------------------------------------------------------------------------

w("scenes/characters/enemies/skeleton/ironbound_model.tscn", """
[gd_scene load_steps=5 format=3]

[ext_resource type="Script" path="res://scenes/characters/enemies/skeleton/skeleton_model.gd" id="1_script"]
[ext_resource type="PackedScene" path="res://assets/characters/kaykit_skeletons/Skeleton_Warrior.glb" id="2_model"]
[ext_resource type="PackedScene" path="res://assets/characters/kaykit_skeletons/Skeleton_Axe.gltf" id="3_axe"]
[ext_resource type="PackedScene" path="res://assets/characters/kaykit_skeletons/Skeleton_Shield_Small_A.gltf" id="4_shield"]

[node name="IronboundModel" type="Node3D"]
script = ExtResource("1_script")
weapon_scene = ExtResource("3_axe")
offhand_scene = ExtResource("4_shield")
target_height = 2.05
tint = Color(0.68, 0.76, 0.92, 1)

[node name="Skeleton_Warrior" parent="." instance=ExtResource("2_model")]
""")

w("scenes/characters/enemies/skeleton/rustbone_model.tscn", """
[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://scenes/characters/enemies/skeleton/skeleton_model.gd" id="1_script"]
[ext_resource type="PackedScene" path="res://assets/characters/kaykit_skeletons/Skeleton_Minion.glb" id="2_model"]
[ext_resource type="PackedScene" path="res://assets/characters/kaykit_skeletons/Skeleton_Blade.gltf" id="3_blade"]

[node name="RustboneModel" type="Node3D"]
script = ExtResource("1_script")
weapon_scene = ExtResource("3_blade")
target_height = 1.75
tint = Color(1.0, 0.7, 0.5, 1)

[node name="Skeleton_Minion" parent="." instance=ExtResource("2_model")]
""")

# --- Items -----------------------------------------------------------------------------------

def item(id_, body):
    w(f"data/items/{id_}.tres", f"""
[gd_resource type="Resource" script_class="ItemData" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/rpg/item_data.gd" id="1_item"]

[resource]
script = ExtResource("1_item")
id = "{id_}"
{body.strip()}
""")

item("ironvein_longsword", """
display_name = "Ironvein Longsword"
description = "Forged in the highland camp from ore that still hums when struck. Heavier than it looks."
kind = 0
slot = 1
icon = "sword"
icon_colour = Color(0.7, 0.78, 0.9, 1)
weight = 3.2
value = 160
required_level = 7
max_stack = 1
weapon_kind = "1h_sword"
damage = 27.0
strength = 2
""")
item("highland_mantle", """
display_name = "Highland Mantle"
description = "Thick grey wool with an oiled outer layer. The wind on the ridge gives up on it eventually."
kind = 0
slot = 4
icon = "cape"
icon_colour = Color(0.55, 0.6, 0.66, 1)
weight = 1.6
value = 120
required_level = 6
max_stack = 1
defense = 4.0
endurance = 2
max_stamina = 15.0
""")
item("ironheart_charm", """
display_name = "Ironheart Charm"
description = "A nugget of Ironvein ore wrapped in copper wire. Miners swear it keeps the heart steady."
kind = 0
slot = 5
icon = "charm"
icon_colour = Color(0.75, 0.55, 0.4, 1)
weight = 0.3
value = 150
required_level = 8
max_stack = 1
max_health = 30.0
vitality = 2
""")
item("iron_ore", """
display_name = "Ironvein Ore"
description = "Dark ore shot through with a faint blue vein. Hadda buys all of it."
kind = 2
slot = 0
icon = "dust"
icon_colour = Color(0.45, 0.5, 0.62, 1)
weight = 0.5
value = 6
required_level = 1
max_stack = 50
can_roll_rarity = false
""")

# --- Loot ------------------------------------------------------------------------------------

def loot(id_, entries, rolls, chance, gmin, gmax, smin=1, smax=2):
    ext = "\n".join(f'[ext_resource type="Resource" path="res://data/items/{it}.tres" id="i{k}"]' for k, (it, _) in enumerate(entries))
    items = ", ".join(f'ExtResource("i{k}")' for k in range(len(entries)))
    weights = ", ".join(f"{wt:.1f}" for _, wt in entries)
    w(f"data/loot/{id_}.tres", f"""
[gd_resource type="Resource" script_class="LootTable" load_steps={len(entries) + 3} format=3]

[ext_resource type="Script" path="res://scripts/rpg/loot_table.gd" id="1_loot"]
[ext_resource type="Script" path="res://scripts/rpg/item_data.gd" id="2_item"]
{ext}

[resource]
script = ExtResource("1_loot")
items = Array[ExtResource("2_item")]([{items}])
weights = PackedFloat32Array({weights})
stack_min = {smin}
stack_max = {smax}
rolls = {rolls}
drop_chance = {chance}
gold_min = {gmin}
gold_max = {gmax}
""")

loot("rustbone_thrall", [("healing_draught", 12), ("iron_ore", 22), ("bone_shard", 14), ("greater_healing_draught", 4),
                         ("highland_mantle", 2), ("ironheart_charm", 1)], 1, 0.75, 10, 22)
loot("ironbound_sentinel", [("greater_healing_draught", 10), ("iron_ore", 18), ("ironvein_longsword", 4),
                            ("highland_mantle", 4), ("ironheart_charm", 3), ("tower_pavise", 3), ("warden_breaker", 2)], 2, 0.8, 22, 45)

# --- Enemies ---------------------------------------------------------------------------------

def enemy(id_, model, loot_id, attacks, fields):
    w(f"data/enemies/{id_}.tres", f"""
[gd_resource type="Resource" script_class="EnemyData" load_steps=7 format=3]

[ext_resource type="Script" path="res://scripts/data/enemy_data.gd" id="1_enemy"]
[ext_resource type="Script" path="res://scripts/combat/attack_data.gd" id="2_attack"]
[ext_resource type="PackedScene" path="res://scenes/characters/enemies/skeleton/{model}.tscn" id="3_model"]
[ext_resource type="Resource" path="res://data/loot/{loot_id}.tres" id="6_loot"]
[ext_resource type="Resource" path="res://data/attacks/{attacks[0]}.tres" id="4_a1"]
[ext_resource type="Resource" path="res://data/attacks/{attacks[1]}.tres" id="5_a2"]

[resource]
script = ExtResource("1_enemy")
id = "{id_}"
model_scene = ExtResource("3_model")
attacks = Array[ExtResource("2_attack")]([ExtResource("4_a1"), ExtResource("5_a2")])
{fields.strip()}
loot_table = ExtResource("6_loot")
""")

enemy("ironbound_sentinel", "ironbound_model", "ironbound_sentinel", ["skeleton_axe_chop", "skeleton_axe_sweep"], """
display_name = "Ironbound Sentinel"
level = 8
max_health = 280.0
base_damage = 27.0
poise = 75.0
stagger_time = 1.0
block_chance = 0.45
body_radius = 0.46
body_height = 2.05
walk_speed = 1.4
run_speed = 4.4
turn_speed = 6.0
detection_radius = 15.0
attack_range = 2.3
attack_cooldown = 1.8
xp_reward = 120
""")
enemy("rustbone_thrall", "rustbone_model", "rustbone_thrall", ["skeleton_blade_slash", "skeleton_blade_stab"], """
display_name = "Rustbone Thrall"
level = 7
max_health = 160.0
base_damage = 19.0
poise = 30.0
stagger_time = 1.0
block_chance = 0.0
body_radius = 0.38
body_height = 1.75
walk_speed = 1.6
run_speed = 4.8
turn_speed = 7.0
detection_radius = 14.0
attack_range = 1.9
attack_cooldown = 1.6
xp_reward = 75
""")

# --- Merchant --------------------------------------------------------------------------------

stock = ["healing_draught", "greater_healing_draught", "ironvein_longsword", "highland_mantle", "ironheart_charm",
         "tower_pavise", "warden_breaker"]
ext = "\n".join(f'[ext_resource type="Resource" path="res://data/items/{it}.tres" id="i{k}"]' for k, it in enumerate(stock))
w("data/merchants/hadda.tres", f"""
[gd_resource type="Resource" script_class="MerchantData" load_steps={len(stock) + 3} format=3]

[ext_resource type="Script" path="res://scripts/rpg/merchant_data.gd" id="1_m"]
[ext_resource type="Script" path="res://scripts/rpg/item_data.gd" id="2_item"]
{ext}

[resource]
script = ExtResource("1_m")
id = "hadda"
display_name = "Hadda's Forge"
stock = Array[ExtResource("2_item")]([{", ".join(f'ExtResource("i{k}")' for k in range(len(stock)))}])
buy_multiplier = 1.5
sell_ratio = 0.45
""")

# --- Quests ----------------------------------------------------------------------------------

def quest(id_, title, desc, giver, giver_name, turn_in, turn_text, prereq, min_level, objectives, xp, gold, rewards, rarity):
    subs = []
    for k, (kind, target, count, text) in enumerate(objectives):
        subs.append(f"""[sub_resource type="Resource" id="o{k}"]
script = ExtResource("2_o")
kind = {kind}
target = "{target}"
count = {count}
text = "{text}"
""")
    rext = "\n".join(f'[ext_resource type="Resource" path="res://data/items/{it}.tres" id="r{k}"]' for k, (it, _) in enumerate(rewards))
    ritems = ", ".join(f'ExtResource("r{k}")' for k in range(len(rewards)))
    rcounts = ", ".join(str(n) for _, n in rewards)
    w(f"data/quests/{id_}.tres", f"""
[gd_resource type="Resource" script_class="QuestData" load_steps={4 + len(rewards) + len(objectives)} format=3]

[ext_resource type="Script" path="res://scripts/quest/quest_data.gd" id="1_q"]
[ext_resource type="Script" path="res://scripts/quest/quest_objective.gd" id="2_o"]
[ext_resource type="Script" path="res://scripts/rpg/item_data.gd" id="3_item"]
{rext}

{chr(10).join(subs)}
[resource]
script = ExtResource("1_q")
id = "{id_}"
title = "{title}"
description = "{desc}"
giver_npc = "{giver}"
giver_name = "{giver_name}"
turn_in_npc = "{turn_in}"
turn_in_text = "{turn_text}"
prerequisite = "{prereq}"
min_level = {min_level}
objectives = Array[ExtResource("2_o")]([{", ".join(f'SubResource("o{k}")' for k in range(len(objectives)))}])
reward_xp = {xp}
reward_gold = {gold}
reward_items = Array[ExtResource("3_item")]([{ritems}])
reward_counts = PackedInt32Array({rcounts})
reward_rarity = {rarity}
""")

# kinds: 0 KILL, 1 COLLECT, 2 REACH, 3 TALK, 4 INTERACT
quest("highland_welcome", "Air Like Iron",
      "Pell of the Lanternbearers met you at the Ironvein Waystone. Meet the camp's smith, then see the Rustfall Quarry for yourself.",
      "pell", "Pell Ashby", "pell", "Return to Pell at the Ironvein Waystone", "the_first_gate", 5,
      [(3, "hadda", 1, "Meet Hadda at the forge"), (2, "Rustfall Quarry", 1, "Look over the Rustfall Quarry")],
      300, 90, [("greater_healing_draught", 2)], 0)
quest("rustfall_quarry", "Rust in the Quarry",
      "The dead have taken the Rustfall Quarry, and Hadda's forge is starving for ore. Break the Rustbone Thralls and the Ironbound Sentinels that lead them.",
      "hadda", "Hadda Flint", "hadda", "Return to Hadda at the forge", "highland_welcome", 6,
      [(0, "rustbone_thrall", 6, "Break Rustbone Thralls"), (0, "ironbound_sentinel", 2, "Bring down Ironbound Sentinels"),
       (1, "iron_ore", 4, "Gather Ironvein Ore")],
      700, 220, [("ironvein_longsword", 1)], 2)
quest("second_gate", "The Second Gate",
      "Pell wants eyes on the Second Gate atop the Cinder Ridge. Climb the pass and examine the seal.",
      "pell", "Pell Ashby", "pell", "Return to Pell at the Ironvein Waystone", "rustfall_quarry", 7,
      [(2, "The Cinder Ridge", 1, "Climb to the Cinder Ridge"), (4, "second_gate_door", 1, "Examine the Second Gate")],
      450, 160, [("ironheart_charm", 1)], 1)

# --- Dialogue --------------------------------------------------------------------------------

w("data/dialogue/pell.tres", '''
[gd_resource type="Resource" script_class="DialogueData" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/dialogue/dialogue_data.gd" id="1_d"]

[resource]
script = ExtResource("1_d")
id = "pell"
lines = "== start
[quest_ready:second_gate] -> gate_turn_in
[quest_active:second_gate] -> gate_waiting
[quest_available:second_gate] -> gate_offer
[quest_ready:highland_welcome] -> welcome_turn_in
[quest_active:highland_welcome] -> welcome_waiting
[quest_available:highland_welcome] -> welcome_offer
[quest_done:second_gate] -> after_gate
Pell: Lanterns lit, boots dry. That's a good day up here.
-> menu
== welcome_offer
Pell: Another one through the First Gate. Pell Ashby, Lanternbearers. We map the floors so nobody has to walk them blind.
Pell: Welcome to the Ironvein Highlands, $name. Iron in the rock, ice in the wind and the dead in the quarry.
Pell: Two things before you wander. Meet Hadda at the forge; nobody up here lasts without her. Then go and look at the Rustfall Quarry, east along the mine road. Just look.
* I'll do both. -> end {start_quest:highland_welcome}
* Later. -> end
== welcome_waiting
Pell: Hadda's at the forge, the quarry's east. Come back when you've seen both.
== welcome_turn_in
Pell: So you've seen it. Rust-coloured bones, and the big ones in iron. Those weren't there a month ago.
{complete_quest:highland_welcome}
Pell: Take those draughts. Hadda will want help with the quarry, and she pays better than I do.
== gate_offer
Pell: The quarry's quieter. Good. Now the hard part.
Pell: North of camp the pass climbs to the Cinder Ridge, and on top of it stands the Second Gate. I want someone who can hold a sword to look at the seal.
* I'll climb the pass. -> end {start_quest:second_gate}
* Not yet. -> end
== gate_waiting
Pell: North, up the pass, to the Cinder Ridge. Look at the seal and come back in one piece.
== gate_turn_in
Pell: Cold, you say? Like it was waiting for something that hasn't happened yet?
{complete_quest:second_gate}
Pell: Then we keep mapping, and we keep climbing when it opens. Wear that charm. Hadda made three and she likes you.
== after_gate
Pell: The Second Gate's still cold. When it wakes, the Lanternbearers will know first, and you'll be second.
-> menu
== menu
* What is this place? -> place
* Farewell. -> end
== place
Pell: The Spire's second floor. Highlands, an old mine, a tarn that freezes at night. The Cinder Ridge to the north, where the gate is.
Pell: Rest at the Waystone and it will carry you back down to Dawnhollow whenever you need.
-> menu
"
''')

w("data/dialogue/hadda.tres", '''
[gd_resource type="Resource" script_class="DialogueData" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/dialogue/dialogue_data.gd" id="1_d"]

[resource]
script = ExtResource("1_d")
id = "hadda"
lines = "== start
[quest_ready:rustfall_quarry] -> quarry_turn_in
[quest_active:rustfall_quarry] -> quarry_waiting
[quest_available:rustfall_quarry] -> quarry_offer
[quest_active:highland_welcome, !flag:met_hadda] -> first_meet
Hadda: The forge is hot and the prices are fair. Mostly.
-> menu
== first_meet
{set_flag:met_hadda}
Hadda: Pell sent you. Hadda Flint. I make the steel that keeps this camp breathing.
Hadda: Need a blade, a mantle, a charm? I've got them. Need ore? So do I. Desperately.
-> menu
== quarry_offer
Hadda: Rustfall Quarry used to feed this forge. Now it feeds the dead. Rust-boned Thralls dig at nothing, and Ironbound Sentinels stand over them like foremen.
Hadda: Break six Thralls, bring down two Sentinels, and carry back four lumps of Ironvein ore. I'll forge you something worth the walk.
* Consider it done. -> end {start_quest:rustfall_quarry}
* Not today. -> end
== quarry_waiting
Hadda: Six Thralls, two Sentinels, four lumps of ore. The quarry's east along the mine road.
== quarry_turn_in
Hadda: Ore! Real ore. Give it here.
{complete_quest:rustfall_quarry}
Hadda: That longsword's from the first good pour in a month. Pell was asking for you, too.
== menu
* Show me your wares. -> end {shop}
* Farewell. -> end
"
''')

# Elder Maren mentions the Waystone travel after the First Gate.
p = os.path.join(ROOT, "data/dialogue/maren.tres")
s = open(p).read()
old = "Maren: Floor Two waits above us, $name. When the others are ready to climb, they'll look to you."
new = ("Maren: Floor Two waits above us, $name. Rest at the Waystone and it will carry you up, and bring you home again.\n"
       "Maren: When the others are ready to climb, they'll look to you.")
if old in s:
    s = s.replace(old, new)
    open(p, "w").write(s)
    print("updated maren")

# --- Lore ------------------------------------------------------------------------------------

def lore(id_, title, location, text):
    w(f"data/lore/{id_}.tres", f'''
[gd_resource type="Resource" script_class="LoreEntry" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/story/lore_entry.gd" id="1_l"]

[resource]
script = ExtResource("1_l")
id = "{id_}"
title = "{title}"
location = "{location}"
floor_number = 2
text = "{text}"
''')

lore("ironvein_camp", "The Camp Ledger Post", "Ironvein Camp",
     "A post at the edge of camp, nailed thick with slates. Each slate is a name, a date and a direction: QUARRY, PASS, TARN.\n\nMost have a second line, added later in a different hand. RETURNED. A few don't.")
lore("rustfall", "Rustfall Survey Marker", "Rustfall Quarry",
     "A brass survey marker, stamped LUMEN FORGE · STRATA TEST 7. The Spire's builders cut this quarry before anyone woke here.\n\nSomeone has scratched beneath it: WHY WOULD A GAME NEED A TEST QUARRY?")
lore("second_gate_seal", "The Cold Seal", "The Cinder Ridge",
     "Words run around the Second Gate's arch, so fine they look etched by frost: THE WARDEN OF IRON SLEEPS UNTIL THE CLIMB REMEMBERS IT.\n\nThe seal is cold to the touch. Nothing you carry warms it.")

# --- Story -----------------------------------------------------------------------------------

w("data/story/cutscenes/floor2_arrival.tres", '''
[gd_resource type="Resource" script_class="Cutscene" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/story/cutscene.gd" id="1_c"]

[resource]
script = ExtResource("1_c")
id = "floor2_arrival"
lines = "fade out 0.01
shot 90,70,120 -> 30,40,70 8.0 look 0,20,-60 -> 0,22,0
fade in 1.5
title FLOOR 2 | Ironvein Highlands
say The Waystone lets go, and the air is suddenly thin and cold.
say Iron-grey hills, a camp of smoke and canvas, and far to the north a ridge with a gate on top.
waitshot
shot 30,40,70 -> @player+3,3,6 4.0 look 0,22,0 -> @player+0,1.4,0
say Pell: Mind the wind, climber. It's the friendliest thing up here.
waitshot
"
''')
w("data/story/events/floor2_arrival.tres", '''
[gd_resource type="Resource" script_class="StoryEvent" load_steps=3 format=3]

[ext_resource type="Script" path="res://scripts/story/story_event.gd" id="1_e"]
[ext_resource type="Resource" path="res://data/story/cutscenes/floor2_arrival.tres" id="2_c"]

[resource]
script = ExtResource("1_e")
id = "floor2_arrival"
scene_key = "floor_002"
requires_flags = PackedStringArray()
blocks_flags = PackedStringArray()
priority = 5
delay = 0.8
cutscene = ExtResource("2_c")
''')

# --- FloorData -------------------------------------------------------------------------------

w("data/floors/floor_002.tres", '''
[gd_resource type="Resource" script_class="FloorData" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/data/floor_data.gd" id="1_floor"]

[resource]
script = ExtResource("1_floor")
floor_number = 2
display_name = "Ironvein Highlands"
subtitle = "Where the Spire's bones show through"
scene_path = "res://scenes/world/floors/floor_002/floor_002.tscn"
recommended_level = 6
music_town = "highlands"
music_wild = "highlands"
ambience = "highlands"
footsteps = "stone"
outdoors = true
weather_weights = {"clear": 3, "cloudy": 4, "rain": 2, "mist": 3}
loading_tips = PackedStringArray("Ironbound Sentinels hit hard and block often. A heavy blow or a parry opens them up.", "Hadda buys Ironvein ore. So does everyone else, at worse prices.", "Rest at a Waystone to travel between the floors you have opened.", "Mist rolls up from the cloud sea at dusk. Lanterns help. So does staying in camp.", "The Lanternbearers map every floor for free. Nobody knows who pays for the lanterns.")
''')

# --- The scene -------------------------------------------------------------------------------

EXCL = "Vector3(0.0, 30.0, 36), Vector3(0.0, -140.0, 30), Vector3(105.0, -30.0, 8), Vector3(-110.0, 45.0, 26)"
camp_y = 20.0
ridge_y = 46.0

ext = [
    ('Script', 'res://scenes/world/common/floor_base.gd', '1_floor_base'),
    ('Resource', 'res://data/floors/floor_002.tres', '2_floor'),
    ('Script', 'res://scenes/world/common/island_terrain.gd', '3_terrain'),
    ('Shader', 'res://shaders/terrain_stylized.gdshader', '4_terrain_shader'),
    ('Script', 'res://scenes/world/common/prop_scatter.gd', '5_scatter'),
    ('Script', 'res://scenes/world/common/grass_field.gd', '6_grass'),
    ('Shader', 'res://shaders/grass_blades.gdshader', '7_grass_shader'),
    ('Script', 'res://scenes/world/common/floating_island.gd', '8_isle'),
    ('Shader', 'res://shaders/cloud_sea.gdshader', '9_cloud_sea'),
    ('Shader', 'res://shaders/water_stylized.gdshader', '10_water'),
    ('Script', 'res://scenes/world/common/area_zone.gd', '11_zone'),
    ('Script', 'res://scenes/world/common/point_of_interest.gd', '12_poi'),
    ('Script', 'res://scenes/world/common/solid_props.gd', '13_solid'),
    ('PackedScene', 'res://scenes/world/common/waystone.tscn', '14_waystone'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/building_blacksmith_blue.gltf', '15_smith'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/building_home_A_blue.gltf', '16_home_a'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/building_home_B_blue.gltf', '17_home_b'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/building_tower_A_blue.gltf', '18_tower_a'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/building_well_blue.gltf', '19_well'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/building_tower_B_blue.gltf', '20_tower_b'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/wall_straight_gate.gltf', '21_gate'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/wall_straight.gltf', '22_wall'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/building_destroyed.gltf', '23_destroyed'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/fence_wood_straight.gltf', '24_fence'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/trees_A_medium.gltf', '25_trees_a_med'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/tree_single_B.gltf', '26_tree_b'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/rock_single_A.gltf', '27_rock_a'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/rock_single_B.gltf', '28_rock_b'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/rock_single_C.gltf', '29_rock_c'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/rock_single_E.gltf', '30_rock_e'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/cloud_big.gltf', '31_cloud_big'),
    ('PackedScene', 'res://assets/environment/kaykit_medieval/cloud_small.gltf', '32_cloud_small'),
    ('Script', 'res://scenes/world/common/enemy_spawner.gd', '60_spawner'),
    ('Resource', 'res://data/enemies/ironbound_sentinel.tres', '61_ironbound'),
    ('Resource', 'res://data/enemies/rustbone_thrall.tres', '62_rustbone'),
    ('PackedScene', 'res://scenes/characters/npcs/npc.tscn', '70_npc'),
    ('PackedScene', 'res://scenes/characters/npcs/npc_rogue_hooded_model.tscn', '71_m_hooded'),
    ('PackedScene', 'res://scenes/characters/npcs/npc_barbarian_model.tscn', '72_m_barb'),
    ('Resource', 'res://data/dialogue/pell.tres', '73_d_pell'),
    ('Resource', 'res://data/dialogue/hadda.tres', '74_d_hadda'),
    ('Resource', 'res://data/merchants/hadda.tres', '75_shop_hadda'),
    ('Script', 'res://scenes/world/interactables/scene_door.gd', '80_door'),
    ('Script', 'res://scenes/world/interactables/lore_stone.gd', '81_lore'),
    ('Resource', 'res://data/lore/ironvein_camp.tres', '82_lore_camp'),
    ('Resource', 'res://data/lore/rustfall.tres', '83_lore_rustfall'),
    ('Resource', 'res://data/lore/second_gate_seal.tres', '84_lore_seal'),
]
zones = [  # name, x, z, radius, safe, priority, description
    ("TheIronveinHighlands", "Ironvein Highlands", 0, 0, 240, False, 0, "Cold hills of iron and stone"),
    ("CampZone", "Ironvein Camp", 0, 30, 30, True, 2, "Lanterns, canvas and a forge that never cools"),
    ("QuarryZone", "Rustfall Quarry", 105, -30, 36, False, 1, "Cut by the Spire's builders, held by the dead"),
    ("RidgeZone", "The Cinder Ridge", 0, -140, 32, False, 1, "The Second Gate stands on its crown"),
    ("TarnZone", "Frostmere Tarn", -110, 45, 30, False, 1, "Still water that freezes at night"),
    ("PassZone", "Ironvein Pass", 4, -80, 26, False, 1, "The climb to the ridge"),
]
lines = []
sub = []
sub.append('''[sub_resource type="FastNoiseLite" id="s1"]
frequency = 0.012
fractal_octaves = 4

[sub_resource type="NoiseTexture2D" id="s2"]
width = 512
height = 512
seamless = true
noise = SubResource("s1")

[sub_resource type="ProceduralSkyMaterial" id="s3"]
sky_top_color = Color(0.26, 0.4, 0.72, 1)
sky_horizon_color = Color(0.74, 0.79, 0.88, 1)
sky_curve = 0.14
ground_bottom_color = Color(0.58, 0.64, 0.76, 1)
ground_horizon_color = Color(0.74, 0.79, 0.88, 1)
sun_angle_max = 20.0
sun_curve = 0.1

[sub_resource type="Sky" id="s4"]
sky_material = SubResource("s3")
radiance_size = 2

[sub_resource type="Environment" id="s5"]
background_mode = 2
sky = SubResource("s4")
ambient_light_source = 3
ambient_light_energy = 0.85
tonemap_mode = 2
tonemap_white = 6.0
glow_enabled = true
glow_intensity = 0.6
glow_bloom = 0.05
glow_blend_mode = 1
fog_enabled = true
fog_light_color = Color(0.7, 0.76, 0.86, 1)
fog_density = 0.0016
fog_aerial_perspective = 0.6
fog_sky_affect = 0.0
volumetric_fog_enabled = true
volumetric_fog_density = 0.005
volumetric_fog_albedo = Color(0.9, 0.93, 1, 1)
volumetric_fog_anisotropy = 0.5
volumetric_fog_length = 90.0
volumetric_fog_sky_affect = 0.0
adjustment_enabled = true
adjustment_contrast = 1.06
adjustment_saturation = 0.95

[sub_resource type="ShaderMaterial" id="s6"]
shader = ExtResource("4_terrain_shader")
shader_parameter/grass_light = Color(0.56, 0.62, 0.4, 1)
shader_parameter/grass_dark = Color(0.33, 0.42, 0.3, 1)
shader_parameter/grass_warm = Color(0.64, 0.6, 0.42, 1)
shader_parameter/dirt = Color(0.5, 0.43, 0.37, 1)
shader_parameter/rock_light = Color(0.6, 0.61, 0.64, 1)
shader_parameter/rock_dark = Color(0.31, 0.32, 0.36, 1)
shader_parameter/flower_a = Color(0.85, 0.88, 0.95, 1)
shader_parameter/flower_b = Color(0.72, 0.62, 0.85, 1)
shader_parameter/noise_tex = SubResource("s2")
shader_parameter/rock_slope = 0.3

[sub_resource type="ShaderMaterial" id="s7"]
shader = ExtResource("7_grass_shader")
shader_parameter/root_colour = Color(0.3, 0.38, 0.25, 1)
shader_parameter/tip_colour = Color(0.68, 0.7, 0.48, 1)
shader_parameter/sway = 0.2
shader_parameter/wind_speed = 2.0

[sub_resource type="ShaderMaterial" id="s8"]
render_priority = -1
shader = ExtResource("9_cloud_sea")
shader_parameter/noise_tex = SubResource("s2")

[sub_resource type="PlaneMesh" id="s9"]
material = SubResource("s8")
size = Vector2(5000, 5000)

[sub_resource type="ShaderMaterial" id="s10"]
shader = ExtResource("10_water")
shader_parameter/noise_tex = SubResource("s2")

[sub_resource type="PlaneMesh" id="s11"]
material = SubResource("s10")
size = Vector2(70, 70)
subdivide_width = 8
subdivide_depth = 8
''')
for k, z in enumerate(zones):
    sub.append(f'''[sub_resource type="CylinderShape3D" id="z{k}"]
height = 400.0
radius = {z[4]}
''')


def node(name, typ, parent, props="", instance=None, extra_attr=""):
    head = f'[node name="{name}"'
    if typ:
        head += f' type="{typ}"'
    head += f' parent="{parent}"' if parent is not None else ""
    if instance:
        head += f' instance=ExtResource("{instance}")'
    head += extra_attr + "]"
    lines.append(head + ("\n" + props.strip() if props.strip() else "") + "\n")


lines.append('[node name="Floor002" type="Node3D" node_paths=PackedStringArray("spawn_waystone")]\nscript = ExtResource("1_floor_base")\nfloor_data = ExtResource("2_floor")\nspawn_waystone = NodePath("IronveinCamp/Waystone")\n')
node("WorldEnvironment", "WorldEnvironment", ".", 'environment = SubResource("s5")')
node("Sun", "DirectionalLight3D", ".", '''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 60, 0)
rotation_degrees = Vector3(-34, -30, 0)
light_color = Color(0.95, 0.95, 1, 1)
light_energy = 1.2
light_angular_distance = 0.8
light_volumetric_fog_energy = 1.2
shadow_enabled = true
directional_shadow_max_distance = 140.0
directional_shadow_blend_splits = true''')
node("Terrain", "Node3D", ".", f'''script = ExtResource("3_terrain")
noise_seed = 37
island_radius = 195.0
base_height = 10.0
hill_height = 30.0
hill_frequency = 0.009
plateaus = Array[Vector4]([Vector4(0.0, 30.0, 40, {camp_y}), Vector4(0.0, -140.0, 30, {ridge_y}), Vector4(105.0, -30.0, 32, 8.0), Vector4(-110.0, 45.0, 30, 6.5), Vector4(2.0, -52.0, 9, 25.5), Vector4(3.0, -64.0, 9, 29.0), Vector4(4.0, -80.0, 14, 33.0), Vector4(2.0, -103.0, 9, 37.0), Vector4(1.8, -108.5, 7, 39.0), Vector4(1.5, -115.0, 8, 41.5), Vector4(1.0, -124.0, 8, 44.0)])
paths = Array[PackedVector2Array]([PackedVector2Array(0, 30, 2, 0, 6, -40, 4, -80, 2, -112, 0, -128), PackedVector2Array(0, 30, 30, 18, 62, -4, 90, -22, 105, -30), PackedVector2Array(0, 30, -30, 40, -70, 46, -100, 45)])
path_width = 4.5
material = SubResource("s6")''')
node("CloudSea", "MeshInstance3D", ".", '''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, -38, 0)
cast_shadow = 0
mesh = SubResource("s9")''')
node("Frostmere", "MeshInstance3D", ".", '''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -110, 6.7, 45)
cast_shadow = 0
mesh = SubResource("s11")''')

# Camp
node("IronveinCamp", "Node3D", ".", 'script = ExtResource("13_solid")')
node("Waystone", None, "IronveinCamp", f'transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, {camp_y}, 30)\nwaystone_name = "Ironvein Waystone"', instance="14_waystone")
for nm, inst, x, z, yaw in [("Forge", "15_smith", 17, 22, -70), ("Bunkhouse", "16_home_a", -16, 18, 60),
                            ("Cookhouse", "17_home_b", -18, 42, 120), ("Lookout", "18_tower_a", 14, 46, 200),
                            ("Well", "19_well", 7, 40, 0)]:
    node(nm, None, "IronveinCamp", f"transform = {xf(x, camp_y, z, yaw, 9.0 if nm != 'Well' else 6.0)}", instance=inst)
for k, (x, z, yaw) in enumerate([(26, 34, 90), (26, 26, 90), (-27, 28, 90), (-6, 54, 0), (6, 54, 0)]):
    node(f"Fence{k}", None, "IronveinCamp", f"transform = {xf(x, camp_y, z, yaw, 4.0)}", instance="24_fence")

# The Second Gate on the Cinder Ridge
node("CinderRidge", "Node3D", ".", 'script = ExtResource("13_solid")')
node("GateArch", None, "CinderRidge", f"transform = {xf(0, ridge_y, -150, 0, 9.0)}", instance="21_gate")
node("WallWest", None, "CinderRidge", f"transform = {xf(-9, ridge_y, -150, 0, 9.0)}", instance="22_wall")
node("WallEast", None, "CinderRidge", f"transform = {xf(9, ridge_y, -150, 0, 9.0)}", instance="22_wall")
node("TowerWest", None, "CinderRidge", f"transform = {xf(-17, ridge_y, -152, 0, 9.0)}", instance="20_tower_b")
node("TowerEast", None, "CinderRidge", f"transform = {xf(17, ridge_y, -152, 0, 9.0)}", instance="20_tower_b")
node("SecondGate", "Node3D", "CinderRidge", f'''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, {ridge_y}, -145.5)
script = ExtResource("80_door")
prompt = "Enter"
label = "The Second Gate"
interact_id = "second_gate_door"
target_scene = ""
arrival_id = "second_gate"
style = "doorway"
required_flag = "second_gate_unsealed"
locked_text = "The seal is cold as deep winter. Whatever sleeps beyond it has not been woken yet."
terrain = NodePath("../../Terrain")''', extra_attr=' node_paths=PackedStringArray("terrain")')

# Quarry ruins
node("RustfallQuarry", "Node3D", ".", 'script = ExtResource("13_solid")')
node("WindingHouse", None, "RustfallQuarry", f"transform = {xf(118, 8, -42, 30, 9.0)}", instance="23_destroyed")

# Props
def scatter(name, src, count, seed, props):
    node(name, "Node3D", "Props", f'''script = ExtResource("5_scatter")
terrain_path = NodePath("../../Terrain")
source = ExtResource("{src}")
count = {count}
scatter_seed = {seed}
exclusions = Array[Vector3]([{EXCL}])
{props.strip()}''')

node("Props", "Node3D", ".")
scatter("Pines", "25_trees_a_med", 70, 11, "radius = 185.0\ncluster_threshold = 0.45\nsize_range = Vector2(6, 9)\ncollider_radius = 0.5\nmin_up = 0.75")
scatter("LonePines", "26_tree_b", 45, 12, "center = Vector2(-90, -40)\nradius = 80.0\nsize_range = Vector2(6, 10)\ncollider_radius = 0.045")
scatter("Crags", "30_rock_e", 60, 13, "radius = 188.0\nsize_range = Vector2(3, 8)\nsize_by_height = false\nsink = 0.2\nmax_tilt_deg = 14.0\ncollider_radius = 0.35\nmin_up = 0.45")
scatter("Scree", "29_rock_c", 120, 14, "radius = 188.0\nsize_range = Vector2(0.8, 2.6)\nsize_by_height = false\nsink = 0.15\nmax_tilt_deg = 16.0\nalign_to_ground = true\ncollider_radius = 0.35\nmin_up = 0.5\nvisibility_range = 160.0")
scatter("QuarryBlocks", "27_rock_a", 40, 15, "center = Vector2(105, -30)\nradius = 30.0\ninner_radius = 9.0\navoid_paths = false\nsize_range = Vector2(1.5, 4.0)\nsize_by_height = false\nsink = 0.1\nmax_tilt_deg = 25.0\ncollider_radius = 0.35\nmin_up = 0.4")
scatter("RidgeStones", "28_rock_b", 30, 16, "center = Vector2(0, -140)\nradius = 30.0\ninner_radius = 14.0\nsize_range = Vector2(1.2, 3.5)\nsize_by_height = false\nsink = 0.2\nmax_tilt_deg = 18.0\ncollider_radius = 0.35\nmin_up = 0.5")
node("Grass", "Node3D", ".", f'''script = ExtResource("6_grass")
terrain_path = NodePath("../Terrain")
tufts_per_chunk = 600
exclusions = Array[Vector3]([Vector3(0.0, 30.0, 14), Vector3(0.0, -146.0, 16), Vector3(105.0, -30.0, 22)])
material = SubResource("s7")''')

# Sky
node("Sky", "Node3D", ".")
node("FloorAbove", "MeshInstance3D", "Sky", '''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 40, 390, -380)
script = ExtResource("8_isle")
radius = 330.0
depth = 150.0
island_seed = 33''')
node("FloorBelow", "MeshInstance3D", "Sky", '''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -60, -300, 380)
script = ExtResource("8_isle")
radius = 300.0
depth = 120.0
island_seed = 21''')
for k, (x, y, z, r, seed) in enumerate([(310, 20, -90, 50, 41), (-300, 40, -60, 38, 42), (180, -10, 260, 44, 43)]):
    node(f"Isle{k}", "MeshInstance3D", "Sky", f'''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x}, {y}, {z})
script = ExtResource("8_isle")
radius = {r}.0
depth = {r + 10}.0
island_seed = {seed}''')
for k, (x, y, z, yaw, sc, big) in enumerate([(200, 25, -220, 30, 14, True), (-230, 10, 120, 80, 18, False), (90, -15, 250, 150, 12, True),
                                              (-70, 20, -270, 210, 16, False)]):
    node(f"Cloud{k}", None, "Sky", f"transform = {xf(x, y, z, yaw, sc)}", instance="31_cloud_big" if big else "32_cloud_small")

# Zones
node("Zones", "Node3D", ".")
for k, (nm, label, x, z, r, safe, prio, desc) in enumerate(zones):
    node(nm, "Area3D", "Zones", f'''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x}, 0, {z})
script = ExtResource("11_zone")
zone_name = "{label}"
description = "{desc}"
is_safe_zone = {"true" if safe else "false"}
zone_priority = {prio}''')
    node("Shape", "CollisionShape3D", f"Zones/{nm}", f'shape = SubResource("z{k}")')

# Landmarks
node("Landmarks", "Node3D", ".")
for nm, label, x, y, z, col in [("CampPoi", "Ironvein Camp", 0, camp_y + 4, 30, "Color(0.5, 0.9, 1, 1)"),
                                 ("QuarryPoi", "Rustfall Quarry", 105, 12, -30, "Color(1, 0.6, 0.4, 1)"),
                                 ("GatePoi", "The Second Gate", 0, ridge_y + 12, -150, "Color(0.7, 0.8, 1, 1)"),
                                 ("TarnPoi", "Frostmere", -110, 9, 45, "Color(0.55, 0.8, 1, 1)")]:
    node(nm, "Marker3D", "Landmarks", f'''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x}, {y}, {z})
script = ExtResource("12_poi")
label = "{label}"
colour = {col}''')

# Enemies
node("Enemies", "Node3D", ".")
for nm, data, x, y, z, count, sr, lr in [
        ("QuarryThrallsNorth", "62_rustbone", 98, 9, -40, 3, 7.0, 28.0),
        ("QuarryThrallsSouth", "62_rustbone", 112, 9, -18, 3, 7.0, 28.0),
        ("QuarrySentinels", "61_ironbound", 106, 9, -30, 2, 5.0, 26.0),
        ("MineRoadThralls", "62_rustbone", 58, 16, -2, 2, 6.0, 28.0),
        ("PassSentinels", "61_ironbound", 4, 34, -86, 2, 4.0, 24.0),
        ("RidgeSentinel", "61_ironbound", 0, ridge_y + 1, -128, 1, 3.0, 22.0),
        ("TarnThralls", "62_rustbone", -95, 8, 30, 2, 6.0, 26.0)]:
    node(nm, "Marker3D", "Enemies", f'''transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, {x}, {y}, {z})
script = ExtResource("60_spawner")
enemy_data = ExtResource("{data}")
count = {count}
spawn_radius = {sr}
leash_radius = {lr}''')

# NPCs
node("NPCs", "Node3D", ".")
node("Pell", None, "NPCs", f'''transform = Transform3D({yaw_basis(200)}, 4.5, {camp_y + 1}, 24.0)
npc_id = "pell"
display_name = "Pell Ashby"
title = "Lanternbearer Scout"
dialogue = ExtResource("73_d_pell")
model_scene = ExtResource("71_m_hooded")''', instance="70_npc")
node("Hadda", None, "NPCs", f'''transform = Transform3D({yaw_basis(-110)}, 10.5, {camp_y + 1}, 25.0)
npc_id = "hadda"
display_name = "Hadda Flint"
title = "Smith of the Camp"
dialogue = ExtResource("74_d_hadda")
model_scene = ExtResource("72_m_barb")
merchant = ExtResource("75_shop_hadda")''', instance="70_npc")

# Lore
node("LoreStones", "Node3D", ".")
for nm, res, x, z, yaw in [("CampLedger", "82_lore_camp", -5.0, 24.0, 40), ("SurveyMarker", "83_lore_rustfall", 92.0, -26.0, -60),
                           ("ColdSeal", "84_lore_seal", 6.0, -140.0, 180)]:
    node(nm, "Node3D", "LoreStones", f'''transform = Transform3D({yaw_basis(yaw)}, {x}, 30, {z})
script = ExtResource("81_lore")
entry = ExtResource("{res}")
terrain = NodePath("../../Terrain")''', extra_attr=' node_paths=PackedStringArray("terrain")')

head = [f'[gd_scene load_steps={len(ext) + len(sub) + 1} format=3]\n']
for typ, path, id_ in ext:
    head.append(f'[ext_resource type="{typ}" path="{path}" id="{id_}"]')
text = "\n".join(head) + "\n\n" + "\n".join(sub) + "\n" + "\n".join(lines)
w("scenes/world/floors/floor_002/floor_002.tscn", text)
