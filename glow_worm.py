"""Glow Worm - steer a glowing worm around a garden bed, eat berries to grow,
and don't run into the border or your own tail. It speeds up as it grows."""

import math
from collections import deque

import pygame

from common import BG, DIM, HUD_TOP, TEXT, WIDTH, BaseScene

CELL = 32
COLS = ROWS = 21          # outer ring is the border
BORDER_FILL = (34, 22, 40)
BORDER_EDGE = (150, 100, 190)
SOIL_DOT = (26, 34, 40)
LIGHT_WORM = (60, 230, 120)


def cell_px(cell):
    return (cell[0] * CELL + CELL // 2, HUD_TOP + cell[1] * CELL + CELL // 2)


class Scene(BaseScene):
    ID = "glow-worm"
    TITLE = "Glow Worm"
    BLURB = "Eat berries to grow longer. Don't bite your own tail."
    ACCENT = (110, 235, 140)

    def new_game(self):
        mid = (COLS // 2, ROWS // 2)
        self.body = deque((mid[0] - i, mid[1]) for i in range(4))  # head first
        self.dir = (1, 0)
        self.turns = deque()
        self.grow = 0
        self.score = 0
        self.eaten = 0
        self.clock = 0.0
        self.berry = self._place_berry()
        self.popups = []
        self.state, self.timer = "ready", 1.5
        self.effects.append(("light", LIGHT_WORM))

    def interval(self):
        return max(0.055, 0.14 - 0.006 * (self.eaten // 3))

    def _place_berry(self):
        taken = set(self.body)
        free = [(x, y) for y in range(1, ROWS - 1) for x in range(1, COLS - 1) if (x, y) not in taken]
        return self.rng.choice(free) if free else None

    def step(self, dt, act, inp):
        d = inp.direction()
        if d:
            last = self.turns[-1] if self.turns else self.dir
            if d != last and d != (-last[0], -last[1]) and len(self.turns) < 3:
                self.turns.append(d)
        self.popups = [[c, txt, ttl - dt] for c, txt, ttl in self.popups if ttl - dt > 0]
        if self.state == "ready":
            self.timer -= dt
            if self.timer <= 0:
                self.state = "play"
            return
        self.clock += dt
        while self.state == "play" and self.clock >= self.interval():
            self.clock -= self.interval()
            self._tick()

    def _tick(self):
        if self.turns:
            self.dir = self.turns.popleft()
        hx, hy = self.body[0]
        head = (hx + self.dir[0], hy + self.dir[1])
        solid = set(self.body)
        if not self.grow:
            solid.discard(self.body[-1])  # the tail moves out of the way this tick
        if not (1 <= head[0] < COLS - 1 and 1 <= head[1] < ROWS - 1) or head in solid:
            self.game_over()
            return
        self.body.appendleft(head)
        if self.grow:
            self.grow -= 1
        else:
            self.body.pop()
        if head == self.berry:
            self.eaten += 1
            pts = 10 * (1 + self.eaten // 5)
            self.add_score(pts)
            self.grow += 2
            self.popups.append([head, "+%d" % pts, 0.8])
            self.effects.append(("rumble", 0.2, 0.4, 90))
            self.berry = self._place_berry()
            if self.berry is None:  # filled the whole bed
                self.game_over()

    # -- drawing
    def draw_game(self, inp):
        s, ui = self.screen, self.ui
        s.fill(BG)
        field = pygame.Rect(0, HUD_TOP, COLS * CELL, ROWS * CELL)
        pygame.draw.rect(s, BORDER_FILL, field)
        inner = field.inflate(-2 * CELL, -2 * CELL)
        pygame.draw.rect(s, (10, 14, 22), inner)
        pygame.draw.rect(s, BORDER_EDGE, inner.inflate(6, 6), 3, border_radius=6)
        for y in range(1, ROWS - 1):
            for x in range(1, COLS - 1):
                pygame.draw.circle(s, SOIL_DOT, cell_px((x, y)), 2)

        if self.berry:
            c = cell_px(self.berry)
            pulse = 0.5 + 0.5 * math.sin(self.t * 6)
            ui.blit_glow(c, 26, (255, 90, 140), 140)
            pygame.draw.circle(s, (240, 70, 120), c, int(8 + 2 * pulse))
            pygame.draw.circle(s, (255, 190, 210), (c[0] - 3, c[1] - 3), 3)
            pygame.draw.line(s, (90, 200, 110), (c[0], c[1] - 9), (c[0] + 5, c[1] - 14), 3)

        n = len(self.body)
        dead = self.state == "over"
        for i, cell in reversed(list(enumerate(self.body))):
            k = i / max(1, n - 1)
            colour = (int(70 + 120 * (1 - k)), int(235 - 80 * k), int(140 + 60 * k))
            if dead:
                colour = tuple(v // 2 for v in colour)
            c = cell_px(cell)
            if i % 3 == 0 and not dead:
                ui.blit_glow(c, 22, (90, 255, 150), 45)
            pygame.draw.circle(s, colour, c, int(14 - 5 * k))
        hx, hy = cell_px(self.body[0])
        dx, dy = self.dir
        px, py = -dy, dx
        for side in (1, -1):
            ex, ey = hx + dx * 5 + px * 6 * side, hy + dy * 5 + py * 6 * side
            pygame.draw.circle(s, (255, 255, 240), (ex, ey), 4)
            pygame.draw.circle(s, (20, 30, 30), (ex + dx * 1.5, ey + dy * 1.5), 2)

        for cell, txt, ttl in self.popups:
            c = cell_px(cell)
            ui.text(ui.small, txt, (255, 200, 220), "center", (c[0], c[1] - 16 - int((0.8 - ttl) * 20)))

        ui.top_bar(self.score, self.high, "LENGTH %d" % n)
        ui.text(ui.small, "Speed %d" % (1 + self.eaten // 3), DIM, "midleft", (20, HUD_TOP + ROWS * CELL + 18))
        if self.state == "ready":
            ui.text(ui.medium, "GET READY", TEXT, "center", (WIDTH // 2, HUD_TOP + 7 * CELL))

    @staticmethod
    def draw_icon(surface, rect, t):
        cx, cy = rect.center
        pts = [(cx - 40 + i * 13, cy + int(12 * math.sin(t * 4 + i * 0.9))) for i in range(6)]
        for i, p in enumerate(pts):
            pygame.draw.circle(surface, (70 + 20 * i, 235 - 12 * i, 150), p, 6 + i)
        head = pts[-1]
        pygame.draw.circle(surface, (255, 255, 240), (head[0] + 4, head[1] - 4), 3)
        pygame.draw.circle(surface, (240, 70, 120), (cx + 44, cy - 26), 8)
        pygame.draw.line(surface, (90, 200, 110), (cx + 44, cy - 34), (cx + 49, cy - 39), 3)
