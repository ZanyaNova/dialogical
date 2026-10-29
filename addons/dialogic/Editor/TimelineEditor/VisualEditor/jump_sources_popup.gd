@tool
## The list of jumps aiming at a target, shown while the mouse is over the target's button or the
## list. The jump the writer last arrived from is highlighted; picking one goes to it.
class_name DialogicJumpSourcesPopup
extends PanelContainer

## Opacity of the rows other than the last arrived-from one.
const OTHER_SOURCE_OPACITY := 0.75

var _list := VBoxContainer.new()
var _anchor: Control = null
var _on_pick: Callable


func _init() -> void:
	top_level = true
	mouse_filter = MOUSE_FILTER_STOP
	add_child(_list)
	hide()
	set_process(false)


## Lists sources under anchor, arrival highlighted; on_pick gets the Source picked.
func show_sources(anchor: Control, sources: Array[DialogicJumpLinks.Source], arrival: DialogicJumpLinks.Source,
		on_pick: Callable) -> void:
	_anchor = anchor
	_on_pick = on_pick
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for source in sources:
		var button := Button.new()
		button.flat = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text = source.label
		button.tooltip_text = source.path
		if source.is_same(arrival):
			button.add_theme_color_override("font_color", get_theme_color("accent_color", "Editor"))
			button.text = "← " + source.label
		else:
			button.modulate.a = OTHER_SOURCE_OPACITY
		button.pressed.connect(_pick.bind(source))
		_list.add_child(button)
	reset_size()
	var rect := anchor.get_global_rect()
	global_position = Vector2(rect.position.x, rect.end.y)
	show()
	set_process(true)


# Hides once the mouse is over neither the anchor nor the list.
func _process(_delta: float) -> void:
	if not is_instance_valid(_anchor) or not _anchor.is_visible_in_tree():
		_close()
		return
	var mouse := get_global_mouse_position()
	if not get_global_rect().grow(2.0).has_point(mouse) and not _anchor.get_global_rect().grow(2.0).has_point(mouse):
		_close()


func _pick(source: DialogicJumpLinks.Source) -> void:
	_close()
	_on_pick.call(source)


func _close() -> void:
	hide()
	set_process(false)
	_anchor = null
