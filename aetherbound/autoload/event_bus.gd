## Global signal hub for events that cross scene boundaries (world -> UI, player -> systems).
## Rule: only declare a signal here when something emits it AND something else listens to it.
## Local parent/child communication should still use ordinary node signals.
extends Node

## A floor scene finished building and the player has been placed in it.
signal floor_entered(floor_data: FloorData)

## The player walked into / out of a named zone (town, field, ruins...). See AreaZone.
signal zone_entered(zone: AreaZone)
signal zone_exited(zone: AreaZone)

## The player fell off the world or was otherwise moved back to a respawn point.
signal player_respawned(reason: String)

## Gameplay pause toggled (pause menu open/closed).
signal pause_changed(paused: bool)
