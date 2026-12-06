# Aetherbound – The Last Ascent: Technical Architecture

Engine: **Godot 4.7.2 stable**, GDScript, Forward+ renderer. Minimum Godot 4.4 because the project uses
`@export_tool_button`. Stay on the 4.7.x line for the whole single-player phase and only move up a minor
version between milestones, after rerunning the tests.

---

## 1. Concept analysis (what we are really building)

A full MMORPG needs servers, persistence, live operations and years of content. A solo or small
team cannot start there. The plan is:

1. Build a **single-player action RPG** that *feels* like an MMO: towns, safe zones, zone banners,
   a compass, waystones, floors and bosses, plus a world that clearly continues above you.
2. Keep gameplay state separate from presentation, and route player intent through commands. Then a
   server can later own the state without rewriting the game (see §10).
3. Make content **data-driven**: a floor, item, skill, enemy or quest is a Resource (`.tres`) plus,
   when needed, a scene. Floor 37 must not need new engine code.

What makes it "feel like an MMO" without other players:
- persistent towns with NPC routines;
- floor-wide progression gates and boss fights;
- named zones with danger levels;
- loot rarity, gear that shows on the character, and the stakes of hardcore death.

NPCs are never presented as real players.

---

## 2. How systems communicate

```
             ┌────────────── Autoloads (always alive) ──────────────┐
             │ EventBus   – cross-scene signals                     │
             │ Settings   – preferences, user://settings.cfg        │
             │ ItemDB     – every ItemData in data/items, by id     │
             │ GameState  – session data + CharacterSheet           │
             │ SceneLoader– threaded loading + loading screen       │
             └──────────────────────────────────────────────────────┘
                 ▲ emit                         │ read / call
                 │                              ▼
  Floor scene (FloorBase) ──spawns──► Player ──owns──► CameraRig, KnightModel, Health, Stamina,
        │                                                 Hurtbox, Hitbox
        ├─ IslandTerrain, PropScatter, GrassField (world building)
        ├─ AreaZone ──zone_entered/exited──► FloorBase ──current_zone_changed──► HUD, Player
        ├─ EnemySpawner ──spawns──► Enemy (EnemyData) ──owns──► SkeletonModel, Health, Hurtbox, Hitbox
        ├─ Waystone (spawn/respawn)        PointOfInterest ──group "poi"──► Compass
        ├─ LootDrop (spawned by FloorBase on enemy_killed, picked up into the CharacterSheet)
        └─ HUD, PauseMenu, CharacterMenu (added by FloorBase)

  RPG:     GameState.character (CharacterSheet: level, XP, attributes, gold, pack, equipment)
           ──changed / equipment_changed──► Player (max health/stamina, damage, knight gear)
           ──changed──► Hud (XP bar), CharacterMenu (when open)
           FloorBase: enemy_killed → add_xp + roll LootTable → LootDrop ×n

  Combat:  attacker's Hitbox ──scan() during the AttackData hit window──► defender's Hurtbox
           ──take_hit(DamageInfo)──► Player / Enemy (block, parry, dodge, poise, damage)
           ──EventBus.damage_dealt──► CombatOverlay (damage numbers), Hud (target frame)
```

Rules:
- **Call down, signal up.** A parent calls its children's methods. A child reports to its parent
  through signals.
- **EventBus only for cross-tree events.** These are events whose sender and receiver don't know
  each other, such as world → UI. Every signal on it must have a real emitter and listener.
- **Data in Resources, behaviour in scenes.** For example, `FloorData` (resource) describes a floor;
  the floor scene builds it.
- **Visual and logic split.** Gameplay code talks to `KnightModel` (show gear, play clip) and never
  to the imported glTF directly. Swapping the art later only touches `knight_model.gd`.

---

## 3. Folder structure

