# PC Arcade

A small game menu for Ubuntu, made for a PS4 DualShock 4 controller over Bluetooth
(keyboard works too). Pick a game with the D-pad or left stick and press Cross to play.

| Game              | File               | What it is                                                        |
|-------------------|--------------------|-------------------------------------------------------------------|
| **Firefly Maze**  | `firefly_maze.py`  | Collect every light in a hedge maze; glow orbs let you chase the moths |
| **Glow Worm**     | `glow_worm.py`     | Eat berries to grow; don't hit the border or your own tail        |
| **Prism Breaker** | `prism_breaker.py` | Bounce the ball off your paddle and shatter every crystal         |
| **Rotor Storm**   | `rotor_storm.py`   | Vertical-scrolling helicopter shooter with power-ups, bombs and a boss each stage |
| **Dread Station** | `dread_station.py` | First-person shooter on a raycasting engine: doors, keycard, three monster types, three weapons, two sectors |
| **Ashen Citadel** | `ashen_citadel.py` | 2D acrobatic sword platformer: wall-run, wall-jump, ledge grab, combos, traps, time rewind, boss |
| **Ember Vale**    | `ember_vale/` (Godot 4) | 3D flight through a valley at dusk: gather light shards, relight five beacons. PBR terrain, volumetric fog, SDFGI, HDR sky |

### Ashen Citadel controls

| Action                 | Controller            | Keyboard            |
|------------------------|-----------------------|---------------------|
| Move                   | Left stick / D-pad    | Arrows / WASD       |
| Jump (hold = higher), wall-jump | Cross        | Space               |
| Attack (3-hit combo)   | Square                | X                   |
| Roll (dodges attacks)  | Circle                | Shift / C           |
| Rewind time (hold)     | L1                    | R                   |
| Climb / drop on ledge  | Up / Down             | Up / Down           |

### Ember Vale (3D, Godot 4)

Ember Vale is a Godot 4 project, not pygame. The launcher starts it in its own fullscreen window
and returns to the menu when you quit it (Options, then Circle). It needs Godot 4.4 or newer on
`PATH` as `godot` (or set `GODOT=/path/to/godot`). To run it directly:

```bash
godot --path ember_vale            # play
godot --path ember_vale -- --autotest   # a bot plays the whole game; exit code 0 on success
```

| Action          | Controller             | Keyboard / mouse           |
|-----------------|------------------------|----------------------------|
| Fly             | Left stick             | W A S D                    |
| Look around     | Right stick            | Arrows / right-drag        |
| Rise / descend  | Cross / Circle or L2   | Space / Ctrl               |
| Boost           | R2 (or R1)             | Shift                      |
| Pause           | Options                | Esc                        |

Terrain, sky and rock textures and the boulder and log models are CC0 assets from
[Poly Haven](https://polyhaven.com).

### Dread Station controls

| Action              | Controller        | Keyboard / mouse            |
|---------------------|-------------------|-----------------------------|
| Move / strafe       | Left stick        | W A S D                     |
| Turn                | Right stick       | Left / Right arrows         |
| Fire                | R2 (or Square)    | Ctrl / left mouse button    |
| Open door / use     | Cross             | E / Enter / Space           |
| Switch weapon       | L1 / R1           | Q, or 1 2 3                 |

## Run

```sh
./run.sh            # opens the menu; creates .venv and installs pygame on first run
```

Inside a game, **Options** pauses; **Circle** on the pause or game-over screen goes back to
the menu. Circle on the menu quits.

### Adding a game

Create a module with a `Scene` class (subclass `common.BaseScene`: set `ID`, `TITLE`, `BLURB`,
`ACCENT` and implement `new_game`, `step`, `draw_game`, `draw_icon`), then add it to `GAMES` in
`launcher.py`.

## Pair the PS4 controller (once)

Ubuntu's kernel already has the driver (`hid_playstation`); you only need to pair it.

1. Hold **SHARE + PS** on the controller until the lightbar flashes quickly.
2. Pair it, either in *Settings → Bluetooth* (pick "Wireless Controller") or in a terminal:
   ```sh
   bluetoothctl
   scan on                # wait for "Wireless Controller" and note its MAC address
   pair   XX:XX:XX:XX:XX:XX
   trust  XX:XX:XX:XX:XX:XX
   connect XX:XX:XX:XX:XX:XX
   ```
3. Next time, just press **PS** to reconnect. The game picks up the controller while running
   (the footer shows it in green).

## Controls

| Action            | Controller           | Keyboard        |
|-------------------|----------------------|-----------------|
| Move / steer      | D-pad or left stick  | Arrows / WASD   |
| Play / confirm / launch ball | Cross     | Enter / Space   |
| Fire (hold, Rotor Storm) | Cross        | Space / Z / J   |
| Bomb (Rotor Storm) | Square              | X / K           |
| Pause / resume    | Options              | P / Esc         |
| Back / quit       | Circle               | Esc / Backspace |
| Fullscreen        | -                    | F11             |

The controller rumbles when you're caught or catch a moth. The lightbar changes colour with the
game state once you install `packaging/99-firefly-maze.rules` (optional, see the file).

## Tests

```sh
.venv/bin/python tests/test_game.py
.venv/bin/python tests/test_arcade.py
.venv/bin/python tests/test_dread.py
.venv/bin/python tests/test_citadel.py
```
