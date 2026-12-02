"""Rotor Storm - an original vertical-scrolling helicopter shooter.

Fly a gunship north over forests, rivers and roads. Shoot down jets, helicopters, tanks and
gun turrets, collect power-ups for wider fire, and bring down the armoured airship that guards
the end of every stage. Left stick moves, hold Cross to fire, Square drops a screen-clearing bomb.
"""

import math
from collections import deque

import pygame

from common import BG, DIM, FOOTER, GOLD, HEIGHT, HUD_TOP, TEXT, WIDTH, BaseScene

TOP, BOTTOM = HUD_TOP, HEIGHT - FOOTER
ROW_H = 48
SCROLL = 60.0                 # ground speed, px/s
PLAYER_SPEED = 290
PLAYER_R = 6                  # small hitbox, as is fair in a bullet game
START_LIVES, START_BOMBS, MAX_POWER = 3, 3, 4
BOSS_AT = 75.0                # seconds into a stage before the boss arrives
EXTRA_LIFE_EVERY = 50000

LIGHT_FLY = (0, 200, 170)
LIGHT_HURT = (255, 0, 0)

GRASS = [(52, 92, 50), (58, 99, 54), (48, 86, 46)]
WATER, WATER_LIGHT, SAND = (38, 82, 140), (70, 120, 180), (168, 152, 108)
ROAD, BRIDGE = (78, 78, 84), (122, 96, 66)

#           hp, radius, score, on the ground?
SPECS = {"jet": (2, 16, 80, False),
         "heli": (6, 20, 150, False),
         "tank": (5, 18, 200, True),
         "turret": (9, 20, 250, True),
         "boss": (300, 64, 0, False)}