```
aetherbound/
├── project.godot              input map, autoloads, physics layers, rendering
├── autoload/                  global singletons (registered in project.godot)
│   ├── event_bus.gd  settings.gd  item_database.gd  game_state.gd  scene_loader.gd
├── assets/                    imported third-party art (CC0 / OFL), never edited by hand
│   ├── characters/kaykit/     Knight.glb (+ 70 animations), LICENSE.txt
│   ├── characters/kaykit_skeletons/  Skeleton_Warrior/Minion.glb, axe, blade, shield (.gltf), LICENSE.txt
│   ├── environment/kaykit_medieval/   buildings, trees, rocks, clouds (.gltf), LICENSE.txt
│   └── fonts/                 Cinzel.ttf, OFL.txt
├── data/                      content as Resources
│   ├── floors/floor_001.tres
│   ├── attacks/               18 AttackData files (knight combos/heavies, skill moves, drinking, skeleton swings)
│   ├── enemies/               skeleton_warrior.tres (Hollow Sentinel), skeleton_minion.tres (Hollow Thrall)
│   ├── items/                 19 ItemData files (weapons, shields, helmets, cloaks, trinkets, draughts, materials)
│   ├── loot/                  hollow_thrall.tres, hollow_sentinel.tres (LootTable)
│   └── skills/                gale_thrust, whirling_ember, second_wind, sundering_quake (SkillData)
├── scripts/data/              Resource class definitions: FloorData, EnemyData
├── scripts/combat/            AttackData, DamageInfo, HealthComponent, StaminaComponent, Hitbox, Hurtbox, HitStop
├── scripts/rpg/               Rarity, ItemData, ItemInstance, LootTable, SkillData, CharacterSheet
├── shaders/                   terrain_stylized, grass_blades, water_stylized, cloud_sea
├── scenes/
│   ├── characters/common/     character_model.gd (base: play / play_once / flash)
│   ├── characters/knight/     knight_model.tscn/.gd   (shared visual)
│   ├── characters/enemies/    enemy.tscn/.gd (generic AI), skeleton/ (model scenes + skeleton_model.gd)
│   ├── characters/player/     player.tscn/.gd, camera_rig.gd
│   ├── menus/                 main_menu.tscn/.gd
│   ├── ui/                    hud, compass, stat_bar, combat_overlay, action_bar, item_icon,
│   │                          character_menu, pause_menu, settings_panel, loading_screen, aether_theme.tres
│   └── world/
│       ├── common/            reusable world pieces: floor_base, island_terrain, prop_scatter,
│       │                      grass_field, floating_island, area_zone, waystone, point_of_interest,
│       │                      solid_props, enemy_spawner, loot_drop
│       └── floors/floor_001/  floor_001.tscn
├── tests/                     smoke_test (movement/world), flow_test (menu→floor→title), combat_test, rpg_test
└── docs/                      this file, MILESTONES.md
```

Planned folders (created when their milestone starts, not before):
- `scenes/characters/npcs/`
- `data/quests/`, `data/dialogue/`
- `autoload/save_manager.gd`

---

## 4. Autoloads

| Name | File | Responsibility |
|---|---|---|
| `EventBus` | autoload/event_bus.gd | Signals: `floor_entered`, `zone_entered/exited`, `current_zone_changed`, `player_respawned`, `player_died`, `pause_changed`, `damage_dealt`, `enemy_killed`, `lock_target_changed`, `notice`, `player_leveled_up`, `loot_picked_up`. Each signal's comment names its emitter and listeners. |
| `Settings` | autoload/settings.gd | Mouse/stick sensitivity, invert Y, FOV, fullscreen, V-Sync, FPS display. Saved to `user://settings.cfg`. Handles F11 / F3 globally. |
| `ItemDB` | autoload/item_database.gd | Loads every `ItemData` in `data/items/` at startup (works in exported builds: `.remap` names are handled). `get_item(id)`, `all_items()`, `count()`. Save data stores item ids and looks them up here. |
| `GameState` | autoload/game_state.gd | Character name and appearance, `character` (the `CharacterSheet`), current/highest floor, play time. `start_new_game` builds the sheet with the starting kit picked in character creation. `enter_floor(n)` loads `data/floors/floor_%03d.tres` and asks SceneLoader to switch. Plain data only (`CharacterSheet.to_dict()`), so Milestone 7 can serialize it directly. |
| `SceneLoader` | autoload/scene_loader.gd | `change_scene(path, floor_data)`: fades in the loading screen, loads on a background thread, swaps the scene, fades out. Exactly one floor in memory. |

Order matters: `GameState` references `SceneLoader` at call time only, so load order is not an issue.
The order in project.godot is EventBus, Settings, ItemDB, GameState, SceneLoader. ItemDB must come
before GameState, whose `_ready()` builds a default character from items.

---

## 5. Scenes and node hierarchies

### Player – `scenes/characters/player/player.tscn`
```
Player (CharacterBody3D) player.gd        group "player", layer 2 (player), mask 1+3 (world, enemies)
├── CollisionShape3D  Capsule r=0.38 h=1.8, y=0.9
├── Health (HealthComponent)  max from sheet   Stamina (StaminaComponent)  max/regen from sheet, after 0.7 s
├── Hurtbox (Area3D, team "player", layer 6)  Capsule r=0.45
├── Visual (Node3D)                       rotated to face movement (model faces +Z)
│   ├── KnightModel (instance of knight_model.tscn)
│   └── Hitbox (Node3D, team "player")    box shaped per AttackData, +Z = forward
└── CameraRig (Node3D) camera_rig.gd      top_level = true (follows smoothly, not rigidly)
    └── SpringArm3D  length 5, margin 0.2, shape Sphere r=0.25, mask 1 (world)
        └── Camera3D  current, fov 70, far 2500
```
Properties to note: `floor_max_angle` 48°, `floor_snap_length` 0.45. Gravity is
`physics/3d/default_gravity` = 18 m/s², heavier than real life for snappy jumps.

