# Milestone record

## ✅ Milestone 1 – Foundation (complete)

### Completed features
- **Godot 4.7 project:**
  - input map for keyboard, mouse and controller
  - named physics layers
  - custom fantasy UI theme with the Cinzel title font
  - four autoloads
- **Title screen:**
  - 3D vignette of the knight on a floating island above a sea of clouds
  - buttons: Begin the Ascent, Settings, Credits, Quit
  - full controller navigation
- **Character creation:**
  - name, helmet on/off, cape on/off, arming sword or greatsword, four shield styles or none
  - a live preview on the title-screen knight
  - the prologue text
- **Loading screen:** threaded scene loading with floor title, subtitle, progress bar and a random lore tip.
- **Floor 1 – The Verdant Reach:**
  - a 380 m floating island whose cliffs drop into a sea of clouds
  - the town of Dawnhollow (Waystone, chapel, market, tavern, blacksmith, houses, watchtowers, windmill)
  - Warden's Keep on the northern hill
  - the Ruins of Old Lumen
  - Mirrormere lake
  - two forests, lone trees, rocks, about 100,000 grass tufts swaying in the wind
  - dirt paths linking the areas
  - neighbouring floating islands, with the floor above visible in the sky
- **Player:**
  - third-person, camera-relative movement
  - walk (Alt or a light stick tilt), run, sprint (Shift / L3)
  - jump with coyote time and input buffering
  - dodge roll
  - smooth turning, animation blending (idle, walk, run, sprint, jump start/air/land, roll)
- **Camera:**
  - mouse (click to capture) or right-stick orbit, wheel / D-pad zoom
  - spring-arm collision, so it never clips through walls or terrain
  - small FOV kick while sprinting
- **HUD:**
  - character name and floor
  - MMO compass with cardinal points and landmarks with distances
  - current zone with Safe Zone / Danger status
  - zone and floor title banners, including "You have left the safe zone"
  - notification toasts
  - controls help (F1), FPS (F3), mouse-capture hint
- **Pause menu:** Resume, Settings, Return to Title, Quit. It pauses the world and frees the mouse.
- **Settings:** mouse and controller sensitivity, FOV, invert Y, fullscreen, V-Sync, FPS display.
  They are saved to `user://settings.cfg` and applied at startup.
- **Falling off the floor:** players who fall off the island are caught below and returned to the
  Waystone with a message. In hardcore mode (Milestone 7) this becomes a death.
- **Reusable floor building blocks:**
  - `IslandTerrain` (@tool, shows in the editor)
  - `PropScatter` (@tool, MultiMesh)
  - `GrassField`, `FloatingIsland`, `AreaZone`, `Waystone`, `PointOfInterest`, `SolidProps`
  - `FloorBase`, and `FloorData` resources

### Files
See `docs/ARCHITECTURE.md` §3 for the full tree. Milestone 1 created:
- **Config:** `project.godot`, `icon.svg`
- **Autoloads:** `autoload/*.gd` (4)
- **Data:** `scripts/data/floor_data.gd`, `data/floors/floor_001.tres`
- **Characters:** `scenes/characters/knight/knight_model.{tscn,gd}`, `scenes/characters/player/{player.tscn, player.gd, camera_rig.gd}`
- **Menus:** `scenes/menus/main_menu.{tscn,gd}`
- **UI:** `scenes/ui/{hud, compass, pause_menu, settings_panel, loading_screen}.*`, `scenes/ui/aether_theme.tres`
- **World:** `scenes/world/common/*` (10 scripts, plus `waystone.tscn`), `scenes/world/floors/floor_001/floor_001.tscn`
- **Shaders:** `shaders/*.gdshader` (4)
- **Tests:** `tests/smoke_test.{tscn,gd}`, `tests/flow_test.{tscn,gd}`
- **Assets:** `assets/` (KayKit CC0 models, Cinzel OFL font, licences included)

### How to run
```bash
cd aetherbound
godot --path . --import      # first time only: imports assets (about 1 minute)
godot --path .               # play
godot -e --path .            # open in the editor
```

