"""Shared pieces for the arcade: controller/keyboard input, DualShock 4 lightbar, high scores,
UI helpers and the base class every game scene builds on."""

import glob
import json
import math
import os
import random

import pygame

try:
    from pygame._sdl2 import controller as sdl_controller
except ImportError:  # older pygame: fall back to the raw joystick API
    sdl_controller = None

WIDTH, HEIGHT = 672, 752   # every screen in the arcade uses this logical size
HUD_TOP, FOOTER = 48, 36

BG = (6, 10, 18)
TEXT = (235, 240, 225)
DIM = (130, 150, 140)
GOLD = (255, 220, 120)
OK = (90, 220, 130)
BAD = (255, 120, 110)

LIGHT_HURT = (255, 0, 0)
LIGHT_DEFAULT = (0, 0, 128)


# ------------------------------------------------------------------ high scores
def high_score_path(game_id):
    base = os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share"))
    return os.path.join(base, game_id, "highscore.json")


def load_high(path):
    try:
        with open(path) as fh:
            return int(json.load(fh).get("high", 0))
    except (OSError, ValueError, AttributeError):
        return 0


def save_high(path, value):
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as fh:
            json.dump({"high": value}, fh)
    except OSError:
        pass


# ------------------------------------------------------------------ input
class Actions:
    """Buttons pressed this frame (edge-triggered)."""

    def __init__(self, **pressed):
        self.confirm = self.pause = self.back = self.fullscreen = self.bomb = False
        self.l1 = self.r1 = self.roll = False
        self.select = None  # number key pressed (0-based), for direct weapon selection
        for key, value in pressed.items():
            setattr(self, key, value)