States:
- `GROUND`: idle / walk / run / sprint (drains stamina), or strafing while locked on.
- `AIR`: jump / fall, with coyote time and jump buffering.
- `DODGE`: fixed-length roll with eased speed; invulnerable for the first 0.32 s; costs 22 stamina.
- `ATTACK`: plays an AttackData (combo swing, heavy, skill, or drinking a draught). Lunges until the hit window closes, scans the Hitbox inside the
  window, accepts a buffered light / heavy / dodge press that fires when the window closes, and
  returns control at `recovery_end`.
- `BLOCK`: guard in a 140° front cone. Within 0.2 s of raising it, a hit is parried (no damage,
  attacker staggered); after that it costs stamina and lets 10 % (shield) or 30 % (weapon) through.
  With too little stamina the guard breaks.
- `HIT`: flinch with knockback (0.42 s; 0.9 s after a guard break).
- `DEAD`: death animation; FloorBase revives the player at the Waystone after 4 s.

Lock-on (Tab / middle mouse / R3) picks the visible enemy closest to the screen centre. The camera
then looks past the player at the target with a shoulder offset; a sideways mouse or stick flick
switches target, and the lock moves on by itself when the target dies. Without a lock, attacks
snap to the nearest enemy within 4 m in the direction being pushed (soft lock).

RPG hooks (Milestone 3):
- `sheet` is `GameState.character`. `_apply_sheet()` pushes max health, max stamina and stamina
  regen into the components whenever the sheet changes; a level-up also refills both.
- Weapon damage comes from `sheet.damage()`, attack animations are sped up by `sheet.attack_speed()`,
  and incoming damage is multiplied by `sheet.damage_taken_multiplier()` (defence).
- `_refresh_model()` shows the equipped gear on the KnightModel and adds the rarity glow to
  Rare-or-better weapons. Whether the player fights with a greatsword or has a shield comes from the
  sheet, not from the creation choices.
- `skills: Array[SkillData]` (4 slots), `skill_cooldowns`, `use_skill(i)` / `skill_error(i)`.
  `drink_potion(index = -1)` drinks the best (or a given) draught, with a 1 s cooldown.
- Overburdened (pack heavier than `carry_capacity()`): no sprint, 75 % move speed, dodges cost double.

### Enemy – `scenes/characters/enemies/enemy.tscn`
```
Enemy (CharacterBody3D) enemy.gd          group "enemy", layer 3 (enemies), mask 1+2+3
├── CollisionShape3D  (capsule sized from EnemyData at runtime)
├── Health (HealthComponent)
├── Hurtbox (Area3D, team "enemy", layer 6) └── Shape
└── Visual
    ├── <model_scene from EnemyData>   e.g. SkeletonWarriorModel (axe + shield attached to hand bones)
    └── Hitbox (Node3D, team "enemy")
```
AI states:
- `SPAWNING` (rise from the ground on respawn) → `IDLE` ⇄ `PATROL` (wander within `patrol_radius`).
- Detection: within `detection_radius`, in a 140° front cone (or within 5 m), with line of sight.
  It then goes `ALERT` (taunt) → `CHASE`.
- In range it takes one of 2 attack slots and goes `ATTACK`; without a slot it circles the player.
- `HIT` and `STAGGER` interrupt it. Poise damage (accumulating, regenerating) and parries cause
  stagger, and a staggered enemy takes 50 % more damage.
- `RETURN`: it gives up when the player is beyond `lose_radius`, it is dragged past `leash_radius`,
  or the player reaches a safe zone. While returning it is immune and heals to full.
- `DEAD`: death clip, corpse sinks after 5 s, spawner respawns after `respawn_time`.
- Idle enemies more than 70 m from the player skip their AI tick.

