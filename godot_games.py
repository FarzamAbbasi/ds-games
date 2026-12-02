"""Launcher cards for games built with Godot (ember_vale/).

The game runs as a separate Godot process in its own fullscreen window. The menu waits for it,
ignoring the controller meanwhile (both programs read the same pad), and returns when it exits."""

import json
import math
import os
import shutil
import subprocess

import pygame

from common import BAD, BG, DIM, GOLD, HEIGHT, TEXT, UI, WIDTH

HERE = os.path.dirname(os.path.abspath(__file__))


def godot_binary():
    for cand in (os.environ.get("GODOT"), shutil.which("godot"), shutil.which("godot4"),
                 os.path.expanduser("~/.local/bin/godot")):
        if cand and os.path.isfile(cand) and os.access(cand, os.X_OK):
            return cand
    return None


def _clock(t):
    return "%d:%04.1f" % (int(t) // 60, t % 60)


class GodotScene:
    """Scene adapter: start the Godot project, wait for it to finish."""

    ID = TITLE = BLURB = PROJECT = APP_NAME = ""
    ACCENT = (255, 255, 255)
    FLAGS = ("--fullscreen",)

    def __init__(self, screen, command=None):
        self.screen = screen
        self.ui = UI(screen) if screen is not None else None
        self.effects = []
        self.done = False
        self.t = 0.0
        self.error = None
        self.proc = None
        if command is None:
            exe = godot_binary()
            if exe is None:
                self.error = "Godot 4 was not found. Install it or set GODOT=/path/to/godot."
                return
            command = [exe, "--path", os.path.join(HERE, self.PROJECT), *self.FLAGS]
        try:
            self.proc = subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError as exc:
            self.error = "Could not start the game: %s" % exc

    @classmethod
    def best_path(cls):
        base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
        return os.path.join(base, "godot", "app_userdata", cls.APP_NAME, "best_time.json")

    @classmethod
    def best(cls):
        return 0

    @classmethod
    def best_label(cls):
        try:
            with open(cls.best_path()) as f:
                best = float(json.load(f).get("best", 0))
        except (OSError, ValueError, AttributeError):
            return None
        return "BEST TIME %s" % _clock(best) if best > 0 else None

    def update(self, dt, act, inp):
        self.t += dt
        if self.error:
            if act.back or act.confirm:
                self.done = True
            return
        if self.proc.poll() is not None:
            self.done = True

    def close(self):
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(3)
            except subprocess.TimeoutExpired:
                self.proc.kill()

    def draw(self, inp):
        s, ui = self.screen, self.ui
        s.fill(BG)
        ui.blit_glow((WIDTH // 2, HEIGHT // 2 - 40), 260, self.ACCENT, 30)
        ui.text(ui.large, self.TITLE.upper(), self.ACCENT, "center", (WIDTH // 2, HEIGHT // 2 - 60))
        if self.error:
            ui.text(ui.small, self.error, BAD, "center", (WIDTH // 2, HEIGHT // 2 + 10))
            ui.text(ui.small, "CIRCLE: back to the menu", DIM, "center", (WIDTH // 2, HEIGHT // 2 + 50))
            return
        dots = "." * (1 + int(self.t * 2) % 3)
        ui.text(ui.medium, "Running in its own window" + dots, TEXT, "center", (WIDTH // 2, HEIGHT // 2 + 10))
        ui.text(ui.small, "Quit from the game's pause menu (Options, then Circle) to come back here.",
                DIM, "center", (WIDTH // 2, HEIGHT // 2 + 50))


class EmberVale(GodotScene):
    ID = "ember_vale"
    TITLE = "Ember Vale"
    BLURB = "3D flight through a valley at dusk. Relight the beacons."
    ACCENT = (255, 170, 90)
    PROJECT = "ember_vale"
    APP_NAME = "Ember Vale"

    @staticmethod
    def draw_icon(surface, rect, t):
        # Dusk sky, ridge line, lake, and a glowing beacon with its light pillar.
        for y in range(rect.top, rect.bottom):
            k = (y - rect.top) / rect.height
            surface.fill((int(40 + 150 * k), int(30 + 70 * k), int(70 + 20 * k)), (rect.left, y, rect.width, 1))
        ridge = [(rect.left, rect.top + 70)]
        for i in range(9):
            x = rect.left + i * rect.width / 8
            ridge.append((x, rect.top + 58 + 12 * math.sin(i * 1.7)))
        ridge += [(rect.right, rect.bottom), (rect.left, rect.bottom)]
        pygame.draw.polygon(surface, (70, 52, 60), ridge)
        pygame.draw.ellipse(surface, (40, 50, 70), (rect.left + 10, rect.top + 84, rect.width - 20, 22))
        bx, by = rect.left + 82, rect.top + 92
        pygame.draw.rect(surface, (255, 200, 140), (bx - 2, rect.top, 4, by - rect.top - 30))
        pygame.draw.rect(surface, (110, 80, 70), (bx - 5, by - 28, 10, 28))
        flicker = 7 + 2 * math.sin(t * 9)
        pygame.draw.circle(surface, (255, 150, 60), (bx, by - 32), int(flicker))
        pygame.draw.circle(surface, (255, 240, 200), (bx, by - 32), 4)
        dx, dy = rect.left + 36 + 8 * math.sin(t * 1.3), rect.top + 50 + 4 * math.sin(t * 2.1)
        pygame.draw.circle(surface, (255, 220, 160), (int(dx), int(dy)), 5)
        pygame.draw.ellipse(surface, (200, 140, 80), (dx - 10, dy - 3, 20, 6), 1)
        for i in range(6):
            fx = rect.left + (i * 37 + t * 12) % rect.width
            fy = rect.top + 80 + 10 * math.sin(t + i)
            pygame.draw.circle(surface, (255, 230, 120), (int(fx), int(fy)), 1)