class Input:
    """DualShock 4 (via SDL's game-controller API, or raw joystick as fallback) plus keyboard.
    Cross = confirm (and fire while held), Circle = back, Options = pause, Square = bomb."""

    def __init__(self):
        self.ctrl = None
        self.joy = None
        self.name = None
        self.prev = {}
        self.cur = {}
        pygame.joystick.init()
        if sdl_controller:
            sdl_controller.init()
        self._open_any()

    @property
    def connected(self):
        return self.ctrl is not None or self.joy is not None

    def _open_any(self):
        for i in range(pygame.joystick.get_count()):
            self._open(i)

    def _open(self, index):
        if self.connected:
            return
        try:
            if sdl_controller and sdl_controller.is_controller(index):
                self.ctrl = sdl_controller.Controller(index)
                self.name = getattr(self.ctrl, "name", None) or "Game controller"
            else:
                self.joy = pygame.joystick.Joystick(index)
                self.joy.init()
                self.name = self.joy.get_name()
        except pygame.error:
            self.ctrl = self.joy = None
        # ignore buttons held while connecting
        self.prev = {"confirm": True, "back": True, "pause": True, "bomb": True, "l1": True, "r1": True}

    def handle_event(self, ev, act):
        if ev.type == pygame.JOYDEVICEADDED:
            self._open(ev.device_index)
        elif ev.type == pygame.JOYDEVICEREMOVED:
            if self.ctrl and not self.ctrl.attached():
                self.ctrl = None
            if self.joy and self.joy.get_instance_id() == ev.instance_id:
                self.joy = None
            if not self.connected:
                self.name = None
                self._open_any()
        elif ev.type == pygame.KEYDOWN:
            if ev.key in (pygame.K_RETURN, pygame.K_SPACE, pygame.K_KP_ENTER):
                act.confirm = True
            elif ev.key == pygame.K_ESCAPE:
                act.pause = act.back = True
            elif ev.key == pygame.K_p:
                act.pause = True
            elif ev.key == pygame.K_BACKSPACE:
                act.back = True
            elif ev.key == pygame.K_F11:
                act.fullscreen = True
            elif ev.key in (pygame.K_x, pygame.K_k):
                act.bomb = True
            elif ev.key == pygame.K_e:
                act.confirm = True
            elif ev.key == pygame.K_q:
                act.l1 = True
            elif ev.key in (pygame.K_LSHIFT, pygame.K_c):
                act.roll = True
            elif ev.key in (pygame.K_1, pygame.K_2, pygame.K_3, pygame.K_4):
                act.select = ev.key - pygame.K_1

    def _buttons(self):
        if self.ctrl:
            c = self.ctrl
            return {"confirm": c.get_button(pygame.CONTROLLER_BUTTON_A),     # Cross
                    "back": c.get_button(pygame.CONTROLLER_BUTTON_B),        # Circle
                    "pause": c.get_button(pygame.CONTROLLER_BUTTON_START),   # Options
                    "bomb": c.get_button(pygame.CONTROLLER_BUTTON_X),        # Square
                    "l1": c.get_button(pygame.CONTROLLER_BUTTON_LEFTSHOULDER),
                    "r1": c.get_button(pygame.CONTROLLER_BUTTON_RIGHTSHOULDER)}
        if self.joy:  # Linux hid_playstation button order
            n = self.joy.get_numbuttons()

            def btn(i):
                return i < n and self.joy.get_button(i)
            return {"confirm": btn(0), "back": btn(1), "pause": btn(9), "bomb": btn(3),
                    "l1": btn(4), "r1": btn(5)}
        return {}

    def sticks(self):
        """(lx, ly, rx, ry) analog sticks in -1..1 with a deadzone; y points down."""
        raw = [0.0, 0.0, 0.0, 0.0]
        try:
            if self.ctrl:
                c = self.ctrl
                raw = [c.get_axis(a) / 32767.0 for a in (
                    pygame.CONTROLLER_AXIS_LEFTX, pygame.CONTROLLER_AXIS_LEFTY,
                    pygame.CONTROLLER_AXIS_RIGHTX, pygame.CONTROLLER_AXIS_RIGHTY)]
            elif self.joy and self.joy.get_numaxes() >= 5:
                raw = [self.joy.get_axis(a) for a in (0, 1, 3, 4)]
        except pygame.error:
            pass
        out = []
        for v in raw:
            v = max(-1.0, min(1.0, v))
            out.append(0.0 if abs(v) < 0.15 else (abs(v) - 0.15) / 0.85 * (1 if v > 0 else -1))
        return tuple(out)

    def shoot_held(self):
        """R2 trigger or Square on the pad; Ctrl or left mouse button on the keyboard."""
        trigger = 0.0
        try:
            if self.ctrl:
                trigger = self.ctrl.get_axis(pygame.CONTROLLER_AXIS_TRIGGERRIGHT) / 32767.0
            elif self.joy and self.joy.get_numaxes() >= 6:
                trigger = (self.joy.get_axis(5) + 1) / 2  # evdev triggers rest at -1
        except pygame.error:
            pass
        keys = pygame.key.get_pressed()
        mouse = pygame.mouse.get_pressed()[0] if pygame.display.get_init() else False
        return bool(trigger > 0.35 or self.cur.get("bomb") or keys[pygame.K_LCTRL]
                    or keys[pygame.K_RCTRL] or mouse)

    def poll(self, act):
        try:
            cur = self._buttons()
        except pygame.error:
            cur = {}
        for key, down in cur.items():
            if down and not self.prev.get(key):
                setattr(act, key, True)
        self.prev = self.cur = cur

    HELD_KEYS = {"confirm": (pygame.K_SPACE, pygame.K_RETURN), "l1": (pygame.K_r,),
                 "bomb": (pygame.K_x, pygame.K_k)}

    def held(self, name):
        """Is this button held right now? (pad button or its keyboard equivalent)"""
        keys = pygame.key.get_pressed()
        return bool(self.cur.get(name) or any(keys[k] for k in self.HELD_KEYS.get(name, ())))

    def fire_held(self):
        keys = pygame.key.get_pressed()
        return bool(self.cur.get("confirm") or keys[pygame.K_SPACE] or keys[pygame.K_z] or keys[pygame.K_j])

    def axis(self):
        """Analog movement (x, y) with length <= 1; d-pad and keys give full-speed 8-way."""
        hat, stick = self._raw()
        if hat != (0, 0):
            x, y = hat
        elif math.hypot(*stick) > 0.2:
            mag = math.hypot(*stick)
            scale = min(1.0, (mag - 0.2) / 0.7) / mag
            x, y = stick[0] * scale, stick[1] * scale
        else:
            keys = pygame.key.get_pressed()
            x = (keys[pygame.K_RIGHT] or keys[pygame.K_d]) - (keys[pygame.K_LEFT] or keys[pygame.K_a])
            y = (keys[pygame.K_DOWN] or keys[pygame.K_s]) - (keys[pygame.K_UP] or keys[pygame.K_w])
        mag = math.hypot(x, y)
        return (x / mag, y / mag) if mag > 1 else (float(x), float(y))

    def _raw(self):
        """(d-pad as (x, y) in -1..1 ints, left stick as (x, y) floats), y pointing down."""
        hat, stick = (0, 0), (0.0, 0.0)
        try:
            if self.ctrl:
                c = self.ctrl
                hat = (c.get_button(pygame.CONTROLLER_BUTTON_DPAD_RIGHT)
                       - c.get_button(pygame.CONTROLLER_BUTTON_DPAD_LEFT),
                       c.get_button(pygame.CONTROLLER_BUTTON_DPAD_DOWN)
                       - c.get_button(pygame.CONTROLLER_BUTTON_DPAD_UP))
                stick = (c.get_axis(pygame.CONTROLLER_AXIS_LEFTX) / 32767.0,
                         c.get_axis(pygame.CONTROLLER_AXIS_LEFTY) / 32767.0)
            elif self.joy:
                if self.joy.get_numhats():
                    hx, hy = self.joy.get_hat(0)
                    hat = (hx, -hy)
                if self.joy.get_numaxes() >= 2:
                    stick = (self.joy.get_axis(0), self.joy.get_axis(1))
        except pygame.error:
            pass
        return hat, stick

    def direction(self):
        """One of the four directions as (dx, dy), or None."""
        hat, stick = self._raw()
        if hat != (0, 0):
            return (hat[0], 0) if hat[0] else (0, hat[1])
        if max(abs(stick[0]), abs(stick[1])) > 0.5:
            if abs(stick[0]) > abs(stick[1]):
                return (1 if stick[0] > 0 else -1, 0)
            return (0, 1 if stick[1] > 0 else -1)
        keys = pygame.key.get_pressed()
        for d, k1, k2 in (((0, -1), pygame.K_UP, pygame.K_w), ((0, 1), pygame.K_DOWN, pygame.K_s),
                          ((-1, 0), pygame.K_LEFT, pygame.K_a), ((1, 0), pygame.K_RIGHT, pygame.K_d)):
            if keys[k1] or keys[k2]:
                return d
        return None

    def axis_x(self):
        """Horizontal steering in -1..1 (analog on the stick, full on d-pad/keys)."""
        hat, stick = self._raw()
        if hat[0]:
            return float(hat[0])
        if abs(stick[0]) > 0.15:
            return max(-1.0, min(1.0, (abs(stick[0]) - 0.15) / 0.85 * (1 if stick[0] > 0 else -1)))
        keys = pygame.key.get_pressed()
        return float((keys[pygame.K_RIGHT] or keys[pygame.K_d]) - (keys[pygame.K_LEFT] or keys[pygame.K_a]))

    def rumble(self, low, high, ms):
        dev = self.ctrl or self.joy
        if dev:
            try:
                dev.rumble(low, high, ms)
            except (AttributeError, pygame.error):
                pass


