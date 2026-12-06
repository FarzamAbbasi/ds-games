## Freeze-frame on impact: slows the whole game for a few hundredths of a second so hits feel heavy.
## Overlapping requests extend the freeze: normal speed returns when the last one has finished.
class_name HitStop
extends RefCounted

const SLOW_SCALE := 0.05

static var _pending := 0


static func apply(tree: SceneTree, seconds: float) -> void:
	if seconds <= 0.0 or tree == null:
		return
	_pending += 1
	Engine.time_scale = SLOW_SCALE
	# Real-time timer: ignores the time scale it just set and keeps running while paused.
	tree.create_timer(seconds, true, false, true).timeout.connect(_release)


static func _release() -> void:
	_pending = maxi(0, _pending - 1)
	if _pending == 0:
		Engine.time_scale = 1.0


## Used when leaving a floor so a freeze can never leak into menus.
static func reset() -> void:
	_pending = 0
	Engine.time_scale = 1.0
