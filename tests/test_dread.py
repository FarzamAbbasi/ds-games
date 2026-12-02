"""Headless tests for Dread Station. Run: .venv/bin/python tests/test_dread.py (or pytest)."""
import math
import os
import random
import sys
import time
from collections import deque

sys.path.insert(0, os.path.dirname(__file__))
from test_arcade import SCREEN, FakeInput, run  # noqa: E402  (sets up headless pygame + temp data dir)

import dread_station as ds  # noqa: E402
from common import Actions  # noqa: E402


def make(seed=1):
    return ds.Scene(SCREEN, rng=random.Random(seed))


def reachable(level, start, open_locked):
    seen, q = {start}, deque([start])
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            ch = level.cell(*n)
            if n in seen or ch in "1234X" or (ch == "L" and not open_locked):
                continue
            seen.add(n)
            q.append(n)
    return seen


def test_maps_are_valid():
    for name, rows in ds.LEVELS:
        assert len({len(r) for r in rows}) == 1, name
        lv = ds.Level(rows)
        assert all(lv.cell(x, 0) in ds.WALLS and lv.cell(x, lv.h - 1) in ds.WALLS for x in range(lv.w))
        assert all(lv.cell(0, y) in ds.WALLS and lv.cell(lv.w - 1, y) in ds.WALLS for y in range(lv.h))
        for (x, y) in lv.doors:  # doors must sit between two walls so the thin-door raycast is correct
            horiz = lv.cell(x - 1, y) in "1234" and lv.cell(x + 1, y) in "1234"
            vert = lv.cell(x, y - 1) in "1234" and lv.cell(x, y + 1) in "1234"
            assert horiz != vert, (name, x, y)
        start = (int(lv.start[0]), int(lv.start[1]))
        exits = [(x, y) for y in range(lv.h) for x in range(lv.w) if lv.cell(x, y) == "X"]
        assert len(exits) == 1

        def touches_exit(area):
            ex, ey = exits[0]
            return any((ex + dx, ey + dy) in area for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
        without_key = reachable(lv, start, open_locked=False)
        assert not touches_exit(without_key), name + ": exit must need the keycard"
        key = [(int(x), int(y)) for x, y, k in lv.items if k == "k"]
        assert key and key[0] in without_key, name + ": keycard must be reachable"
        assert touches_exit(reachable(lv, start, open_locked=True)), name
        everything = reachable(lv, start, open_locked=True)
        for m in lv.mobs:
            assert (int(m.x), int(m.y)) in everything


def test_raycast_hits_walls_and_doors():
    lv = ds.Level(ds.LEVELS[0][1])
    dist, ch, u, side = lv.cast(1.5, 1.5, -1.0, 0.0)  # straight west into the outer wall
    assert ch == "1" and abs(dist - 0.5) < 1e-6 and side == 0
    dist, ch, _, _ = lv.cast(5.5, 3.5, 1.0, 0.0)       # east: closed door in the middle of cell 7
    assert ch == "D" and abs(dist - 2.0) < 1e-6
    lv.doors[(7, 3)][0] = 1.0                          # fully open: ray passes on to the next door
    dist, ch, _, _ = lv.cast(5.5, 3.5, 1.0, 0.0)
    assert ch == "D" and abs(dist - 10.0) < 1e-6
    lv.doors[(7, 3)][0] = 0.5                          # half open: the gap is on the low-y side
    assert lv.cast(5.5, 3.3, 1.0, 0.0)[0] > 3 and abs(lv.cast(5.5, 3.7, 1.0, 0.0)[0] - 2.0) < 1e-6


def test_walking_and_wall_collision():
    g = make()
    inp = FakeInput()
    inp.stick_values = (0.0, -1.0, 0.0, 0.0)  # push forward (east) for a long time
    run(g, inp, 4)
    assert g.px < 7 - ds.PLAYER_R + 1e-6 and g.px > 6
    inp.stick_values = (0.0, 0.0, 1.0, 0.0)   # turn right
    a0 = g.angle
    run(g, inp, 0.5)
    assert abs(((g.angle - a0) % math.tau) - ds.TURN_SPEED * 0.5) < 0.05


def test_use_opens_door_and_locked_needs_key():
    g = make()
    g.px, g.py, g.angle = 6.5, 3.5, 0.0
    g.update(1 / 60, Actions(confirm=True), FakeInput())
    run(g, FakeInput(), 1.0)
    assert g.level.doors[(7, 3)][0] == 1.0
    g.px, g.py, g.angle = 15.5, 11.5, math.pi / 2       # facing the locked door south
    g.update(1 / 60, Actions(confirm=True), FakeInput())
    run(g, FakeInput(), 1.0)
    assert g.level.doors[(15, 12)][0] == 0.0 and "keycard" in g.message[0]
    g.key = True
    g.update(1 / 60, Actions(confirm=True), FakeInput())
    run(g, FakeInput(), 1.0)
    assert g.level.doors[(15, 12)][0] == 1.0


def test_shooting_kills_mob():
    g = make()
    g.level.mobs = [ds.Mob("z", 4.5, 1.5)]
    g.px, g.py, g.angle = 1.5, 1.5, 0.0
    inp = FakeInput()
    inp.shoot = True
    run(g, inp, 2.0)
    assert not g.level.mobs[0].alive and g.kills == 1 and g.score >= 100
    assert g.ammo["cells"] < 40


def test_mob_hurts_player_armour_absorbs():
    g = make()
    g.armor = 30
    g.level.mobs = [ds.Mob("z", 2.2, 1.5)]
    g.px, g.py = 1.5, 1.5
    run(g, FakeInput(), 2.0)
    assert g.health < 100 and g.armor < 30


def test_projectile_and_death_then_game_over():
    g = make()
    g.level.mobs = []
    g.health = 5
    g.projectiles.append([g.px + 1.0, g.py, -8.0, 0.0, 10, "g"])
    run(g, FakeInput(), 0.5)
    assert g.state == "dead"
    run(g, FakeInput(), 2.1)
    assert g.state == "over"


def test_pickups_and_weapon_switch():
    g = make()
    g.health = 50
    g.level.items = [[g.px, g.py, "h"], [g.px, g.py, "S"], [g.px, g.py, "k"]]
    g.update(1 / 60, Actions(), FakeInput())
    assert g.health == 75 and g.owned[2] and g.weapon == 2 and g.key and not g.level.items
    g.update(1 / 60, Actions(l1=True), FakeInput())
    assert g.weapon == 1
    g.update(1 / 60, Actions(select=0), FakeInput())
    assert g.weapon == 0
    g.health = 100
    g.level.items = [[g.px, g.py, "h"]]
    g.update(1 / 60, Actions(), FakeInput())
    assert g.level.items, "medkit stays when health is full"


def test_out_of_ammo_falls_back():
    g = make()
    g.ammo["cells"] = 0
    inp = FakeInput()
    inp.shoot = True
    run(g, inp, 0.2)
    assert g.weapon == 0


def test_exit_switch_advances_then_wins():
    g = make()
    g.px, g.py, g.angle = 10.5, 17.5, math.pi / 2
    g.update(1 / 60, Actions(confirm=True), FakeInput())
    assert g.state == "intermission"
    g.update(1.1, Actions(), FakeInput())
    g.update(1 / 60, Actions(confirm=True), FakeInput())
    assert g.level_no == 1 and g.state == "play"
    g.px, g.py, g.angle = 11.5, 17.5, math.pi / 2
    g.update(1 / 60, Actions(confirm=True), FakeInput())
    assert g.state == "won"
    g.update(1.1, Actions(), FakeInput())
    g.update(1 / 60, Actions(back=True), FakeInput())
    assert g.done


def test_render_speed_and_autoplay():
    g = make(5)
    inp = FakeInput()
    inp.shoot = True
    g.draw(inp)  # first draw builds textures and sprites once
    worst = 0.0
    for i in range(60 * 40):
        inp.stick_values = (0.3 * math.sin(i / 40), -0.8, 0.5 * math.sin(i / 90), 0.0)
        g.update(1 / 60, Actions(confirm=(i % 30 == 0)), inp)
        if g.state == "over":
            g.update(1.1, Actions(), inp)
            g.update(1 / 60, Actions(confirm=True), inp)
        if i % 10 == 0:
            t = time.perf_counter()
            g.draw(inp)
            worst = max(worst, time.perf_counter() - t)
    print("    worst frame draw: %.1f ms" % (worst * 1000))
    assert worst < 0.016, "must stay inside a 60 fps frame"


if __name__ == "__main__":
    for name, fn in list(globals().items()):
        if name.startswith("test_") and fn.__module__ == __name__:
            fn()
            print("ok  ", name)