### KnightModel – `scenes/characters/knight/knight_model.tscn`
```
KnightModel (Node3D) knight_model.gd
└── Knight (instance of assets/characters/kaykit/Knight.glb, scaled to 1.8 m)
    ├── Rig/Skeleton3D/handslot_r/1H_Sword, 2H_Sword       ← weapon meshes
    ├── Rig/Skeleton3D/handslot_l/*_Shield                  ← shield meshes
    ├── Rig/Skeleton3D/head/Knight_Helmet, chest/Knight_Cape
    └── AnimationPlayer (Idle, Walking_A, Running_A/B, Jump_*, Dodge_*, 1H/2H attacks, Block*, Hit_*, Death_*…)
```
`apply_options({helmet, cape, shield, weapon})` shows or hides gear; the player calls it with
`CharacterSheet.appearance()`, which is derived from the equipped items' `model_key`.
`set_weapon_glow(colour)` adds an additive overlay on the sword meshes that survives hit flashes
(`CharacterModel.set_base_overlay`). `play(clip, blend, speed)` cross-fades; `play_once` restarts a clip.

### Floor – `scenes/world/floors/floor_001/floor_001.tscn`
```
Floor001 (Node3D) floor_base.gd     exports: floor_data, spawn_waystone, kill_height
├── WorldEnvironment, Sun (DirectionalLight3D)
├── Terrain (IslandTerrain @tool)   plateaus (Vector4 x,z,r,h), paths (PackedVector2Array), material
├── CloudSea (MeshInstance3D + cloud_sea shader), Mirrormere (water)
├── Dawnhollow (SolidProps) ─ Waystone + KayKit buildings       (trimesh colliders added at runtime)
├── WardensKeep (SolidProps), RuinsOfOldLumen (SolidProps)
├── Props ─ PropScatter ×7 (trees, groves, rocks)               (MultiMesh + cylinder colliders)
├── Grass (GrassField)                                           (chunked MultiMesh, 85 m fade)
├── Sky ─ FloatingIsland ×6, KayKit clouds                       (the floor above is visible)
├── Zones ─ AreaZone ×7 (Area3D + tall CylinderShape3D)
├── Landmarks ─ PointOfInterest ×4                               (shown on the compass)
└── Enemies ─ EnemySpawner ×6 (14 skeletons): road, keep gate, ruins ×2, Thornwood, Hollowpine
```
At runtime FloorBase adds `Player`, `Hud` (CanvasLayer 10), `PauseMenu` (CanvasLayer 50) and
`CharacterMenu` (CanvasLayer 40, added last so it sees Esc before the pause menu).
It also keeps the zone stack and emits `current_zone_changed`, and revives the player after defeat
(taking `defeat_xp_penalty` = 10 % of the XP toward the next level, never a level).
On `enemy_killed` it gives XP (`sheet.xp_for_kill`: ±10 % per level of difference, 10–150 %),
rolls the enemy's `LootTable` and spawns `LootDrop`s; `spawn_drop(item, gold, origin, delay)` is
also used by the character menu's Drop button.

### LootDrop – `scenes/world/common/loot_drop.gd` (built in code, `LootDrop.make()`)
A spinning gem in the item's colour (gold: a stack of coins) with an OmniLight3D; equipment of
Uncommon or better also sends up a light beam whose height grows with rarity. It arcs out of the
body, then drifts toward the player within 2.6 m and is picked up within 0.9 m. A full pack leaves
it on the ground with a warning. Items the player dropped wait 2 s *and* until the player has
walked away. Drops vanish after 180 s.

**Making a new floor** (the floor template workflow):
1. Duplicate `floor_001.tscn` into `floors/floor_00N/`.
2. Change the Terrain seed, plateaus and paths, and the terrain shader colours (snow, sand, ash).
3. Re-place the buildings, zones and landmarks.
4. Create `data/floors/floor_00N.tres` (Inspector → New FloorData) and set `scene_path`.

`GameState.enter_floor(N)` then works with no code changes.

### Waystone – `scenes/world/common/waystone.tscn`
```
Waystone (Node3D) waystone.gd       group "waystone"
├── Base, Step, Plinth (MeshInstance3D)   Crystal (mesh + OmniLight3D)   Rings (2 tori)
├── Motes (GPUParticles3D)
├── Body (StaticBody3D) – plinth cylinder; a sloped platform collider is added in _ready
└── SpawnPoint (Marker3D) – player arrives here facing -Z
```

