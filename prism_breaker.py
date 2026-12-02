"""Prism Breaker - steer the paddle, keep the ball in play and shatter every crystal.
Where the ball lands on the paddle sets its angle; each level brings a new layout."""

import math

import pygame

from common import BG, DIM, FOOTER, HEIGHT, HUD_TOP, TEXT, WIDTH, BaseScene

FIELD = pygame.Rect(16, HUD_TOP + 8, WIDTH - 32, HEIGHT - HUD_TOP - FOOTER - 8)
BRICK_COLS, BRICK_W, BRICK_H = 10, 64, 24
BRICK_TOP = FIELD.top + 56
PADDLE_W, PADDLE_H, PADDLE_SPEED = 104, 14, 600
PADDLE_Y = FIELD.bottom - 40
BALL_R = 7
START_LIVES = 3
ROW_COLOURS = [(255, 90, 110), (255, 160, 80), (250, 220, 90), (110, 230, 140),
               (90, 200, 255), (130, 140, 255), (200, 120, 255), (255, 120, 200), (200, 200, 220)]
LIGHT_BALL = (40, 160, 255)


def layout(level):
    """{(col, row): hit points} for a level; three shapes that cycle and get tougher."""
    bricks = {}
    shape = (level - 1) % 3
    rows = 6 + min(level - 1, 3)
    for r in range(rows):
        for c in range(BRICK_COLS):
            if shape == 1 and (c + r) % 2 and r >= 2:
                continue
            if shape == 2 and abs(c - 4.5) > r + 0.5:
                continue
            hp = 1 + (level >= 2 and r == 0) + (level >= 4 and r <= 1) + (level >= 6 and r <= 2)
            bricks[(c, r)] = hp
    return bricks


def brick_rect(cell):
    c, r = cell
    return pygame.Rect(FIELD.left + c * BRICK_W, BRICK_TOP + r * BRICK_H, BRICK_W, BRICK_H)


