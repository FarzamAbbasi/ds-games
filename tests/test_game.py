"""Headless tests for Firefly Maze. Run: .venv/bin/python tests/test_game.py (or pytest)."""
import os
import random
import sys
import tempfile
from collections import deque

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import pygame  # noqa: E402
import firefly_maze as fm  # noqa: E402


def make_game(seed=1):
    path = os.path.join(tempfile.mkdtemp(), "high.json")
    return fm.Game(rng=random.Random(seed), high_score_path=path)


def act(**kw):
    a = fm.Actions()
    for k, v in kw.items():
        setattr(a, k, v)
    return a


def start_playing(g):
    g.update(0.016, act(confirm=True), None)
    assert g.state == "ready"
    g.update(2.1, act(), None)
    assert g.state == "play"


def reachable(maze, start, gate_ok):
    seen, q = {start}, deque([start])
    while q:
        x, y = q.popleft()
        for dx, dy in fm.DIRS:
            n = (x + dx, y + dy)
            if n not in seen and maze.open_for(*n, gate_ok=gate_ok):
                seen.add(n)
                q.append(n)
    return seen


def test_maze_shape_and_connectivity():
    rows = fm.build_rows()
    assert len(rows) == fm.ROWS == 21 and all(len(r) == fm.COLS == 21 for r in rows)
    m = fm.Maze()
    assert m.cell(*fm.PLAYER_START) != "#" and m.cell(*fm.NEST_EXIT) == " "
    assert m.cell(*fm.NEST_HOME) == "M"
    player_area = reachable(m, fm.PLAYER_START, gate_ok=False)
    assert m.lights | m.glow <= player_area, "every light must be reachable"
    assert fm.NEST_HOME not in player_area, "player must not enter the nest"
    # no dead ends for the player (moths can't reverse, dead ends would trap them)
    for x, y in player_area:
        exits = sum(m.open_for(x + dx, y + dy) for dx, dy in fm.DIRS)
        assert exits >= 2, "dead end at %s" % ((x, y),)
    for _, _, _, _, start, _ in fm.MOTHS:
        assert fm.NEST_EXIT in reachable(m, start, gate_ok=True)


def test_player_eats_light_and_scores():
    g = make_game()
    start_playing(g)
    before = g.maze.remaining()
    for _ in range(60):
        g.update(1 / 60, act(), (-1, 0))
    assert g.score > 0 and g.maze.remaining() < before


def test_scared_moth_is_caught():
    g = make_game()
    start_playing(g)
    g._start_fright()
    m = g.moths[0]
    m.tx, m.ty, m.p = g.player.tx, g.player.ty, 0.0
    g._collide()
    assert m.state == "returning" and g.score == 200 and g.state == "play"


def test_touching_moth_costs_a_life_then_game_over():
    g = make_game()
    start_playing(g)
    for expected_lives in (2, 1, 0):
        m = g.moths[0]
        m.tx, m.ty, m.p, m.scared = g.player.tx, g.player.ty, 0.0, False
        g._collide()
        assert g.state == "dying"
        g.update(1.7, act(), None)
        assert g.lives == expected_lives
        if expected_lives:
            g.update(2.1, act(), None)
    assert g.state == "over"
    g.update(1.1, act(), None)
    g.update(0.016, act(confirm=True), None)
    assert g.state == "title"


def test_level_clear_advances_level():
    g = make_game()
    start_playing(g)
    target = (g.player.tx - 1, g.player.ty)
    g.maze.lights, g.maze.glow = {target}, set()
    for _ in range(30):
        g.update(1 / 60, act(), (-1, 0))
    assert g.state == "clear"
    g.update(2.1, act(), None)
    assert g.level == 2 and g.state == "ready" and g.maze.remaining() > 100


def test_pause_and_resume():
    g = make_game()
    start_playing(g)
    g.update(0.016, act(pause=True), None)
    assert g.state == "paused"
    pos = g.player.pos
    g.update(1.0, act(), (-1, 0))
    assert g.player.pos == pos
    g.update(0.016, act(pause=True), None)
    assert g.state == "play"


def test_long_autoplay_with_rendering():
    """Bot plays for 3 simulated minutes; exercises moths, fright, deaths and drawing."""
    pygame.init()
    screen = pygame.display.set_mode((fm.WIDTH, fm.HEIGHT))
    r = fm.Renderer(screen)

    class FakeInput:
        connected, name = False, None

    g = make_game(seed=7)
    states = set()
    g.update(0.016, act(confirm=True), None)
    for frame in range(60 * 180):
        d = None
        if g.state == "play" and g.player.p == 0.0:
            goals = g.maze.lights | g.maze.glow
            if goals:
                goal = min(goals, key=lambda t: fm.dist2(t, g.player.tile))
                d = g.maze.step_towards(g.player.tile, goal, gate_ok=False)
        g.update(1 / 60, act(confirm=g.state in ("over", "title")), d)
        states.add(g.state)
        for m in g.moths:
            assert g.maze.cell(m.tx, m.ty) != "#"
        assert g.maze.cell(*g.player.tile) not in "#-"
        if frame % 15 == 0:
            r.draw(g, FakeInput())
    assert {"ready", "play"} <= states
    assert any(m.state != "nest" for m in g.moths)
    print("autoplay states:", sorted(states), "score:", g.score, "level:", g.level)


if __name__ == "__main__":
    for name, fn in sorted(globals().items()):
        if name.startswith("test_"):
            fn()
            print("ok  ", name)