### HUD – `scenes/ui/hud.tscn`
```
Hud (CanvasLayer) hud.gd
└── Root (Control, full rect, mouse ignore)
    ├── CombatOverlay (Control) combat_overlay.gd   enemy bars, lock marker, damage numbers (drawn)
    ├── CharacterPlate: NameLabel, FloorLabel, HealthBar (StatBar) + HealthText, StaminaBar (StatBar),
    │                   XpText ("Lv 3   120 / 311 XP   +3 points (I)"), XpBar (StatBar)
    ├── TargetFrame: TargetName, TargetBar    locked target, or the last enemy hit (6 s)
    ├── ActionBar (HBox) action_bar.gd   4 skill ItemIcons (cooldown sweep, lock veil "Lv 5") + draught slot
    ├── PickupFeed (VBox)                 "+54 XP", "+12 gold", item names in rarity colour; lines fade
    ├── DeathOverlay: "YOU HAVE FALLEN"
    ├── Compass (Control) compass.gd       ZoneLabel
    ├── Banner: BannerTitle, BannerSubtitle      Toast      MouseHint      FpsLabel
    └── HelpPanel (PanelContainer)              F1 toggles; hides itself after 15 s
```

### Menus
- **MainMenu** (`scenes/menus/main_menu.tscn`, root Node3D) has two parts:
  - A 3D vignette: the knight on a floating island, with a slowly swaying camera.
  - A `UI` CanvasLayer containing MainButtons, CreatePanel (name and appearance, previewed live),
    CreditsPanel and SettingsPanel.
- **PauseMenu** runs while the tree is paused (`process_mode = Always`). It pauses and unpauses the
  SceneTree and releases or recaptures the mouse.
- **CharacterMenu** (`scenes/ui/character_menu.tscn`, layout built in code) pauses the tree while
  open. Columns: attributes with "+" buttons and derived combat stats; 5 equipment slots; the 8×5
  pack; a details panel comparing the selected item with the equipped one, with Equip / Use /
  Unequip and Drop. Mouse: click selects, double-click or right-click acts. Gamepad: focus selects,
  Cross acts, Triangle drops, Circle or Share closes. Item and skill icons are vector glyphs drawn
  by `ItemIcon`, so no image files are needed.
- **SettingsPanel** builds its rows in code from a short list. Every change writes to `Settings`
  immediately, and the file is saved on close.

### Signals wired in code (no editor connections needed)
| Emitter | Signal | Listener |
|---|---|---|
| AreaZone | `body_entered/exited` → `EventBus.zone_entered/exited` | FloorBase (zone stack) |
| FloorBase | `EventBus.current_zone_changed(zone, previous)` | Hud (label, banner), Player (`in_safe_zone`) |
| FloorBase | `EventBus.player_respawned("fell" / "defeated")` | Hud (toast, hide defeat screen) |
| Player | `EventBus.player_died` | FloorBase (revive after 4 s), Hud (defeat screen) |
| Player, Enemy | `EventBus.damage_dealt(target, info)` | CombatOverlay (numbers), Hud (target memory) |
| Enemy | `EventBus.enemy_killed(enemy)` | Hud (toast), FloorBase (XP and loot) |
| CharacterSheet | `changed` | Player (`_apply_sheet`), Hud (XP bar), CharacterMenu (refresh while open) |
| CharacterSheet | `equipment_changed` | Player (`_refresh_model`: gear and weapon glow) |
| CharacterSheet | `leveled_up(level)` → FloorBase → `EventBus.player_leveled_up` | Hud (banner), Player (refill) |
| LootDrop | `EventBus.loot_picked_up(item, amount)` | Hud (pickup feed) |
| Player, LootDrop, FloorBase | `EventBus.notice(text, kind)` | Hud ("warning" → toast, "xp" / "info" → feed) |
| Enemy | `died(enemy)` | EnemySpawner (respawn timer) |
| Player | `EventBus.lock_target_changed(target)` | No listener yet (the HUD reads `player.lock_target` each frame; Milestone 8 audio) |
| Hitbox | `hit_landed(hurtbox, info)` | Player (hit-stop, camera shake) |
| HealthComponent | `changed`, `died` | Hud (bar), Player / Enemy (death) |
| StaminaComponent | `changed`, `exhausted` | Hud (bar, flash when empty) |
| CameraRig | `target_switch_requested(direction)` | Player (switch lock target) |
| SettingsPanel | `closed` | PauseMenu / MainMenu (show their buttons again) |
| Buttons | `pressed` | connected in each menu's `_ready()` |

To connect in the editor instead: select the node → **Node** dock → **Signals** → double-click the
signal → pick the receiver → Connect. Delete the matching `.connect()` line in the code, or the
handler will run twice.

---

## 6. Input map (Project → Project Settings → Input Map)