class Lightbar:
    """Sets the DualShock 4 lightbar via the kernel LED interface. Needs write access to
    /sys/class/leds/*:rgb:indicator (see packaging/99-firefly-maze.rules); silently skipped otherwise."""

    def __init__(self):
        self.last = None

    def set(self, rgb):
        if rgb == self.last:
            return
        self.last = rgb
        for led in glob.glob("/sys/class/leds/*:rgb:indicator"):
            try:
                with open(os.path.join(led, "multi_intensity"), "w") as fh:
                    fh.write("%d %d %d" % rgb)
                with open(os.path.join(led, "brightness"), "w") as fh:
                    fh.write("255")
            except OSError:
                pass


def apply_effects(effects, inp, lightbar):
    for fx in effects:
        if fx[0] == "rumble":
            inp.rumble(*fx[1:])
        else:
            lightbar.set(fx[1])
    effects.clear()


# ------------------------------------------------------------------ UI
class UI:
    def __init__(self, screen):
        self.screen = screen
        self.small = pygame.font.Font(None, 24)
        self.medium = pygame.font.Font(None, 34)
        self.large = pygame.font.Font(None, 76)
        self._glows = {}

    def text(self, font, msg, colour, anchor="center", pos=(0, 0)):
        surf = font.render(msg, True, colour)
        rect = surf.get_rect(**{anchor: pos})
        self.screen.blit(surf, rect)
        return rect

    def glow(self, radius, colour, peak):
        key = (radius, colour, peak)
        if key not in self._glows:
            surf = pygame.Surface((radius * 2, radius * 2), pygame.SRCALPHA)
            for r in range(radius, 0, -1):
                alpha = int(peak * (1 - r / radius) ** 1.6)
                pygame.draw.circle(surf, (*colour, alpha), (radius, radius), r)
            self._glows[key] = surf
        return self._glows[key]

    def blit_glow(self, centre, radius, colour, peak):
        self.screen.blit(self.glow(radius, colour, peak), (centre[0] - radius, centre[1] - radius))

    def panel(self, height, edge=(60, 150, 100)):
        w = WIDTH - 80
        panel = pygame.Surface((w, height), pygame.SRCALPHA)
        panel.fill((4, 10, 14, 225))
        pygame.draw.rect(panel, edge, panel.get_rect(), 2, border_radius=10)
        top = HUD_TOP + (HEIGHT - HUD_TOP - FOOTER - height) // 2
        self.screen.blit(panel, (40, top))
        return top

    def controller_status(self, inp):
        fy = HEIGHT - FOOTER // 2
        colour = OK if inp.connected else DIM
        label = (inp.name or "Controller")[:34] if inp.connected else "No controller - keyboard"
        rect = self.text(self.small, label, colour, "midright", (WIDTH - 14, fy))
        pygame.draw.circle(self.screen, colour, (rect.left - 12, fy), 5, 0 if inp.connected else 1)

    def top_bar(self, score, high, right_label):
        self.text(self.medium, "SCORE %d" % score, TEXT, "midleft", (20, HUD_TOP // 2))
        self.text(self.medium, "HIGH %d" % high, GOLD, "center", (WIDTH // 2, HUD_TOP // 2))
        self.text(self.medium, right_label, TEXT, "midright", (WIDTH - 20, HUD_TOP // 2))


# ------------------------------------------------------------------ scene base
class BaseScene:
    """A game the launcher can run. Subclasses set ID/TITLE/BLURB/ACCENT and implement
    new_game(), step(dt, act, inp) for the playing states, draw_game(inp) and draw_icon()."""

    ID = TITLE = BLURB = ""
    ACCENT = (255, 255, 255)

    def __init__(self, screen, rng=None, high_path=None):
        self.screen = screen
        self.ui = UI(screen) if screen is not None else None
        self.rng = rng or random.Random()
        self.high_path = high_path or high_score_path(self.ID)
        self.high = load_high(self.high_path)
        self.effects = []
        self.done = False
        self.t = 0.0
        self.score = 0
        self.state, self.timer = "play", 0.0
        self._resume = "play"
        self.new_game()

    @classmethod
    def best(cls):
        return load_high(high_score_path(cls.ID))

    # -- flow shared by every game: pause menu and game-over screen
    def update(self, dt, act, inp):
        self.t += dt
        if self.state == "paused":
            if act.pause or act.confirm:
                self.state = self._resume
            elif act.back:
                self.finish()
            return
        if self.state == "over":
            self.timer -= dt
            if self.timer <= 0:
                if act.confirm:
                    self.new_game()
                elif act.back:
                    self.finish()
            return
        if act.pause:
            self._resume, self.state = self.state, "paused"
            return
        self.step(dt, act, inp)

    def add_score(self, pts):
        self.score += pts
        self.high = max(self.high, self.score)

    def game_over(self):
        self.state, self.timer = "over", 1.0
        save_high(self.high_path, self.high)
        self.effects += [("rumble", 1.0, 1.0, 600), ("light", LIGHT_HURT)]

    def close(self):
        save_high(self.high_path, self.high)

    def finish(self):
        self.close()
        self.done = True

    def draw(self, inp):
        self.draw_game(inp)
        self.ui.controller_status(inp)
        mid = WIDTH // 2
        if self.state == "paused":
            top = self.ui.panel(150)
            self.ui.text(self.ui.large, "PAUSED", TEXT, "center", (mid, top + 50))
            self.ui.text(self.ui.small, "OPTIONS / CROSS: resume     CIRCLE: back to menu", DIM, "center", (mid, top + 110))
        elif self.state == "over":
            top = self.ui.panel(170)
            self.ui.text(self.ui.large, "GAME OVER", BAD, "center", (mid, top + 50))
            self.ui.text(self.ui.medium, "Score %d" % self.score, TEXT, "center", (mid, top + 100))
            if self.timer <= 0:
                self.ui.text(self.ui.small, "CROSS: play again     CIRCLE: back to menu", DIM, "center", (mid, top + 140))

    # -- to implement
    def new_game(self):
        raise NotImplementedError

    def step(self, dt, act, inp):
        raise NotImplementedError

    def draw_game(self, inp):
        raise NotImplementedError

    @staticmethod
    def draw_icon(surface, rect, t):
        pass
