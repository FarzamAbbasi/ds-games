## Which device the player is using, and what to call its buttons. The last real input decides:
## a key, mouse click or mouse movement means "keyboard"; a controller button or a stick pushed
## past half way means a pad. The pad family ("xbox", "playstation" or "nintendo") comes from the
## controller's name. Prompts on the HUD, dialogue box, shop, character menu, cutscenes and death
## screen ask `label(action)` and refresh on `device_changed`.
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
