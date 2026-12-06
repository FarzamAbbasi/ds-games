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
  AnimationTree. Milestone 3 did not get to it; it is still open (see Milestone 3 known issues).
- **Enemy pathing:** enemies steer straight at the player and slide around obstacles. There is no
  navmesh, so they can get stuck behind a ruin wall until they give up. Floor 1 is open enough for
  this; navigation meshes come with the Milestone 4 dungeon.
- **No air attacks.** Attacking while jumping does nothing.
- **Lock-on target switching** with a mouse needs a quick sideways flick of about 90 px; it is not
  rebindable yet.
- ~~No XP or loot yet.~~ Done in Milestone 3.
- **Engine quirk (worked around):** in Godot 4.7, a `const preload()` inside a script that is
  itself loaded on a background thread leaks one object at exit. FloorBase and EnemySpawner
  therefore load their scenes at runtime with `load()`.
- **No combat sounds** (Milestone 8 audio).

---

## ✅ Milestone 3 – RPG systems (complete)

### Completed features
- **Character sheet** (`CharacterSheet`, kept in `GameState.character`): every RPG number lives
  here and is plain data, ready for saving in Milestone 7 (`to_dict()` / `from_dict()`, tested
  through JSON).
- **XP and levels:**
  - Kills give XP: Hollow Thrall 18, Hollow Sentinel 45, ±10 % per level of difference
    (10–150 %). "+54 XP" appears in the pickup feed.
  - The curve is round(60 × level^1.5): 60 XP for level 2, 170 for level 3, 480 for level 5.
    Max level 100.
  - A level-up shows a "LEVEL N" banner, refills health and stamina, and grants 3 attribute points.
  - Defeat costs 10 % of the XP toward the next level (never a level), with a "Lost N XP" message.
- **Attributes** (start at 5): Strength (weapon damage +4 % per point, carry weight), Vitality
  (+8 health), Endurance (+5 stamina), Agility (attack speed +1.5 %, stamina regen +4 %).
- **Derived stats:** max health, max stamina, damage, defence (damage taken × 50 / (50 + defence)),
  attack speed, stamina regen, carry capacity. The full table is in ARCHITECTURE §8.
- **Items:** 19 original items as data (`data/items/*.tres`):
  - weapons: Traveler's Arming Sword, Dawnhollow Militia Blade, Lumen Sabre, Climber's
    Greatsword, Warden-Breaker
  - shields: Pinewood Buckler, Crested Kite, Tower Pavise, Thornback Shield (one per KayKit
    shield mesh)
  - helmets: Knight's Sallet, Bonewarden Helm
  - cloaks: Wayfarer's Cloak, Mirrormere Mantle
  - trinkets: Bone Charm, Ember of Lumen
  - Healing Draught (40 HP), Greater Healing Draught (90 HP)
  - materials: Bone Shard, Grave Dust (they stack to 50; crafting comes later)
- **Rarity:** Common, Uncommon, Rare, Epic, Legendary, Mythic.
  - Drop odds are about 60 / 25 / 10 / 4 / 0.9 / 0.1 %.
  - Base stats are multiplied by 1.0 → 1.85, and each tier above Common adds one random bonus
    stat.
  - Names, slot borders and drop beams use the tier colour; Rare and better weapons glow on the
    knight.
- **Equipment:** five slots: weapon, off-hand, head, back, trinket.
  - The knight shows what is equipped: sword or greatsword, which shield, helmet and cloak.
  - Greatswords are two-handed: equipping one moves the shield to the pack, and a shield can't be
    equipped next to one.
  - Some items need a minimum level. The weapon slot can't be emptied.
  - The starting kit follows the character-creation choices, plus 3 Healing Draughts.
- **Pack:** 40 slots, stacking (draughts 10, materials 50) and weight. Carrying more than
  50 + 3 × STR makes you overburdened: no sprinting, 75 % speed, and dodges cost double stamina.
- **Loot:** each enemy has a `LootTable`.
  - A Thrall gives 1 roll at 55 % plus 2–8 gold: draughts, materials and the early gear
    (Militia Blade, Crested Kite, Bone Charm, Mirrormere Mantle).
  - A Sentinel gives 2 rolls at 70 % plus 8–20 gold, and is the only source of the best gear
    (Lumen Sabre, Warden-Breaker, Tower Pavise, Thornback Shield, Bonewarden Helm, Ember of Lumen).
  - Drops pop out of the body as glowing gems (or coins) and drift to you when you come close.
  - A full pack leaves the item on the ground with a warning; drops vanish after 3 minutes.