class Scene(BaseScene):
    ID = "prism-breaker"
    TITLE = "Prism Breaker"
    BLURB = "Bounce the ball off your paddle and shatter every crystal."
    ACCENT = (90, 200, 255)

    def new_game(self):
        self.score, self.lives, self.level = 0, START_LIVES, 1
        self._start_level()

    def _start_level(self):
        self.bricks = layout(self.level)
        self.max_hp = dict(self.bricks)
        self.shards = []
        self.paddle_x = FIELD.centerx
        self._serve()

    def _serve(self):
        self.state = "serve"
        self.ball = [float(self.paddle_x), float(PADDLE_Y - BALL_R - 1)]
        self.vel = [0.0, 0.0]
        self.speed = min(360 + 30 * (self.level - 1), 520)
        self.effects.append(("light", LIGHT_BALL))

    def _launch(self):
        angle = math.radians(self.rng.uniform(-25, 25))
        self.vel = [self.speed * math.sin(angle), -self.speed * math.cos(angle)]
        self.state = "play"

    def step(self, dt, act, inp):
        self.shards = [[x + vx * dt, y + vy * dt, vx, vy + 600 * dt, col, ttl - dt]
                       for x, y, vx, vy, col, ttl in self.shards if ttl - dt > 0]
        if self.state == "clear":
            self.timer -= dt
            if self.timer <= 0:
                self.level += 1
                self._start_level()
            return
        half = PADDLE_W // 2
        self.paddle_x += inp.axis_x() * PADDLE_SPEED * dt
        self.paddle_x = max(FIELD.left + half, min(FIELD.right - half, self.paddle_x))
        if self.state == "serve":
            self.ball = [float(self.paddle_x), float(PADDLE_Y - BALL_R - 1)]
            if act.confirm:
                self._launch()
            return
        n = int(self.speed * dt / 4) + 1  # sub-steps so the ball never skips a brick
        for _ in range(n):
            if self._move(dt / n) or self.state != "play":
                break

    def _move(self, h):
        """Advance the ball one sub-step. Returns True when the ball was lost."""
        for axis in (0, 1):
            self.ball[axis] += self.vel[axis] * h
            bx, by = self.ball
            if axis == 0 and (bx - BALL_R < FIELD.left or bx + BALL_R > FIELD.right):
                self.ball[0] = min(max(bx, FIELD.left + BALL_R), FIELD.right - BALL_R)
                self.vel[0] = -self.vel[0]
            if axis == 1 and by - BALL_R < FIELD.top:
                self.ball[1] = FIELD.top + BALL_R
                self.vel[1] = abs(self.vel[1])
            ball = pygame.Rect(int(self.ball[0] - BALL_R), int(self.ball[1] - BALL_R), BALL_R * 2, BALL_R * 2)
            for cell in list(self.bricks):
                if ball.colliderect(brick_rect(cell)):
                    self.ball[axis] -= self.vel[axis] * h
                    self.vel[axis] = -self.vel[axis]
                    self._hit(cell)
                    break
        bx, by = self.ball
        paddle = pygame.Rect(int(self.paddle_x - PADDLE_W / 2), PADDLE_Y, PADDLE_W, PADDLE_H)
        if self.vel[1] > 0 and paddle.colliderect((bx - BALL_R, by - BALL_R, 2 * BALL_R, 2 * BALL_R)):
            offset = max(-1.0, min(1.0, (bx - self.paddle_x) / (PADDLE_W / 2)))
            angle = math.radians(60 * offset)
            self.vel = [self.speed * math.sin(angle), -self.speed * math.cos(angle)]
            self.ball[1] = PADDLE_Y - BALL_R - 1
            self.effects.append(("rumble", 0.1, 0.2, 40))
        if by - BALL_R > FIELD.bottom:
            self.lives -= 1
            if self.lives <= 0:
                self.game_over()
            else:
                self.effects.append(("rumble", 0.8, 0.8, 350))
                self._serve()
            return True
        return False

    def _hit(self, cell):
        self.bricks[cell] -= 1
        self.add_score(10)
        if self.bricks[cell] > 0:
            return
        del self.bricks[cell]
        rows = max(r for _, r in self.max_hp) + 1
        self.add_score(10 * (rows - cell[1]))
        rect = brick_rect(cell)
        colour = ROW_COLOURS[cell[1] % len(ROW_COLOURS)]
        for i in range(6):
            vx = self.rng.uniform(-140, 140)
            self.shards.append([rect.centerx, rect.centery, vx, self.rng.uniform(-200, 0), colour, 0.6])
        self.effects.append(("rumble", 0.2, 0.3, 60))
        self.speed = min(self.speed + 3, 640)
        norm = math.hypot(*self.vel) or 1
        self.vel = [v * self.speed / norm for v in self.vel]
        if not self.bricks:
            self.state, self.timer = "clear", 1.5
            self.effects.append(("rumble", 0.4, 0.4, 300))

    # -- drawing
    def draw_game(self, inp):
        s, ui = self.screen, self.ui
        s.fill(BG)
        pygame.draw.rect(s, (12, 16, 30), FIELD)
        pygame.draw.rect(s, (70, 110, 170), FIELD, 3, border_radius=6)

        for cell, hp in self.bricks.items():
            rect = brick_rect(cell).inflate(-4, -4)
            base = ROW_COLOURS[cell[1] % len(ROW_COLOURS)]
            fade = 0.55 + 0.45 * hp / self.max_hp[cell]
            colour = tuple(int(v * fade) for v in base)
            pygame.draw.rect(s, colour, rect, border_radius=4)
            pygame.draw.line(s, tuple(min(255, v + 70) for v in colour),
                             (rect.left + 3, rect.top + 2), (rect.right - 4, rect.top + 2), 2)
            if hp > 1:
                pygame.draw.rect(s, (255, 255, 255), rect, 1, border_radius=4)

        for x, y, _, _, colour, ttl in self.shards:
            size = max(1, int(6 * ttl / 0.6))
            pygame.draw.rect(s, colour, (int(x), int(y), size, size))

        paddle = pygame.Rect(int(self.paddle_x - PADDLE_W / 2), PADDLE_Y, PADDLE_W, PADDLE_H)
        ui.blit_glow(paddle.center, 60, (90, 200, 255), 40)
        pygame.draw.rect(s, (200, 235, 255), paddle, border_radius=7)
        pygame.draw.rect(s, (90, 200, 255), paddle.inflate(-30, -8), border_radius=3)

        if self.state != "over":
            ball = (int(self.ball[0]), int(self.ball[1]))
            ui.blit_glow(ball, 22, (255, 255, 220), 120)
            pygame.draw.circle(s, (255, 255, 235), ball, BALL_R)

        ui.top_bar(self.score, self.high, "LEVEL %d" % self.level)
        fy = HEIGHT - FOOTER // 2
        for i in range(max(0, self.lives)):
            pygame.draw.rect(s, (200, 235, 255), (20 + i * 34, fy - 4, 26, 8), border_radius=4)
        mid = (WIDTH // 2, PADDLE_Y - 90)
        if self.state == "serve":
            ui.text(ui.medium, "Press CROSS to launch", TEXT, "center", mid)
            ui.text(ui.small, "Steer with the left stick or D-pad", DIM, "center", (mid[0], mid[1] + 30))
        elif self.state == "clear":
            ui.text(ui.medium, "LEVEL CLEAR!", (150, 255, 190), "center", mid)

    @staticmethod
    def draw_icon(surface, rect, t):
        for r in range(3):
            for c in range(4):
                b = pygame.Rect(rect.left + 8 + c * 26, rect.top + 14 + r * 14, 24, 12)
                pygame.draw.rect(surface, ROW_COLOURS[r], b, border_radius=3)
        bx = rect.centerx + int(30 * math.sin(t * 2.2))
        by = rect.centery + 18 - int(abs(18 * math.cos(t * 3.1)))
        pygame.draw.circle(surface, (255, 255, 235), (bx, by), 6)
        pygame.draw.rect(surface, (200, 235, 255), (rect.centerx - 26 + int(20 * math.sin(t * 2.2)),
                                                     rect.bottom - 20, 52, 9), border_radius=4)
