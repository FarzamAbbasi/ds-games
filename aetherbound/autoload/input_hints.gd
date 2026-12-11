## Which device the player is using, and what to call its buttons. The last real input decides:
## a key, mouse click or mouse movement means "keyboard"; a controller button or a stick pushed
## past half way means a pad. The pad family ("xbox", "playstation" or "nintendo") comes from the
## controller's name. Prompts on the HUD, dialogue box, shop, character menu and cutscenes are
## PromptRows: each button is a ButtonIcon drawn from `icon_spec(action)` (a key cap, a mouse
## button, or the controller family's face button, shoulder, trigger, stick or d-pad), and they
## redraw on `device_changed`. `label(action)` gives the same button as words.
extends Node

signal device_changed(device: String)

## "keyboard", "xbox", "playstation" or "nintendo".
var device := "keyboard"

# SDL / Godot joypad button indices.
const PAD_NAMES := {
	"xbox": ["A", "B", "X", "Y", "View", "Guide", "Menu", "LS", "RS", "LB", "RB", "D-pad up", "D-pad down", "D-pad left", "D-pad right"],
	"playstation": ["Cross", "Circle", "Square", "Triangle", "Share", "PS", "Options", "L3", "R3", "L1", "R1", "D-pad up", "D-pad down", "D-pad left", "D-pad right"],
	"nintendo": ["B", "A", "Y", "X", "−", "Home", "+", "LS", "RS", "L", "R", "D-pad up", "D-pad down", "D-pad left", "D-pad right"],
}
const PAD_AXES := {
	"xbox": {4: "LT", 5: "RT"},
	"playstation": {4: "L2", 5: "R2"},
	"nintendo": {4: "ZL", 5: "ZR"},
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _input(event: InputEvent) -> void:
	var next := device
	if event is InputEventKey or event is InputEventMouseButton:
		next = "keyboard"
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() > 4.0:
		next = "keyboard"
	elif event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
		next = family(Input.get_joy_name(event.device))
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5:
		next = family(Input.get_joy_name(event.device))
	set_device(next)


func set_device(d: String) -> void:
	if d == device:
		return
	device = d
	device_changed.emit(d)


func is_pad() -> bool:
	return device != "keyboard"


## Pad family from a controller name.
static func family(joy_name: String) -> String:
	var n := joy_name.to_lower()
	if n.contains("ps") or n.contains("sony") or n.contains("dualshock") or n.contains("dualsense") or n.contains("playstation"):
		return "playstation"
	if n.contains("nintendo") or n.contains("switch") or n.contains("joy-con") or n.contains("pro controller"):
		return "nintendo"
	return "xbox"


## Name of the button bound to `action` on the current device ("E", "Cross", "Left click"...).
## Falls back to the other device's binding, then to the action name.
func label(action: String) -> String:
	var want_pad := is_pad()
	var found := _label_for(action, want_pad)
	if found == "":
		found = _label_for(action, not want_pad)
	return found if found != "" else action.capitalize()


## How to draw the button bound to `action` on the current device, or on `for_device` (see ButtonIcon):
## {kind: "key" | "mouse" | "face" | "shoulder" | "trigger" | "stick" | "dpad" | "menu",
##  text, family ("keyboard", "xbox", "playstation", "nintendo"), index (face: 0 bottom, 1 right,
##  2 left, 3 top), button (mouse: "left" | "right" | "middle"), dir (d-pad: "up" ...)}.
func icon_spec(action: String, for_device := "") -> Dictionary:
	var dev := for_device if for_device != "" else device
	var want_pad := dev != "keyboard"
	var ev := _event_for(action, want_pad)
	if ev == null:
		ev = _event_for(action, not want_pad)
	var fam := dev if dev != "keyboard" else "xbox"
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		return {"kind": "key", "text": short_key(OS.get_keycode_string(code)), "family": "keyboard"}
	if ev is InputEventMouseButton:
		var b := (ev as InputEventMouseButton).button_index
		var which := "left" if b == MOUSE_BUTTON_LEFT else ("right" if b == MOUSE_BUTTON_RIGHT else "middle")
		return {"kind": "mouse", "button": which, "text": _label_of(ev, fam), "family": "keyboard"}
	if ev is InputEventJoypadButton:
		var i := (ev as InputEventJoypadButton).button_index
		var text := _label_of(ev, fam)
		match i:
			JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y:
				return {"kind": "face", "index": [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y].find(i), "text": text, "family": fam}
			JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
				return {"kind": "shoulder", "text": text, "family": fam}
			JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK:
				return {"kind": "stick", "text": "L" if i == JOY_BUTTON_LEFT_STICK else "R", "family": fam}
			JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
				var dirs := {JOY_BUTTON_DPAD_UP: "up", JOY_BUTTON_DPAD_DOWN: "down", JOY_BUTTON_DPAD_LEFT: "left", JOY_BUTTON_DPAD_RIGHT: "right"}
				return {"kind": "dpad", "dir": dirs[i], "text": text, "family": fam}
		return {"kind": "menu", "text": text, "family": fam}
	if ev is InputEventJoypadMotion:
		return {"kind": "trigger", "text": _label_of(ev, fam), "family": fam}
	return {"kind": "key", "text": action.capitalize(), "family": "keyboard"}


## Short names for wide keys, so key caps stay compact.
static func short_key(name: String) -> String:
	var short := {"Escape": "Esc", "Delete": "Del", "Backspace": "Bksp", "Kp Enter": "Enter", "Page Up": "PgUp",
			"Page Down": "PgDn", "Insert": "Ins"}
	return short.get(name, name)


func _event_for(action: String, pad: bool) -> InputEvent:
	if not InputMap.has_action(action):
		return null
	for ev in InputMap.action_get_events(action):
		if pad and (ev is InputEventJoypadButton or (ev is InputEventJoypadMotion and PAD_AXES["xbox"].has((ev as InputEventJoypadMotion).axis))):
			return ev
		if not pad and (ev is InputEventKey or ev is InputEventMouseButton):
			return ev
	return null


func _label_of(ev: InputEvent, fam: String) -> String:
	if ev is InputEventJoypadButton:
		var names: Array = PAD_NAMES[fam]
		var i := (ev as InputEventJoypadButton).button_index
		return str(names[i]) if i >= 0 and i < names.size() else "Button %d" % i
	if ev is InputEventJoypadMotion:
		return str((PAD_AXES[fam] as Dictionary).get((ev as InputEventJoypadMotion).axis, "Stick"))
	if ev is InputEventMouseButton:
		match (ev as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				return "Left click"
			MOUSE_BUTTON_RIGHT:
				return "Right click"
		return "Middle click"
	return ""


func _label_for(action: String, pad: bool) -> String:
	if not InputMap.has_action(action):
		return ""
	var fam := device if device != "keyboard" else "xbox"
	for ev in InputMap.action_get_events(action):
		if pad:
			if ev is InputEventJoypadButton:
				var names: Array = PAD_NAMES[fam]
				var i := (ev as InputEventJoypadButton).button_index
				return str(names[i]) if i >= 0 and i < names.size() else "Button %d" % i
			if ev is InputEventJoypadMotion:
				var axis := (ev as InputEventJoypadMotion).axis
				var axes: Dictionary = PAD_AXES[fam]
				if axes.has(axis):
					return str(axes[axis])
		else:
			if ev is InputEventKey:
				var k := ev as InputEventKey
				var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
				return OS.get_keycode_string(code)
			if ev is InputEventMouseButton:
				match (ev as InputEventMouseButton).button_index:
					MOUSE_BUTTON_LEFT:
						return "Left click"
					MOUSE_BUTTON_RIGHT:
						return "Right click"
					MOUSE_BUTTON_MIDDLE:
						return "Middle click"
	return ""
