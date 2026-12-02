"""Ashen Citadel - an original 2D acrobatic sword platformer.

Climb a ruined fortress at dusk. Wall-run, wall-jump, grab ledges and roll past blades; cut
down shield-bearing sentinels and wraiths; and when a jump goes wrong, hold L1 to rewind time.
Two areas, with the Iron Keeper waiting at the top.

Pad: left stick / d-pad move, Cross jump (hold for height), Square attack (3-hit combo),
Circle roll, hold L1 rewind time, up/down on a ledge to climb/drop, Options pause.
Keys: arrows/WASD, Space jump, X attack, Shift roll, hold R rewind.
"""

import math
import random
from collections import deque

import pygame

from common import BAD, DIM, GOLD, HUD_TOP, OK, TEXT, WIDTH, BaseScene

T = 32
ROWS = 22
VIEW_TOP = HUD_TOP
GRAV, RUN, JUMP = 1900.0, 240.0, 640.0
WALLJUMP_X, WALLJUMP_Y, WALLRUN_V = 340.0, 580.0, 430.0
ROLL_SPEED, MAX_FALL = 400.0, 900.0
REWIND_SECONDS, REWIND_DRAIN = 5.0, 24.0
SOLID = "#=C"

LIGHT_PLAY = (255, 120, 30)
LIGHT_REWIND = (40, 90, 255)
LIGHT_HURT = (255, 0, 0)


# ------------------------------------------------------------------ levels
# Levels are built from 20-wide chunks (the boss arena is 30). Unlisted rows are open air.
#  #  stone   =  ledge slab   C  crumbling floor   ^  spikes   G  arena gate (shuts during the fight)
#  P  start   F  brazier (checkpoint)   E  exit    h  health   *  time shard
#  S  sentinel   W  wraith   K  the Iron Keeper   O  sliding saw   V  rising saw
FLOOR = "#" * 20


def ground(rows, width=20, top=19):
    out = {r: "#" * width for r in range(top, ROWS)}
    out.update(rows)
    return out


LEVEL_1 = ("THE OUTER WALL", [
    ground({18: "..P................."}),
    ground({16: ".........h..........", 19: "######^^^^##########"}),
    ground({14: "...............S....", **{r: "..........##########" for r in range(15, 19)}}),
    {12: ".....*..............", 15: "###..CCC....CCC..###",
     **{r: "###..............###" for r in range(16, ROWS)}},
    ground({9: "...............W....", 14: ".F........O.......h."}, top=15),
    ground({3: ".........##.........", 4: ".........##......E..",
            **{r: ".........##...######" for r in range(5, 13)},
            13: "..............######", 14: "..............######"}, top=15),
], [
    (2, 14, "CROSS jump    SQUARE attack    CIRCLE roll"),
    (11, 14, "Hold L1 to rewind time - even after a fall"),
    (41, 12, "Run at the wall: hold toward it to wall-run or grab the ledge"),
    (61, 11, "Crumbling floor - keep moving"),
    (101, 12, "Jump from wall to wall to climb"),
])

LEVEL_2 = ("THE INNER SANCTUM", [
    ground({14: "..P...F.....S....S.."}, top=15),
    ground({10: ".......*............", 9: "..........V.........", 13: "......===..===......",
            15: "####^^^^^^^^^^^^####"}, top=15),
    {7: ".............W......", 8: "......W.............", 15: "###.CC..CC..CC.CC###",
     **{r: "###..............###" for r in range(16, ROWS)}},
    ground({14: "...F....h..........."}, top=15),
    ground({**{r: "G" + "." * 27 + "##" for r in range(0, 14)},
            14: "G.....................K.....##"}, width=30, top=15),
], [])

LEVELS = [LEVEL_1, LEVEL_2]


def build_rows(chunks):
    rows = []
    for r in range(ROWS):
        line = ""
        for ch in chunks:
            width = max(len(s) for s in ch.values())
            line += ch.get(r, "." * width)
        rows.append(line)
    return rows


# ------------------------------------------------------------------ actors
class Body:
    def __init__(self, x, y, w, h):
        self.x, self.y, self.w, self.h = float(x), float(y), w, h
        self.vx = self.vy = 0.0
        self.on_ground = False
        self.wall = 0

    @property
    def rect(self):
        return pygame.Rect(int(self.x), int(self.y), self.w, self.h)

    @property
    def cx(self):
        return self.x + self.w / 2


class Player(Body):
    FIELDS = ("x", "y", "vx", "vy", "on_ground", "wall", "facing", "state", "t", "hp", "invuln",
              "wallrun_ok", "wall_dir", "combo", "combo_window", "queued", "air_attacked",
              "roll_cd", "coyote", "control_lock", "regrab", "hang_side", "ledge")

    def __init__(self, x, y):
        super().__init__(x, y, 20, 44)
        self.facing = 1
        self.state = "normal"   # normal, attack, roll, wallrun, hang, climb, hurt, dead
        self.t = 0.0
        self.hp = 100
        self.invuln = 0.0
        self.wallrun_ok = True
        self.wall_dir = 0
        self.combo = 0
        self.combo_window = 0.0
        self.queued = False
        self.air_attacked = False
        self.roll_cd = 0.0
        self.coyote = 0.0
        self.jump_buf = 0.0
        self.control_lock = 0.0
        self.regrab = 0.0
        self.hang_side = 0
        self.ledge = (0.0, 0.0)
        self.hit_set = set()

    def snap(self):
        return tuple(getattr(self, f) for f in self.FIELDS)

    def load(self, data):
        for f, v in zip(self.FIELDS, data):
            setattr(self, f, v)


class Enemy(Body):
    FIELDS = ("x", "y", "vx", "vy", "on_ground", "wall", "facing", "state", "t", "hp", "alive",
              "cool", "hit_done", "flash")
    SIZES = {"sentinel": (26, 46), "wraith": (28, 28), "boss": (60, 84)}

    def __init__(self, kind, x, y, hp):
        w, h = self.SIZES[kind]
        super().__init__(x + (T - w) / 2, y + T - h, w, h)
        self.kind = kind
        self.hp = self.max_hp = hp
        self.facing = -1
        self.state = {"sentinel": "patrol", "wraith": "hover", "boss": "dormant"}[kind]
        self.t = 0.0
        self.alive = True
        self.cool = 0.0
        self.hit_done = False
        self.flash = 0.0
        self.home = (self.x, self.y)
        self.phase = random.random() * math.tau
        self.scored = False

    def snap(self):
        return tuple(getattr(self, f) for f in self.FIELDS)

    def load(self, data):
        for f, v in zip(self.FIELDS, data):
            setattr(self, f, v)


