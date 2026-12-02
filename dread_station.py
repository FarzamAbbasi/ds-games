"""Dread Station - an original first-person shooter on a raycasting engine.

A research station has gone dark and something is crawling through the corridors. Fight through
two sectors, find the red keycard, open the sealed door and throw the exit switch.

Pad: left stick move/strafe, right stick turn, R2 (or Square) fire, Cross open/use,
L1/R1 switch weapon, Options pause.
Keys: WASD move/strafe, arrows turn, Ctrl/left mouse fire, E/Enter use, Q or 1-3 weapons.
"""

import math

import pygame

from common import BAD, DIM, GOLD, HEIGHT, OK, TEXT, WIDTH, BaseScene

# ------------------------------------------------------------------ view setup
VIEW_H = 600                   # pixels of 3D view on screen; the HUD sits below
SCALE = 3                      # the view is rendered small and scaled up for a chunky retro look
RW, RH = WIDTH // SCALE, VIEW_H // SCALE
PLANE = 0.66                   # camera plane length -> ~66 degree field of view
K = RW / 2 / PLANE             # projection constant (pixels per unit at distance 1)
TEX = 64
SHADES = 8

MOVE_SPEED, TURN_SPEED, PLAYER_R = 3.4, 2.7, 0.22
WALLS = "1234DLX"
DOORS = "DL"

LIGHT_PLAY = (200, 60, 0)
LIGHT_HURT = (255, 0, 0)

# ------------------------------------------------------------------ levels
#  1 metal  2 brick  3 tech  4 stone   D door   L locked door (red key)   X exit switch
#  P player (faces east)   z skitter  g warden  B brute
#  h medkit  a armour  c cells  s shells  S scattergun  k red keycard
LEVELS = [
    ("SECTOR 1 - INTAKE HALL", [
        "111111111111111111111111",
        "1P.....1..c....1.......1",
        "1......1.......1..z....1",
        "1..h...D...z...D.......1",
        "1......1.......1.....s.1",
        "1......1.......1.......1",
        "1111D111111D1111111D1111",
        "2......2...........3...3",
        "2..g...2...........3.a.3",
        "2......D.....z.....D...3",
        "2..c...2...........3...3",
        "2......2.....S.....3.k.3",
        "222222222222222L22233333",
        "4......4444444.........4",
        "4..z...D.......g.......4",
        "4......4...............4",
        "4..h...4.......g.......4",
        "4......4...........a...4",
        "4444444444X4444444444444",
    ]),
    ("SECTOR 2 - REACTOR CORE", [
        "333333333333333333333333",
        "3P......3.......3......3",
        "3.......3...g...3..c...3",
        "3...h...D.......D......3",
        "3.......3...z...3..g...3",
        "3.......3.......3....k.3",
        "333D33333333D33333333D33",
        "1......................1",
        "1..z...44......44..z...1",
        "1......44......44......1",
        "1..c..........B......s.1",
        "1......44......44......1",
        "1..h...44..g...44...h..1",
        "1......................1",
        "11111111111L111111111111",
        "2......................2",
        "2...g..............g...2",
        "2..........a...........2",
        "22222222222X222222222222",
    ]),
]

MOBS = {  # hp, speed, radius, sprite scale, melee?, damage, attack cooldown, score, projectile speed, shots
    "z": dict(name="skitter", hp=30, speed=2.6, radius=0.32, scale=0.55, melee=True, dmg=8, cool=0.9,
              score=100, pain=0.7),
    "g": dict(name="warden", hp=50, speed=1.7, radius=0.32, scale=0.85, melee=False, dmg=10, cool=1.8,
              score=150, pain=0.5, proj=7.5, shots=1),
    "B": dict(name="brute", hp=220, speed=1.3, radius=0.45, scale=1.15, melee=False, dmg=16, cool=2.2,
              score=600, pain=0.2, proj=6.5, shots=3),
}

WEAPONS = [  # name, ammo type, cooldown
    ("PULSE KNIFE", None, 0.45),
    ("BLASTER", "cells", 0.28),
    ("SCATTERGUN", "shells", 0.85),
]

PICKUP_SCALE = 0.4


# ------------------------------------------------------------------ generated art
def _clamp(v):
    return max(0, min(255, int(v)))


def _noise(surf, rng, amount, count=500):
    for _ in range(count):
        x, y = rng.randrange(TEX), rng.randrange(TEX)
        r, g, b, *_ = surf.get_at((x, y))
        d = rng.randint(-amount, amount)
        surf.set_at((x, y), (_clamp(r + d), _clamp(g + d), _clamp(b + d)))


def _door_base(rng):
    s = pygame.Surface((TEX, TEX))
    s.fill((104, 108, 116))
    for y in range(6, TEX, 8):
        pygame.draw.line(s, (80, 84, 92), (8, y), (TEX - 9, y), 2)
    for x0 in (0, TEX - 8):
        pygame.draw.rect(s, (30, 30, 30), (x0, 0, 8, TEX))
        for y in range(-8, TEX, 12):
            pygame.draw.polygon(s, (220, 180, 40), [(x0, y), (x0 + 8, y - 6), (x0 + 8, y), (x0, y + 6)])
    _noise(s, rng, 10, 300)
    return s