| Action | Keyboard / mouse | Controller (Godot / SDL layout) |
|---|---|---|
| move_forward / back / left / right | W S A D | Left stick |
| camera_left / right / up / down | Arrow keys (and mouse when captured) | Right stick |
| camera_zoom_in / out | Mouse wheel | – |
| camera_zoom_cycle | – | D-pad down (button 12): near / middle / far |
| jump | Space | Cross / A (button 0) |
| sprint (hold) | Shift | L3 (button 7) |
| walk (hold) | Alt | (tilt the stick lightly) |
| dodge | Ctrl | Circle / B (button 1) |
| pause | Esc | Options / Start (button 6) |
| toggle_help / toggle_fps / toggle_fullscreen | F1 / F3 / F11 | – |

| attack_light | Left mouse | R1 (button 10) |
| attack_heavy | Right mouse | R2 (axis 5) |
| block (hold) | Q | L1 (button 9) |
| lock_target | Middle mouse, Tab | R3 (button 8); flick right stick to switch |
| skill_1 / skill_2 / skill_3 / skill_4 | 1 / 2 / 3 / 4 | Square (2) / Triangle (3) / D-pad left (13) / D-pad right (14) |
| use_potion | R | D-pad up (11) |
| character_menu | I | Share / Back (button 4) |
| item_drop (in the character menu) | Delete, X | Triangle (3) |

Menus use Godot's built-in `ui_*` actions, so the D-pad and Cross/A work there automatically.
Triangle is both skill 2 and item_drop: the character menu pauses the game, so they never clash.
Reserved for Milestone 4: `interact` (E / a free button, decided with the NPC work).

## 7. Physics layers
| Layer | Name | Used by |
|---|---|---|
| 1 | world | terrain, buildings, trees, rocks, waystones |
| 2 | player | Player body |
| 3 | enemies | Enemy bodies |
| 4 | interactables | (M4) NPCs, chests, doors |
| 5 | triggers | AreaZone (mask = player) |
| 6 | hurtboxes | Hurtbox areas; Hitbox shape queries use mask 6. Teams prevent friendly fire. |

---

## 8. Data-driven content (Resources)

Already in use:
- `FloorData`: number, name, subtitle, scene path, recommended level, loading tips.
- `AttackData`:
  - animation and speed, damage multiplier, poise damage, knockback, heavy flag, stamina cost,
    hit-stop
  - hit window and recovery as fractions of the clip, lunge distance, tracking, hit box size
  - The hit windows were measured from the weapon-tip speed in each KayKit clip.
- `EnemyData`:
  - name, level, model scene, health, damage, poise, stagger time, block chance
  - speeds, detection / lose / leash / patrol radii, attacks, attack range and cooldown
  - animation clip names
  - A new enemy type is a model scene plus a `.tres`.

- `EnemyData` also has `xp_reward` and `loot_table` (Milestone 3).
- `ItemData` (`scripts/rpg/item_data.gd`):
  - id, display name, description, kind (equipment / consumable / material), slot (weapon,
    off-hand, head, back, trinket), icon glyph and colour, weight, value, required level, max stack
  - `weapon_kind` (1h_sword / 2h_sword) and `model_key` (which KnightModel mesh it shows)
  - stats: damage, defense, max health, max stamina, STR / VIT / END / AGI; heal and stamina restore
  - `can_roll_rarity` (off for starter gear)
- `ItemInstance` (RefCounted, not a Resource): one owned item = ItemData + count + rarity +
  rolled bonus stats. `stat(key)` = base × rarity multiplier (damage, defence, health, stamina)
  + bonuses. `to_dict()` / `from_dict()` store the id, so saves survive data edits.
- `Rarity`: Common, Uncommon, Rare, Epic, Legendary, Mythic. Drop weights 600/250/100/40/9/1,
  stat multipliers 1.0 → 1.85, one bonus stat per tier above Common, a colour per tier.
- `LootTable`: weighted items, rolls, chance per roll, stack range, minimum rarity, gold range.
- `SkillData`: name, description, unlock level, cooldown, stamina cost, icon, an `AttackData` for
  one-handed and one for two-handed weapons, damage bonus, heal and stamina fractions.
  A new skill is a new `.tres` (plus an AttackData if it swings), not new code.
- `CharacterSheet` (RefCounted, in `GameState.character`): all RPG state and formulas:

  | Value | Formula |
  |---|---|
  | XP to next level | round(60 × level^1.5); 3 attribute points per level; max level 100 |
  | Max health | 60 + 8 × VIT + gear |
  | Max stamina | 75 + 5 × END + gear |
  | Damage | weapon damage × (1 + 0.04 × (STR − 5)) + other gear damage |
  | Damage taken | × 50 / (50 + defence) |
  | Attack speed | 1 + 0.015 × (AGI − 5), at least 0.7 |
  | Stamina regen | × (1 + 0.04 × (AGI − 5)) |
  | Carry capacity | 50 + 3 × STR |