# ------------------------------------------------------------------ the game
class Scene(BaseScene):
    ID = "ashen-citadel"
    TITLE = "Ashen Citadel"
    BLURB = "Acrobatic sword platformer. Wall-run, fight, rewind time."
    ACCENT = (255, 150, 70)

    def new_game(self):
        self.score = 0
        self.level_no = 0
        self.deaths = 0
        self.meter = 100.0
        self._load_level()

    # -- setup
    def _load_level(self):
        name, chunks, signs = LEVELS[self.level_no]
        self.level_name = name
        self.signs = signs
        rows = build_rows(chunks)
        self.cols = len(rows[0])
        self.grid = [list(r) for r in rows]
        self.enemies, self.saws, self.items, self.braziers = [], [], [], []
        self.exit = None
        self.boss = None
        self.arena_x = None
        start = (2 * T, 17 * T)
        hp = {"sentinel": 3 + self.level_no, "wraith": 2, "boss": 24}
        for r, row in enumerate(self.grid):
            for c, ch in enumerate(row):
                x, y = c * T, r * T
                if ch == "P":
                    start = (x + 6, y + T - 44)
                elif ch == "S":
                    self.enemies.append(Enemy("sentinel", x, y, hp["sentinel"]))
                elif ch == "W":
                    self.enemies.append(Enemy("wraith", x, y, hp["wraith"]))
                elif ch == "K":
                    self.boss = Enemy("boss", x, y, hp["boss"])
                    self.enemies.append(self.boss)
                elif ch in "OV":
                    self.saws.append((ch, x + T / 2, y + T / 2, random.random() * math.tau))
                elif ch in "h*":
                    self.items.append([x + T / 2, y + T / 2, ch])
                elif ch == "F":
                    self.braziers.append([x, y, False])
                elif ch == "E":
                    self.exit = pygame.Rect(x, y - T, T, 2 * T)
                elif ch == "G" and self.arena_x is None:
                    self.arena_x = x
                if ch in "PSWKOVh*FE":
                    row[c] = "."
        self.start = start
        self.checkpoint = start
        self.p = Player(*start)
        self.crumble = {}
        self.gate_locked = False
        self.fight = False
        self.shockwaves = []
        self.sparks = []
        self.clock = 0.0
        self.snaps = deque(maxlen=int(REWIND_SECONDS * 60))
        self.rewinding = False
        self.cam = max(0.0, start[0] - WIDTH / 3)
        self.shake = 0.0
        self.banner = [name, 3.0]
        self.state = "play"
        self.effects.append(("light", LIGHT_PLAY))
        self._backdrop = None

    # -- tiles and collision
    def cell(self, c, r):
        if 0 <= r < ROWS and 0 <= c < self.cols:
            return self.grid[r][c]
        return "#" if (c < 0 or c >= self.cols) else "."

    def solid(self, c, r):
        ch = self.cell(c, r)
        if ch == "C":
            return self.crumble.get((c, r), 0.0) < 0.5
        if ch == "G":
            return self.gate_locked
        return ch in SOLID

    def _move_axis(self, b, dx, dy):
        if dx:
            b.x += dx
            r0, r1 = int(b.y // T), int((b.y + b.h - 1e-6) // T)
            if dx > 0:
                c = int((b.x + b.w - 1e-6) // T)
                if any(self.solid(c, r) for r in range(r0, r1 + 1)):
                    b.x, b.vx, b.wall = c * T - b.w, 0.0, 1
            else:
                c = int(b.x // T)
                if any(self.solid(c, r) for r in range(r0, r1 + 1)):
                    b.x, b.vx, b.wall = (c + 1) * T, 0.0, -1
        if dy:
            b.y += dy
            c0, c1 = int(b.x // T), int((b.x + b.w - 1e-6) // T)
            if dy > 0:
                r = int((b.y + b.h - 1e-6) // T)
                if any(self.solid(c, r) for c in range(c0, c1 + 1)):
                    b.y, b.vy, b.on_ground = r * T - b.h, 0.0, True
            else:
                r = int(b.y // T)
                if any(self.solid(c, r) for c in range(c0, c1 + 1)):
                    b.y, b.vy = (r + 1) * T, 0.0

    def move(self, b, dt):
        b.on_ground, b.wall = False, 0
        dx, dy = b.vx * dt, b.vy * dt
        n = int(max(abs(dx), abs(dy)) // 10) + 1
        for _ in range(n):
            self._move_axis(b, dx / n, 0)
            self._move_axis(b, 0, dy / n)

    def touching(self, b, side):
        c = int((b.x + b.w + 1) // T) if side > 0 else int((b.x - 1) // T)
        return any(self.solid(c, r) for r in range(int((b.y + 6) // T), int((b.y + b.h - 6) // T) + 1))

    def ground_ahead(self, b, facing):
        c = int((b.x + b.w + 2) // T) if facing > 0 else int((b.x - 2) // T)
        return self.solid(c, int((b.y + b.h + 2) // T))

    # -- frame
    def step(self, dt, act, inp):
        if self.banner:
            self.banner[1] -= dt
            if self.banner[1] <= 0:
                self.banner = None
        self.shake = max(0.0, self.shake - dt)
        self._sparks(dt)

        if self.state in ("play", "dead") and inp.held("l1") and self.meter > 0 and len(self.snaps) > 1:
            if not self.rewinding:
                self.effects.append(("light", LIGHT_REWIND))
            self.rewinding = True
            for _ in range(2 if len(self.snaps) > 2 else 1):
                self._restore(self.snaps.pop())
            self.meter = max(0.0, self.meter - REWIND_DRAIN * dt)
            self.state = "play"
            return
        if self.rewinding:
            self.rewinding = False
            self.effects.append(("light", LIGHT_PLAY))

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
            self._update_enemies(dt)
            if self.timer <= 0 or (act.confirm and self.timer < 2.0):
                self._respawn()
            return
        if self.state == "victory":
            self.timer -= dt
            self._update_enemies(dt)
            if self.timer <= 0:
                self.state, self.timer = "won", 1.0
                self.close()
            return

        self.clock += dt
        self._update_crumble(dt)
        self._update_player(dt, act, inp)
        if self.state != "play":
            return
        self._update_enemies(dt)
        self._update_hazards(dt)
        self._update_camera(dt)
        if self.p.state != "dead":
            self.snaps.append(self._snapshot())

    # -- time
    def _snapshot(self):
        return (self.p.snap(), [e.snap() for e in self.enemies], dict(self.crumble), self.clock,
                [list(s) for s in self.shockwaves], self.gate_locked, self.fight)

    def _restore(self, s):
        p, es, crumble, clock, waves, gate, fight = s
        self.p.load(p)
        for e, data in zip(self.enemies, es):
            e.load(data)
        self.crumble = dict(crumble)
        self.clock = clock
        self.shockwaves = [list(w) for w in waves]
        self.gate_locked, self.fight = gate, fight
        self._update_camera(1 / 60)

    def _respawn(self):
        self.deaths += 1
        self.p = Player(*self.checkpoint)
        self.meter = max(self.meter, 40.0)
        self.crumble.clear()
        self.shockwaves.clear()
        self.snaps.clear()
        if self.boss and self.boss.alive:
            self.boss.x, self.boss.y = self.boss.home
            self.boss.vx = 0.0
            self.boss.state = "dormant"
        self.gate_locked = self.fight = False
        self.state = "play"
        self.effects.append(("light", LIGHT_PLAY))

    # -- player
    def _update_player(self, dt, act, inp):
        p = self.p
        ax, ay = inp.axis()
        if abs(ax) < 0.3:
            ax = 0.0
        jump_held = inp.held("confirm")
        p.jump_buf = 0.12 if act.confirm else max(0.0, p.jump_buf - dt)
        for f in ("invuln", "roll_cd", "control_lock", "regrab", "combo_window"):
            setattr(p, f, max(0.0, getattr(p, f) - dt))
        p.t += dt
        st = p.state

        if st == "hang":
            p.vx = p.vy = 0.0
            if p.jump_buf > 0 or ay < -0.5:
                p.state, p.t, p.jump_buf = "climb", 0.0, 0.0
            elif ay > 0.5 or ax * p.hang_side < 0:
                p.state, p.regrab = "normal", 0.35
            return
        if st == "climb":
            if p.t >= 0.22:
                p.x, p.y = p.ledge
                p.state, p.vx, p.vy, p.on_ground = "normal", 0.0, 0.0, True
            return

        if st == "normal" and act.bomb and (p.on_ground or not p.air_attacked):
            self._start_attack(p.combo + 1 if p.combo_window > 0 and p.combo < 3 else 1)
            st = p.state
        elif st == "attack" and act.bomb and p.t > 0.1 and p.combo < 3:
            p.queued = True
        elif st == "normal" and (act.back or act.roll) and p.on_ground and p.roll_cd <= 0:
            if ax:
                p.facing = 1 if ax > 0 else -1
            p.state, p.t, p.invuln = "roll", 0.0, max(p.invuln, 0.36)
            self._dust(p.cx, p.y + p.h)
            st = "roll"

        if st == "attack":
            self._attack_tick()
            dur = 0.38 if p.combo == 3 else 0.28
            if p.t >= dur:
                if p.queued and p.combo < 3:
                    self._start_attack(p.combo + 1)
                else:
                    p.state, p.combo_window = "normal", 0.35
            if p.on_ground:
                p.vx *= max(0.0, 1 - 10 * dt)
        elif st == "roll":
            p.vx = p.facing * ROLL_SPEED
            if p.t >= 0.36:
                p.state, p.roll_cd = "normal", 0.3
        elif st == "hurt":
            if p.t >= 0.3:
                p.state = "normal"
        elif st == "wallrun":
            p.vy, p.vx = -WALLRUN_V, p.wall_dir * 30.0
            if p.jump_buf > 0:
                self._wall_jump(p.wall_dir)
            elif p.t >= 0.38 or not self.touching(p, p.wall_dir):
                p.state = "normal"
                p.vy = min(p.vy, -150.0)

        if p.state == "normal":
            if p.control_lock <= 0:
                target = ax * RUN
                accel = 2600.0 if p.on_ground else 1500.0
                if p.vx < target:
                    p.vx = min(target, p.vx + accel * dt)
                elif p.vx > target:
                    p.vx = max(target, p.vx - accel * dt)
                if ax:
                    p.facing = 1 if ax > 0 else -1
            if p.jump_buf > 0:
                if p.coyote > 0:
                    p.vy, p.coyote, p.jump_buf = -JUMP, 0.0, 0.0
                    self._dust(p.cx, p.y + p.h)
                elif not p.on_ground:
                    for side in (p.facing, -p.facing):
                        if self.touching(p, side):
                            self._wall_jump(side)
                            break
            if (not p.on_ground and p.wallrun_ok and ax and p.vy < 250
                    and self.touching(p, 1 if ax > 0 else -1)):
                p.state, p.t, p.wall_dir, p.wallrun_ok = "wallrun", 0.0, (1 if ax > 0 else -1), False

        if p.state != "wallrun":
            p.vy += GRAV * dt
            if p.state == "normal" and not jump_held and p.vy < 0:
                p.vy += GRAV * 1.4 * dt
            if (p.state == "normal" and not p.on_ground and p.vy > 0 and ax
                    and self.touching(p, 1 if ax > 0 else -1)):
                p.vy = min(p.vy, 170.0)
        p.vy = min(p.vy, MAX_FALL)

        was_ground = p.on_ground
        self.move(p, dt)
        if p.on_ground:
            p.coyote, p.wallrun_ok, p.air_attacked = 0.1, True, False
            if not was_ground and p.vy == 0:
                self._step_on_crumble(p)
        else:
            p.coyote = max(0.0, p.coyote - dt)
        if p.on_ground:
            self._step_on_crumble(p)

        if p.state == "normal" and not p.on_ground and p.vy >= 0 and p.regrab <= 0:
            self._try_grab(ax)

        # traps, pits, pickups
        if p.y > ROWS * T + 40:
            self._die("You fell.")
            return
        feet = pygame.Rect(int(p.x) + 3, int(p.y + p.h) - 14, p.w - 6, 14)
        for c in range(int(p.x // T), int((p.x + p.w) // T) + 1):
            for r in range(int(p.y // T), int((p.y + p.h) // T) + 1):
                if self.cell(c, r) == "^" and feet.colliderect((c * T, r * T + 14, T, T - 14)):
                    self._die("Impaled.")
                    return
        body = p.rect
        for it in self.items:
            if body.collidepoint(it[0], it[1]) or body.inflate(16, 16).collidepoint(it[0], it[1]):
                if it[2] == "h":
                    p.hp = min(100, p.hp + 35)
                else:
                    self.meter = min(100.0, self.meter + 34)
                self.add_score(50)
                it[2] = None
                self.effects.append(("rumble", 0.1, 0.3, 80))
        self.items = [it for it in self.items if it[2]]
        for b in self.braziers:
            if not b[2] and body.colliderect((b[0], b[1] - T, T, 2 * T)):
                b[2] = True
                self.checkpoint = (b[0] + 6, b[1] + T - 44)
                p.hp, self.meter = 100, 100.0
                self.add_score(100)
                self.banner = ["Brazier lit - checkpoint", 2.0]
                self.effects.append(("rumble", 0.2, 0.2, 150))
        if self.exit and body.colliderect(self.exit):
            self.add_score(1000)
            self.state, self.timer = "intermission", 1.0
            self.effects.append(("rumble", 0.4, 0.4, 300))

    def _wall_jump(self, side):
        p = self.p
        p.vx, p.vy = -side * WALLJUMP_X, -WALLJUMP_Y
        p.facing = -side
        p.state, p.control_lock, p.wallrun_ok, p.jump_buf = "normal", 0.16, True, 0.0
        self._dust(p.x + (p.w if side > 0 else 0), p.y + p.h / 2)

    def _try_grab(self, ax):
        p = self.p
        for side in (1, -1):
            if not (ax * side > 0 or p.wall == side) or not self.touching(p, side):
                continue
            c = int((p.x + p.w + 1) // T) if side > 0 else int((p.x - 1) // T)
            r = int((p.y + 10) // T)
            ledge_y = r * T
            if (self.solid(c, r) and not self.solid(c, r - 1) and not self.solid(c, r - 2)
                    and -12 <= p.y - ledge_y <= 14):
                own = int(p.cx // T)
                if self.solid(own, r - 1):
                    continue
                p.state, p.t, p.hang_side = "hang", 0.0, side
                p.vx = p.vy = 0.0
                p.y = ledge_y - 6
                p.facing = side
                p.ledge = (c * T + (T - p.w) / 2, ledge_y - p.h)
                return

    def _start_attack(self, n):
        p = self.p
        p.state, p.t, p.combo, p.queued = "attack", 0.0, n, False
        p.hit_set = set()
        if not p.on_ground:
            p.air_attacked = True
        p.vx += p.facing * (60 if p.on_ground else 0)

    def _attack_tick(self):
        p = self.p
        if not 0.06 <= p.t <= 0.18:
            return
        box = pygame.Rect(int(p.x + p.w) if p.facing > 0 else int(p.x - 52), int(p.y + 2), 52, 38)
        heavy = p.combo == 3
        for e in self.enemies:
            if e.alive and id(e) not in p.hit_set and e.state != "dormant" and box.colliderect(e.rect):
                p.hit_set.add(id(e))
                self._hit_enemy(e, 2 if heavy else 1, heavy, p.facing)

    def _hit_enemy(self, e, dmg, heavy, direction):
        x, y = e.cx, e.y + e.h * 0.4
        if (e.kind == "sentinel" and not heavy and e.state in ("patrol", "chase", "recover")
                and e.facing == -direction and self.rng.random() < 0.4):
            e.state, e.t = "block", 0.0
            self._burst(x - direction * 10, y, (255, 230, 150), 8)
            self.effects.append(("rumble", 0.1, 0.4, 60))
            return
        if e.kind == "boss":
            dmg *= 2 if e.state == "stunned" else 1
        e.hp -= dmg
        e.flash = 0.12
        self._burst(x, y, (255, 120, 90), 10)
        self.effects.append(("rumble", 0.2, 0.5 if heavy else 0.3, 90))
        if e.hp <= 0:
            e.alive, e.state, e.t = False, "dead", 0.0
            if not e.scored:
                e.scored = True
                self.add_score({"sentinel": 200, "wraith": 150, "boss": 5000}[e.kind])
            if e.kind == "boss":
                self.state, self.timer = "victory", 2.5
                self.shake = 1.0
                self.gate_locked = False
                self.shockwaves.clear()
                self.effects.append(("rumble", 1.0, 1.0, 1000))
        elif e.kind != "boss":
            e.state, e.t = "stagger", 0.0
            e.vx = direction * (260 if heavy else 160)

    def _hurt(self, dmg, direction):
        p = self.p
        if p.invuln > 0 or p.state in ("roll", "dead", "climb"):
            return
        p.hp -= dmg
        p.state, p.t, p.invuln = "hurt", 0.0, 0.9
        p.vx, p.vy = direction * 260, -260
        self.shake = 0.2
        self._burst(p.cx, p.y + 18, (255, 70, 70), 8)
        self.effects.append(("rumble", 0.6, 0.6, 200))
        if p.hp <= 0:
            self._die("Cut down.")

    def _die(self, reason):
        p = self.p
        p.hp = max(0, p.hp)
        p.state = "dead"
        self.state, self.timer = "dead", 4.0
        self.death_reason = reason
        self.shake = 0.3
        self.effects += [("rumble", 1.0, 1.0, 500), ("light", LIGHT_HURT)]

    # -- world
    def _step_on_crumble(self, b):
        r = int((b.y + b.h + 1) // T)
        for c in range(int(b.x // T), int((b.x + b.w - 1e-6) // T) + 1):
            if self.cell(c, r) == "C" and self.crumble.get((c, r), 0.0) == 0.0:
                self.crumble[(c, r)] = 1e-6

    def _update_crumble(self, dt):
        for key, t in list(self.crumble.items()):
            t += dt
            if t >= 4.5:
                c, r = key
                if not self.p.rect.colliderect((c * T, r * T, T, T)):
                    del self.crumble[key]
                    continue
            self.crumble[key] = t

    def saw_pos(self, saw):
        kind, x, y, phase = saw
        s = math.sin(self.clock * 2.0 + phase)
        return (x + s * 3 * T, y) if kind == "O" else (x, y + s * 2.5 * T)

    def _update_hazards(self, dt):
        p = self.p
        for saw in self.saws:
            sx, sy = self.saw_pos(saw)
            nx, ny = max(p.x, min(sx, p.x + p.w)), max(p.y, min(sy, p.y + p.h))
            if (nx - sx) ** 2 + (ny - sy) ** 2 < 15 ** 2:
                self._hurt(30, 1 if p.cx > sx else -1)
        for w in self.shockwaves:
            w[0] += w[2] * dt
            w[3] -= dt
            front = int((w[0] + (16 if w[2] > 0 else -16)) // T)
            if self.solid(front, int((w[1] - 4) // T)):
                w[3] = 0
            if p.rect.colliderect((w[0] - 14, w[1] - 26, 28, 26)):
                self._hurt(15, 1 if w[2] > 0 else -1)
        self.shockwaves = [w for w in self.shockwaves if w[3] > 0]
        if self.boss and self.boss.alive and not self.fight and self.arena_x is not None:
            if p.x > self.arena_x + 4 * T:
                self.fight = self.gate_locked = True
                self.boss.state, self.boss.t = "idle", 0.0
                self.banner = ["THE IRON KEEPER", 2.5]
                self.shake = 0.4

    def _update_enemies(self, dt):
        for e in self.enemies:
            e.t += dt
            e.flash = max(0.0, e.flash - dt)
            if not e.alive:
                continue
            {"sentinel": self._sentinel, "wraith": self._wraith, "boss": self._boss}[e.kind](e, dt)

    def _sentinel(self, e, dt):
        p = self.p
        dx, dy = p.cx - e.cx, (p.y + p.h) - (e.y + e.h)
        alive = p.state != "dead"
        sees = alive and abs(dx) < 280 and abs(dy) < 80
        st = e.state
        e.cool = max(0.0, e.cool - dt)
        if st == "patrol":
            if ((e.facing < 0 and e.x < e.home[0] - 96) or (e.facing > 0 and e.x > e.home[0] + 96)
                    or e.wall == e.facing or not self.ground_ahead(e, e.facing)):
                e.facing = -e.facing
            e.vx = e.facing * 60
            if sees:
                e.state = "chase"
        elif st == "chase":
            e.facing = 1 if dx > 0 else -1
            if abs(dx) > 46 and self.ground_ahead(e, e.facing):
                e.vx = e.facing * 115
            else:
                e.vx = 0.0
                if abs(dx) <= 56 and abs(dy) < 50 and e.cool <= 0:
                    e.state, e.t = "windup", 0.0
            if not alive or abs(dx) > 420:
                e.state = "patrol"
        elif st == "windup":
            e.vx = 0.0
            if e.t >= 0.45:
                e.state, e.t, e.hit_done = "slash", 0.0, False
        elif st == "slash":
            e.vx = e.facing * 70
            box = pygame.Rect(int(e.x + e.w) if e.facing > 0 else int(e.x - 48), int(e.y + 4), 48, 36)
            if not e.hit_done and box.colliderect(p.rect):
                e.hit_done = True
                self._hurt(18, e.facing)
            if e.t >= 0.18:
                e.state, e.t = "recover", 0.0
        elif st == "recover":
            e.vx = 0.0
            if e.t >= 0.6:
                e.state, e.cool = "chase", 0.3
        elif st == "stagger":
            e.vx *= max(0.0, 1 - 8 * dt)
            if e.t >= 0.35:
                e.state = "chase"
        elif st == "block":
            e.vx = 0.0
            if e.t >= 0.3:
                e.state, e.t = "windup", 0.15  # riposte comes quickly
        e.vy = min(e.vy + GRAV * dt, MAX_FALL)
        self.move(e, dt)
        if e.y > ROWS * T + 40:
            e.alive, e.state = False, "dead"

    def _wraith(self, e, dt):
        p = self.p
        hx = e.home[0] + math.sin(self.clock * 1.3 + e.phase) * 40
        hy = e.home[1] + math.sin(self.clock * 2.1 + e.phase) * 14
        dist = math.hypot(p.cx - e.cx, p.y + 20 - e.y - e.h / 2)
        e.cool = max(0.0, e.cool - dt)
        if e.state == "hover":
            e.x += (hx - e.x) * min(1.0, dt * 4)
            e.y += (hy - e.y) * min(1.0, dt * 4)
            if dist < 320 and e.cool <= 0 and p.state != "dead":
                vx, vy = p.cx - e.cx, p.y + 20 - e.y - e.h / 2
                n = math.hypot(vx, vy) or 1
                e.vx, e.vy = vx / n * 330, vy / n * 330
                e.state, e.t = "swoop", 0.0
                e.facing = 1 if vx > 0 else -1
        elif e.state == "swoop":
            e.x += e.vx * dt
            e.y += e.vy * dt
            if e.t >= 0.8:
                e.state = "return"
        elif e.state in ("return", "stagger", "block"):
            if e.state == "stagger":
                e.x += e.vx * dt
                e.vx *= max(0.0, 1 - 6 * dt)
                if e.t < 0.3:
                    return
            e.x += (hx - e.x) * min(1.0, dt * 2.5)
            e.y += (hy - e.y) * min(1.0, dt * 2.5)
            if abs(hx - e.x) < 8 and abs(hy - e.y) < 8:
                e.state, e.cool = "hover", 2.0
        if e.state != "stagger" and e.rect.colliderect(p.rect):
            self._hurt(14, 1 if p.cx > e.cx else -1)

    def _boss(self, e, dt):
        p = self.p
        st = e.state
        if st == "dormant":
            e.vy = min(e.vy + GRAV * dt, MAX_FALL)
            self.move(e, dt)
            return
        dx = p.cx - e.cx
        angry = e.hp <= e.max_hp / 2
        if st == "idle":
            e.facing = 1 if dx > 0 else -1
            e.vx = 0.0
            if e.t >= (0.55 if angry else 0.9) and p.state != "dead":
                roll = self.rng.random()
                if abs(dx) < 120:
                    e.state = "windup_sweep"
                elif roll < 0.5:
                    e.state = "windup_charge"
                else:
                    e.state = "windup_slam"
                e.t = 0.0
        elif st == "windup_charge":
            e.vx = 0.0
            if e.t >= 0.6:
                e.state, e.t = "charge", 0.0
        elif st == "charge":
            e.vx = e.facing * (600 if angry else 520)
            if e.t > 2.5:
                e.state, e.t = "idle", 0.0
        elif st == "stunned":
            e.vx = 0.0
            if e.t >= 1.6:
                e.state, e.t = "idle", 0.0
        elif st == "windup_sweep":
            e.vx = 0.0
            if e.t >= 0.5:
                e.state, e.t, e.hit_done = "sweep", 0.0, False
        elif st == "sweep":
            box = pygame.Rect(int(e.x + e.w) if e.facing > 0 else int(e.x - 90), int(e.y + 24), 90, 56)
            if not e.hit_done and box.colliderect(p.rect):
                e.hit_done = True
                self._hurt(20, e.facing)
            if e.t >= 0.25:
                e.state, e.t = "idle", 0.0
        elif st == "windup_slam":
            e.vx = 0.0
            if e.t >= 0.7:
                gy = e.y + e.h
                speed = 380 if angry else 330
                self.shockwaves += [[e.cx, gy, speed, 2.2], [e.cx, gy, -speed, 2.2]]
                self.shake = 0.35
                self.effects.append(("rumble", 0.8, 0.3, 250))
                e.state, e.t = "slam_recover", 0.0
        elif st == "slam_recover":
            if e.t >= 0.7:
                e.state, e.t = "idle", 0.0
        e.vy = min(e.vy + GRAV * dt, MAX_FALL)
        self.move(e, dt)
        if st == "charge" and e.wall:
            e.state, e.t = "stunned", 0.0
            self.shake = 0.5
            self._burst(e.x + (e.w if e.facing > 0 else 0), e.y + 30, (255, 220, 140), 16)
            self.effects.append(("rumble", 1.0, 0.5, 400))
        if st not in ("stunned", "dormant") and e.rect.inflate(-10, 0).colliderect(p.rect):
            self._hurt(25 if st == "charge" else 12, 1 if p.cx > e.cx else -1)

    def _update_camera(self, dt):
        p = self.p
        target = p.cx - WIDTH / 2 + p.facing * 60
        target = max(0.0, min(self.cols * T - WIDTH, target))
        self.cam += (target - self.cam) * min(1.0, dt * 6)

    # -- particles
    def _burst(self, x, y, colour, n):
        for _ in range(n):
            a = self.rng.uniform(0, math.tau)
            v = self.rng.uniform(60, 260)
            self.sparks.append([x, y, math.cos(a) * v, math.sin(a) * v - 80, 0.4, colour])

    def _dust(self, x, y):
        for i in range(5):
            self.sparks.append([x, y, self.rng.uniform(-80, 80), self.rng.uniform(-60, -10), 0.35, (170, 150, 120)])

    def _sparks(self, dt):
        for s in self.sparks:
            s[0] += s[2] * dt
            s[1] += s[3] * dt
            s[3] += 600 * dt
            s[4] -= dt
        self.sparks = [s for s in self.sparks if s[4] > 0]

    # ------------------------------------------------------------------ drawing
    def _make_backdrop(self):
        rng = random.Random(7 + self.level_no)
        view_h = ROWS * T
        sky = pygame.Surface((WIDTH, view_h))
        top, bottom = ((40, 22, 60), (230, 120, 70)) if self.level_no == 0 else ((18, 14, 40), (150, 60, 70))
        for y in range(view_h):
            k = y / view_h
            pygame.draw.line(sky, tuple(int(a + (b - a) * k) for a, b in zip(top, bottom)), (0, y), (WIDTH, y))
        pygame.draw.circle(sky, (255, 210, 150), (WIDTH - 140, 170), 46)
        layers = []
        for depth, colour, base in ((0.25, (70, 40, 70), 380), (0.55, (45, 26, 48), 470)):
            w = 1400
            layer = pygame.Surface((w, view_h), pygame.SRCALPHA)
            x = 0
            while x < w:
                bw = rng.randint(40, 110)
                bh = rng.randint(60, 220)
                pygame.draw.rect(layer, colour, (x, base - bh, bw, view_h))
                if rng.random() < 0.4:
                    pygame.draw.circle(layer, colour, (x + bw // 2, base - bh), bw // 2)
                if rng.random() < 0.3:
                    pygame.draw.polygon(layer, colour, [(x + bw // 2 - 6, base - bh - 20), (x + bw // 2 + 6, base - bh - 20),
                                                        (x + bw // 2, base - bh - 60)])
                x += bw + rng.randint(0, 30)
            layers.append((depth, layer))
        tiles = {}
        for variant in range(4):
            for lip in (False, True):
                s = pygame.Surface((T, T))
                base_c = (124 + variant * 6, 92 + variant * 4, 70)
                s.fill((70, 50, 42))
                for i, (bx, by, bw, bh) in enumerate(((1, 1, 14, 14), (17, 1, 14, 14), (1, 17, 22, 14), (25, 17, 6, 14))):
                    c = tuple(max(0, v - rng.randint(0, 18)) for v in base_c)
                    pygame.draw.rect(s, c, (bx, by, bw, bh))
                if lip:
                    pygame.draw.rect(s, (196, 160, 112), (0, 0, T, 5))
                    pygame.draw.line(s, (90, 64, 50), (0, 5), (T, 5), 1)
                tiles[(variant, lip)] = s
        crumble = pygame.Surface((T, T))
        crumble.fill((150, 120, 90))
        pygame.draw.rect(crumble, (196, 170, 130), (0, 0, T, 5))
        for pts in (((6, 6), (12, 18), (9, 30)), ((22, 6), (18, 16), (26, 28))):
            pygame.draw.lines(crumble, (80, 60, 46), False, pts, 2)
        spikes = pygame.Surface((T, T), pygame.SRCALPHA)
        pygame.draw.rect(spikes, (60, 50, 50), (0, T - 8, T, 8))
        for i in range(4):
            pygame.draw.polygon(spikes, (200, 200, 210), [(i * 8, T - 8), (i * 8 + 8, T - 8), (i * 8 + 4, 12)])
            pygame.draw.line(spikes, (255, 255, 255), (i * 8 + 4, 13), (i * 8 + 5, T - 9), 1)
        self._backdrop = (sky, layers, tiles, crumble, spikes)

    def draw_game(self, inp):
        if self._backdrop is None:
            self._make_backdrop()
        sky, layers, tiles, crumble, spikes = self._backdrop
        s, ui = self.screen, self.ui
        ox = int(self.cam)
        oy = VIEW_TOP + (int(self.rng.uniform(-4, 4)) if self.shake > 0 else 0)
        s.blit(sky, (0, VIEW_TOP))
        for depth, layer in layers:
            off = int(ox * depth) % layer.get_width()
            s.blit(layer, (-off, VIEW_TOP))
            s.blit(layer, (layer.get_width() - off, VIEW_TOP))

        c0, c1 = ox // T, (ox + WIDTH) // T + 1
        for r in range(ROWS):
            for c in range(c0, c1 + 1):
                ch = self.cell(c, r)
                x, y = c * T - ox, r * T + oy
                if ch == "#":
                    lip = self.cell(c, r - 1) not in "#C"
                    s.blit(tiles[((c * 7 + r * 13) % 4, lip)], (x, y))
                elif ch == "=":
                    pygame.draw.rect(s, (150, 118, 84), (x, y, T, 12))
                    pygame.draw.rect(s, (200, 166, 120), (x, y, T, 3))
                    pygame.draw.line(s, (90, 66, 50), (x, y + 12), (x + T, y + 12), 2)
                elif ch == "C":
                    t = self.crumble.get((c, r), 0.0)
                    if t < 0.5:
                        jitter = int(self.rng.uniform(-2, 2)) if t > 0 else 0
                        s.blit(crumble, (x + jitter, y))
                    elif t < 0.9:
                        s.blit(crumble, (x, y + int((t - 0.5) * 400)))
                elif ch == "^":
                    s.blit(spikes, (x, y))
                elif ch == "G" and self.gate_locked:
                    for bx in range(4, T, 8):
                        pygame.draw.line(s, (60, 60, 70), (x + bx, y), (x + bx, y + T), 4)
                    pygame.draw.line(s, (90, 90, 100), (x, y + 6), (x + T, y + 6), 3)

        for sx, sy, text in self.signs:
            if c0 - 10 <= sx <= c1:
                surf = ui.small.render(text, True, (255, 240, 210))
                rect = surf.get_rect(topleft=(sx * T - ox, sy * T + oy))
                bg = pygame.Surface(rect.inflate(16, 10).size, pygame.SRCALPHA)
                bg.fill((20, 12, 20, 170))
                s.blit(bg, rect.inflate(16, 10))
                s.blit(surf, rect)

        if self.exit:
            ex, ey = self.exit.x - ox, self.exit.y + oy
            ui.blit_glow((ex + T // 2, ey + T), 50, (255, 210, 120), 90)
            pygame.draw.rect(s, (60, 36, 30), (ex - 4, ey, T + 8, 2 * T), border_top_left_radius=18, border_top_right_radius=18)
            pygame.draw.rect(s, (255, 220, 150), (ex + 2, ey + 6, T - 4, 2 * T - 6), border_top_left_radius=14, border_top_right_radius=14)
        for bx, by, lit in self.braziers:
            x, y = bx - ox + T // 2, by + oy + T
            pygame.draw.rect(s, (70, 60, 56), (x - 4, y - 26, 8, 26))
            pygame.draw.polygon(s, (110, 90, 80), [(x - 14, y - 34), (x + 14, y - 34), (x + 8, y - 24), (x - 8, y - 24)])
            if lit:
                flick = 4 * math.sin(self.t * 20 + bx)
                ui.blit_glow((x, y - 44), 46, (255, 160, 60), 120)
                pygame.draw.polygon(s, (255, 150, 40), [(x - 10, y - 34), (x + 10, y - 34), (x, y - 62 - flick)])
                pygame.draw.polygon(s, (255, 240, 160), [(x - 5, y - 34), (x + 5, y - 34), (x, y - 50 - flick)])
            else:
                pygame.draw.circle(s, (160, 60, 30), (x, y - 36), 4)
        for x, y, kind in self.items:
            px, py = int(x - ox), int(y + oy + 4 * math.sin(self.t * 3 + x))
            if kind == "h":
                ui.blit_glow((px, py), 20, (255, 80, 80), 90)
                pygame.draw.rect(s, (230, 60, 60), (px - 6, py - 6, 12, 14), border_radius=4)
                pygame.draw.rect(s, (200, 200, 210), (px - 3, py - 11, 6, 5))
            else:
                ui.blit_glow((px, py), 24, (255, 220, 110), 120)
                w = max(2, int(9 * abs(math.cos(self.t * 3 + x))))
                pygame.draw.polygon(s, (255, 230, 140), [(px, py - 12), (px + w, py), (px, py + 12), (px - w, py)])
        for saw in self.saws:
            sx, sy = self.saw_pos(saw)
            self._draw_saw(int(sx - ox), int(sy + oy))
        for w in self.shockwaves:
            x, y = int(w[0] - ox), int(w[1] + oy)
            ui.blit_glow((x, y - 10), 30, (255, 170, 80), 120)
            pygame.draw.polygon(s, (255, 200, 120), [(x - 14, y), (x, y - 26), (x + 14, y)])

        for e in self.enemies:
            if e.alive or e.t < 0.8:
                self._draw_enemy(e, ox, oy)
        self._draw_player(ox, oy)
        for x, y, _, _, ttl, colour in self.sparks:
            pygame.draw.circle(s, colour, (int(x - ox), int(y + oy)), max(1, int(ttl * 8)))

        if self.boss and self.fight and self.boss.alive:
            frac = max(0.0, self.boss.hp / self.boss.max_hp)
            pygame.draw.rect(s, (40, 20, 20), (120, VIEW_TOP + 14, WIDTH - 240, 12), border_radius=5)
            pygame.draw.rect(s, (230, 110, 60), (120, VIEW_TOP + 14, int((WIDTH - 240) * frac), 12), border_radius=5)
            ui.text(ui.small, "THE IRON KEEPER", TEXT, "center", (WIDTH // 2, VIEW_TOP + 40))

        if self.rewinding:
            tint = pygame.Surface((WIDTH, ROWS * T), pygame.SRCALPHA)
            tint.fill((60, 110, 255, 60))
            s.blit(tint, (0, VIEW_TOP))
            for i in range(2):
                x0 = WIDTH // 2 - 30 + i * 30
                pygame.draw.polygon(s, (220, 235, 255), [(x0 + 24, VIEW_TOP + 70), (x0 + 24, VIEW_TOP + 110), (x0, VIEW_TOP + 90)])
        self._draw_hud()
        self._draw_overlays()

    def _draw_saw(self, x, y):
        s = self.screen
        a = self.clock * 14
        teeth = []
        for i in range(16):
            r = 16 if i % 2 == 0 else 11
            ang = a + i * math.tau / 16
            teeth.append((x + math.cos(ang) * r, y + math.sin(ang) * r))
        pygame.draw.polygon(s, (190, 190, 200), teeth)
        pygame.draw.circle(s, (120, 120, 130), (x, y), 7)
        pygame.draw.circle(s, (60, 60, 70), (x, y), 3)

    def _draw_player(self, ox, oy):
        p, s = self.p, self.screen
        if p.invuln > 0 and p.state not in ("roll", "dead") and int(self.t * 16) % 2:
            return
        cx, by = int(p.cx - ox), int(p.y + p.h + oy)
        f = p.facing
        tunic, sash, skin, hair, boot = (40, 112, 120), (210, 50, 50), (222, 172, 132), (40, 26, 22), (60, 46, 40)
        blade = (225, 230, 240)
        if p.state == "dead":
            pygame.draw.ellipse(s, tunic, (cx - 22, by - 12, 44, 12))
            pygame.draw.circle(s, skin, (cx + 18 * f, by - 8), 6)
            return
        if p.state == "roll":
            ang = p.t * 18 * f
            pygame.draw.circle(s, tunic, (cx, by - 15), 14)
            pygame.draw.line(s, sash, (cx + math.cos(ang) * 13, by - 15 + math.sin(ang) * 13),
                             (cx - math.cos(ang) * 13, by - 15 - math.sin(ang) * 13), 4)
            pygame.draw.circle(s, hair, (int(cx + math.cos(ang + 1.5) * 9), int(by - 15 + math.sin(ang + 1.5) * 9)), 5)
            return
        running = p.on_ground and abs(p.vx) > 30 and p.state == "normal"
        hip = (cx, by - 20)
        if p.state == "hang":
            feet = [(cx - 3, by), (cx + 3, by - 2)]
        elif p.state == "wallrun":
            k = math.sin(self.t * 24) * 8
            feet = [(cx + 8 * f, by - 10 + k), (cx + 8 * f, by - 10 - k)]
        elif not p.on_ground:
            feet = [(cx - 7 * f, by - 6), (cx + 6 * f, by - 2)]
        elif running:
            k = math.sin(self.t * 16) * 9
            feet = [(cx + k, by), (cx - k, by)]
        else:
            feet = [(cx - 5, by), (cx + 5, by)]
        for foot in feet:
            pygame.draw.line(s, boot, hip, foot, 6)
        pygame.draw.rect(s, tunic, (cx - 8, by - 38, 16, 20), border_radius=4)
        pygame.draw.line(s, sash, (cx - 8, by - 23), (cx + 8, by - 23), 4)
        pygame.draw.line(s, sash, (cx - 6 * f, by - 23), (cx - 14 * f, by - 16 + int(2 * math.sin(self.t * 10))), 3)
        head = (cx + 2 * f, by - 44)
        pygame.draw.circle(s, skin, head, 7)
        pygame.draw.circle(s, hair, (head[0] - 3 * f, head[1] - 3), 6)
        pygame.draw.line(s, hair, (head[0] - 6 * f, head[1] - 1), (head[0] - 14 * f, head[1] + 6), 3)
        shoulder = (cx + 3 * f, by - 34)
        if p.state == "hang":
            for dxh in (-5, 5):
                pygame.draw.line(s, skin, (cx + dxh, by - 36), (cx + dxh + 4 * f, by - 50), 4)
            return
        if p.state == "attack":
            prog = min(1.0, p.t / (0.38 if p.combo == 3 else 0.28))
            if p.combo == 2:
                a0, a1 = 0.9, -1.6
            else:
                a0, a1 = -1.9, 0.8
            ang = a0 + (a1 - a0) * min(1.0, prog * 1.6)
            dirx, diry = math.cos(ang) * f, math.sin(ang)
            hand = (shoulder[0] + dirx * 12, shoulder[1] + diry * 12)
            tip = (hand[0] + dirx * 34, hand[1] + diry * 34)
            if 0.04 <= p.t <= 0.2:
                arc = [(shoulder[0] + math.cos(a0 + (a1 - a0) * k) * f * 44, shoulder[1] + math.sin(a0 + (a1 - a0) * k) * 44)
                       for k in (i / 8 for i in range(9))]
                pygame.draw.lines(s, (255, 250, 230), False, arc, 5 if p.combo == 3 else 3)
            pygame.draw.line(s, skin, shoulder, hand, 4)
            pygame.draw.line(s, blade, hand, tip, 4)
        else:
            hand = (shoulder[0] + 4 * f, shoulder[1] + 12)
            pygame.draw.line(s, skin, shoulder, hand, 4)
            pygame.draw.line(s, blade, hand, (hand[0] - 10 * f, hand[1] + 24), 3)

    def _draw_enemy(self, e, ox, oy):
        s = self.screen
        cx, by = int(e.cx - ox), int(e.y + e.h + oy)
        f = e.facing
        lit = e.flash > 0
        fade = 1.0 if e.alive else max(0.0, 1 - e.t / 0.8)
        if not e.alive:
            ghost = pygame.Surface((90, 100), pygame.SRCALPHA)
            pygame.draw.ellipse(ghost, (120, 100, 90, int(200 * fade)), (10, 70, 70, 24))
            s.blit(ghost, (cx - 45, by - 95))
            return
        if e.kind == "sentinel":
            armour = (255, 255, 255) if lit else (92, 104, 124)
            step = int(math.sin(self.t * 10) * 6) if abs(e.vx) > 20 else 0
            for k in (step, -step):
                pygame.draw.line(s, (50, 54, 64), (cx, by - 20), (cx + k, by), 7)
            pygame.draw.rect(s, armour, (cx - 11, by - 42, 22, 24), border_radius=4)
            pygame.draw.circle(s, armour, (cx, by - 46), 9)
            pygame.draw.rect(s, (30, 30, 36), (cx - 2 + 3 * f, by - 48, 8, 3))
            pygame.draw.polygon(s, (190, 40, 40), [(cx - 2, by - 55), (cx - 14 * f, by - 50), (cx - 2, by - 52)])
            sword_col = (255, 120, 90) if e.state == "windup" and int(self.t * 20) % 2 else (210, 214, 224)
            if e.state == "windup":
                pygame.draw.line(s, sword_col, (cx - 2 * f, by - 40), (cx - 10 * f, by - 78), 4)
            elif e.state == "slash":
                pygame.draw.line(s, sword_col, (cx + 8 * f, by - 32), (cx + 50 * f, by - 26), 4)
                pygame.draw.arc(s, (255, 240, 220), (cx - 10 if f > 0 else cx - 60, by - 70, 70, 70), -0.6 if f > 0 else 2.0, 0.9 if f > 0 else 3.6, 3)
            else:
                pygame.draw.line(s, sword_col, (cx - 8 * f, by - 30), (cx - 14 * f, by - 6), 4)
            shield = (255, 240, 180) if e.state == "block" else (160, 122, 64)
            pygame.draw.rect(s, shield, (cx + 8 * f - (0 if f > 0 else 8), by - 42, 8, 30), border_radius=3)
        elif e.kind == "wraith":
            body = (255, 255, 255) if lit else (110, 80, 160)
            wob = math.sin(self.t * 6 + e.phase) * 4
            surf = pygame.Surface((60, 60), pygame.SRCALPHA)
            pygame.draw.ellipse(surf, (*body, 210), (16, 10, 28, 30))
            pygame.draw.polygon(surf, (*body, 170), [(18, 30), (42, 30), (30 - 10 * f + wob, 56)])
            pygame.draw.circle(surf, (255, 240, 120), (25 + 4 * f, 22), 3)
            pygame.draw.circle(surf, (255, 240, 120), (35 + 4 * f, 22), 3)
            s.blit(surf, (cx - 30, by - 44))
        else:
            self._draw_boss(e, cx, by, f, lit)

    def _draw_boss(self, e, cx, by, f, lit):
        s, ui = self.screen, self.ui
        bronze = (255, 255, 255) if lit else (150, 104, 60)
        dark = (90, 62, 40)
        step = int(math.sin(self.t * 8) * 8) if abs(e.vx) > 20 else 0
        for k in (-14, 14):
            pygame.draw.rect(s, dark, (cx + k - 7, by - 34 + (step if k > 0 else -step) // 2, 14, 34))
        pygame.draw.rect(s, bronze, (cx - 28, by - 78, 56, 48), border_radius=10)
        pygame.draw.rect(s, dark, (cx - 28, by - 60, 56, 6))
        glow = (255, 90, 40) if e.state != "stunned" else (120, 120, 140)
        ui.blit_glow((cx, by - 56), 24, glow, 120)
        pygame.draw.circle(s, glow, (cx, by - 56), 7)
        pygame.draw.rect(s, bronze, (cx - 14 + 4 * f, by - 98, 28, 22), border_radius=6)
        pygame.draw.rect(s, glow, (cx - 8 + 8 * f, by - 90, 14, 4))
        for side in (-1, 1):
            pygame.draw.polygon(s, dark, [(cx + side * 10, by - 96), (cx + side * 22, by - 110), (cx + side * 16, by - 92)])
        if e.state in ("windup_sweep", "windup_slam"):
            pygame.draw.line(s, (220, 220, 230), (cx + 20 * f, by - 70), (cx + 10 * f, by - 150), 9)
        elif e.state == "sweep":
            pygame.draw.line(s, (220, 220, 230), (cx + 24 * f, by - 50), (cx + 110 * f, by - 40), 9)
        elif e.state in ("charge", "windup_charge"):
            pygame.draw.line(s, (220, 220, 230), (cx + 24 * f, by - 50), (cx + 80 * f, by - 50), 9)
        else:
            pygame.draw.line(s, (220, 220, 230), (cx + 26 * f, by - 60), (cx + 46 * f, by - 2), 9)
        if e.state == "windup_charge" and int(self.t * 16) % 2:
            pygame.draw.circle(s, (255, 60, 40), (cx, by - 88), 5)
        if e.state == "stunned":
            for i in range(3):
                a = self.t * 4 + i * math.tau / 3
                pygame.draw.circle(s, (255, 240, 140), (int(cx + math.cos(a) * 22), int(by - 112 + math.sin(a) * 6)), 4)

    def _draw_hud(self):
        s, ui = self.screen, self.ui
        pygame.draw.rect(s, (14, 10, 16), (0, 0, WIDTH, VIEW_TOP))
        p = self.p
        ui.text(ui.small, "LIFE", DIM, "midleft", (14, 16))
        pygame.draw.rect(s, (50, 20, 24), (14, 26, 150, 12), border_radius=5)
        pygame.draw.rect(s, (230, 60, 60), (14, 26, int(150 * max(0, p.hp) / 100), 12), border_radius=5)
        ui.text(ui.small, "TIME", DIM, "midleft", (184, 16))
        pygame.draw.rect(s, (40, 34, 20), (184, 26, 150, 12), border_radius=5)
        colour = (140, 180, 255) if self.rewinding else GOLD
        pygame.draw.rect(s, colour, (184, 26, int(150 * self.meter / 100), 12), border_radius=5)
        ui.text(ui.small, "SCORE %d" % self.score, TEXT, "midleft", (356, 16))
        ui.text(ui.small, "HIGH %d" % self.high, GOLD, "midleft", (356, 36))
        ui.text(ui.small, "DEATHS %d" % self.deaths, DIM, "midright", (WIDTH - 14, 16))
        ui.text(ui.small, "AREA %d" % (self.level_no + 1), DIM, "midright", (WIDTH - 14, 36))

    def _draw_overlays(self):
        ui = self.ui
        mid = WIDTH // 2
        if self.banner:
            ui.text(ui.medium, self.banner[0], (255, 230, 190), "center", (mid, VIEW_TOP + 120))
        if self.state == "dead":
            ui.text(ui.large, getattr(self, "death_reason", "You died."), BAD, "center", (mid, VIEW_TOP + 220))
            hint = "Hold L1 to rewind time     CROSS: back to the brazier" if self.meter > 0 and len(self.snaps) > 1 \
                else "CROSS: back to the brazier"
            ui.text(ui.small, hint, TEXT, "center", (mid, VIEW_TOP + 280))
        if self.state in ("intermission", "won"):
            top = ui.panel(220, edge=self.ACCENT)
            title = "THE CITADEL FALLS" if self.state == "won" else "%s CLEARED" % self.level_name
            ui.text(ui.medium if len(title) > 18 else ui.large, title, GOLD, "center", (mid, top + 50))
            ui.text(ui.medium, "Score %d      Deaths %d" % (self.score, self.deaths), TEXT, "center", (mid, top + 110))
            if self.timer <= 0:
                hint = ("CROSS: play again     CIRCLE: back to menu" if self.state == "won"
                        else "CROSS: continue")
                ui.text(ui.small, hint, DIM, "center", (mid, top + 175))

    @staticmethod
    def draw_icon(surface, rect, t):
        for y in range(rect.height):
            k = y / rect.height
            pygame.draw.line(surface, (int(40 + 190 * k), int(22 + 98 * k), int(60 + 10 * k)),
                             (rect.left, rect.top + y), (rect.right, rect.top + y))
        for x, h in ((0, 50), (24, 70), (50, 40), (78, 64), (100, 46)):
            pygame.draw.rect(surface, (60, 34, 60), (rect.left + x, rect.bottom - h, 22, h))
        pygame.draw.rect(surface, (120, 90, 70), (rect.left, rect.bottom - 16, rect.width, 16))
        jump = abs(math.sin(t * 2.5)) * 26
        cx, by = rect.centerx, rect.bottom - 16 - int(jump)
        pygame.draw.line(surface, (60, 46, 40), (cx, by - 18), (cx - 6, by - 4), 5)
        pygame.draw.line(surface, (60, 46, 40), (cx, by - 18), (cx + 7, by - 2), 5)
        pygame.draw.rect(surface, (40, 112, 120), (cx - 7, by - 34, 14, 18), border_radius=3)
        pygame.draw.line(surface, (210, 50, 50), (cx - 7, by - 21), (cx + 7, by - 21), 3)
        pygame.draw.circle(surface, (222, 172, 132), (cx + 2, by - 40), 6)
        pygame.draw.line(surface, (225, 230, 240), (cx + 6, by - 30), (cx + 34, by - 52), 3)
        pygame.draw.arc(surface, (255, 250, 230), (cx - 10, by - 80, 70, 70), 0.2, 1.4, 2)
