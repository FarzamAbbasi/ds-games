#!/usr/bin/env python3
"""Firefly Maze - an original maze-chase game for Ubuntu, made for a PS4 (DualShock 4)
controller connected over Bluetooth. Keyboard works too.

Guide a firefly through a night-time hedge maze, collect every light and avoid the moths.
Glow orbs make the moths skittish for a few seconds so you can chase them back to their nest.
"""

import json
import math
import os
import random
from collections import deque

import pygame

from common import (Actions, Input, Lightbar, apply_effects,  # noqa: F401 (Actions re-exported)
                    high_score_path, load_high)

# ------------------------------------------------------------------ layout
TILE = 32
HUD_TOP = 48
FOOTER = 36

# Left half of the maze; the last column is the centre and the right half is mirrored.
#   #  hedge      .  light      o  glow orb      -  nest gate (moths only)
#   space / M   open floor with nothing on it (M marks the moth nest)
HALF_MAZE = [
    "###########",
    "#o...#.....",
    "#.##.#.###.",
    "#..........",
    "#.##.#.####",
    "#....#.....",
    "####.###.##",
    "####.#     ",
    "####.# ##--",
    "####.# #MMM",
    "####.# ####",
    "####.#     ",
    "####.#.####",
    "#....#.....",
    "#.##.###.#.",
    "#o.#.......",
    "##.#.#.###.",
    "#....#.....",
    "#.#######.#",
    "#..........",
    "###########",
]


def build_rows():
    return [half + half[:-1][::-1] for half in HALF_MAZE]


COLS = len(HALF_MAZE[0]) * 2 - 1
ROWS = len(HALF_MAZE)
WIDTH = COLS * TILE
HEIGHT = HUD_TOP + ROWS * TILE + FOOTER

PLAYER_START = (10, 15)
NEST_EXIT = (10, 7)
NEST_HOME = (10, 9)
DIRS = [(0, -1), (-1, 0), (0, 1), (1, 0)]  # up, left, down, right (tie-break order)

MOTHS = [  # name, colour, behaviour, home corner, start tile, release delay (s)
    ("Ember", (235, 125, 70), "hunter", (19, 1), NEST_EXIT, 0.0),
    ("Dusk", (170, 115, 235), "ambusher", (1, 1), (9, 9), 2.0),
    ("Ash", (150, 175, 195), "shy", (1, 19), (10, 9), 6.0),
    ("Plum", (225, 95, 165), "wanderer", (19, 19), (11, 9), 10.0),
]

START_LIVES = 3
EXTRA_LIFE_AT = 10000

# DualShock 4 lightbar colours per game state
LIGHT_TITLE = (0, 90, 60)
LIGHT_PLAY = (255, 170, 0)
LIGHT_SCARED = (30, 70, 255)
LIGHT_HURT = (255, 0, 0)
LIGHT_DEFAULT = (0, 0, 128)

BG = (6, 10, 18)
HEDGE_FILL = (14, 32, 28)
HEDGE_EDGE = (60, 150, 100)
GATE = (200, 160, 230)
LIGHT_DOT = (240, 228, 150)
TEXT = (235, 240, 225)
DIM = (130, 150, 140)


