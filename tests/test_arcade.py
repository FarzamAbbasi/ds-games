"""Headless tests for the launcher, Glow Worm and Prism Breaker.
Run: .venv/bin/python tests/test_arcade.py (or pytest)."""
import os
import random
import sys
import tempfile

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ["XDG_DATA_HOME"] = tempfile.mkdtemp()  # keep test high scores out of ~/.local/share
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import pygame  # noqa: E402
import common  # noqa: E402
import glow_worm  # noqa: E402
import launcher  # noqa: E402
import godot_games  # noqa: E402
import json  # noqa: E402
import time  # noqa: E402
import prism_breaker as pb  # noqa: E402
import rotor_storm as rs  # noqa: E402
import math  # noqa: E402
from common import Actions  # noqa: E402

pygame.init()
SCREEN = pygame.display.set_mode((common.WIDTH, common.HEIGHT))


class FakeInput:
    connected, name = True, "Test pad"

    def __init__(self):
        self.dir = None
        self.x = 0.0
        self.move = (0.0, 0.0)
        self.fire = False

    def direction(self):
        return self.dir

    def axis_x(self):
        return self.x

    def axis(self):
        return self.move

    def fire_held(self):
        return self.fire

    stick_values = (0.0, 0.0, 0.0, 0.0)
    shoot = False

    def sticks(self):
        return self.stick_values

    def shoot_held(self):
        return self.shoot

    holding = frozenset()

    def held(self, name):
        return name in self.holding


def run(scene, inp, seconds, act_fn=None, draw_every=0):
    frames = int(seconds * 60)
    for i in range(frames):
        scene.update(1 / 60, act_fn(i) if act_fn else Actions(), inp)
        if draw_every and i % draw_every == 0:
            scene.draw(inp)


# ------------------------------------------------------------------ Glow Worm
def test_worm_eats_and_grows():
    w = glow_worm.Scene(None, rng=random.Random(1))
    inp = FakeInput()
    run(w, inp, 1.6)  # ready -> play
    assert w.state == "play"
    head = w.body[0]
    w.berry = (head[0] + 1, head[1])
    length = len(w.body)
    run(w, inp, 0.2)
    assert w.score == 10 and w.eaten == 1
    run(w, inp, 0.4)
    assert len(w.body) == length + 2


def test_worm_cannot_reverse_and_dies_on_wall():
    w = glow_worm.Scene(None, rng=random.Random(2))
    inp = FakeInput()
    inp.dir = (-1, 0)  # straight back into itself: must be ignored
    run(w, inp, 1.6)
    inp.dir = None
    w.berry = (1, 1)
    run(w, inp, 3.0)  # keeps heading right into the border
    assert w.state == "over"
    assert w.dir == (1, 0)


def test_worm_bites_tail():
    w = glow_worm.Scene(None, rng=random.Random(3))
    inp = FakeInput()
    run(w, inp, 1.6)
    w.grow = 6
    w.berry = (1, 1)
    for d in [(0, 1), (-1, 0), (0, -1)]:  # tight loop into its own body
        inp.dir = d
        run(w, inp, 0.15)
    inp.dir = None
    run(w, inp, 0.5)
    assert w.state == "over"


def test_worm_game_over_menu_choices():
    w = glow_worm.Scene(None, rng=random.Random(4))
    w.game_over()
    w.update(1.1, Actions(), FakeInput())
    w.update(0.016, Actions(confirm=True), FakeInput())
    assert w.state == "ready" and not w.done
    w.game_over()
    w.update(1.1, Actions(), FakeInput())
    w.update(0.016, Actions(back=True), FakeInput())
    assert w.done


# ------------------------------------------------------------------ Prism Breaker
def test_layouts_fit_the_field():
    for level in range(1, 10):
        bricks = pb.layout(level)
        assert bricks
        for cell in bricks:
            r = pb.brick_rect(cell)
            assert pb.FIELD.contains(r) and r.bottom < pb.PADDLE_Y - 150


def test_ball_breaks_bricks_and_paddle_returns_it():
    b = pb.Scene(None, rng=random.Random(5))
    inp = FakeInput()
    start = len(b.bricks)
    b.update(0.016, Actions(confirm=True), inp)
    assert b.state == "play" and b.vel[1] < 0
    bounces = 0
    for _ in range(60 * 20):  # autopilot: keep the paddle under the ball
        inp.x = max(-1.0, min(1.0, (b.ball[0] - b.paddle_x) / 20))
        vy = b.vel[1]
        b.update(1 / 60, Actions(confirm=True), inp)
        bounces += vy > 0 and b.vel[1] < 0 and b.ball[1] > pb.PADDLE_Y - 30
    assert len(b.bricks) < start and b.score > 0
    assert bounces > 0 and b.lives == pb.START_LIVES


