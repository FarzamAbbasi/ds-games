"""Headless tests for Ashen Citadel. Run: .venv/bin/python tests/test_citadel.py (or pytest)."""
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(__file__))
from test_arcade import SCREEN, FakeInput  # noqa: E402  (sets up headless pygame + temp data dir)

import ashen_citadel as ac  # noqa: E402
from common import Actions  # noqa: E402

T = ac.T
DT = 1 / 60


def make(level=0, seed=1):
    g = ac.Scene(SCREEN, rng=random.Random(seed))
    if level:
        g.level_no = level
        g._load_level()
    g.banner = None
    return g


def place(g, col, floor_row):
    """Stand the player in column `col` on the floor whose top is row `floor_row`."""
    g.p = ac.Player(col * T + 6, floor_row * T - 44)
    g.snaps.clear()


def frames(g, inp, seconds, act=None):
    for _ in range(int(seconds * 60)):
        g.update(DT, act() if callable(act) else (act or Actions()), inp)


def test_levels_are_well_formed():
    for name, chunks, signs in ac.LEVELS:
        rows = ac.build_rows(chunks)
        assert len(rows) == ac.ROWS and len({len(r) for r in rows}) == 1, name
        text = "".join(rows)
        assert text.count("P") == 1, name
        for col, row, _ in signs:
            assert rows[row][col] == ".", (name, col, row)
    assert "E" in "".join(ac.build_rows(ac.LEVEL_1[1]))
    l2 = "".join(ac.build_rows(ac.LEVEL_2[1]))
    assert "K" in l2 and "G" in l2


def test_run_and_jump_height():
    g = make()
    inp = FakeInput()
    inp.move = (1.0, 0.0)
    frames(g, inp, 1.0)
    assert abs(g.p.vx - ac.RUN) < 1 and g.p.on_ground
    inp.move = (0.0, 0.0)
    frames(g, inp, 0.5)
    y0 = g.p.y
    inp.holding = {"confirm"}
    g.update(DT, Actions(confirm=True), inp)
    top = y0
    for _ in range(90):
        g.update(DT, Actions(), inp)
        top = min(top, g.p.y)
    assert 95 <= y0 - top <= 120, y0 - top
    assert g.p.on_ground


def test_short_hop_when_jump_released():
    g = make()
    inp = FakeInput()
    frames(g, inp, 0.3)
    y0 = g.p.y
    g.update(DT, Actions(confirm=True), inp)  # tap, not held
    top = y0
    for _ in range(60):
        g.update(DT, Actions(), inp)
        top = min(top, g.p.y)
    assert y0 - top < 60


def test_wallrun_gets_over_the_tall_block():
    g = make()
    place(g, 47, 19)                          # block of chunk C rises at column 50, top at row 15
    inp = FakeInput()
    inp.move = (1.0, 0.0)
    inp.holding = {"confirm"}
    for i in range(150):
        g.update(DT, Actions(confirm=(i == 20)), inp)
    assert g.p.on_ground and abs(g.p.y + g.p.h - 15 * T) < 1 and g.p.x > 50 * T


def test_ledge_grab_and_climb():
    g = make()
    place(g, 49, 19)
    g.p.x = 50 * T - g.p.w                    # flush against the block
    inp = FakeInput()
    frames(g, inp, 0.1)                       # settle on the floor first
    inp.holding = {"confirm"}
    g.update(DT, Actions(confirm=True), inp)
    g.p.wallrun_ok = False                    # force a plain jump so we test the grab
    inp.move = (1.0, 0.0)
    for _ in range(60):
        g.update(DT, Actions(), inp)
        g.p.wallrun_ok = False
        if g.p.state == "hang":
            break
    assert g.p.state == "hang"
    inp.move = (0.0, -1.0)
    frames(g, inp, 0.5)
    assert g.p.state == "normal" and abs(g.p.y + g.p.h - 15 * T) < 1


def test_wall_jumps_climb_the_chimney_to_the_exit():
    g = make()
    place(g, 112, 15)                         # bottom of the chimney in chunk F
    inp = FakeInput()
    inp.holding = {"confirm"}
    toward = 1
    best = g.p.y
    for i in range(60 * 8):
        p = g.p
        jump = False
        if p.on_ground and i % 20 == 0:
            jump = True
        elif not p.on_ground and p.state in ("normal", "wallrun"):
            for side in (1, -1):
                if g.touching(p, side) and p.vy > -200:
                    jump, toward = True, -side
        if p.y + p.h < 6 * T:
            toward = 1                        # above the walls: step onto the block towards the exit
        inp.move = (float(toward), 0.0)
        g.update(DT, Actions(confirm=jump), inp)
        best = min(best, g.p.y)
        if g.state == "intermission":
            break
    assert g.state == "intermission", "best height reached: row %.1f" % (best / T)