def make_textures(rng):
    tex = {}
    # metal panels
    s = pygame.Surface((TEX, TEX))
    s.fill((92, 96, 104))
    for p in (0, 32):
        pygame.draw.line(s, (60, 62, 70), (p, 0), (p, TEX), 2)
        pygame.draw.line(s, (60, 62, 70), (0, p), (TEX, p), 2)
        pygame.draw.line(s, (130, 134, 142), (p + 2, 0), (p + 2, TEX), 1)
    for x in (5, 27, 37, 59):
        for y in (5, 27, 37, 59):
            pygame.draw.circle(s, (150, 152, 160), (x, y), 2)
    _noise(s, rng, 14)
    tex["1"] = s
    # brick
    s = pygame.Surface((TEX, TEX))
    s.fill((46, 34, 30))
    for row in range(4):
        off = 0 if row % 2 else 16
        for col in range(-1, 3):
            c = (120 + rng.randint(-18, 18), 50 + rng.randint(-10, 10), 38 + rng.randint(-8, 8))
            pygame.draw.rect(s, c, (col * 32 + off + 1, row * 16 + 1, 30, 14))
    _noise(s, rng, 16)
    tex["2"] = s
    # tech wall with a screen
    s = pygame.Surface((TEX, TEX))
    s.fill((40, 46, 54))
    pygame.draw.rect(s, (26, 30, 36), (6, 6, 52, 52))
    pygame.draw.rect(s, (10, 40, 24), (12, 12, 40, 20))
    for y in range(15, 30, 4):
        pygame.draw.line(s, (60, 220, 120), (15, y), (15 + rng.randint(8, 34), y), 1)
    for i, c in enumerate([(220, 60, 50), (60, 220, 90), (240, 200, 60)]):
        pygame.draw.circle(s, c, (18 + i * 10, 44), 3)
    pygame.draw.rect(s, (70, 78, 90), (12, 50, 40, 4))
    _noise(s, rng, 8, 300)
    tex["3"] = s
    # stone blocks
    s = pygame.Surface((TEX, TEX))
    s.fill((50, 56, 70))
    for row in range(3):
        x = -rng.randint(0, 20)
        while x < TEX:
            w = rng.randint(18, 30)
            c = (72 + rng.randint(-10, 10), 80 + rng.randint(-10, 10), 100 + rng.randint(-10, 10))
            pygame.draw.rect(s, c, (x + 1, row * 21 + 1, w - 2, 19))
            x += w
    _noise(s, rng, 14)
    tex["4"] = s
    # doors
    tex["D"] = _door_base(rng)
    s = _door_base(rng)
    pygame.draw.rect(s, (170, 30, 30), (8, 24, 48, 14))
    pygame.draw.circle(s, (255, 70, 60), (32, 31), 4)
    tex["L"] = s
    # exit switch
    s = tex["3"].copy()
    pygame.draw.rect(s, (60, 64, 72), (14, 10, 36, 44))
    pygame.draw.rect(s, (20, 20, 24), (20, 16, 24, 26))
    pygame.draw.rect(s, (230, 40, 40), (26, 18, 12, 14))
    pygame.draw.rect(s, (150, 20, 20), (26, 30, 12, 10))
    font = pygame.font.Font(None, 16)
    s.blit(font.render("EXIT", True, (240, 220, 80)), (20, 44))
    tex["X"] = s
    return tex


def _sprite():
    return pygame.Surface((TEX, TEX), pygame.SRCALPHA)


def art_skitter(frame):
    s = _sprite()
    if frame.startswith("dead"):
        flat = frame == "dead1"
        pygame.draw.ellipse(s, (70, 30, 80), (8, 50 if flat else 40, 48, 12 if flat else 20))
        pygame.draw.ellipse(s, (110, 190, 60), (18, 56, 28, 7))
        return s
    leg = 4 if frame == "walk1" else -4
    for i in range(3):
        for side in (-1, 1):
            off = leg if (i % 2 == 0) == (side > 0) else -leg
            pygame.draw.line(s, (50, 20, 60), (32 + side * 10, 42 + i * 2),
                             (32 + side * (22 + i * 3) + off, 62 - i * 4), 3)
    pygame.draw.ellipse(s, (100, 45, 120), (12, 28, 40, 26))
    pygame.draw.ellipse(s, (150, 90, 170), (18, 31, 18, 8))
    for ex in (24, 40):
        pygame.draw.circle(s, (255, 220, 60), (ex, 42), 4)
        pygame.draw.circle(s, (40, 20, 10), (ex, 42), 1)
    if frame == "attack":
        pygame.draw.polygon(s, (230, 40, 50), [(24, 48), (40, 48), (32, 60)])
    return s


def art_warden(frame):
    s = _sprite()
    if frame.startswith("dead"):
        if frame == "dead0":
            pygame.draw.polygon(s, (110, 115, 125), [(14, 40), (44, 30), (50, 46), (20, 56)])
            pygame.draw.rect(s, (90, 95, 105), (44, 22, 12, 12))
        else:
            pygame.draw.ellipse(s, (95, 100, 110), (10, 50, 44, 12))
            pygame.draw.rect(s, (255, 60, 50), (38, 52, 8, 3))
        return s
    step = 2 if frame == "walk1" else -2
    pygame.draw.rect(s, (70, 74, 82), (22, 44 + step, 8, 20 - step))
    pygame.draw.rect(s, (70, 74, 82), (35, 44 - step, 8, 20 + step))
    pygame.draw.rect(s, (110, 115, 125), (18, 22, 28, 24), border_radius=3)
    pygame.draw.rect(s, (60, 64, 72), (18, 22, 28, 24), 2, border_radius=3)
    pygame.draw.rect(s, (130, 135, 145), (14, 20, 8, 8))
    pygame.draw.rect(s, (90, 95, 105), (25, 8, 14, 14), border_radius=2)
    pygame.draw.rect(s, (255, 60, 50), (27, 12, 10, 4))
    pygame.draw.rect(s, (80, 84, 92), (44, 26, 8, 8))
    pygame.draw.rect(s, (40, 42, 48), (46, 24, 14, 5))
    if frame == "attack":
        pygame.draw.circle(s, (255, 220, 80), (60, 26), 6)
        pygame.draw.circle(s, (255, 255, 230), (60, 26), 3)
    return s


