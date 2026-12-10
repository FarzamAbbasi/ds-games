## Global signal hub for events that cross scene boundaries (world -> UI, player -> systems).
## Rule: every signal here has a real emitter, and its comment names who listens (or which
## milestone will).
## Local parent/child communication should still use ordinary node signals.
extends Node

## A floor scene finished building and the player has been placed in it.
## Emitted by FloorBase. No listener yet: Milestone 5 ("reach Floor 2") will use it.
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

## An enemy died. Emitted by Enemy. Heard by Hud (toast), FloorBase (XP, loot) and GameState
## (quest kill objectives).
signal enemy_killed(enemy: Node3D)

## The player locked on to a new target, or released the lock (target = null).
## Emitted by Player. No gameplay listener yet (the HUD reads Player.lock_target every frame);
## Milestone 8 audio plays the lock-on sound from it.
signal lock_target_changed(target: Node3D)

## A short message for the player (pickups, "Inventory full", "Skill not ready"...).
## Emitted by Player, LootDrop, FloorBase, CharacterMenu, QuestLog, ShopMenu and Chest.
## Heard by Hud. `kind` is "warning" (centre toast), "xp" (gold feed line), "quest" (blue feed
## line) or "info" (white feed line).
signal notice(text: String, kind: String)

## The player reached a new level. Emitted by FloorBase (from CharacterSheet.leveled_up).
## Heard by Hud (level-up banner) and Player (full heal, flash).
signal player_leveled_up(level: int)

## The player picked something up: `item` with `amount` in the stack, or gold when item is null.
## Emitted by LootDrop. Heard by Hud (pickup feed).
signal loot_picked_up(item: ItemInstance, amount: int)

## The player used an Interactable that has an interact_id (levers, seals...).
## Emitted by Interactable. Heard by GameState (quest INTERACT objectives).
signal object_interacted(interact_id: String)

## The player started talking to an NPC. Emitted by Npc. Heard by GameState (quest TALK objectives).
signal npc_talked(npc_id: String)

## A quest changed. what: "started", "progress", "ready" or "completed".
## Emitted by QuestLog. Heard by Hud (tracker) and Npc (quest markers).
signal quest_changed(quest_id: String, what: String)

## A conversation opened or closed. Emitted by DialogueBox. Heard by Hud (hides the prompt and bars).
signal dialogue_toggled(open: bool)

# --- Bosses (Milestone 5) ------------------------------------------------------------------

## A boss woke and the fight began. Emitter: Boss. Listeners: Hud (boss bar), DungeonBuilder
## (seals the arena).
signal boss_engaged(boss: Node3D)

## A boss entered phase `index` (0-based). Emitter: Boss. Listener: Hud.
signal boss_phase_changed(boss: Node3D, index: int)

## A boss enraged (fight ran too long). Emitter: Boss. Listener: Hud.
signal boss_enraged(boss: Node3D)

## The fight was abandoned (player died or left) and the boss reset. Emitter: Boss.
## Listeners: Hud, DungeonBuilder (opens the arena).
signal boss_reset(boss: Node3D)

## A boss died. Emitter: Boss. Listeners: GameState (defeat flag, floor unlock), Hud (victory
## banner), DungeonBuilder (opens the arena).
signal boss_defeated(boss: Node3D)
## A boss telegraphed a ground attack. Emitted by Boss; NetEnemies (host) shows it to the other
## players in the scene, where it can hurt them.
signal aoe_spawned(aoe: Node3D)

# --- Story (Milestone 6) -------------------------------------------------------------------

## A world flag was set or cleared. Emitter: GameState.set_flag. Listener: StoryDirector.
signal flag_changed(flag: String, on: bool)

## A cutscene started / finished (or was skipped). Emitter: CutscenePlayer. Listeners: Hud
## (hides itself), tests.
signal cutscene_started(id: String)
signal cutscene_finished(id: String, skipped: bool)

## A lore stone was read for the first time. Emitter: LoreStone. Listener: Hud (notice via
## EventBus.notice), journal (reads the flags).
signal lore_read(lore_id: String)

# --- Saving and death (Milestone 7) ---------------------------------------------------------

## The game was written to a save slot. Emitter: SaveManager. Listeners: Hud ("Saved" mark),
## PauseMenu (last-saved line, read on open), tests.
signal game_saved(slot: int, reason: String)

## The death screen made its choice: "here", "town", "load" or "title". Emitter: DeathScreen.
## Listener: FloorBase (acts on it), tests.
signal death_choice_made(choice: String)