### How to test
Automated (exit code 0 = pass):
```bash
godot --path . res://tests/smoke_test.tscn                 # 28 checks: menu, movement, jump, dodge, zones, fall, pause (+ fps ≥ 60 with a GPU)
godot --path . res://tests/smoke_test.tscn -- --shots=/tmp/shots   # also saves 11 screenshots
godot --path . res://tests/flow_test.tscn                  # 9 checks: title → create → load → floor → pause → title
godot --headless --path . res://tests/smoke_test.tscn      # same checks without a window (no fps check)
```
Manual checklist:
1. On the title screen, use the D-pad or arrows to move between buttons. Begin the Ascent opens
   character creation. Toggle the helmet and cape and change the weapon and shield: the knight
   updates live, and the greatsword greys out the shield choice.
2. Enter the Spire. The loading screen shows a lore tip, then the floor banner appears. You stand at
   the Waystone in Dawnhollow, and the zone label reads "Dawnhollow · Safe Zone".
3. Click once to capture the mouse, then look around. Hold Shift to sprint (the FOV widens), hold Alt
   to walk, press Space to jump and Ctrl to roll. On a controller: left stick, right stick, L3,
   Cross and Circle.
4. Follow the dirt path north out of town. The "You have left the safe zone" banner appears, and the
   compass shows Warden's Keep and Old Lumen with their distances.
5. Walk off the island edge. You fall into the clouds and return to the Waystone with a message.
6. Press Esc or Options to pause. Open Settings and change the sensitivity and FOV: it applies as you
   drag. Return to Title.
7. F11 toggles fullscreen, F3 shows FPS and F1 shows the controls help.

### Test results (2026-12-03, RTX 4070 Laptop GPU, 1600×900)
- **Smoke test:** 28/28 pass (plus the fps check on the GPU). Flow test: 9/9 pass, both on the GPU and headless.
- **Frame rate:** 165 fps at the Waystone (V-Sync off in the test window), 90-165 fps elsewhere.
- **Floor 1 build time:** about 1.6 s (generated behind the loading screen).

### Known issues / limitations
- **No step-up:** the character can't climb vertical ledges taller than about 0.3 m, such as
  building doorsteps. Slopes up to 48° are fine. A step-up check is planned with the M2 controller work.
- **Controller not tested on hardware:** no controller was connected during testing. Pad support
  relies on the input map and Godot's SDL controller database (DualShock 4 is supported there).
- **Alt to walk:** some Linux desktops grab Alt+mouse for window dragging. Rebind `walk` in Project
  Settings → Input Map if that happens.
- **Limited customization:** only the gear on the KayKit Knight can be changed. More body types and
  classes can come from the other KayKit Adventurers (Barbarian, Mage, Rogue), which use the same
  rig and animations.
- **Grass in the editor:** grass is generated only at runtime, so the editor viewport shows the
  terrain and trees but no grass.
- **Buildings:** they are closed models, so interiors are not enterable yet (Milestone 4 adds
  interior scenes).
- **Not yet built (by design):** day/night cycle, weather, sound and music, which are planned for
  Milestone 8.

---

## ✅ Milestone 2 – Combat (complete)

### Completed features
- **Light combos:**
  - Arming sword: Rising Slash → Sweeping Cut → Driving Thrust.
  - Greatsword: Cleaving Arc → Pommel Lunge → Whirlwind (the spin hits all around).
  - A press during a swing is buffered and chains when that swing's hit window closes; the
    combo also continues if pressed within 0.35 s of the previous attack ending.
- **Heavy attacks:** Overhead Chop and Sundering Blow. They hit about 2.4–3.2× a light attack,
  break enemy guards and deal high poise damage.
- **Hit timing:** every hit window was measured from the weapon-tip speed in the KayKit animation.
  Hits land when the blade visibly connects, and each enemy is hit at most once per swing.
- **Aiming:** attacks lunge forward and track the target during the wind-up. Without a lock they
  snap to the nearest enemy within 4 m in the direction you push (soft lock).
- **Stamina:**
  - costs: attacks 12–32, dodge 22, sprint 14/s, blocking per point of damage
  - regenerates after 0.7 s; empty stamina refuses the action and flashes the bar
  - after running dry, sprint waits until the bar is 30 % full again