def test_missed_ball_costs_life_and_game_over():
    b = pb.Scene(None, rng=random.Random(6))
    inp = FakeInput()
    for lives_left in (2, 1):
        b.update(0.016, Actions(confirm=True), inp)
        b.ball, b.vel = [100.0, float(pb.FIELD.bottom - 5)], [0.0, 400.0]
        b.paddle_x = pb.FIELD.right - 60
        run(b, inp, 0.2)
        assert b.lives == lives_left and b.state == "serve"
    b.update(0.016, Actions(confirm=True), inp)
    b.ball, b.vel = [100.0, float(pb.FIELD.bottom - 5)], [0.0, 400.0]
    run(b, inp, 0.2)
    assert b.state == "over"


def test_clearing_bricks_advances_level():
    b = pb.Scene(None, rng=random.Random(7))
    last = next(iter(b.bricks))
    b.bricks = {last: 1}
    b.max_hp = {last: 1}
    b._hit(last)
    assert b.state == "clear"
    run(b, FakeInput(), 1.6)
    assert b.level == 2 and b.state == "serve" and len(b.bricks) > 10


def test_paddle_stays_in_field():
    b = pb.Scene(None)
    inp = FakeInput()
    inp.x = -1.0
    run(b, inp, 3)
    assert b.paddle_x - pb.PADDLE_W / 2 >= pb.FIELD.left
    inp.x = 1.0
    run(b, inp, 3)
    assert b.paddle_x + pb.PADDLE_W / 2 <= pb.FIELD.right


# ------------------------------------------------------------------ Rotor Storm
def test_rotor_moves_fires_and_stays_on_screen():
    g = rs.Scene(None, rng=random.Random(8))
    g.spawn_t = 99
    inp = FakeInput()
    inp.fire = True
    run(g, inp, 0.5)
    assert len(g.bullets) >= 5, "holding fire should shoot"
    inp.move = (-1.0, -1.0)
    run(g, inp, 3)
    assert g.px == 20 and g.py == rs.TOP + 30
    g.power = 4
    g.bullets.clear()
    g.cool = 0
    g._fire()
    assert len(g.bullets) == 7


def test_rotor_shooting_kills_enemy_and_scores():
    g = rs.Scene(None, rng=random.Random(9))
    g.spawn_t = 99
    e = rs.Enemy("jet", g.px, g.py - 200, vy=0.0)
    g.enemies.append(e)
    inp = FakeInput()
    inp.fire = True
    run(g, inp, 1.0)
    assert e.hp <= 0 and g.score >= 80 and e not in g.enemies


def test_rotor_bullet_hit_costs_life_then_respawn_then_game_over():
    g = rs.Scene(None, rng=random.Random(10))
    g.spawn_t = 99
    inp = FakeInput()
    run(g, inp, 3)  # let spawn invulnerability run out
    for lives_left in (2, 1, 0):
        g.invuln = 0
        g.ebullets.append([g.px, g.py, 0.0, 0.0])
        g.update(1 / 60, Actions(), inp)
        assert not g.alive and g.lives == lives_left
        run(g, inp, 1.8)
        if lives_left:
            assert g.alive and g.invuln > 0 and not g.ebullets
    assert g.state == "over"


def test_rotor_bomb_clears_bullets_and_damages():
    g = rs.Scene(None, rng=random.Random(11))
    g.spawn_t = 99
    tank = rs.Enemy("tank", 100, 300)
    g.enemies.append(tank)
    g.ebullets += [[300, 300, 0, 0], [200, 200, 0, 0]]
    g.update(1 / 60, Actions(bomb=True), FakeInput())
    assert g.bombs == rs.START_BOMBS - 1 and not g.ebullets and tank.hp <= 0
    for _ in range(5):
        g.update(1 / 60, Actions(bomb=True), FakeInput())
    assert g.bombs == 0


def test_rotor_powerup_pickup():
    g = rs.Scene(None, rng=random.Random(12))
    g.items.append([g.px, g.py, "P", 0.0])
    g.items.append([g.px, g.py, "B", 0.0])
    g.update(1 / 60, Actions(), FakeInput())
    assert g.power == 2 and g.bombs == rs.START_BOMBS + 1


def test_rotor_boss_arrives_and_stage_clears():
    g = rs.Scene(None, rng=random.Random(13))
    inp = FakeInput()
    g.stage_time = rs.BOSS_AT
    g.invuln = 999
    run(g, inp, 6)
    assert g.boss is not None and g.boss in g.enemies
    run(g, inp, 4)
    assert g.boss.y >= rs.TOP + 120 and g.ebullets, "boss should be in place and shooting"
    g._damage(g.boss, 10_000)
    assert g.boss is None and g.score >= 5000
    run(g, inp, 5)
    assert g.stage == 2 and g.stage_time < 1


