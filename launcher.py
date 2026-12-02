#!/usr/bin/env python3
"""PC Arcade - a game menu for Ubuntu, driven by a PS4 (DualShock 4) controller.
Choose a game with the D-pad or left stick, press Cross to play.
Inside a game, Circle on the pause or game-over screen comes back here."""

import math

import pygame

import firefly_maze
import glow_worm
import prism_breaker
import rotor_storm
import dread_station
import ashen_citadel
import godot_games
from common import (BG, DIM, FOOTER, GOLD, HEIGHT, LIGHT_DEFAULT, TEXT, UI, WIDTH, Actions, Input,
                    Lightbar, apply_effects)

GAMES = [firefly_maze.Scene, glow_worm.Scene, prism_breaker.Scene, rotor_storm.Scene,
         dread_station.Scene, ashen_citadel.Scene, godot_games.EmberVale]

CARD_X, CARD_TOP, CARD_H, CARD_GAP = 32, 124, 88, 8
ICON_SRC = 120  # games draw their icon at this size; it is scaled to fit the card
REPEAT_DELAY, REPEAT_RATE = 0.35, 0.13
LIST_BOTTOM = HEIGHT - FOOTER - 8  # cards scroll when they do not all fit above the footer


class Launcher:
    def __init__(self, screen, games=GAMES):
        self.screen = screen
        self.games = games
        self.ui = UI(screen) if screen is not None else None
        self.selected = 0
        self.scene = None
        self.quit = False
        self.t = 0.0
        self.held, self.repeat = 0, 0.0
        self.effects = []
        self.bests = {}
        self.scroll = 0.0
        self.first = 0
        self._enter_menu()

    def _enter_menu(self):
        self.scene = None
        self.bests = {g.ID: (g.best_label() if hasattr(g, "best_label") else
                             ("BEST %d" % g.best() if g.best() else None)) for g in self.games}
        self.effects.append(("light", self.games[self.selected].ACCENT))

    def _move(self, step):
        self.selected = (self.selected + step) % len(self.games)
        self.effects += [("rumble", 0.05, 0.15, 30), ("light", self.games[self.selected].ACCENT)]

    def _target_scroll(self):
        """Scroll just enough to keep the selected card on screen."""
        pitch = CARD_H + CARD_GAP
        visible = (LIST_BOTTOM - CARD_TOP + CARD_GAP) // pitch
        self.first = min(self.first, self.selected)
        self.first = max(self.first, self.selected - visible + 1)
        return self.first * pitch

    def update(self, dt, act, inp):
        self.t += dt
        self.scroll += (self._target_scroll() - self.scroll) * min(1.0, dt * 14)
        if self.scene:
            self.scene.update(dt, act, inp)
            self.effects += self.scene.effects
            self.scene.effects.clear()
            if self.scene.done:
                self._enter_menu()
            return
        d = inp.direction()
        dy = d[1] if d and d[0] == 0 else 0
        if dy:
            if dy != self.held:
                self._move(dy)
                self.held, self.repeat = dy, REPEAT_DELAY
            else:
                self.repeat -= dt
                if self.repeat <= 0:
                    self._move(dy)
                    self.repeat = REPEAT_RATE
        else:
            self.held = 0
        if act.confirm:
            self.scene = self.games[self.selected](self.screen)
            self.effects.append(("rumble", 0.3, 0.3, 120))
        elif act.back:
            self.quit = True

    def close(self):
        if self.scene:
            self.scene.close()

    # -- drawing
    def draw(self, inp):
        if self.scene:
            self.scene.draw(inp)
            return
        s, ui = self.screen, self.ui
        s.fill(BG)
        for i in range(40):  # drifting background sparks
            x = (i * 97 + self.t * (8 + i % 5)) % WIDTH
            y = (i * 61 + 30 * math.sin(self.t * 0.5 + i)) % HEIGHT
            pygame.draw.circle(s, (30, 40, 55), (int(x), int(y)), 2)
        ui.text(ui.large, "PC ARCADE", GOLD, "center", (WIDTH // 2, 54))
        ui.text(ui.small, "Pick a game with the D-pad or left stick", DIM, "center", (WIDTH // 2, 98))

        s.set_clip(pygame.Rect(0, CARD_TOP - 6, WIDTH, LIST_BOTTOM - CARD_TOP + 12))
        for i, game in enumerate(self.games):
            card = pygame.Rect(CARD_X, CARD_TOP + i * (CARD_H + CARD_GAP) - round(self.scroll),
                               WIDTH - 2 * CARD_X, CARD_H)
            if card.bottom < CARD_TOP - 6 or card.top > LIST_BOTTOM + 6:
                continue
            chosen = i == self.selected
            if chosen:
                ui.blit_glow(card.center, 330, game.ACCENT, 26)
            panel = pygame.Surface(card.size, pygame.SRCALPHA)
            panel.fill((18, 26, 38, 240) if chosen else (12, 16, 26, 220))
            s.blit(panel, card)
            pygame.draw.rect(s, game.ACCENT if chosen else (45, 55, 70), card, 3 if chosen else 1,
                             border_radius=12)
            size = CARD_H - 20
            icon = pygame.Rect(card.left + 12, card.top + 10, size, size)
            art = pygame.Surface((ICON_SRC, ICON_SRC))
            art.fill((6, 10, 18))
            game.draw_icon(art, art.get_rect(), self.t if chosen else 0.0)
            s.blit(pygame.transform.smoothscale(art, icon.size), icon)
            pygame.draw.rect(s, (45, 55, 70), icon, 1, border_radius=6)
            tx = icon.right + 20
            ui.text(ui.medium, game.TITLE, game.ACCENT if chosen else TEXT, "topleft", (tx, card.top + 8))
            self._wrap(game.BLURB, tx, card.top + 36, card.right - tx - 18)
            best = self.bests.get(game.ID)
            ui.text(ui.small, best or "Not played yet", GOLD if best else DIM, "topleft", (tx, card.bottom - 22))
            if chosen:
                ui.text(ui.small, "CROSS to play", game.ACCENT, "bottomright", (card.right - 18, card.bottom - 8))

        s.set_clip(None)
        pitch = CARD_H + CARD_GAP
        if self.scroll > 1:
            ui.text(ui.small, "more", DIM, "midright", (WIDTH - CARD_X, CARD_TOP - 14))
        if CARD_TOP + len(self.games) * pitch - CARD_GAP - self.scroll > LIST_BOTTOM + 1:
            ui.text(ui.small, "more", DIM, "midright", (WIDTH - CARD_X, LIST_BOTTOM + 2))
        hint_y = HEIGHT - FOOTER // 2
        ui.text(ui.small, "CROSS: play    CIRCLE: quit    F11: fullscreen", DIM, "midleft", (16, hint_y))
        ui.controller_status(inp)

    def _wrap(self, msg, x, y, width):
        line = ""
        for word in msg.split():
            trial = (line + " " + word).strip()
            if self.ui.small.size(trial)[0] > width and line:
                self.ui.text(self.ui.small, line, DIM, "topleft", (x, y))
                y += 22
                line = word
            else:
                line = trial
        if line:
            self.ui.text(self.ui.small, line, DIM, "topleft", (x, y))


def main():
    pygame.init()
    screen = pygame.display.set_mode((WIDTH, HEIGHT), pygame.SCALED | pygame.RESIZABLE)
    pygame.display.set_caption("PC Arcade")
    clock = pygame.time.Clock()
    inp, lightbar = Input(), Lightbar()
    app = Launcher(screen)

    while not app.quit:
        dt = min(clock.tick(60) / 1000.0, 0.05)
        act = Actions()
        for ev in pygame.event.get():
            if ev.type == pygame.QUIT:
                app.quit = True
            inp.handle_event(ev, act)
        inp.poll(act)
        if act.fullscreen:
            pygame.display.toggle_fullscreen()
        app.update(dt, act, inp)
        apply_effects(app.effects, inp, lightbar)
        app.draw(inp)
        pygame.display.flip()

    app.close()
    lightbar.set(LIGHT_DEFAULT)
    pygame.quit()


if __name__ == "__main__":
    main()
