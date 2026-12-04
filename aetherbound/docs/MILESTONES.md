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

## ⏭ Milestone 2 – Combat (next)
- **Controls and stamina:** new input actions for light attack, heavy attack, block and lock-on.
  A stamina component that sprint and dodge start using.
- **Health:** `Health` component, plus `Hitbox`/`Hurtbox` areas on a new combat layer.
- **Player combat:**
  - 3-hit light combo with animation-timed hit windows (1H attack clips)
  - heavy attack
  - block, and parry (a block within 0.2 s of the hit)
  - dodge invulnerability frames
- **First enemy:** Skeleton Warrior from KayKit Skeletons (CC0). Its AI states are
  idle → patrol → detect → chase → attack → block → stagger → die, configured with EnemyData resources.
- **Lock-on camera** and a target health bar in the HUD.
- **Damage numbers** and hit-stop feedback.