def test_rotor_long_autoplay_with_rendering():
    g = rs.Scene(SCREEN, rng=random.Random(14))
    inp = FakeInput()
    inp.fire = True
    for i in range(60 * 100):  # 100 s: waves, boss, maybe deaths
        inp.move = (math.sin(i / 50), 0.3 * math.cos(i / 70))
        g.update(1 / 60, Actions(bomb=(i % 900 == 0)), inp)
        if g.state == "over":
            g.update(1.1, Actions(), inp)
            g.update(1 / 60, Actions(confirm=True), inp)
        if i % 30 == 0:
            g.draw(inp)
        assert len(g.ebullets) < 400 and len(g.enemies) < 60
    assert g.kills > 10


# ------------------------------------------------------------------ launcher
def test_menu_navigation_launch_and_return():
    app = launcher.Launcher(SCREEN)
    inp = FakeInput()
    assert app.selected == 0
    inp.dir = (0, 1)
    app.update(0.016, Actions(), inp)
    assert app.selected == 1
    app.update(0.1, Actions(), inp)       # held: no repeat before the delay
    assert app.selected == 1
    app.update(0.3, Actions(), inp)       # held past the delay: repeats
    assert app.selected == 2
    inp.dir = None
    app.update(0.016, Actions(), inp)
    inp.dir = (0, -1)
    for _ in range(len(launcher.GAMES)):  # wraps around
        app.update(0.016, Actions(), inp)
        inp.dir, keep = None, inp.dir
        app.update(0.016, Actions(), inp)
        inp.dir = keep
    assert app.selected == 2

    inp.dir = None
    for index, cls in enumerate(launcher.GAMES):
        if issubclass(cls, godot_games.GodotScene):
            continue  # separate process; covered by the tests below
        app.selected = index
        app.update(0.016, Actions(confirm=True), inp)
        assert isinstance(app.scene, cls)
        for i in range(120):
            app.update(1 / 60, Actions(), inp)
            if i % 20 == 0:
                app.draw(inp)
        app.update(0.016, Actions(pause=True), inp)
        app.draw(inp)
        app.update(0.016, Actions(back=True), inp)
        assert app.scene is None, cls.TITLE
    app.draw(inp)
    assert not app.quit
    app.update(0.016, Actions(back=True), inp)
    assert app.quit


def test_menu_shows_saved_best_scores():
    common.save_high(common.high_score_path(glow_worm.Scene.ID), 420)
    app = launcher.Launcher(SCREEN)
    assert app.bests[glow_worm.Scene.ID] == "BEST 420"
    app.draw(FakeInput())


def test_menu_scrolls_to_keep_the_selection_visible():
    app = launcher.Launcher(SCREEN)
    inp = FakeInput()
    app.selected = len(app.games) - 1
    for _ in range(60):
        app.update(1 / 60, Actions(), inp)
    top = launcher.CARD_TOP + app.selected * (launcher.CARD_H + launcher.CARD_GAP) - app.scroll
    assert launcher.CARD_TOP <= top and top + launcher.CARD_H <= launcher.LIST_BOTTOM + 1
    app.draw(inp)
    app.selected = 0
    for _ in range(60):
        app.update(1 / 60, Actions(), inp)
    assert app.scroll < 1


def test_godot_card_waits_for_the_game_process():
    scene = godot_games.EmberVale(SCREEN, command=[sys.executable, "-c", "import time; time.sleep(0.3)"])
    inp = FakeInput()
    scene.update(0.016, Actions(back=True), inp)  # the pad belongs to the game while it runs
    assert not scene.done
    scene.draw(inp)
    deadline = time.time() + 5
    while not scene.done and time.time() < deadline:
        scene.update(0.016, Actions(), inp)
        time.sleep(0.02)
    assert scene.done


def test_godot_card_reports_missing_engine():
    real = godot_games.godot_binary
    godot_games.godot_binary = lambda: None
    try:
        scene = godot_games.EmberVale(SCREEN)
    finally:
        godot_games.godot_binary = real
    assert scene.error and scene.proc is None
    scene.draw(FakeInput())
    scene.update(0.016, Actions(back=True), FakeInput())
    assert scene.done


def test_godot_card_close_stops_the_game():
    scene = godot_games.EmberVale(SCREEN, command=[sys.executable, "-c", "import time; time.sleep(30)"])
    scene.close()
    assert scene.proc.poll() is not None


def test_godot_best_time_label():
    path = godot_games.EmberVale.best_path()
    assert godot_games.EmberVale.best_label() is None
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump({"best": 95.25}, f)
    assert godot_games.EmberVale.best_label() == "BEST TIME 1:35.2"


if __name__ == "__main__":
    for name, fn in list(globals().items()):
        if name.startswith("test_"):
            fn()
            print("ok  ", name)
