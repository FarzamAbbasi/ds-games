# Aetherbound – The Last Ascent

A 3D fantasy MMORPG-inspired survival adventure, built with **Godot 4.7** and GDScript. Forty thousand
players are trapped inside a virtual world of one hundred floating floors, and the only way out is up.

**Status:** Milestones 1 (Foundation), 2 (Combat) and 3 (RPG systems) are complete. That covers
the title screen, character creation, the Floor 1 world, third-person movement and camera, melee
combat (combos, heavies, block/parry, dodge, stamina, lock-on), two skeleton enemy types with AI,
XP and levels, attributes, a 40-slot pack with weight, equipment shown on the knight, item rarity,
loot drops, four skills, healing draughts, a character menu, HUD, pause menu, settings and
automated tests.
See [docs/MILESTONES.md](docs/MILESTONES.md).

## Run
```bash
godot --path . --import    # first run only
godot --path .
```
Needs Godot 4.4 or newer (developed and tested on 4.7.2 stable).

## Controls
| | Keyboard / mouse | Controller |
|---|---|---|
| Move | WASD | Left stick |
| Camera | Mouse (click to capture), arrows | Right stick |
| Zoom | Wheel | D-pad down (cycles near / middle / far) |
| Sprint / Walk | Shift / Alt | L3 / tilt lightly |
| Jump / Dodge roll | Space / Ctrl | Cross (A) / Circle (B) |
| Light / Heavy attack | Left / Right click | R1 / R2 |
| Block (parry: just before the hit) | hold Q | hold L1 |
| Lock on / switch target | Tab or middle click / flick mouse | R3 / flick right stick |
| Skills 1–4 | 1 2 3 4 | Square, Triangle, D-pad left, D-pad right |
| Drink a healing draught | R | D-pad up |
| Character and pack | I | Share (Back) |
| Drop selected item (in the menu) | Delete or X | Triangle |
| Pause | Esc | Options |
| Help / FPS / Fullscreen | F1 / F3 / F11 | |

## Tests
```bash
godot --path . res://tests/smoke_test.tscn   # gameplay checks (add: -- --shots=DIR for screenshots)
godot --path . res://tests/flow_test.tscn    # title → floor → pause → title
godot --path . res://tests/combat_test.tscn  # combat, enemies, lock-on, defeat
godot --path . res://tests/rpg_test.tscn     # XP, items, loot, skills, character menu
# add --headless before --path to run without a window
```

## Docs
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): systems, folder layout, scenes, input map,
  save/multiplayer design, roadmap and story bible
- [docs/MILESTONES.md](docs/MILESTONES.md): what's done, how to test it, known issues, what's next

## Credits
- **Characters and environment models:** [KayKit](https://kaylousberg.com) Adventurers, Skeletons
  and Medieval Hexagon packs by Kay Lousberg, CC0.
- **Title font:** Cinzel, SIL Open Font License 1.1.
- **Everything else** (terrain, grass, water, clouds, waystones, islands, UI) is original and
  generated in code.

Aetherbound is an original work. Its world, characters and story are not based on any existing franchise.