def art_brute(frame):
    s = _sprite()
    if frame.startswith("dead"):
        pygame.draw.ellipse(s, (110, 50, 34), (6, 44 if frame == "dead0" else 50, 52, 18))
        pygame.draw.circle(s, (120, 70, 30), (32, 54), 5)
        return s
    step = 3 if frame == "walk1" else -3
    pygame.draw.rect(s, (100, 44, 30), (14, 46 + step, 13, 18 - step))
    pygame.draw.rect(s, (100, 44, 30), (37, 46 - step, 13, 18 + step))
    pygame.draw.ellipse(s, (100, 46, 32), (0, 22, 14, 26))
    pygame.draw.ellipse(s, (100, 46, 32), (50, 22, 14, 26))
    pygame.draw.ellipse(s, (140, 64, 44), (8, 14, 48, 40))
    pygame.draw.ellipse(s, (165, 95, 62), (16, 30, 32, 18))
    for side in (-1, 1):
        pygame.draw.polygon(s, (230, 220, 190), [(32 + side * 8, 12), (32 + side * 18, 0), (32 + side * 13, 14)])
    pygame.draw.ellipse(s, (120, 50, 36), (22, 6, 20, 16))
    for ex in (28, 36):
        pygame.draw.circle(s, (255, 210, 60), (ex, 13), 2)
    core = 9 if frame == "attack" else 6
    pygame.draw.circle(s, (255, 150, 40), (32, 36), core)
    pygame.draw.circle(s, (255, 240, 180), (32, 36), core // 2)
    return s


def art_pickup(kind):
    s = _sprite()
    if kind == "h":
        pygame.draw.rect(s, (235, 235, 230), (10, 22, 44, 34), border_radius=4)
        pygame.draw.rect(s, (220, 40, 40), (28, 26, 8, 26))
        pygame.draw.rect(s, (220, 40, 40), (19, 35, 26, 8))
    elif kind == "a":
        pygame.draw.polygon(s, (60, 170, 90), [(14, 18), (26, 14), (32, 20), (38, 14), (50, 18), (48, 58), (16, 58)])
        pygame.draw.line(s, (30, 100, 50), (32, 22), (32, 56), 3)
    elif kind == "c":
        for i in range(2):
            pygame.draw.rect(s, (50, 120, 220), (12 + i * 22, 22, 18, 36), border_radius=3)
            pygame.draw.rect(s, (160, 220, 255), (16 + i * 22, 18, 10, 6))
    elif kind == "s":
        pygame.draw.rect(s, (160, 40, 40), (8, 30, 48, 28), border_radius=3)
        for i in range(5):
            pygame.draw.rect(s, (220, 180, 60), (12 + i * 9, 22, 6, 10))
    elif kind == "S":
        pygame.draw.rect(s, (90, 60, 40), (4, 38, 20, 12), border_radius=3)
        pygame.draw.rect(s, (70, 74, 80), (20, 34, 40, 8))
        pygame.draw.rect(s, (70, 74, 80), (20, 43, 40, 6))
    elif kind == "k":
        pygame.draw.rect(s, (220, 40, 40), (16, 22, 32, 36), border_radius=4)
        pygame.draw.rect(s, (255, 255, 255), (16, 30, 32, 5))
        pygame.draw.circle(s, (255, 230, 120), (32, 48), 5)
    return s


def art_orb(colour):
    s = _sprite()
    for r in range(30, 0, -1):
        a = int(255 * (1 - r / 30) ** 1.3)
        pygame.draw.circle(s, (*colour, a), (32, 32), r)
    pygame.draw.circle(s, (255, 255, 230), (32, 32), 8)
    return s


def art_puff():
    s = _sprite()
    for i in range(8):
        a = i * math.tau / 8
        pygame.draw.line(s, (255, 230, 150), (32, 32), (32 + math.cos(a) * 24, 32 + math.sin(a) * 24), 4)
    pygame.draw.circle(s, (255, 255, 220), (32, 32), 9)
    return s


def _shaded(surf, f):
    s = surf.copy()
    v = _clamp(255 * f)
    s.fill((v, v, v, 255), special_flags=pygame.BLEND_RGBA_MULT)
    return s


class Assets:
    """Everything drawn procedurally once, plus pre-shaded variants so rendering only blits."""

    def __init__(self):
        import random
        rng = random.Random(1234)
        self.textures = make_textures(rng)
        self.columns = {}
        for key, tex in self.textures.items():
            per_side = []
            for side in (0, 1):
                levels = []
                for lvl in range(SHADES):
                    f = (1.0 - lvl * 0.11) * (0.78 if side else 1.0)
                    shaded = _shaded(tex, f)
                    levels.append([shaded.subsurface((x, 0, 1, TEX)) for x in range(TEX)])
                per_side.append(levels)
            self.columns[key] = per_side
        raw = {}
        for code, fn in (("z", art_skitter), ("g", art_warden), ("B", art_brute)):
            for frame in ("walk0", "walk1", "attack", "dead0", "dead1"):
                raw[(code, frame)] = fn(frame)
            pain = fn("walk0")
            pain.fill((110, 110, 110, 0), special_flags=pygame.BLEND_RGBA_ADD)
            raw[(code, "pain")] = pain
        for kind in "hacsSk":
            raw[("item", kind)] = art_pickup(kind)
        raw[("orb", "g")] = art_orb((255, 70, 60))
        raw[("orb", "B")] = art_orb((255, 160, 40))
        raw[("puff", "")] = art_puff()
        self.sprites = {k: [_shaded(v, f) for f in (1.0, 0.8, 0.62, 0.45)] for k, v in raw.items()}
        self.background = pygame.Surface((RW, RH))
        for y in range(RH):
            if y < RH // 2:
                k = y / (RH / 2)
                c = (int(58 - 30 * k), int(60 - 30 * k), int(70 - 34 * k))
            else:
                k = (y - RH / 2) / (RH / 2)
                c = (int(16 + 56 * k), int(15 + 46 * k), int(14 + 36 * k))
            pygame.draw.line(self.background, c, (0, y), (RW, y))


_ASSETS = None


def assets():
    global _ASSETS
    if _ASSETS is None:
        _ASSETS = Assets()
    return _ASSETS


# ------------------------------------------------------------------ world
class Level:
    def __init__(self, rows):
        self.rows = [list(r) for r in rows]
        self.h, self.w = len(rows), len(rows[0])
        self.doors = {}
        self.mobs, self.items = [], []
        self.start = (1.5, 1.5)
        for y, row in enumerate(self.rows):
            for x, ch in enumerate(row):
                if ch in DOORS:
                    self.doors[(x, y)] = [0.0, False]  # open amount, opening?
                    continue
                if ch in WALLS:
                    continue
                if ch == "P":
                    self.start = (x + 0.5, y + 0.5)
                elif ch in MOBS:
                    self.mobs.append(Mob(ch, x + 0.5, y + 0.5))
                elif ch in "hacsSk":
                    self.items.append([x + 0.5, y + 0.5, ch])
                self.rows[y][x] = "."

    def cell(self, x, y):
        if 0 <= y < self.h and 0 <= x < self.w:
            return self.rows[y][x]
        return "1"

    def solid(self, x, y):
        ch = self.cell(x, y)
        if ch in DOORS:
            return self.doors[(x, y)][0] < 0.95
        return ch in WALLS

    def blocked(self, x, y, r):
        return (self.solid(int(x - r), int(y - r)) or self.solid(int(x + r), int(y - r))
                or self.solid(int(x - r), int(y + r)) or self.solid(int(x + r), int(y + r)))

    def slide(self, x, y, dx, dy, r):
        if not self.blocked(x + dx, y, r):
            x += dx
        if not self.blocked(x, y + dy, r):
            y += dy
        return x, y

    def los(self, ax, ay, bx, by):
        dist = math.hypot(bx - ax, by - ay)
        steps = int(dist / 0.2) + 1
        for i in range(1, steps):
            t = i / steps
            if self.solid(int(ax + (bx - ax) * t), int(ay + (by - ay) * t)):
                return False
        return True

    def cast(self, px, py, rdx, rdy):
        """DDA raycast. Returns (perpendicular distance, wall char, texture u 0..1, side)."""
        mx, my = int(px), int(py)
        ddx = abs(1 / rdx) if rdx else 1e30
        ddy = abs(1 / rdy) if rdy else 1e30
        if rdx < 0:
            sx, sdx = -1, (px - mx) * ddx
        else:
            sx, sdx = 1, (mx + 1 - px) * ddx
        if rdy < 0:
            sy, sdy = -1, (py - my) * ddy
        else:
            sy, sdy = 1, (my + 1 - py) * ddy
        for _ in range(96):
            if sdx < sdy:
                sdx += ddx
                mx += sx
                side = 0
            else:
                sdy += ddy
                my += sy
                side = 1
            ch = self.cell(mx, my)
            if ch == ".":
                continue
            if ch in DOORS:  # doors sit in the middle of their cell and slide sideways
                opened = self.doors[(mx, my)][0]
                if side == 0:
                    perp = (mx + 0.5 - px) / rdx
                    hit = py + perp * rdy
                    if int(math.floor(hit)) != my:
                        continue
                    u = hit - my
                else:
                    perp = (my + 0.5 - py) / rdy
                    hit = px + perp * rdx
                    if int(math.floor(hit)) != mx:
                        continue
                    u = hit - mx
                if u < opened:
                    continue
                return perp, ch, u - opened, side
            perp = (sdx - ddx) if side == 0 else (sdy - ddy)
            u = (py + perp * rdy) if side == 0 else (px + perp * rdx)
            u -= math.floor(u)
            if (side == 0 and rdx > 0) or (side == 1 and rdy < 0):
                u = 1 - u
            return perp, ch, u, side
        return 1e9, None, 0.0, 0


class Mob:
    def __init__(self, code, x, y):
        self.code = code
        self.spec = MOBS[code]
        self.x, self.y = x, y
        self.hp = self.spec["hp"]
        self.state = "idle"     # idle, chase, attack, pain, dead
        self.t = 0.0
        self.anim = 0.0
        self.cool = 0.5
        self.look = 0.0
        self.sees = False
        self.fired = False
        self.target = (x, y)

    @property
    def alive(self):
        return self.state != "dead"


# ------------------------------------------------------------------ the game
class Scene(BaseScene):
    ID = "dread-station"
    TITLE = "Dread Station"
    BLURB = "First-person shooter. Find the keycard, reach the exit."
    ACCENT = (230, 90, 60)

    def new_game(self):
        self.score = 0
        self.level_no = 0
        self.health, self.armor = 100, 0
        self.ammo = {"cells": 40, "shells": 0}
        self.owned = [True, True, False]
        self.weapon = 1
        self._load_level()

    def _load_level(self):
        name, rows = LEVELS[self.level_no]
        self.level = Level(rows)
        self.px, self.py = self.level.start
        self.angle = 0.0
        self.key = False
        self.projectiles, self.puffs = [], []
        self.cool = 0.0
        self.flash = self.hurt = self.pickup_flash = 0.0
        self.bob = 0.0
        self.moving = 0.0
        self.level_time = 0.0
        self.kills = 0
        self.total = len(self.level.mobs)
        self.message = [name, 3.0]
        self.state = "play"
        self.effects.append(("light", LIGHT_PLAY))

    # -- helpers
    def say(self, text, ttl=2.0):
        self.message = [text, ttl]

    def _hurt(self, dmg):
        if self.state != "play":
            return
        absorbed = min(self.armor, int(dmg / 3))
        self.armor -= absorbed
        self.health -= dmg - absorbed
        self.hurt = min(1.0, self.hurt + dmg / 25)
        self.effects.append(("rumble", min(1.0, dmg / 20), min(1.0, dmg / 15), 160))
        if self.health <= 0:
            self.health = 0
            self.state, self.timer = "dead", 2.0
            self.effects += [("rumble", 1.0, 1.0, 700), ("light", LIGHT_HURT)]

    def _alert(self, radius):
        for m in self.level.mobs:
            if m.state == "idle" and math.hypot(m.x - self.px, m.y - self.py) < radius:
                m.state = "chase"
                m.target = (self.px, self.py)

    # -- per-frame
    def step(self, dt, act, inp):
        self.flash = max(0.0, self.flash - dt)
        self.hurt = max(0.0, self.hurt - dt * 1.5)
        self.pickup_flash = max(0.0, self.pickup_flash - dt * 2)
        if self.message:
            self.message[1] -= dt
            if self.message[1] <= 0:
                self.message = None
        if self.state in ("intermission", "won"):
            self.timer -= dt
            if self.timer <= 0:
                if act.confirm:
                    if self.state == "won":
                        self.new_game()
                    else:
                        self.level_no += 1
                        self._load_level()
                elif act.back and self.state == "won":
                    self.finish()
            return
        if self.state == "dead":
            self.timer -= dt
            self._update_world(dt)
            if self.timer <= 0:
                self.game_over()
            return
        self.level_time += dt
        self._update_player(dt, act, inp)
        self._update_world(dt)

    def _update_player(self, dt, act, inp):
        lx, ly, rx, _ = inp.sticks()
        try:
            keys = pygame.key.get_pressed()
            fwd_k = (keys[pygame.K_w] or keys[pygame.K_UP]) - (keys[pygame.K_s] or keys[pygame.K_DOWN])
            strafe_k = keys[pygame.K_d] - keys[pygame.K_a]
            turn_k = keys[pygame.K_RIGHT] - keys[pygame.K_LEFT]
        except pygame.error:
            fwd_k = strafe_k = turn_k = 0
        fwd = max(-1.0, min(1.0, -ly + fwd_k))
        strafe = max(-1.0, min(1.0, lx + strafe_k))
        turn = max(-1.0, min(1.0, rx + turn_k))
        self.angle = (self.angle + turn * TURN_SPEED * dt) % math.tau
        dx, dy = math.cos(self.angle), math.sin(self.angle)
        mag = math.hypot(fwd, strafe)
        if mag > 1:
            fwd, strafe = fwd / mag, strafe / mag
        mx = (dx * fwd - dy * strafe) * MOVE_SPEED * dt
        my = (dy * fwd + dx * strafe) * MOVE_SPEED * dt
        self.px, self.py = self.level.slide(self.px, self.py, mx, my, PLAYER_R)
        self.moving = min(1.0, mag)
        self.bob += dt * 7 * self.moving

        # weapon switching
        if act.select is not None and act.select < len(WEAPONS) and self.owned[act.select]:
            self.weapon = act.select
        if act.l1 or act.r1:
            step = -1 if act.l1 else 1
            w = self.weapon
            for _ in range(len(WEAPONS)):
                w = (w + step) % len(WEAPONS)
                if self.owned[w]:
                    break
            self.weapon = w

        self.cool -= dt
        if inp.shoot_held() and self.cool <= 0:
            self._fire()
        if act.confirm:
            self._use()

        # pickups
        for it in self.level.items:
            if math.hypot(it[0] - self.px, it[1] - self.py) < 0.55 and self._take(it[2]):
                it[2] = None
        self.level.items = [it for it in self.level.items if it[2]]

    def _take(self, kind):
        if kind == "h":
            if self.health >= 100:
                return False
            self.health = min(100, self.health + 25)
            self.say("Medkit")
        elif kind == "a":
            if self.armor >= 100:
                return False
            self.armor = min(100, self.armor + 50)
            self.say("Armour vest")
        elif kind == "c":
            if self.ammo["cells"] >= 200:
                return False
            self.ammo["cells"] = min(200, self.ammo["cells"] + 20)
            self.say("Energy cells")
        elif kind == "s":
            if self.ammo["shells"] >= 50:
                return False
            self.ammo["shells"] = min(50, self.ammo["shells"] + 8)
            self.say("Shells")
        elif kind == "S":
            self.owned[2] = True
            self.weapon = 2
            self.ammo["shells"] = min(50, self.ammo["shells"] + 8)
            self.say("SCATTERGUN!  (L1 / R1 to switch)", 3.0)
        elif kind == "k":
            self.key = True
            self.say("Red keycard")
        self.pickup_flash = 0.5
        self.add_score(10)
        self.effects.append(("rumble", 0.1, 0.25, 70))
        return True

    def _use(self):
        dx, dy = math.cos(self.angle), math.sin(self.angle)
        for i in range(1, 7):
            t = i * 0.25
            cx, cy = int(self.px + dx * t), int(self.py + dy * t)
            ch = self.level.cell(cx, cy)
            if ch == ".":
                continue
            if ch in DOORS:
                door = self.level.doors[(cx, cy)]
                if ch == "L" and not self.key:
                    self.say("Sealed. You need the red keycard.")
                elif not door[1]:
                    door[1] = True
                    self.effects.append(("rumble", 0.2, 0.0, 200))
            elif ch == "X":
                self._finish_level()
            return

    def _finish_level(self):
        self.effects.append(("rumble", 0.5, 0.5, 400))
        bonus = 1000 + (500 if self.kills == self.total else 0)
        self.add_score(bonus)
        self.state = "won" if self.level_no == len(LEVELS) - 1 else "intermission"
        self.timer = 1.0
        if self.state == "won":
            self.close()  # save the high score

    def _fire(self):
        name, ammo, cool = WEAPONS[self.weapon]
        if ammo and self.ammo[ammo] <= 0:
            for w in (2, 1, 0):
                if self.owned[w] and (WEAPONS[w][1] is None or self.ammo[WEAPONS[w][1]] > 0):
                    self.weapon = w
                    break
            self.say("Out of ammo")
            self.cool = 0.3
            return
        self.cool = cool
        self.flash = 0.08
        if ammo:
            self.ammo[ammo] -= 1
        if self.weapon == 0:
            for m in self.level.mobs:
                if not m.alive:
                    continue
                vx, vy = m.x - self.px, m.y - self.py
                d = math.hypot(vx, vy)
                diff = (math.atan2(vy, vx) - self.angle + math.pi) % math.tau - math.pi
                if d < 1.2 and abs(diff) < 0.5:
                    self._damage(m, self.rng.randint(20, 30))
                    self.effects.append(("rumble", 0.3, 0.2, 80))
                    break
            return
        if self.weapon == 1:
            self._hitscan(self.angle + self.rng.uniform(-0.02, 0.02), self.rng.randint(14, 18))
            self.effects.append(("rumble", 0.05, 0.2, 50))
            self._alert(10)
        else:
            for _ in range(7):
                self._hitscan(self.angle + self.rng.uniform(-0.09, 0.09), self.rng.randint(8, 11))
            self.effects.append(("rumble", 0.5, 0.4, 120))
            self._alert(14)

    def _hitscan(self, angle, dmg):
        dx, dy = math.cos(angle), math.sin(angle)
        wall = self.level.cast(self.px, self.py, dx, dy)[0]
        best = None
        for m in self.level.mobs:
            if not m.alive:
                continue
            vx, vy = m.x - self.px, m.y - self.py
            along = vx * dx + vy * dy
            if 0 < along < wall and abs(vx * dy - vy * dx) < m.spec["radius"]:
                if best is None or along < best[0]:
                    best = (along, m)
        if best:
            self._damage(best[1], dmg)
            dist = best[0] - 0.2
        else:
            dist = wall - 0.05
        self.puffs.append([self.px + dx * dist, self.py + dy * dist, 0.15])

    def _damage(self, m, dmg):
        m.hp -= dmg
        if m.state == "idle":
            m.state = "chase"
        m.target = (self.px, self.py)
        if m.hp <= 0:
            m.state, m.t = "dead", 0.0
            self.kills += 1
            self.add_score(m.spec["score"])
            if m.code == "g" and self.rng.random() < 0.6:
                self.level.items.append([m.x, m.y, "c"])
            elif m.code == "B":
                self.level.items.append([m.x, m.y, "a"])
        elif self.rng.random() < m.spec["pain"] and m.state != "attack":
            m.state, m.t = "pain", 0.0

    def _update_world(self, dt):
        for door in self.level.doors.values():
            if door[1] and door[0] < 1.0:
                door[0] = min(1.0, door[0] + dt * 1.6)
        for m in self.level.mobs:
            self._update_mob(m, dt)
        alive = []
        for p in self.projectiles:
            p[0] += p[2] * dt
            p[1] += p[3] * dt
            if self.level.solid(int(p[0]), int(p[1])):
                self.puffs.append([p[0] - p[2] * 0.02, p[1] - p[3] * 0.02, 0.15])
                continue
            if math.hypot(p[0] - self.px, p[1] - self.py) < 0.35:
                self._hurt(p[4])
                continue
            alive.append(p)
        self.projectiles = alive
        for pf in self.puffs:
            pf[2] -= dt
        self.puffs = [pf for pf in self.puffs if pf[2] > 0]

    def _update_mob(self, m, dt):
        m.t += dt
        m.anim += dt
        if not m.alive:
            return
        spec = m.spec
        m.cool -= dt
        m.look -= dt
        dist = math.hypot(self.px - m.x, self.py - m.y)
        if m.look <= 0:
            m.look = 0.25
            m.sees = dist < 16 and self.level.los(m.x, m.y, self.px, self.py)
        if self.state != "play":
            return
        if m.state == "idle":
            if m.sees and dist < 12:
                m.state = "chase"
            return
        if m.state == "pain":
            if m.t >= 0.25:
                m.state = "chase"
            return
        if m.state == "attack":
            if not m.fired and m.t >= 0.35:
                m.fired = True
                if spec["melee"]:
                    if dist < 1.3:
                        self._hurt(spec["dmg"])
                elif m.sees:
                    base = math.atan2(self.py - m.y, self.px - m.x)
                    n = spec["shots"]
                    for i in range(n):
                        a = base + (i - (n - 1) / 2) * 0.16
                        self.projectiles.append([m.x, m.y, math.cos(a) * spec["proj"], math.sin(a) * spec["proj"],
                                                 spec["dmg"], m.code])
            if m.t >= 0.6:
                m.state = "chase"
            return
        # chase
        if m.sees:
            m.target = (self.px, self.py)
        ready = m.cool <= 0
        if spec["melee"]:
            if ready and dist < 0.95:
                self._start_attack(m)
                return
        elif ready and m.sees and dist < 14 and self.rng.random() < dt * 2.5:
            self._start_attack(m)
            return
        keep = 0.7 if spec["melee"] else (2.5 if m.sees else 0.3)
        tx, ty = m.target
        d = math.hypot(tx - m.x, ty - m.y)
        if d > keep:
            step = spec["speed"] * dt / d
            m.x, m.y = self.level.slide(m.x, m.y, (tx - m.x) * step, (ty - m.y) * step, spec["radius"] * 0.8)

    def _start_attack(self, m):
        m.state, m.t, m.fired = "attack", 0.0, False
        m.cool = m.spec["cool"] * self.rng.uniform(0.8, 1.2)

    # -- drawing
    def draw_game(self, inp):
        a = assets()
        view = getattr(self, "_view", None)
        if view is None:
            view = self._view = pygame.Surface((RW, RH))
        self._render(view, a)
        self.screen.blit(pygame.transform.scale(view, (WIDTH, VIEW_H)), (0, 0))
        self._draw_weapon()
        self._draw_overlays()
        self._draw_hud()

    def _render(self, v, a):
        v.blit(a.background, (0, 0))
        px, py = self.px, self.py
        dx, dy = math.cos(self.angle), math.sin(self.angle)
        plx, ply = -dy * PLANE, dx * PLANE
        zbuf = [1e9] * RW
        cast = self.level.cast
        cols = a.columns
        scale = pygame.transform.scale
        for x in range(RW):
            cam = 2 * x / RW - 1
            perp, ch, u, side = cast(px, py, dx + plx * cam, dy + ply * cam)
            if ch is None:
                continue
            perp = max(perp, 1e-3)
            zbuf[x] = perp
            col = cols[ch][side][min(SHADES - 1, int(perp * 0.45))][min(TEX - 1, int(u * TEX))]
            line = int(K / perp)
            if line <= RH:
                v.blit(scale(col, (1, line)), (x, (RH - line) // 2))
            else:
                vis = TEX * RH / line
                y0 = int((TEX - vis) / 2)
                v.blit(scale(col.subsurface((0, y0, 1, max(1, int(vis)))), (1, RH)), (x, 0))

        sprites = []
        for m in self.level.mobs:
            if m.state == "dead":
                frame = "dead0" if m.t < 0.2 else "dead1"
            elif m.state == "pain":
                frame = "pain"
            elif m.state == "attack":
                frame = "attack"
            elif m.state == "chase":
                frame = "walk%d" % (int(m.anim * 5) % 2)
            else:
                frame = "walk0"
            sprites.append((m.x, m.y, (m.code, frame), m.spec["scale"], False))
        for x, y, kind in self.level.items:
            sprites.append((x, y, ("item", kind), PICKUP_SCALE, False))
        for p in self.projectiles:
            sprites.append((p[0], p[1], ("orb", p[5]), 0.3, True))
        for pf in self.puffs:
            sprites.append((pf[0], pf[1], ("puff", ""), 0.22, True))

        inv = 1.0 / (plx * dy - dx * ply)
        order = sorted(sprites, key=lambda s: -((s[0] - px) ** 2 + (s[1] - py) ** 2))
        for sx, sy, key, size_k, floating in order:
            rx, ry = sx - px, sy - py
            tx = inv * (dy * rx - dx * ry)
            ty = inv * (-ply * rx + plx * ry)
            if ty <= 0.15:
                continue
            full = K / ty
            size = int(full * size_k)
            if size < 2:
                continue
            size = min(size, RH * 3)
            cx = int(RW / 2 * (1 + tx / ty))
            left = cx - size // 2
            if left >= RW or left + size <= 0:
                continue
            top = int(RH / 2 - size / 2) if floating else int(RH / 2 + full / 2 - size)
            img = scale(a.sprites[key][min(3, int(ty * 0.3))], (size, size))
            run = None
            for x in range(max(0, left), min(RW, left + size)):
                if ty < zbuf[x]:
                    if run is None:
                        run = x
                elif run is not None:
                    v.blit(img, (run, top), (run - left, 0, x - run, size))
                    run = None
            if run is not None:
                end = min(RW, left + size)
                v.blit(img, (run, top), (run - left, 0, end - run, size))

    def _draw_weapon(self):
        s = self.screen
        bx = WIDTH // 2 + int(math.sin(self.bob) * 14 * self.moving)
        by = VIEW_H + int(abs(math.cos(self.bob)) * 12 * self.moving)
        kick = int(self.flash * 220)
        if self.state == "dead":
            by += int((2.0 - self.timer) * 120)
        if self.weapon == 0:
            jab = -40 if self.flash else 0
            pygame.draw.polygon(s, (60, 64, 72), [(bx + 60, by), (bx + 100, by), (bx + 90, by - 90 + jab), (bx + 70, by - 90 + jab)])
            pygame.draw.polygon(s, (120, 220, 255), [(bx + 72, by - 90 + jab), (bx + 88, by - 90 + jab), (bx + 80, by - 190 + jab)])
            pygame.draw.line(s, (220, 250, 255), (bx + 80, by - 100 + jab), (bx + 80, by - 180 + jab), 2)
            return
        if self.flash:
            glow = pygame.Surface((160, 160), pygame.SRCALPHA)
            colour = (120, 200, 255) if self.weapon == 1 else (255, 210, 120)
            for r in range(80, 0, -4):
                pygame.draw.circle(glow, (*colour, int(200 * (1 - r / 80))), (80, 80), r)
            s.blit(glow, (bx - 80, by - 300 + kick))
        if self.weapon == 1:
            pygame.draw.polygon(s, (70, 76, 86), [(bx - 40, by), (bx + 40, by), (bx + 26, by - 150 + kick), (bx - 26, by - 150 + kick)])
            pygame.draw.rect(s, (40, 44, 52), (bx - 14, by - 225 + kick, 28, 80))
            pygame.draw.rect(s, (90, 200, 255), (bx - 6, by - 220 + kick, 12, 60))
            pygame.draw.rect(s, (110, 116, 128), (bx - 30, by - 120 + kick, 60, 14))
        else:
            pygame.draw.polygon(s, (100, 70, 46), [(bx - 60, by), (bx + 60, by), (bx + 34, by - 110 + kick), (bx - 34, by - 110 + kick)])
            for ox in (-14, 14):
                pygame.draw.rect(s, (60, 64, 70), (bx + ox - 11, by - 250 + kick, 22, 150))
                pygame.draw.circle(s, (20, 20, 22), (bx + ox, by - 250 + kick), 8)
            pygame.draw.rect(s, (130, 134, 140), (bx - 28, by - 150 + kick, 56, 16))

    def _draw_overlays(self):
        s, ui = self.screen, self.ui
        cx, cy = WIDTH // 2, VIEW_H // 2
        pygame.draw.line(s, (230, 230, 230), (cx - 8, cy), (cx - 3, cy), 2)
        pygame.draw.line(s, (230, 230, 230), (cx + 3, cy), (cx + 8, cy), 2)
        pygame.draw.line(s, (230, 230, 230), (cx, cy - 8), (cx, cy - 3), 2)
        pygame.draw.line(s, (230, 230, 230), (cx, cy + 3), (cx, cy + 8), 2)
        tint = None
        if self.state == "dead":
            tint = (150, 0, 0, int(min(200, (2.0 - self.timer) * 140)))
        elif self.hurt > 0:
            tint = (200, 0, 0, int(120 * self.hurt))
        elif self.pickup_flash > 0:
            tint = (255, 220, 120, int(70 * self.pickup_flash))
        if tint:
            over = pygame.Surface((WIDTH, VIEW_H), pygame.SRCALPHA)
            over.fill(tint)
            s.blit(over, (0, 0))
        if self.message:
            ui.text(ui.medium, self.message[0], TEXT, "topleft", (16, 14))
        if self.state == "dead":
            ui.text(ui.large, "YOU DIED", BAD, "center", (cx, cy - 60))
        if self.state in ("intermission", "won"):
            top = ui.panel(250, edge=self.ACCENT)
            title = "STATION SECURED" if self.state == "won" else "SECTOR CLEAR"
            ui.text(ui.large, title, GOLD, "center", (cx, top + 50))
            mins, secs = divmod(int(self.level_time), 60)
            ui.text(ui.medium, "Kills  %d / %d" % (self.kills, self.total), TEXT, "center", (cx, top + 110))
            ui.text(ui.medium, "Time  %d:%02d      Score  %d" % (mins, secs, self.score), TEXT, "center", (cx, top + 150))
            if self.timer <= 0:
                hint = ("CROSS: play again     CIRCLE: back to menu" if self.state == "won"
                        else "CROSS: next sector")
                ui.text(ui.small, hint, DIM, "center", (cx, top + 210))

    def _draw_hud(self):
        s, ui = self.screen, self.ui
        top = VIEW_H
        pygame.draw.rect(s, (24, 26, 30), (0, top, WIDTH, HEIGHT - top))
        pygame.draw.line(s, (90, 95, 105), (0, top), (WIDTH, top), 3)

        def block(x, label, value, colour):
            ui.text(ui.small, label, DIM, "topleft", (x, top + 14))
            ui.text(ui.large, str(value), colour, "topleft", (x - 2, top + 34))

        block(20, "HEALTH", self.health, BAD if self.health <= 30 else TEXT)
        block(160, "ARMOUR", self.armor, OK if self.armor else DIM)
        name, ammo, _ = WEAPONS[self.weapon]
        block(300, name, self.ammo[ammo] if ammo else "--", GOLD)
        ui.text(ui.small, "WEAPONS", DIM, "topleft", (480, top + 14))
        for i, owned in enumerate(self.owned):
            colour = GOLD if i == self.weapon else (TEXT if owned else (60, 64, 70))
            ui.text(ui.medium, str(i + 1), colour, "topleft", (480 + i * 26, top + 36))
        if self.key:
            pygame.draw.rect(s, (220, 40, 40), (570, top + 36, 20, 26), border_radius=3)
            pygame.draw.rect(s, (255, 255, 255), (570, top + 42, 20, 4))
        ui.text(ui.small, "KILLS %d/%d" % (self.kills, self.total), DIM, "topleft", (480, top + 76))
        ui.text(ui.small, "SCORE %d   HIGH %d" % (self.score, self.high), DIM, "topleft", (20, top + 108))

    @staticmethod
    def draw_icon(surface, rect, t):
        w, h = rect.size
        pygame.draw.rect(surface, (28, 28, 36), (rect.left, rect.top, w, h // 2))
        pygame.draw.rect(surface, (52, 44, 36), (rect.left, rect.centery, w, h // 2))
        for i, (x0, x1) in enumerate(((0, 30), (90, 120))):
            shade = 110 - i * 10
            pygame.draw.polygon(surface, (shade, shade + 4, shade + 12),
                                [(rect.left + x0, rect.top + (10 if i == 0 else 30)),
                                 (rect.left + x1, rect.top + (30 if i == 0 else 10)),
                                 (rect.left + x1, rect.bottom - (30 if i == 0 else 10)),
                                 (rect.left + x0, rect.bottom - (10 if i == 0 else 30))])
        pygame.draw.rect(surface, (80, 84, 92), (rect.left + 30, rect.top + 30, 60, 60))
        bob = int(3 * math.sin(t * 6))
        mx, my = rect.centerx, rect.centery + 10 + bob
        pygame.draw.ellipse(surface, (100, 45, 120), (mx - 16, my - 8, 32, 18))
        for ex in (-6, 6):
            pygame.draw.circle(surface, (255, 220, 60), (mx + ex, my), 3)
        pygame.draw.polygon(surface, (70, 76, 86), [(rect.centerx - 14, rect.bottom), (rect.centerx + 14, rect.bottom),
                                                    (rect.centerx + 8, rect.bottom - 30), (rect.centerx - 8, rect.bottom - 30)])
        if int(t * 3) % 2:
            pygame.draw.circle(surface, (120, 200, 255), (rect.centerx, rect.bottom - 34), 6)
