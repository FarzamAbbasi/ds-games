## A line of text with button icons in it, written as a template: "{interact}  Talk to Pell",
## "Continue  {interact}", "Tabs {menu_tab_prev} {menu_tab_next}". Each {action} becomes a
## ButtonIcon for the device in use; the rest are labels in this row's font size and colour.
## `text` gives the same line in words (InputHints.label), for tests and screen readers.
class_name PromptRow
extends HBoxContainer

var template := ""
var font_size := 18
var colour := Color(1, 1, 1)
## A dark outline around the words (for prompts over the 3D world).
var outline := 0

var _pattern := RegEx.create_from_string("\\{([a-z_0-9]+)\\}")


func _init(size_px := 18, text_colour := Color(1, 1, 1), outline_px := 0) -> void:
	font_size = size_px
	colour = text_colour
	outline = outline_px
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)


## Show `t`. Calling it again with the same template does nothing (cheap to call every frame).
func set_template(t: String) -> void:
	if t == template:
		return
	template = t
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var at := 0
	for m in _pattern.search_all(t):
		_add_words(t.substr(at, m.get_start() - at))
		add_child(ButtonIcon.new(m.get_string(1), roundf(font_size * 1.5)))
		at = m.get_end()
	_add_words(t.substr(at))


## The actions shown as icons, in order.
func actions() -> Array[String]:
	var out: Array[String] = []
	for c in get_children():
		if c is ButtonIcon:
			out.append((c as ButtonIcon).action)
	return out


## The line in words, as the device in use names the buttons.
var text: String:
	get:
		var out := template
		for m in _pattern.search_all(template):
			out = out.replace(m.get_string(), InputHints.label(m.get_string(1)))
		return out


func _add_words(words: String) -> void:
	if words.strip_edges() == "":
		return
	var l := Label.new()
	l.text = words.strip_edges()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", colour)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