- **Skills** (data-driven `SkillData`; the bar is on 1–4, or Square, Triangle, D-pad left and right):

  | Skill | Unlocks | Cost | Cooldown | Effect |
  |---|---|---|---|---|
  | Gale Thrust | Lv 1 | 18 stamina | 6 s | lunging stab, 2× weapon damage (sword or greatsword version) |
  | Whirling Ember | Lv 3 | 26 stamina | 10 s | spinning cut, 1.7×, hits everything within about 2.6 m |
  | Second Wind | Lv 5 | none | 40 s | heals 35 % and fully restores stamina |
  | Sundering Quake | Lv 8 | 32 stamina | 16 s | heavy two-handed chop, 2.6×, breaks guards |

  Skills scale with your weapon damage, so better gear and Strength make them stronger too.
- **Healing draughts:** R or D-pad up drinks the strongest draught you carry, with the drinking
  animation and a 1 s cooldown. It is refused at full health or with none left.
- **HUD:**
  - a level and XP line with a bar, showing unspent points
  - a skill bar with cooldown sweeps and "Lv N" locks
  - a draught slot with its count
  - a pickup feed (items in rarity colour, gold, XP)
  - warnings as toasts
- **Character menu (I / Share):** pauses the game.
  - attributes with "+" buttons and combat stats
  - the equipment slots and the 8×5 pack with vector-drawn icons
  - a details panel comparing the selected item with what you wear (green and red differences)
  - Equip, Use, Unequip and Drop buttons
  - It works with mouse (double- or right-click acts) and gamepad (focus selects, Cross acts,
    Triangle drops, Circle closes).
- **Controller layout change:** the D-pad now carries the draught (up), camera zoom cycle (down) and
  skills 3–4 (left and right). Zoom on keyboard and mouse is still the wheel.

### Files
- **New:**
  - `autoload/item_database.gd` (ItemDB)
  - `scripts/rpg/{rarity, item_data, item_instance, loot_table, skill_data, character_sheet}.gd`
  - `data/items/*.tres` (19), `data/loot/{hollow_thrall, hollow_sentinel}.tres`
  - `data/skills/{gale_thrust, whirling_ember, second_wind, sundering_quake}.tres`
  - `data/attacks/{skill_gale_thrust_1h, skill_gale_thrust_2h, skill_whirling_ember, skill_second_wind, skill_sundering_quake, drink_potion}.tres`
  - `scenes/world/common/loot_drop.gd`
  - `scenes/ui/{item_icon, action_bar}.gd`, `scenes/ui/character_menu.{gd,tscn}`
  - `tests/rpg_test.{gd,tscn}`
- **Modified:**
  - `project.godot`: ItemDB autoload; actions `skill_1`–`skill_4`, `use_potion`,
    `character_menu`, `item_drop`, `camera_zoom_cycle`; the D-pad was removed from zoom in/out
  - `autoload/{event_bus, game_state}.gd`: signals `notice`, `player_leveled_up`,
    `loot_picked_up`; `GameState.character`
  - `scripts/data/enemy_data.gd`, `data/enemies/*.tres`: `xp_reward`, `loot_table`
  - `scenes/characters/player/{player.gd, player.tscn, camera_rig.gd}`
  - `scenes/characters/common/character_model.gd`: base overlay that survives hit flashes
  - `scenes/characters/knight/knight_model.gd`: `set_weapon_glow`
  - `scenes/world/common/floor_base.gd`: kill rewards, drops, defeat XP penalty, CharacterMenu
  - `scenes/ui/{hud.gd, hud.tscn}`
  - `tests/combat_test.gd`: the greatsword is now equipped through the sheet
  - docs

### How to run
Same as before: `godot --path . --import` once, then `godot --path .`.