def dist2(a, b):
    return (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2


# ------------------------------------------------------------------ world
class Maze:
    def __init__(self):
        self.rows = build_rows()
        self.lights = set()
        self.glow = set()
        for y, row in enumerate(self.rows):
            for x, ch in enumerate(row):
                if ch == ".":
                    self.lights.add((x, y))
                elif ch == "o":
                    self.glow.add((x, y))
        self.lights.discard(PLAYER_START)
        self.floor = [(x, y) for y in range(ROWS) for x in range(COLS)
                      if self.cell(x, y) not in "#-M"]

    def cell(self, x, y):
        if 0 <= y < ROWS and 0 <= x < COLS:
            return self.rows[y][x]
        return "#"

    def open_for(self, x, y, gate_ok=False):
        ch = self.cell(x, y)
        return ch != "#" and (gate_ok or ch != "-")

    def remaining(self):
        return len(self.lights) + len(self.glow)

    def step_towards(self, start, goal, gate_ok=True):
        """First direction of the shortest path from start to goal (BFS)."""
        if start == goal:
            return (0, 0)
        first = {start: None}
        queue = deque([start])
        while queue:
            cur = queue.popleft()
            for d in DIRS:
                nxt = (cur[0] + d[0], cur[1] + d[1])
                if nxt in first or not self.open_for(*nxt, gate_ok=gate_ok):
                    continue
                first[nxt] = d if cur == start else first[cur]
                if nxt == goal:
                    return first[nxt]
                queue.append(nxt)
        return (0, 0)


class Mover:
    """Moves along tile centres. (tx, ty) is the last centre passed, p the progress (0..1)
    towards the next one in `dir`."""

    def __init__(self, tile):
        self.tx, self.ty = tile
        self.dir = (0, 0)
        self.p = 0.0

    @property
    def tile(self):
        return (self.tx, self.ty)

    @property
    def pos(self):
        return (self.tx + self.dir[0] * self.p, self.ty + self.dir[1] * self.p)

    def reverse(self):
        if self.p > 0:
            self.tx += self.dir[0]
            self.ty += self.dir[1]
            self.p = 1.0 - self.p
        self.dir = (-self.dir[0], -self.dir[1])

    def advance(self, dist, choose, arrive=None):
        for _ in range(8):  # never more than a few tiles per frame
            if dist <= 1e-9:
                return
            if self.p == 0.0:
                d = choose()
                if d == (0, 0):
                    return
                self.dir = d
            need = 1.0 - self.p
            if dist >= need:
                dist -= need
                self.tx += self.dir[0]
                self.ty += self.dir[1]
                self.p = 0.0
                if arrive:
                    arrive()
            else:
                self.p += dist
                dist = 0.0


class Moth(Mover):
    def __init__(self, name, colour, kind, corner, start, delay, rng):
        super().__init__(start)
        self.name, self.colour, self.kind, self.corner = name, colour, kind, corner
        self.state = "out" if start == NEST_EXIT else "nest"  # nest, leaving, out, returning
        self.wait = delay
        self.scared = False
        self.phase = rng.random() * math.tau
        self.wander = corner
        self.wander_time = 0.0


# ------------------------------------------------------------------ game rules
class Game:
    def __init__(self, rng=None, high_score_path=None):
        self.rng = rng or random.Random()
        self.high_path = high_score_path or os.path.join(
            os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share")),
            "firefly-maze", "highscore.json")
        self.high = self._load_high()
        self.t = 0.0
        self.effects = []  # ("rumble", low, high, ms) / ("light", rgb), drained by the app
        self.score, self.lives, self.level = 0, START_LIVES, 1
        self.maze = Maze()
        self._reset_positions()
        self.state = "title"
        self.effects.append(("light", LIGHT_TITLE))

    # -- persistence
    def _load_high(self):
        try:
            with open(self.high_path) as fh:
                return int(json.load(fh).get("high", 0))
        except (OSError, ValueError, AttributeError):
            return 0

    def save_high(self):
        try:
            os.makedirs(os.path.dirname(self.high_path), exist_ok=True)
            with open(self.high_path, "w") as fh:
                json.dump({"high": self.high}, fh)
        except OSError:
            pass

    # -- setup
    def new_game(self):
        self.score, self.lives, self.level = 0, START_LIVES, 1
        self._start_level()

    def _start_level(self):
        self.maze = Maze()
        self._reset_positions()

    def _reset_positions(self):
        self.player = Mover(PLAYER_START)
        self.desired = None
        self.facing = (1, 0)
        speedup = max(0.4, 1.0 - 0.1 * (self.level - 1))
        self.moths = [Moth(n, c, k, corner, start, delay * speedup, self.rng)
                      for n, c, k, corner, start, delay in MOTHS]
        self.mode, self.mode_time = "scatter", 0.0
        self.fright, self.chain = 0.0, 0
        self.popups = []
        self.state, self.timer = "ready", 2.0
        self.effects.append(("light", LIGHT_PLAY))

    def pace(self):
        return min(1.0 + 0.06 * (self.level - 1), 1.45)

    def fright_length(self):
        return max(2.0, 7.0 - 0.6 * (self.level - 1))

    # -- per-frame update
    def update(self, dt, act, direction):
        self.t += dt
        s = self.state
        if s == "title":
            if act.confirm:
                self.new_game()
            return
        if s == "over":
            self.timer -= dt
            if self.timer <= 0 and act.confirm:
                self.state = "title"
                self.effects.append(("light", LIGHT_TITLE))
            return
        if s == "paused":
            if act.pause or act.confirm:
                self.state = self.resume_state
            elif act.back:
                self.state = "title"
                self.effects.append(("light", LIGHT_TITLE))
            return
        if act.pause and s in ("ready", "play"):
            self.resume_state, self.state = s, "paused"
            return
        if direction and s in ("ready", "play"):
            self.desired = direction
        self.popups = [[x, y, txt, ttl - dt] for x, y, txt, ttl in self.popups if ttl - dt > 0]
        if s == "ready":
            self.timer -= dt
            if self.timer <= 0:
                self.state = "play"
        elif s == "dying":
            self.timer -= dt
            if self.timer <= 0:
                self.lives -= 1
                if self.lives <= 0:
                    self.state, self.timer = "over", 1.0
                    self.save_high()
                    self.effects.append(("light", LIGHT_HURT))
                else:
                    self._reset_positions()
        elif s == "clear":
            self.timer -= dt
            if self.timer <= 0:
                self.level += 1
                self._start_level()
        elif s == "play":
            self._play_step(dt)

    def _play_step(self, dt):
        if self.fright > 0:
            self.fright -= dt
            if self.fright <= 0:
                for m in self.moths:
                    m.scared = False
                self.effects.append(("light", LIGHT_PLAY))
        else:
            self.mode_time += dt
            if self.mode_time >= (6.0 if self.mode == "scatter" else 20.0):
                self.mode = "chase" if self.mode == "scatter" else "scatter"
                self.mode_time = 0.0
                for m in self.moths:
                    if m.state == "out":
                        m.reverse()

        p = self.player
        if p.dir != (0, 0) and self.desired == (-p.dir[0], -p.dir[1]):
            p.reverse()
        p.advance(6.5 * self.pace() * dt, self._player_choice, self._player_arrive)
        if p.dir != (0, 0):
            self.facing = p.dir
        if self.state != "play":
            return
        for m in self.moths:
            self._update_moth(m, dt)
        self._collide()

    def _player_choice(self):
        p, d = self.player, self.desired
        if d and self.maze.open_for(p.tx + d[0], p.ty + d[1]):
            return d
        if p.dir != (0, 0) and self.maze.open_for(p.tx + p.dir[0], p.ty + p.dir[1]):
            return p.dir
        return (0, 0)

    def _player_arrive(self):
        pos = self.player.tile
        if pos in self.maze.lights:
            self.maze.lights.discard(pos)
            self._add_score(10)
        elif pos in self.maze.glow:
            self.maze.glow.discard(pos)
            self._add_score(50)
            self._start_fright()
        if self.state == "play" and self.maze.remaining() == 0:
            self.state, self.timer = "clear", 2.0
            self.effects.append(("rumble", 0.3, 0.3, 300))

    def _add_score(self, pts):
        before = self.score
        self.score += pts
        if before < EXTRA_LIFE_AT <= self.score:
            self.lives += 1
        self.high = max(self.high, self.score)

    def _start_fright(self):
        self.fright, self.chain = self.fright_length(), 0
        for m in self.moths:
            if m.state != "returning":
                m.scared = True
                if m.state == "out":
                    m.reverse()
        self.effects += [("rumble", 0.2, 0.2, 120), ("light", LIGHT_SCARED)]

    def _update_moth(self, m, dt):
        if m.state == "nest":
            m.wait -= dt
            if m.wait <= 0:
                m.state = "leaving"
            return
        if m.state == "returning":
            speed = 12.0
        elif m.scared:
            speed = 3.6
        elif m.state == "leaving":
            speed = 4.0
        else:
            speed = 6.0 * self.pace()
        m.advance(speed * dt, lambda: self._moth_choice(m))

    def _moth_choice(self, m):
        if m.state == "leaving":
            if m.tile != NEST_EXIT:
                return self.maze.step_towards(m.tile, NEST_EXIT)
            m.state = "out"
        elif m.state == "returning":
            if m.tile != NEST_HOME:
                return self.maze.step_towards(m.tile, NEST_HOME)
            m.state, m.wait = "nest", 1.0
            return (0, 0)

        x, y = m.tile
        options = [d for d in DIRS if self.maze.open_for(x + d[0], y + d[1])]
        back = (-m.dir[0], -m.dir[1])
        if len(options) > 1 and back in options:
            options.remove(back)
        if not options:
            return (0, 0)
        if m.scared:
            return self.rng.choice(options)
        target = self._moth_target(m)
        return min(options, key=lambda d: dist2((x + d[0], y + d[1]), target))

    def _moth_target(self, m):
        if self.mode == "scatter":
            return m.corner
        player = self.player.tile
        if m.kind == "hunter":
            return player
        if m.kind == "ambusher":
            f = self.facing
            return (player[0] + 4 * f[0], player[1] + 4 * f[1])
        if m.kind == "shy":
            return player if dist2(m.tile, player) > 36 else m.corner
        # wanderer: drifts between random spots in the maze
        if m.tile == m.wander or self.t - m.wander_time > 6.0:
            m.wander, m.wander_time = self.rng.choice(self.maze.floor), self.t
        return m.wander

    def _collide(self):
        pp = self.player.pos
        for m in self.moths:
            if m.state not in ("out", "leaving") or dist2(pp, m.pos) >= 0.36:
                continue
            if m.scared:
                m.scared, m.state = False, "returning"
                pts = 200 * 2 ** min(self.chain, 3)
                self.chain += 1
                self._add_score(pts)
                self.popups.append([m.pos[0], m.pos[1], str(pts), 1.0])
                self.effects.append(("rumble", 0.3, 0.7, 150))
            else:
                self.state, self.timer = "dying", 1.6
                self.effects += [("rumble", 1.0, 1.0, 600), ("light", LIGHT_HURT)]
                return


# ------------------------------------------------------------------ drawing
def to_px(pos):
    return (int(pos[0] * TILE + TILE / 2), int(HUD_TOP + pos[1] * TILE + TILE / 2))


class Renderer:
    def __init__(self, screen):
        self.screen = screen
        self.small = pygame.font.Font(None, 24)
        self.medium = pygame.font.Font(None, 34)
        self.large = pygame.font.Font(None, 76)
        self._glows = {}
        self.bg = self._build_background(Maze())
        self.pause_hint = "OPTIONS / CROSS: resume     CIRCLE: quit to title"
        self.over_hint = "press CROSS to continue"

    def _glow(self, radius, colour, peak):
        key = (radius, colour, peak)
        if key not in self._glows:
            surf = pygame.Surface((radius * 2, radius * 2), pygame.SRCALPHA)
            for r in range(radius, 0, -1):
                alpha = int(peak * (1 - r / radius) ** 1.6)
                pygame.draw.circle(surf, (*colour, alpha), (radius, radius), r)
            self._glows[key] = surf
        return self._glows[key]

    def _build_background(self, maze):
        surf = pygame.Surface((WIDTH, ROWS * TILE))
        surf.fill(BG)
        for y in range(ROWS):
            for x in range(COLS):
                ch = maze.cell(x, y)
                rx, ry = x * TILE, y * TILE
                if ch == "#":
                    pygame.draw.rect(surf, HEDGE_FILL, (rx, ry, TILE, TILE))
                    for dx, dy in DIRS:
                        nx, ny = x + dx, y + dy
                        if not (0 <= nx < COLS and 0 <= ny < ROWS) or maze.cell(nx, ny) == "#":
                            continue
                        if dx == -1:
                            pygame.draw.line(surf, HEDGE_EDGE, (rx, ry), (rx, ry + TILE - 1), 3)
                        elif dx == 1:
                            pygame.draw.line(surf, HEDGE_EDGE, (rx + TILE - 2, ry), (rx + TILE - 2, ry + TILE - 1), 3)
                        elif dy == -1:
                            pygame.draw.line(surf, HEDGE_EDGE, (rx, ry), (rx + TILE - 1, ry), 3)
                        else:
                            pygame.draw.line(surf, HEDGE_EDGE, (rx, ry + TILE - 2), (rx + TILE - 1, ry + TILE - 2), 3)
                elif ch == "-":
                    pygame.draw.line(surf, GATE, (rx, ry + TILE // 2), (rx + TILE - 1, ry + TILE // 2), 4)
        return surf

    def text(self, font, msg, colour, center):
        surf = font.render(msg, True, colour)
        self.screen.blit(surf, surf.get_rect(center=center))

    def draw(self, game, inp):
        s = self.screen
        s.fill(BG)
        s.blit(self.bg, (0, HUD_TOP))
        if game.state == "clear" and int(game.t * 6) % 2:
            flash = pygame.Surface((WIDTH, ROWS * TILE), pygame.SRCALPHA)
            flash.fill((120, 255, 170, 40))
            s.blit(flash, (0, HUD_TOP))

        for pos in game.maze.lights:
            pygame.draw.circle(s, LIGHT_DOT, to_px(pos), 3)
        pulse = 0.5 + 0.5 * math.sin(game.t * 5)
        for pos in game.maze.glow:
            cx, cy = to_px(pos)
            g = self._glow(18, (255, 240, 150), 150)
            s.blit(g, (cx - 18, cy - 18))
            pygame.draw.circle(s, (255, 248, 200), (cx, cy), int(5 + 2 * pulse))

        for m in game.moths:
            self._draw_moth(game, m)
        self._draw_player(game)

        for x, y, txt, ttl in game.popups:
            cx, cy = to_px((x, y))
            self.text(self.small, txt, (170, 230, 255), (cx, cy - int((1 - ttl) * 16)))

        self._draw_hud(game, inp)
        self._draw_overlay(game, inp)

    def _draw_player(self, game):
        p = game.player
        cx, cy = to_px(p.pos)
        scale = 1.0
        if game.state == "dying":
            scale = max(0.0, game.timer / 1.6)
            if scale <= 0.05:
                return
        g = self._glow(30, (255, 220, 80), 110)
        s = self.screen
        s.blit(g, (cx - 30, cy - 30))
        d = game.facing
        perp = (-d[1], d[0])
        moving = p.dir != (0, 0) and game.state == "play"
        flap = abs(math.sin(game.t * 22)) if moving else 0.5
        span = (9 + 5 * flap) * scale
        for side in (1, -1):
            base = (cx - d[0] * 2, cy - d[1] * 2)
            tip = (base[0] + perp[0] * span * side - d[0] * 5 * scale,
                   base[1] + perp[1] * span * side - d[1] * 5 * scale)
            rear = (base[0] - d[0] * 8 * scale, base[1] - d[1] * 8 * scale)
            pygame.draw.polygon(s, (185, 215, 235), [base, tip, rear])
        pygame.draw.circle(s, (250, 225, 80), (cx, cy), max(1, int(9 * scale)))
        pygame.draw.circle(s, (255, 255, 200), (int(cx - d[0] * 5 * scale), int(cy - d[1] * 5 * scale)),
                           max(1, int(6 * scale)))
        pygame.draw.circle(s, (70, 60, 30), (int(cx + d[0] * 7 * scale), int(cy + d[1] * 7 * scale)),
                           max(1, int(4 * scale)))

    def _draw_moth(self, game, m):
        s = self.screen
        x, y = m.pos
        if m.state == "nest":
            y += 0.12 * math.sin(game.t * 4 + m.phase)
        cx, cy = to_px((x, y))
        if m.state == "returning":
            for ex in (-4, 4):
                pygame.draw.circle(s, (255, 250, 220), (cx + ex, cy - 2), 3)
            return
        colour = m.colour
        if m.scared:
            ending = game.fright < 2.0 and int(game.t * 8) % 2
            colour = (235, 240, 255) if ending else (130, 170, 255)
        span = 13 * (0.6 + 0.4 * abs(math.sin(game.t * 14 + m.phase)))
        for side in (1, -1):
            pts = [(cx + 2 * side, cy - 6), (cx + span * side, cy - 11),
                   (cx + (span - 2) * side, cy + 7), (cx + 2 * side, cy + 4)]
            pygame.draw.polygon(s, colour, pts)
            pygame.draw.line(s, (30, 20, 35), (cx + 3 * side, cy - 4), (cx + (span - 3) * side, cy - 7), 1)
            pygame.draw.line(s, (60, 50, 60), (cx + side, cy - 9), (cx + 5 * side, cy - 14), 1)
        pygame.draw.ellipse(s, (45, 32, 45), (cx - 3, cy - 9, 6, 18))
        eye = (255, 240, 200) if not m.scared else (40, 50, 90)
        for ex in (-2, 2):
            pygame.draw.circle(s, eye, (cx + ex, cy - 6), 1)

    def _draw_hud(self, game, inp):
        s = self.screen
        self.text(self.medium, "SCORE %d" % game.score, TEXT, (110, HUD_TOP // 2))
        self.text(self.medium, "HIGH %d" % game.high, (255, 220, 120), (WIDTH // 2, HUD_TOP // 2))
        self.text(self.medium, "LEVEL %d" % game.level, TEXT, (WIDTH - 90, HUD_TOP // 2))

        fy = HUD_TOP + ROWS * TILE + FOOTER // 2
        for i in range(max(0, game.lives)):
            pygame.draw.circle(s, (250, 225, 80), (24 + i * 24, fy), 7)
        status_colour = (90, 220, 130) if inp.connected else DIM
        label = (inp.name or "Controller")[:34] if inp.connected else "No controller - keyboard"
        surf = self.small.render(label, True, status_colour)
        rect = surf.get_rect(midright=(WIDTH - 14, fy))
        pygame.draw.circle(s, status_colour, (rect.left - 12, fy), 5, 0 if inp.connected else 1)
        s.blit(surf, rect)

    def _panel(self, lines, height=None):
        w = WIDTH - 80
        h = height or 60 + 34 * len(lines)
        panel = pygame.Surface((w, h), pygame.SRCALPHA)
        panel.fill((4, 10, 14, 225))
        pygame.draw.rect(panel, HEDGE_EDGE, panel.get_rect(), 2, border_radius=10)
        top = HUD_TOP + (ROWS * TILE - h) // 2
        self.screen.blit(panel, (40, top))
        return top

    def _draw_overlay(self, game, inp):
        st = game.state
        mid = WIDTH // 2
        if st == "title":
            lines = ["Collect every light. Avoid the moths.",
                     "Glow orbs let you chase them for a few seconds.",
                     "",
                     "Move: D-pad or left stick (arrows/WASD)",
                     "Pause: OPTIONS (P / Esc)",
                     "",
                     "Press CROSS (Enter) to start",
                     "CIRCLE (Esc) to quit"]
            top = self._panel(lines, 120 + 30 * len(lines))
            self.text(self.large, "FIREFLY MAZE", (255, 225, 110), (mid, top + 55))
            for i, line in enumerate(lines):
                colour = (255, 235, 150) if "start" in line else TEXT
                self.text(self.small, line, colour, (mid, top + 115 + i * 30))
            if not inp.connected:
                self.text(self.small, "No controller found - pair it over Bluetooth (see README)",
                          (255, 160, 120), (mid, top + 120 + 30 * len(lines)))
        elif st == "ready":
            self.text(self.medium, "READY!", (255, 235, 120), to_px((10, 11)))
        elif st == "paused":
            top = self._panel(["", "", ""])
            self.text(self.large, "PAUSED", TEXT, (mid, top + 45))
            self.text(self.small, self.pause_hint, DIM, (mid, top + 105))
        elif st == "over":
            top = self._panel(["", "", ""])
            self.text(self.large, "GAME OVER", (255, 120, 110), (mid, top + 45))
            msg = "Score %d   -   %s" % (game.score, self.over_hint)
            self.text(self.small, msg, TEXT, (mid, top + 105))
        elif st == "clear":
            self.text(self.medium, "LEVEL CLEAR!", (150, 255, 190), to_px((10, 11)))


# ------------------------------------------------------------------ arcade menu entry
class Scene:
    """Adapter so the launcher can run Firefly Maze. Starts straight into play;
    Circle on the pause or game-over screen returns to the menu."""

    ID = "firefly-maze"
    TITLE = "Firefly Maze"
    BLURB = "Collect every light in the hedge maze and dodge the moths."
    ACCENT = (255, 205, 80)

    def __init__(self, screen, rng=None, high_path=None):
        self.game = Game(rng=rng, high_score_path=high_path)
        self.game.new_game()
        self.renderer = Renderer(screen) if screen is not None else None
        if self.renderer:
            self.renderer.pause_hint = "OPTIONS / CROSS: resume     CIRCLE: back to menu"
            self.renderer.over_hint = "CROSS: again   CIRCLE: menu"
        self.done = False

    @property
    def effects(self):
        return self.game.effects

    @classmethod
    def best(cls):
        return load_high(high_score_path(cls.ID))

    def update(self, dt, act, inp):
        g = self.game
        if g.state == "paused" and act.back and not act.pause:
            self.finish()
            return
        if g.state == "over" and g.timer <= 0:
            if act.confirm:
                g.new_game()
            elif act.back:
                self.finish()
            g.t += dt
            return
        g.update(dt, act, inp.direction())

    def draw(self, inp):
        self.renderer.draw(self.game, inp)

    def close(self):
        self.game.save_high()

    def finish(self):
        self.close()
        self.done = True

    @staticmethod
    def draw_icon(surface, rect, t):
        cx, cy = rect.center
        for i in range(5):
            pygame.draw.circle(surface, LIGHT_DOT, (rect.left + 14 + i * 22, cy + 30), 3)
        pygame.draw.line(surface, HEDGE_EDGE, (rect.left + 6, cy + 46), (rect.right - 6, cy + 46), 3)
        pygame.draw.line(surface, HEDGE_EDGE, (rect.left + 6, cy + 14), (rect.right - 6, cy + 14), 3)
        bob = int(4 * math.sin(t * 3))
        glow = pygame.Surface((60, 60), pygame.SRCALPHA)
        for r in range(30, 0, -1):
            pygame.draw.circle(glow, (255, 220, 80, int(120 * (1 - r / 30) ** 1.6)), (30, 30), r)
        surface.blit(glow, (cx - 30, cy - 22 + bob))
        span = 10 + 5 * abs(math.sin(t * 18))
        for side in (1, -1):
            pygame.draw.polygon(surface, (185, 215, 235),
                                [(cx, cy + 6 + bob), (cx + span * side, cy - 6 + bob), (cx, cy - 2 + bob)])
        pygame.draw.circle(surface, (250, 225, 80), (cx, cy + 8 + bob), 9)
        mx = rect.right - 24
        for side in (1, -1):
            pygame.draw.polygon(surface, (170, 115, 235),
                                [(mx, cy - 30), (mx + 12 * side, cy - 36), (mx + 10 * side, cy - 20)])


# ------------------------------------------------------------------ app
def main():
    pygame.init()
    screen = pygame.display.set_mode((WIDTH, HEIGHT), pygame.SCALED | pygame.RESIZABLE)
    pygame.display.set_caption("Firefly Maze")
    clock = pygame.time.Clock()
    inp, lightbar = Input(), Lightbar()
    game = Game()
    renderer = Renderer(screen)

    running = True
    while running:
        dt = min(clock.tick(60) / 1000.0, 0.05)
        act = Actions()
        for ev in pygame.event.get():
            if ev.type == pygame.QUIT:
                running = False
            inp.handle_event(ev, act)
        inp.poll(act)
        if act.fullscreen:
            pygame.display.toggle_fullscreen()
        if game.state == "title" and act.back:
            break
        game.update(dt, act, inp.direction())
        apply_effects(game.effects, inp, lightbar)
        renderer.draw(game, inp)
        pygame.display.flip()

    game.save_high()
    lightbar.set(LIGHT_DEFAULT)
    pygame.quit()


if __name__ == "__main__":
    main()