def test_spikes_kill_and_rewind_saves_you():
    g = make()
    inp = FakeInput()
    place(g, 23, 19)
    inp.move = (1.0, 0.0)
    frames(g, inp, 2.0)                       # run straight into the spike pit (columns 26-29)
    assert g.state == "dead" and g.p.state == "dead"
    meter = g.meter
    inp.move = (0.0, 0.0)
    inp.holding = {"l1"}
    frames(g, inp, 0.6)
    assert g.state == "play" and g.p.state != "dead" and g.meter < meter
    assert g.p.x < 26 * T


def test_rewind_stops_when_meter_empty():
    g = make()
    inp = FakeInput()
    inp.move = (1.0, 0.0)
    frames(g, inp, 1.0)
    g.meter = 1.0
    inp.holding = {"l1"}
    frames(g, inp, 0.5)
    assert g.meter == 0.0 and not g.rewinding


def test_death_then_respawn_at_lit_brazier():
    g = make()
    place(g, 80, 15)                          # chunk E brazier at column 81
    inp = FakeInput()
    inp.move = (1.0, 0.0)
    frames(g, inp, 0.3)
    assert g.braziers[0][2] and g.checkpoint[0] == 81 * T + 6
    g._die("test")
    g.update(DT, Actions(), inp)
    g.timer = 0.0
    g.update(DT, Actions(), inp)
    assert g.state == "play" and g.deaths == 1 and abs(g.p.x - (81 * T + 6)) < 1


def test_crumbling_floor_gives_way():
    g = make()
    place(g, 66, 15)                          # standing on crumble tiles of chunk D
    inp = FakeInput()
    frames(g, inp, 0.3)
    assert g.p.on_ground
    frames(g, inp, 0.6)
    assert not g.solid(66, 15)
    frames(g, inp, 1.5)
    assert g.state == "dead"


def test_combo_kills_a_sentinel():
    g = make(level=1)
    place(g, 10, 15)
    s = [e for e in g.enemies if e.kind == "sentinel"][0]
    s.x = 11.5 * T
    inp = FakeInput()
    combos = []
    for i in range(60 * 8):
        g.p.hp = 100
        g.update(DT, Actions(bomb=(i % 8 == 0)), inp)
        if g.p.state == "attack" and (not combos or combos[-1] != g.p.combo):
            combos.append(g.p.combo)
        if not s.alive:
            break
    assert not s.alive and g.score >= 200
    assert combos[:3] == [1, 2, 3], combos


def test_combo_restarts_after_third_hit():
    g = make()
    g.enemies = []
    inp = FakeInput()
    frames(g, inp, 0.2)
    combos = []
    for i in range(60 * 3):
        g.update(DT, Actions(bomb=(i % 8 == 0)), inp)
        if g.p.state == "attack" and (not combos or combos[-1] != g.p.combo):
            combos.append(g.p.combo)
    assert combos[:6] == [1, 2, 3, 1, 2, 3], combos


def test_saw_hurts():
    g = make()
    place(g, 90, 15)
    g.clock = 0.0
    g.saws = [("O", g.p.cx, g.p.y + 30, 0.0)]
    g.update(DT, Actions(), FakeInput())
    assert g.p.hp < 100 and g.p.state == "hurt"


def test_boss_fight_locks_arena_and_victory():
    g = make(level=1)
    place(g, 86, 15)
    inp = FakeInput()
    frames(g, inp, 0.2)
    assert g.fight and g.gate_locked and g.boss.state != "dormant"
    frames(g, inp, 3.0)                       # boss gets a few attacks in
    g.boss.hp = 1
    g.boss.state = "stunned"
    g._hit_enemy(g.boss, 1, False, 1)
    assert not g.boss.alive and g.state == "victory"
    frames(g, inp, 3.0)
    assert g.state == "won"
    g.update(1.1, Actions(), inp)
    g.update(DT, Actions(back=True), inp)
    assert g.done


def test_exit_leads_to_area_two():
    g = make()
    g.p.x, g.p.y = 117 * T, 5 * T - 44
    g.update(DT, Actions(), FakeInput())
    assert g.state == "intermission"
    g.update(1.1, Actions(), FakeInput())
    g.update(DT, Actions(confirm=True), FakeInput())
    assert g.level_no == 1 and g.state == "play"


def test_render_speed_and_autoplay():
    for level in (0, 1):
        g = make(level, seed=3)
        inp = FakeInput()
        g.draw(inp)
        worst = 0.0
        for i in range(60 * 20):
            inp.move = (1.0 if (i // 90) % 4 else -1.0, 0.0)
            act = Actions(confirm=(i % 37 == 0), bomb=(i % 11 == 0), roll=(i % 97 == 0))
            inp.holding = {"confirm"} if i % 37 < 15 else frozenset()
            g.update(DT, act, inp)
            if g.state == "dead":
                g.update(DT, Actions(confirm=True), inp)
            if i % 6 == 0:
                t = time.perf_counter()
                g.draw(inp)
                worst = max(worst, time.perf_counter() - t)
        print("    area %d worst frame draw: %.1f ms" % (level + 1, worst * 1000))
        assert worst < 0.016


if __name__ == "__main__":
    for name, fn in list(globals().items()):
        if name.startswith("test_") and fn.__module__ == __name__:
            fn()
            print("ok  ", name)