- **Blocking and parrying (hold Q / L1):**
  - The guard covers a 140° front cone. Shields let 10 % of the damage through; the swords let
    30 % through.
  - Raising the guard within 0.2 s of a hit parries it: no damage, and the attacker is staggered.
  - Running out of stamina while blocking breaks the guard and leaves you open.
- **Dodge roll:** invulnerable for the first 0.32 s. While locked on, the roll goes in any direction
  with the matching animation (forward / back / left / right).
- **Taking hits:** flinch with knockback, a red flash and camera shake.
- **Defeat:** "YOU HAVE FALLEN" screen, then you wake at the Waystone with full health. Normal
  mode only; hardcore comes in Milestone 7.
- **Lock-on (Tab / middle mouse / R3):**
  - targets the visible enemy nearest the screen centre
  - the camera keeps both of you in view, with a shoulder offset
  - movement strafes with strafe / backwards animations
  - a sideways mouse or stick flick switches target; the lock moves on when the target dies
- **Two enemy types** from KayKit Skeletons (CC0), both data-driven (`EnemyData`):

  | | Hollow Thrall | Hollow Sentinel |
  |---|---|---|
  | Level | 1 | 3 |
  | Health | 55 | 120 |
  | Weapon | rusty blade (slash, stab) | bone axe and shield (chop, sweep) |
  | Notes | fast | blocks 35 % of light hits from the front; heavy attacks break its guard |

- **Enemy AI:**
  - idle and patrol; notices the player by sight in a front cone, or anywhere within 5 m
  - taunts, chases, then attacks
  - only 2 enemies swing at once; the others circle
  - flinches, and is staggered by poise damage or a parry; staggered enemies take 50 % more
    damage, shown as a gold number
  - gives up when you get away or reach a safe zone, then walks home, immune, and heals
  - death animation, corpse sinks, respawns 45 s later by rising from the ground
- **Floor 1 camps:** 6 camps with 14 skeletons:
  - the north road
  - Warden's Keep gate
  - two at the Ruins of Old Lumen
  - Thornwood
  - Hollowpine

  Dawnhollow stays a true safe zone: enemies won't follow you in, and nothing can damage you there.
- **HUD and feel:**
  - your health bar (with a damage trail) and stamina bar
  - target frame (name, level, health)
  - health bars over enemies that are fighting or hurt
  - animated lock-on marker
  - floating damage numbers ("Blocked", "Parry!", "Dodged", "Guard broken", critical "!")
  - kill notifications, hit-stop freeze frames, camera shake

### Files
- **New:**
  - `scripts/combat/{attack_data, damage_info, health_component, stamina_component, hitbox, hurtbox, hit_stop}.gd`
  - `scripts/data/enemy_data.gd`
  - `data/attacks/*.tres` (12), `data/enemies/{skeleton_warrior, skeleton_minion}.tres`
  - `scenes/characters/common/character_model.gd`
  - `scenes/characters/enemies/{enemy.gd, enemy.tscn}`
  - `scenes/characters/enemies/skeleton/{skeleton_model.gd, skeleton_warrior_model.tscn, skeleton_minion_model.tscn}`
  - `scenes/world/common/enemy_spawner.gd`
  - `scenes/ui/{stat_bar, combat_overlay}.gd`
  - `tests/combat_test.{gd,tscn}`
  - `assets/characters/kaykit_skeletons/` (CC0, licence included)
- **Modified:**
  - `project.godot`: 4 input actions, physics layer 6 "hurtboxes"
  - `autoload/event_bus.gd`
  - `scenes/characters/player/{player.gd, player.tscn, camera_rig.gd}`
  - `scenes/characters/knight/knight_model.gd`: now extends CharacterModel
  - `scenes/world/common/floor_base.gd`: zone stack, defeat/revive, runtime scene loading
  - `scenes/ui/{hud.gd, hud.tscn}`
  - `scenes/world/floors/floor_001/floor_001.tscn`: Enemies node with 6 spawners
  - docs