Planned. Each gets a `class_name` script and `.tres` files in `data/`:
- `BossData`:
  - `BossPhase` list (health threshold, attack pattern weights, enrage timer), arena scene, rewards
- `QuestData`:
  - objectives (kill N of id, collect item, reach zone, talk to NPC, escort), rewards, prerequisites
  - Progress advances from `EventBus` events such as `enemy_killed`, `item_picked`, `zone_entered`.
- `DialogueData`:
  - nodes with lines, speaker, choices and conditions (quest state, story flags)

---

## 9. Save system (Milestone 7, designed now)

`SaveManager` autoload. One file per character: `user://saves/<slot>.json`.
- **Format:** JSON with a `"version"` field. A table of migration functions upgrades old saves.
- **What is stored:**
  - GameState: character, floor, story flags, play time
  - player transform, level, XP and attributes
  - inventory, equipment, skills and quest states (ids, not node paths)
- **Corruption protection:**
  1. Write to `<slot>.json.tmp`, flush and close.
  2. Rename the previous file to `<slot>.json.bak`.
  3. Rename `.tmp` → `.json`. A crash at any point leaves at least one valid file.
  4. Store a SHA-256 of the payload. Reject and fall back to `.bak` if it doesn't match.
  5. Validate types and ranges on load. Never `str_to_var` untrusted data, which can create objects.
- **When it autosaves:**
  - at Waystones
  - on floor change
  - after boss kills and quest turn-ins
  - every 5 minutes in safe zones
  - on quit
- **Hardcore:**
  - single slot, autosave only, and the save is deleted (moved to a "Memorial" record) on death
  - The death screen shows character statistics either way.
  - Normal mode respawns at the last Waystone with a small durability/XP penalty.

## 10. Multiplayer path (Milestone 9, designed now)

- **Authority:**
  - A dedicated authoritative server built from the same Godot project with a headless export.
  - Clients send *commands* (move input, "use skill 3", "buy item 12"), never results.
- **Prepare now:**
  - The player controller reads input in one place (`_move_input()` and actions). That can be
    swapped for a command stream.
  - Damage, loot and quest state will live in plain-data components, not in UI nodes.
- **Transport:**
  - Godot high-level multiplayer (ENet) with `MultiplayerSynchronizer` for remote characters in
    shared towns.
  - Server-side validation of movement speed, cooldowns, inventory changes and trades.
- **Accounts and persistence:**
  - A separate small web service with a database for accounts, characters, guilds and friends.
  - The game server talks to it; clients never touch the database.
- **Parties, guilds, chat, trading:** server-owned systems with their own EventBus-style message
  types, added only after the single-player game is complete.

## 11. Performance strategy

- **One floor in memory at a time.** The next floor is loaded on a background thread behind the
  loading screen.
- **Instancing:** trees, rocks and grass use MultiMesh, about 30 draw calls for thousands of
  instances. Grass is chunked and fades out at 85 m through visibility ranges.
- **Collision:** cheap cylinder colliders for props. Exact trimesh colliders only for the few buildings.
- **AI:**
  - Idle enemies more than 70 m away skip their AI tick (done).
  - Detection checks run 4 times a second rather than every frame (done).
  - Planned: spawners pool enemy instances instead of freeing and re-creating them.
- **Profiling:** use the Godot profiler and monitors, plus the F3 FPS counter. The smoke test asserts
  ≥ 60 fps; the current result is 165 fps on an RTX 4070 Laptop GPU at 1600×900.

---

## 12. Roadmap

| # | Milestone | Done when |
|---|---|---|
| 1 | Foundation | ✅ Title, character creation, Floor 1 world, third-person movement/camera, HUD, pause, settings, tests |
| 2 | Combat | ✅ Light combos and heavies (1H and 2H), block/parry, dodge i-frames, stamina, health, hit reactions, two skeleton enemy types with full AI, lock-on, damage numbers, hit-stop, defeat and respawn |
| 3 | RPG systems | ✅ XP/levels, attributes, derived stats, 40-slot pack with weight, 5 equipment slots shown on the knight, rarity (Common → Mythic), loot tables and world drops, 4 data-driven skills, healing draughts, character menu |
| 4 | World | Dawnhollow NPCs with dialogue, merchant, quests + tracker, first dungeon (KayKit Dungeon pack, CC0), interactables |
| 5 | Boss | Floor 1 boss at Warden's Keep: phases, AoE, enrage, boss bar, rewards, unlock Floor 2 |
| 6 | Story | Dialogue system, cutscenes (AnimationPlayer + camera rails), story flags and events |
| 7 | Save + death | SaveManager, autosave, death screen, hardcore mode |
| 8 | Expansion | Floors 2-5 from the template, new monsters and bosses, day/night, weather, visual polish |
| 9 | Multiplayer | Prototype authoritative server, shared town, parties, then guilds and trading |