# ------------------------------------------------------------------ scrolling ground
class Terrain:
    """Endless ground made of pre-rendered rows; a river meanders through it."""

    def __init__(self, rng):
        self.rng = rng
        self.river = WIDTH / 2
        self.drift = 0.0
        self.n = 0
        self.offset = 0.0
        self.rows = deque()
        for _ in range((BOTTOM - TOP) // ROW_H + 3):
            self.rows.appendleft(self._new_row())

    def _new_row(self):
        self.n += 1
        bottom = self.river
        self.drift = max(-30.0, min(30.0, self.drift + self.rng.uniform(-10, 10)))
        self.river = max(150.0, min(WIDTH - 150.0, self.river + self.drift))
        top = self.river
        surf = pygame.Surface((WIDTH, ROW_H))
        rng = self.rng
        for c in range(WIDTH // ROW_H):
            pygame.draw.rect(surf, rng.choice(GRASS), (c * ROW_H, 0, ROW_H, ROW_H))
        w = 72
        pygame.draw.polygon(surf, SAND, [(top - w - 10, 0), (top + w + 10, 0), (bottom + w + 10, ROW_H), (bottom - w - 10, ROW_H)])
        pygame.draw.polygon(surf, WATER, [(top - w, 0), (top + w, 0), (bottom + w, ROW_H), (bottom - w, ROW_H)])
        for _ in range(3):
            y = rng.randint(4, ROW_H - 4)
            x = (top + (bottom - top) * y / ROW_H) + rng.uniform(-w + 12, w - 30)
            pygame.draw.line(surf, WATER_LIGHT, (x, y), (x + rng.randint(8, 22), y), 2)
        if self.n % 18 == 0:  # a road with a bridge over the river
            pygame.draw.rect(surf, ROAD, (0, 14, WIDTH, 20))
            for x in range(0, WIDTH, 34):
                pygame.draw.line(surf, (190, 185, 150), (x, 24), (x + 16, 24), 2)
            lo, hi = min(top, bottom) - w - 14, max(top, bottom) + w + 14
            pygame.draw.rect(surf, BRIDGE, (lo, 10, hi - lo, 28))
            pygame.draw.line(surf, (70, 55, 40), (lo, 10), (hi, 10), 3)
            pygame.draw.line(surf, (70, 55, 40), (lo, 37), (hi, 37), 3)
        else:
            clear = max(top, bottom) + w + 24, min(top, bottom) - w - 24
            for _ in range(rng.randint(2, 6)):  # trees and the odd farmhouse
                x = rng.randint(10, WIDTH - 10)
                if clear[1] < x < clear[0]:
                    continue
                y = rng.randint(8, ROW_H - 8)
                if rng.random() < 0.1:
                    pygame.draw.rect(surf, (150, 120, 100), (x - 10, y - 8, 20, 16))
                    pygame.draw.rect(surf, (120, 60, 50), (x - 12, y - 10, 24, 8))
                else:
                    r = rng.randint(7, 12)
                    pygame.draw.circle(surf, (28, 60, 32), (x + 2, y + 3), r)
                    pygame.draw.circle(surf, (40, 80, 42), (x, y), r)
                    pygame.draw.circle(surf, (56, 104, 56), (x - 3, y - 3), r // 2)
        return surf

    def update(self, dt):
        self.offset += SCROLL * dt
        while self.offset >= ROW_H:
            self.offset -= ROW_H
            self.rows.pop()
            self.rows.appendleft(self._new_row())

    def land_x(self):
        """A horizontal position on dry land at the top of the screen."""
        for _ in range(30):
            x = self.rng.uniform(40, WIDTH - 40)
            if abs(x - self.river) > 120:
                return x
        return 50.0 if self.river > WIDTH / 2 else WIDTH - 50.0

    def draw(self, surface):
        for i, row in enumerate(self.rows):
            surface.blit(row, (0, TOP + (i - 1) * ROW_H + int(self.offset)))


# ------------------------------------------------------------------ actors
class Enemy:
    def __init__(self, kind, x, y, **extra):
        self.kind, self.x, self.y = kind, float(x), float(y)
        self.hp, self.r, self.score, self.ground = SPECS[kind]
        self.vx = self.vy = 0.0
        self.t = 0.0
        self.fire = 1.0
        self.angle = math.pi / 2
        self.flash = 0.0
        self.drop = None
        self.shot = False
        self.x0 = x
        self.__dict__.update(extra)
        self.max_hp = self.hp


class Scene(BaseScene):
    ID = "rotor-storm"
    TITLE = "Rotor Storm"
    BLURB = "Vertical-scrolling gunship shooter. Hold CROSS to fire, SQUARE to bomb."
    ACCENT = (80, 220, 200)

    def new_game(self):
        self.score, self.lives, self.bombs, self.power, self.stage = 0, START_LIVES, START_BOMBS, 1, 1
        self.next_extra = EXTRA_LIFE_EVERY
        self.terrain = Terrain(self.rng)
        self.enemies, self.bullets, self.ebullets, self.items, self.sparks = [], [], [], [], []
        self.kills = self.helis = 0
        self.boss = None
        self.bomb_flash = 0.0
        self._start_stage()
        self._respawn()
        self.state = "play"

    def _start_stage(self):
        self.stage_time = 0.0
        self.spawn_t = 2.5
        self.warned = False
        self.clear_t = 0.0
        self.banner = ["STAGE %d" % self.stage, 2.5, TEXT]

    def _respawn(self):
        self.px, self.py = WIDTH / 2, BOTTOM - 90
        self.alive, self.dead_t, self.invuln, self.cool = True, 0.0, 2.5, 0.0
        self.ebullets.clear()
        self.effects.append(("light", LIGHT_FLY))

    # -- helpers
    def _aim(self, e, speed, n=1, spread=0.0, offset=0.0):
        base = math.atan2(self.py - e.y, self.px - e.x) + offset
        for i in range(n):
            a = base + (i - (n - 1) / 2) * spread
            self.ebullets.append([e.x, e.y, math.cos(a) * speed, math.sin(a) * speed])

    def _ring(self, e, speed, n, phase=0.0):
        for i in range(n):
            a = phase + i * math.tau / n
            self.ebullets.append([e.x, e.y, math.cos(a) * speed, math.sin(a) * speed])

    def _explode(self, x, y, size):
        for _ in range(int(6 + size / 4)):
            a = self.rng.uniform(0, math.tau)
            v = self.rng.uniform(10, size * 2.2)
            life = self.rng.uniform(0.35, 0.8)
            self.sparks.append([x, y, math.cos(a) * v, math.sin(a) * v, self.rng.uniform(3, size / 3 + 4), life, life])

    def add_score(self, pts):
        super().add_score(pts)
        while self.score >= self.next_extra:
            self.lives += 1
            self.next_extra += EXTRA_LIFE_EVERY
            self.banner = ["1UP", 1.5, GOLD]

    def bullet_speed(self):
        return 190 + 15 * min(self.stage, 6)

    # -- main update
    def step(self, dt, act, inp):
        self.terrain.update(dt)
        self.stage_time += dt
        if self.banner:
            self.banner[1] -= dt
            if self.banner[1] <= 0:
                self.banner = None
        self.bomb_flash = max(0.0, self.bomb_flash - dt)
        self._direct(dt)
        self._update_player(dt, act, inp)

        for b in self.bullets:
            b[0] += b[2] * dt
            b[1] += b[3] * dt
        self.bullets = [b for b in self.bullets if TOP - 20 < b[1] and -20 < b[0] < WIDTH + 20]
        for b in self.ebullets:
            b[0] += b[2] * dt
            b[1] += b[3] * dt
        self.ebullets = [b for b in self.ebullets if TOP - 20 < b[1] < BOTTOM + 20 and -20 < b[0] < WIDTH + 20]
        for e in self.enemies:
            self._update_enemy(e, dt)
        self.enemies = [e for e in self.enemies if e.hp > 0 and TOP - 260 < e.y < BOTTOM + 70
                        and -80 < e.x < WIDTH + 80]
        for it in self.items:
            it[3] += dt
            it[1] += 70 * dt
            it[0] += math.sin(it[3] * 3) * 40 * dt
        self.items = [it for it in self.items if it[1] < BOTTOM + 20]
        for s in self.sparks:
            s[0] += s[2] * dt
            s[1] += s[3] * dt + SCROLL * dt
            s[5] -= dt
        self.sparks = [s for s in self.sparks if s[5] > 0]
        self._collide()

    def _direct(self, dt):
        """Spawns waves, then the boss, then moves on to the next stage once it is down."""
        if self.clear_t:
            self.clear_t -= dt
            if self.clear_t <= 0:
                self.stage += 1
                self.clear_t = 0.0
                self._start_stage()
            return
        if self.stage_time < BOSS_AT:
            self.spawn_t -= dt
            if self.spawn_t <= 0:
                self._spawn_wave()
                self.spawn_t = max(0.8, 2.4 - 0.2 * self.stage) * self.rng.uniform(0.8, 1.2)
        elif not self.warned:
            self.warned = True
            self.banner = ["WARNING - FORTRESS APPROACHING", 3.0, (255, 120, 110)]
        elif self.boss is None and self.stage_time >= BOSS_AT + 3:
            hp = 260 + 120 * (self.stage - 1)
            self.boss = Enemy("boss", WIDTH / 2, TOP - 110, hp=hp, ring=3.0)
            self.enemies.append(self.boss)

    def _spawn_wave(self):
        rng, s = self.rng, self.stage
        roll = rng.random()
        if roll < 0.3:  # V formation of jets
            n = 3 + min(s, 3)
            x0 = rng.uniform(120, WIDTH - 120)
            vx = rng.choice([-50.0, 0.0, 50.0])
            for i in range(n):
                k = i - (n - 1) / 2
                self.enemies.append(Enemy("jet", x0 + k * 42, TOP - 30 - abs(k) * 34, vx=vx, vy=270 + 20 * s))
        elif roll < 0.55:
            for _ in range(1 + (s >= 2 and rng.random() < 0.5)):
                self.helis += 1
                self.enemies.append(Enemy("heli", rng.uniform(90, WIDTH - 90), TOP - 30,
                                          drop="P" if self.helis % 3 == 0 else None,
                                          fire=rng.uniform(1.2, 2.0)))
        elif roll < 0.85:
            for i in range(2 + (rng.random() < 0.5)):
                self.enemies.append(Enemy("tank", self.terrain.land_x(), TOP - 24 - i * 60,
                                          fire=rng.uniform(1.0, 2.0)))
        else:
            self.enemies.append(Enemy("turret", self.terrain.land_x(), TOP - 24))

    def _update_player(self, dt, act, inp):
        if not self.alive:
            self.dead_t -= dt
            if self.dead_t <= 0:
                if self.lives <= 0:
                    self.game_over()
                else:
                    self._respawn()
            return
        ax, ay = inp.axis()
        self.px = max(20, min(WIDTH - 20, self.px + ax * PLAYER_SPEED * dt))
        self.py = max(TOP + 30, min(BOTTOM - 24, self.py + ay * PLAYER_SPEED * dt))
        self.invuln = max(0.0, self.invuln - dt)
        self.cool -= dt
        if inp.fire_held() and self.cool <= 0:
            self.cool = 0.07 if self.power >= 4 else 0.09
            self._fire()
        if act.bomb and self.bombs > 0:
            self._bomb()

    def _fire(self):
        x, y, v = self.px, self.py - 22, 760
        shots = {1: [(-7, 0), (7, 0)],
                 2: [(-7, 0), (7, 0), (-10, -8), (10, 8)],
                 3: [(-10, 0), (0, 0), (10, 0), (-12, -12), (12, 12)],
                 4: [(-10, 0), (0, 0), (10, 0), (-12, -10), (12, 10), (-14, -22), (14, 22)]}[self.power]
        for dx, deg in shots:
            a = math.radians(deg) - math.pi / 2
            self.bullets.append([x + dx, y, math.cos(a) * v, math.sin(a) * v])

    def _bomb(self):
        self.bombs -= 1
        self.bomb_flash = 1.0
        self.invuln = max(self.invuln, 1.2)
        self.ebullets.clear()
        for e in self.enemies:
            if TOP - 10 < e.y < BOTTOM:
                self._damage(e, 40 if e.kind == "boss" else 12)
        self.effects.append(("rumble", 0.9, 0.6, 500))

    def _update_enemy(self, e, dt):
        e.t += dt
        e.fire -= dt
        e.flash = max(0.0, e.flash - dt)
        k = e.kind
        on_screen = e.y > TOP + 10
        if k == "jet":
            e.x += e.vx * dt
            e.y += e.vy * dt
            if not e.shot and e.y > TOP + 150:
                e.shot = True
                self._aim(e, self.bullet_speed() + 40)
        elif k == "heli":
            if e.t < 1.4:
                e.y += 150 * dt
            elif e.t < 9.0:
                e.x = e.x0 + 70 * math.sin((e.t - 1.4) * 1.3)
                if e.fire <= 0:
                    self._aim(e, self.bullet_speed(), n=3, spread=0.18)
                    e.fire = max(1.2, 2.3 - 0.15 * self.stage)
            else:
                e.y += 130 * dt
        elif k == "tank":
            e.y += (SCROLL + 12) * dt
            e.angle = math.atan2(self.py - e.y, self.px - e.x)
            if e.fire <= 0 and on_screen and e.y < BOTTOM - 60:
                self._aim(e, self.bullet_speed())
                e.fire = max(1.3, 2.2 - 0.1 * self.stage)
        elif k == "turret":
            e.y += SCROLL * dt
            e.angle += dt * 1.1
            if e.fire <= 0 and on_screen:
                self._ring(e, self.bullet_speed() * 0.8, 4 + min(self.stage, 4), e.angle)
                e.fire = 1.5
        elif k == "boss":
            if e.y < TOP + 120:
                e.y += 80 * dt
                e.fire, e.ring = 1.0, 2.5
                return
            angry = e.hp < e.max_hp / 2
            e.x = WIDTH / 2 + 170 * math.sin(e.t * (0.8 if angry else 0.55))
            e.ring -= dt
            if e.fire <= 0:
                self._aim(e, self.bullet_speed() + 20, n=5 if angry else 3, spread=0.2)
                e.fire = 0.9 if angry else 1.3
            if e.ring <= 0:
                self._ring(e, self.bullet_speed() * 0.75, 16 if angry else 12, e.t)
                e.ring = 2.2 if angry else 3.2

    def _damage(self, e, amount):
        if e.hp <= 0:
            return
        e.hp -= amount
        e.flash = 0.06
        if e.hp > 0:
            return
        self.kills += 1
        if e.kind == "boss":
            bonus = 5000 * self.stage
            self.add_score(bonus)
            for i in range(8):
                self._explode(e.x + self.rng.uniform(-80, 80), e.y + self.rng.uniform(-40, 40), 50)
            self.ebullets.clear()
            self.boss = None
            self.clear_t = 4.5
            self.banner = ["STAGE CLEAR   +%d" % bonus, 4.0, (150, 255, 190)]
            self.effects.append(("rumble", 1.0, 1.0, 900))
            return
        self.add_score(e.score)
        self._explode(e.x, e.y, 2.2 * e.r)
        self.effects.append(("rumble", 0.25, 0.4, 80))
        drop = e.drop or (self.kills % 14 == 0 and ("P" if self.power < MAX_POWER and self.rng.random() < 0.7 else "B"))
        if drop:
            self.items.append([e.x, e.y, drop, 0.0])

    def _collide(self):
        for b in self.bullets:
            for e in self.enemies:
                if e.hp > 0 and e.y > TOP - 10 and (b[0] - e.x) ** 2 + (b[1] - e.y) ** 2 < (e.r + 4) ** 2:
                    self._damage(e, 1)
                    b[1] = -1000  # spent
                    break
        self.bullets = [b for b in self.bullets if b[1] > -500]
        if not self.alive:
            return
        for it in self.items:
            if (it[0] - self.px) ** 2 + (it[1] - self.py) ** 2 < 26 ** 2:
                it[1] = BOTTOM + 100
                if it[2] == "P":
                    if self.power < MAX_POWER:
                        self.power += 1
                    else:
                        self.add_score(1000)
                else:
                    self.bombs = min(self.bombs + 1, 6)
                self.add_score(100)
                self.effects.append(("rumble", 0.1, 0.3, 60))
        if self.invuln > 0:
            return
        hit = any((b[0] - self.px) ** 2 + (b[1] - self.py) ** 2 < (PLAYER_R + 4) ** 2 for b in self.ebullets)
        hit = hit or any(not e.ground and e.hp > 0 and
                         (e.x - self.px) ** 2 + (e.y - self.py) ** 2 < (e.r * 0.7 + PLAYER_R) ** 2
                         for e in self.enemies)
        if hit:
            self.alive, self.dead_t = False, 1.6
            self.lives -= 1
            self.power = max(1, self.power - 1)
            self.bombs = max(self.bombs, START_BOMBS - 1)
            self._explode(self.px, self.py, 45)
            self.effects += [("rumble", 1.0, 1.0, 700), ("light", LIGHT_HURT)]

    # -- drawing
    def _shadow(self, x, y, w, h):
        sh = pygame.Surface((w, h), pygame.SRCALPHA)
        pygame.draw.ellipse(sh, (0, 0, 0, 70), sh.get_rect())
        self.screen.blit(sh, (x + 14 - w / 2, y + 24 - h / 2))

    def draw_game(self, inp):
        s, ui = self.screen, self.ui
        s.fill(BG)
        clip = s.get_clip()
        s.set_clip(pygame.Rect(0, TOP, WIDTH, BOTTOM - TOP))
        self.terrain.draw(s)

        for e in self.enemies:
            if e.ground:
                self._draw_ground(e)
        for e in self.enemies:
            if not e.ground:
                self._shadow(e.x, e.y, e.r * 2, e.r)
        if self.alive:
            self._shadow(self.px, self.py, 34, 14)

        for x, y, kind, t in self.items:
            colour = (255, 90, 80) if kind == "P" else (255, 190, 60)
            ui.blit_glow((int(x), int(y)), 22, colour, 110)
            pygame.draw.circle(s, colour, (int(x), int(y)), 12)
            pygame.draw.circle(s, (255, 255, 255), (int(x), int(y)), 12, 2)
            ui.text(ui.small, kind, (255, 255, 255), "center", (int(x), int(y) + 1))

        for x, y, vx, vy in self.bullets:
            pygame.draw.line(s, (255, 250, 170), (x, y), (x - vx * 0.014, y - vy * 0.014), 4)

        for e in self.enemies:
            if not e.ground:
                {"jet": self._draw_jet, "heli": self._draw_heli, "boss": self._draw_boss}[e.kind](e)

        if self.alive and not (self.invuln > 0 and int(self.t * 14) % 2):
            self._draw_player()

        for x, y, _, _ in self.ebullets:
            ui.blit_glow((int(x), int(y)), 10, (255, 110, 150), 120)
            pygame.draw.circle(s, (255, 170, 190), (int(x), int(y)), 5)
            pygame.draw.circle(s, (255, 255, 255), (int(x), int(y)), 2)

        for x, y, _, _, r, life, full in self.sparks:
            k = life / full
            colour = (255, int(120 + 120 * k), int(60 * k)) if k > 0.4 else (90, 85, 80)
            pygame.draw.circle(s, colour, (int(x), int(y)), max(1, int(r * (1.6 - k))))

        if self.bomb_flash > 0:
            k = 1 - self.bomb_flash
            flash = pygame.Surface((WIDTH, BOTTOM - TOP), pygame.SRCALPHA)
            flash.fill((255, 255, 230, int(150 * self.bomb_flash)))
            s.blit(flash, (0, TOP))
            pygame.draw.circle(s, (255, 255, 255), (int(self.px), int(self.py)), int(40 + 700 * k), 6)

        if self.boss and self.boss.y > TOP:
            frac = max(0.0, self.boss.hp / self.boss.max_hp)
            pygame.draw.rect(s, (40, 20, 25), (60, TOP + 8, WIDTH - 120, 10), border_radius=4)
            pygame.draw.rect(s, (255, 90, 90), (60, TOP + 8, int((WIDTH - 120) * frac), 10), border_radius=4)
        if self.banner:
            text, _, colour = self.banner
            ui.text(ui.medium, text, colour, "center", (WIDTH // 2, TOP + 230))
        s.set_clip(clip)

        ui.top_bar(self.score, self.high, "STAGE %d" % self.stage)
        fy = HEIGHT - FOOTER // 2
        for i in range(max(0, self.lives)):
            pygame.draw.circle(s, (60, 200, 180), (22 + i * 22, fy), 7)
            pygame.draw.line(s, (220, 230, 230), (14 + i * 22, fy - 7), (30 + i * 22, fy - 7), 2)
        bx = 30 + 22 * max(self.lives, 3)
        for i in range(self.bombs):
            pygame.draw.circle(s, (255, 190, 60), (bx + i * 20, fy), 7)
            ui.text(ui.small, "B", (60, 30, 0), "center", (bx + i * 20, fy + 1))
        ui.text(ui.small, "PWR " + "|" * self.power, DIM if self.power < MAX_POWER else GOLD,
                "midleft", (bx + 20 * max(self.bombs, 3) + 12, fy))

    def _rotor(self, x, y, radius, speed, colour):
        a = self.t * speed
        for k in (0, math.pi / 2):
            dx, dy = math.cos(a + k) * radius, math.sin(a + k) * radius
            pygame.draw.line(self.screen, colour, (x - dx, y - dy), (x + dx, y + dy), 3)
        pygame.draw.circle(self.screen, colour, (int(x), int(y)), 3)

    def _draw_player(self):
        s, x, y = self.screen, int(self.px), int(self.py)
        pygame.draw.rect(s, (30, 140, 125), (x - 2, y + 6, 5, 24))              # tail boom
        pygame.draw.line(s, (200, 210, 210), (x - 8, y + 28), (x + 8, y + 28), 2)  # tail rotor
        pygame.draw.rect(s, (40, 120, 110), (x - 17, y - 2, 34, 6), border_radius=3)  # stub wings
        for gx in (-15, 15):
            pygame.draw.rect(s, (230, 200, 60), (x + gx - 2, y - 7, 5, 10))
        pygame.draw.ellipse(s, (45, 190, 170), (x - 9, y - 18, 18, 30))         # fuselage
        pygame.draw.ellipse(s, (180, 240, 255), (x - 5, y - 16, 10, 11))         # canopy
        pygame.draw.line(s, (240, 200, 60), (x - 8, y + 4), (x + 8, y + 4), 2)
        self._rotor(x, y - 2, 25, 28, (215, 225, 225))

    def _draw_heli(self, e):
        s, x, y = self.screen, int(e.x), int(e.y)
        body = (255, 255, 255) if e.flash else (95, 100, 112)
        pygame.draw.rect(s, body, (x - 2, y - 30, 5, 24))
        pygame.draw.line(s, (180, 180, 180), (x - 7, y - 28), (x + 7, y - 28), 2)
        pygame.draw.ellipse(s, body, (x - 11, y - 14, 22, 30))
        pygame.draw.ellipse(s, (230, 90, 70), (x - 6, y + 2, 12, 11))
        pygame.draw.rect(s, (60, 64, 72), (x - 16, y - 2, 32, 5))
        self._rotor(x, y, 24, -24, (200, 200, 205))

    def _draw_jet(self, e):
        s, x, y = self.screen, e.x, e.y
        body = (255, 255, 255) if e.flash else (190, 75, 70)
        pygame.draw.polygon(s, body, [(x, y + 18), (x - 17, y - 8), (x - 5, y - 6), (x, y - 16),
                                      (x + 5, y - 6), (x + 17, y - 8)])
        pygame.draw.polygon(s, (120, 40, 40), [(x, y - 16), (x - 7, y - 20), (x + 7, y - 20)])
        pygame.draw.ellipse(s, (240, 220, 160), (x - 3, y + 2, 6, 9))

    def _draw_ground(self, e):
        s, x, y = self.screen, int(e.x), int(e.y)
        lit = e.flash > 0
        if e.kind == "tank":
            pygame.draw.rect(s, (40, 40, 36), (x - 17, y - 18, 8, 36), border_radius=2)
            pygame.draw.rect(s, (40, 40, 36), (x + 9, y - 18, 8, 36), border_radius=2)
            pygame.draw.rect(s, (255, 255, 255) if lit else (120, 112, 80), (x - 11, y - 15, 22, 30), border_radius=3)
            tip = (x + math.cos(e.angle) * 20, y + math.sin(e.angle) * 20)
            pygame.draw.line(s, (50, 48, 40), (x, y), tip, 5)
            pygame.draw.circle(s, (95, 90, 64), (x, y), 8)
        else:
            pygame.draw.circle(s, (70, 72, 76), (x, y), 21)
            pygame.draw.circle(s, (255, 255, 255) if lit else (132, 134, 140), (x, y), 17)
            for k in range(4):
                a = e.angle + k * math.pi / 2
                pygame.draw.line(s, (50, 52, 58), (x, y), (x + math.cos(a) * 22, y + math.sin(a) * 22), 5)
            pygame.draw.circle(s, (200, 60, 60), (x, y), 6)

    def _draw_boss(self, e):
        s, x, y = self.screen, int(e.x), int(e.y)
        hull = (255, 255, 255) if e.flash else (72, 78, 96)
        pygame.draw.ellipse(s, (50, 54, 66), (x - 100, y - 46, 200, 92))
        pygame.draw.rect(s, hull, (x - 86, y - 40, 172, 80), border_radius=18)
        for dx in (-60, -20, 20, 60):
            pygame.draw.line(s, (52, 56, 70), (x + dx, y - 38), (x + dx, y + 38), 2)
        for side in (-1, 1):  # engine pods with props
            px = x + side * 104
            pygame.draw.ellipse(s, (60, 64, 78), (px - 14, y - 26, 28, 52))
            self._rotor(px, y - 10, 16, 30 * side, (190, 190, 200))
        pulse = 0.5 + 0.5 * math.sin(self.t * 6)
        self.ui.blit_glow((x, y), 34, (255, 60, 60), int(90 + 80 * pulse))
        pygame.draw.circle(s, (255, int(80 + 80 * pulse), 80), (x, y), 12)
        for dx in (-55, 55):
            a = math.atan2(self.py - y, self.px - (x + dx))
            pygame.draw.circle(s, (100, 104, 120), (x + dx, y + 16), 11)
            pygame.draw.line(s, (40, 42, 50), (x + dx, y + 16),
                             (x + dx + math.cos(a) * 20, y + 16 + math.sin(a) * 20), 5)

    @staticmethod
    def draw_icon(surface, rect, t):
        pygame.draw.rect(surface, (52, 92, 50), rect)
        rx = rect.centerx + 20
        pygame.draw.polygon(surface, (38, 82, 140), [(rx - 14, rect.top), (rx + 14, rect.top),
                                                     (rx + 4, rect.bottom), (rx - 24, rect.bottom)])
        x, y = rect.centerx - 10 + int(10 * math.sin(t * 1.5)), rect.centery + 22
        for k in range(3):
            by = y - 24 - ((t * 260 + k * 30) % 80)
            pygame.draw.line(surface, (255, 250, 170), (x - 6, by), (x - 6, by - 8), 3)
            pygame.draw.line(surface, (255, 250, 170), (x + 6, by), (x + 6, by - 8), 3)
        pygame.draw.rect(surface, (30, 140, 125), (x - 2, y + 6, 5, 20))
        pygame.draw.ellipse(surface, (45, 190, 170), (x - 9, y - 16, 18, 28))
        pygame.draw.ellipse(surface, (180, 240, 255), (x - 5, y - 14, 10, 10))
        a = t * 20
        for k in (0, math.pi / 2):
            dx, dy = math.cos(a + k) * 22, math.sin(a + k) * 22
            pygame.draw.line(surface, (215, 225, 225), (x - dx, y - dy), (x + dx, y + dy), 3)
        jx, jy = rect.centerx + 30, rect.top + 26
        pygame.draw.polygon(surface, (190, 75, 70), [(jx, jy + 14), (jx - 13, jy - 6), (jx, jy - 12), (jx + 13, jy - 6)])