### How to test
```bash
godot --headless --path . res://tests/rpg_test.tscn        # 131 checks (windowed: -- --shots=DIR for 4 screenshots)
godot --headless --path . res://tests/combat_test.tscn     # 63 checks
godot --headless --path . res://tests/smoke_test.tscn      # 28 checks
godot --headless --path . res://tests/flow_test.tscn       # 9 checks
```
The RPG test covers:
- the starting kit and every derived-stat formula
- the XP curve, multi-level gains, kill-XP scaling, attribute spending
- level requirements, the greatsword moving the shield, the weapon slot that can't be emptied
- stacking, a full pack, overburdened weight
- the rarity distribution over 20,000 rolls, rarity stat scaling and bonus rolls, loot-table
  averages over 1,000 kills
- a JSON save round-trip
- in Floor 1:
  - a Sentinel kill giving XP and drops, walking over drops, magnet pickup, a full pack
  - draughts (heal, cooldown, full health, none left)
  - all four skills (hit, cooldown, lock, Second Wind healing), level-ups reaching the HUD
  - the overburdened dodge cost
  - the character menu (open/close, pause interaction, equip/unequip/use/drop, comparison, "+"
    button), the HUD skill bar and feed
  - the defeat XP penalty

Manual checklist:
1. Start a new character. Press I (Share): your gear, 3 Healing Draughts, attributes at 5. Close
   with I or Esc. Esc does not also open the pause menu.
2. Kill Thralls on the north road. "+18 XP" appears on the right, and gems and coins pop out.
   Walk near them and they fly into your pack.
3. At level 2, a "LEVEL 2" banner appears and the XP line shows "+3 points (I)". Open the menu and
   spend them with "+": max health rises with Vitality.
4. Press 1 (Square) near an enemy for Gale Thrust and watch the cooldown sweep. Keys 2–4 show
   "Lv 3 / 5 / 8" locks until then.
5. Get hurt and press R (D-pad up) to drink a draught.
6. Fight the Sentinels at the Keep for better gear. In the menu, select a piece to see its
   comparison, then double-click (or Cross) to equip it: the knight's model changes. Try a
   greatsword: the shield goes into the pack.
7. Select a material and press Delete (Triangle): it lands on the ground. Walk away and back to
   pick it up again.

### Test results (2026-12-06)
- **Headless:** rpg test 131/131, combat test 63/63, smoke test 28/28, flow test 9/9, with no
  errors or leak warnings.
- **Windowed** (Intel iGPU; see Milestone 2 about the NVIDIA driver): all rpg-test checks pass.
  The screenshots of the loot drops, the skill and potion bar, the XP line and the character menu
  were reviewed. Frame rate is still unmeasured until the driver is fixed.

### Known issues / limitations
- **Blocking while moving** still slides the legs (carried over from Milestone 2). It needs an
  AnimationTree with upper- and lower-body layers. That is a rework of the player's animation
  code, so it is scheduled as its own task at the start of Milestone 4 rather than squeezed in here.
- **No chest armour slot.** The KayKit Knight has no separate armour meshes to swap, so the planned
  "chest" slot became a **trinket** slot (stat-only). Helmet and cloak items only show or hide the
  existing meshes; they don't change their look. Different-looking gear needs extra art.
- **Skill animations reuse KayKit clips.** For example, Gale Thrust is the stab and Second Wind is
  the spell-raise. There are no special effects (trails, particles) yet; those come with Milestone 8.
- **Materials do nothing yet.** Bone Shards and Grave Dust are for crafting and selling once the
  Milestone 4 merchant exists.
- **Gold has no use yet.** The merchant arrives in Milestone 4.
- **Not saved yet:** the character sheet is ready for saving, but is lost on quitting until
  Milestone 7.
- **Controller not tested on hardware.** The menu's focus navigation was exercised in code
  only.
- **Gamepad button labels:** the skill bar shows keyboard keys (1–4, R) and the help panel shows
  both layouts. Prompts that switch with the device in use are planned for Milestone 8 polish.

---

## ⏭ Milestone 4 – World (next)
- **First task:** upper/lower-body animation blending (AnimationTree), so blocking while walking
  looks right.
- **Dawnhollow NPCs** with an `interact` action, plus a dialogue box (dialogue nodes as data).
- **A merchant:** buy draughts and gear, and sell materials and unwanted items for gold.
- **Quests:** data-driven quests (kill, collect, reach, talk) with a HUD tracker and rewards.
- **First dungeon:** a small instanced crypt below the Ruins of Old Lumen (KayKit Dungeon pack,
  CC0), with a navmesh so enemies path properly.
- **Interactables:** doors, chests with loot tables, levers.