---

## 13. Story bible (summary)

**The game inside the game.** *Aetherbound* is a full-dive VR MMORPG from the studio Lumen Forge. Its
world is the **Spire**: one hundred floating floors stacked into the sky, each a world of its own,
joined by gates that open only when that floor's warden falls.

**Launch night.** Forty thousand players log in. An hour later the logout option disappears, and a
voice calling itself **the Architect** speaks to everyone at once: *the only way out is up.* What
happens to those who fall, it does not say.

**The central mystery.** The Spire was built on top of something older. The **Ruins of Old Lumen** on
Floor 1 belong to *Lumen*, an earlier world from the same studio that was quietly shut down after its
testers stopped waking up. The Architect is Corin Ashvale, Lumen Forge's lead designer, who vanished
a year before launch. He did not lock the players in. Something left behind in Lumen, which players
come to call **the Undercurrent**, seized the login system. Corin's announcement was a desperate
improvisation. The Spire's top floor holds the **Keystone**, which can only be turned by players who
have earned authority over every floor beneath it. The climb itself is the override.

The fallen are not simply dead. They are drawn into the Undercurrent, and fragments of them return
on later floors as "echoes". This is the source of the game's saddest side stories.

**Important characters (original):**
- **Mira Solenne**, the quiet guide at the Dawnhollow Waystone. She knows too much about the ruins,
  and is revealed on Floor 50 as an echo of a Lumen tester.
- **Brother Hale**, chapel keeper, who writes the name of every fallen player in a book that never
  runs out of pages.
- **Varek Holt**, charismatic founder of the guild *Vanguard of the Dawn* and the front-line hero of
  the early floors. On Floor 25 he betrays the other guilds: he seals a gate to bargain with the
  Undercurrent for his own guild's release.
- **Tamsin Reed**, a blacksmith's apprentice who refuses to leave the safe zone. Her arc is about
  courage, not combat.
- **Guilds:**
  - *The Gilded Ledger*: merchants who hoard and profit from fear.
  - *The Lanternbearers*: healers and scouts who map every floor for free.
  - *Vanguard of the Dawn*: the front-line guild.

**Floor themes (1-100).** Floors 1-10 follow the brief:
1. Verdant Reach
2. Ironvein Highlands
3. Thornwild
4. Mirrorfall Lakes
5. Sunken Dunes
6. Frosthold
7. Emberdeep
8. Kingdom of Aldmere
9. Gloamwood
10. Bastion of the First Ten

Later floors by band:

| Band | Theme |
|---|---|
| 11-20 | Coastal cliffs and pirates, crystal caverns, sky bridges, fungal jungle, clockwork city, sunken cathedral, salt flats, storm peaks, twin-moon marsh, Hall of Echoes |
| 21-30 | Autumn vineyards, bone deserts, floating archipelago, mirror maze, Vanguard's betrayal (sealed gate), glass forest, lava terraces, library of lost names, aurora tundra, colosseum |
| 31-40 | Cherry-blossom valley, rust wastes, coral kingdom (underwater), haunted manor district, giant's garden, inverted castle, starlit plains, plague village, wind temples, Dragon roost |
| 41-50 | Obsidian canyon, moth forests, frozen sea, sand-buried metropolis, clocktower vertical floor, Elder grove, Thunder steppes, dream orchard, Lumen remnant (first glitches), Mira's revelation |
| 51-60 | Broken floors stitched together, gravity islands, abyssal trench, painted world, beast kingdom, silent city of echoes, crystal sea, phantom railway, ash cathedral, Undercurrent breach |
| 61-70 | Sky whales, mechanical forest, labyrinth of doors, volcanic archipelago, moonlit monastery, ruined Lumen Forge office (meta floor), tidal fortress, mirror of the player's past, black-ice peaks, Twin Wardens |
| 71-80 | Overgrown wreckage, nightmare carnival, cloud citadel, sunless jungle, Corin found, dragon graveyard, citadel of guilds, world-tree roots, frozen time, Floor of the Fallen (echo boss) |
| 81-90 | Heaven's gate meadows, collapsing floors, starfall desert, silver kingdom, prison of the Undercurrent, hall of every boss, ocean of glass, last town (Final Waystone), storm of memories, Keystone approach |
| 91-100 | Ten "trial" floors that remix earlier themes with the Undercurrent's corruption, ending at Floor 100: The Keystone |
