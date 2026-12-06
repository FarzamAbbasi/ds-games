## Global signal hub for events that cross scene boundaries (world -> UI, player -> systems).
## Rule: every signal here has a real emitter, and its comment names who listens (or which
## milestone will).
## Local parent/child communication should still use ordinary node signals.
extends Node

## A floor scene finished building and the player has been placed in it.
## Emitted by FloorBase. No listener yet: Milestone 4 quests ("reach Floor N") will use it.
signal floor_entered(floor_data: FloorData)

## The player walked into / out of a named zone. Emitted by AreaZone, heard by FloorBase.
signal zone_entered(zone: AreaZone)
signal zone_exited(zone: AreaZone)

## The zone that "counts" (highest priority the player is inside) changed. `previous` may be null.
## Emitted by FloorBase. Heard by Hud (zone label, banners) and Player (safe-zone protection).
signal current_zone_changed(zone: AreaZone, previous: AreaZone)

## The player was moved back to a respawn point. reason: "fell" or "defeated".
## Emitted by FloorBase. Heard by Hud.
signal player_respawned(reason: String)

## The player's health reached zero. Emitted by Player. Heard by FloorBase (respawn) and Hud.
signal player_died

## Gameplay pause toggled (pause menu open/closed). Emitted by PauseMenu.
## No listener yet: Milestone 8 audio ducks the music on pause.
signal pause_changed(paused: bool)

## A hit was resolved on `target` (Player or Enemy); info.result/final_amount say what happened.
## Emitted by Player and Enemy. Heard by CombatOverlay (damage numbers) and Hud (target frame).
signal damage_dealt(target: Node3D, info: DamageInfo)

## An enemy died. Emitted by Enemy. Heard by Hud (toast). Milestone 3 adds XP and loot here.
signal enemy_killed(enemy: Node3D)

## The player locked on to a new target, or released the lock (target = null).
## Emitted by Player. No gameplay listener yet (the HUD reads Player.lock_target every frame);
## Milestone 8 audio plays the lock-on sound from it.
signal lock_target_changed(target: Node3D)

## A short message for the player (pickups, "Inventory full", "Skill not ready"...).
## Emitted by Player, LootDrop, FloorBase and CharacterMenu. Heard by Hud (toast / pickup feed).
## `kind` is "warning" (centre toast), "xp" (gold feed line) or "info" (feed line).
signal notice(text: String, kind: String)

## The player reached a new level. Emitted by FloorBase (from CharacterSheet.leveled_up).
## Heard by Hud (level-up banner) and Player (full heal, flash).
signal player_leveled_up(level: int)

## The player picked something up: `item` with `amount` in the stack, or gold when item is null.
## Emitted by LootDrop. Heard by Hud (pickup feed).
signal loot_picked_up(item: ItemInstance, amount: int)