### How to test
```bash
godot --path . res://tests/combat_test.tscn      # 61 checks (add: -- --shots=DIR for 7 screenshots)
godot --path . res://tests/smoke_test.tscn       # Milestone 1 checks still pass
godot --path . res://tests/flow_test.tscn
```
The combat test covers:
- the camps on Floor 1
- the 3-hit combo, heavy attack, stagger and critical hits, stamina limits, killing an enemy
- lock-on, switching, auto-switch on death, strafing
- enemy detection, chase and attack
- blocking a real attack, parry, dodge invulnerability
- an enemy blocking and having its guard broken
- the greatsword combo and its spin hitting behind you
- safe-zone protection, and defeat and respawn

Manual checklist:
1. Leave Dawnhollow on the north road. Two or three Hollow Thralls patrol about 80 m out. Walk
   toward one: it taunts, then runs at you.
2. Press Tab (or R3) to lock on. Strafe around it, then attack with Left click / R1 three times
   for the combo.
3. Hold Q (L1) as it winds up. Raise the guard just before the blow lands to parry ("Parry!"),
   then punish the stagger for gold critical numbers.
4. Roll through a swing with Ctrl (Circle) and watch for "Dodged".
5. Go up to the Keep gate and fight the shielded Hollow Sentinels. Light attacks get blocked;
   Right click / R2 heavy attacks break the guard.
6. Run back into Dawnhollow during a fight. The enemies turn back, and "Protected" shows if
   anything hits you.
7. Let them defeat you: the defeat screen appears, then you wake at the Waystone.

### Test results (2026-12-06)
- **Headless:** combat test 61/61, smoke test 28/28, flow test 9/9, no errors or leak warnings.
- **Windowed run:** all checks pass; screenshots were reviewed for weapon attachment, scale, HUD,
  lock marker and defeat screen.
- **Not measured: frame rate.** The NVIDIA driver currently fails to load on this machine (kernel
  and driver versions don't match after a system update), so Godot fell back to the Intel UHD iGPU,
  which ran at about 15–22 fps. That is also why the Milestone 1 smoke test's fps check and its
  sprint-speed check (which needs a steady frame rate) failed in that windowed run. Both pass
  headless. Fix the driver by rebooting (or reinstalling the matching NVIDIA driver), then rerun
  `smoke_test` windowed to recheck.

### Known issues / limitations
- **Blocking while moving:** the guard pose is a full-body animation, so the legs don't walk while
  you move with the shield up (they slide). A proper fix needs upper/lower-body blending with an
  AnimationTree, planned with the Milestone 3 equipment work.
- **Enemy pathing:** enemies steer straight at the player and slide around obstacles. There is no
  navmesh, so they can get stuck behind a ruin wall until they give up. Floor 1 is open enough for
  this; navigation meshes come with the Milestone 4 dungeon.
- **No air attacks.** Attacking while jumping does nothing.
- **Lock-on target switching** with a mouse needs a quick sideways flick of about 90 px; it is not
  rebindable yet.
- **No XP or loot yet.** Kills only show a notification; Milestone 3 adds XP, levels and drops
  through `EventBus.enemy_killed`.
- **Engine quirk (worked around):** in Godot 4.7, a `const preload()` inside a script that is
  itself loaded on a background thread leaks one object at exit. FloorBase and EnemySpawner
  therefore load their scenes at runtime with `load()`.
- **No combat sounds** (Milestone 8 audio).

---

## ⏭ Milestone 3 – RPG systems (next)
- **XP and levels:** XP from kills (`EnemyData` gets an XP reward), level-ups with attribute
  points (Strength, Vitality, Endurance, Agility).
- **Derived stats:** max health, stamina, damage and defence.
- **Inventory and equipment:**
  - a grid inventory with weight
  - equipment slots (weapon, shield, helmet, chest, cape) that show on the knight
  - item rarity (Common → Mythic) with coloured names
- **Loot:** drops from loot tables, and pickups in the world.
- **Skills:** 4 data-driven skills on 1–4 / face-button combos, using `AttackData` steps with
  cooldowns.
- **Character screen:** stats and equipment.
