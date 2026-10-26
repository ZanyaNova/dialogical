@tool
class_name DialogicLabelListPopout
extends Control

## While the mouse is over list or its scroll's bar, redraws each visible item whose text the list elides at full
## length, its right side reaching past the list over whatever lies beside it. Drawn from list's
## own theme and item rects, so it covers the elided items exactly; selection and hover carry over.
## The scroll keeps the mouse over its own rect; a press or wheel on a popped-out part acts as on
## the list. Hides as the mouse leaves both.

## An item drawn popped out: its index in the list, and its background rect in this control's space.
class Popped:
	var index: int
	var rect: Rect2

	func _init(item_index: int, item_rect: Rect2) -> void:
		index = item_index
		rect = item_rect


var _list: ItemList
var _scroll: ScrollContainer
# The full text of each list item, untrimmed.
var _lines: Array[TextLine] = []
var _popped: Array[Popped] = []
# Which of the list, the scroll's bar and this control the mouse is over, one bit each.
var _hovered_parts := 0
# The item under the mouse, over the list or a popped-out part, or -1.
var _hovered_item := -1


## list sits in scroll, which clips it. Add this as the last child of a node drawn over everything
## the items should cover.
func setup(list: ItemList, scroll: ScrollContainer) -> void:
	_list = list
	_scroll = scroll
	top_level = true
	clip_contents = true
	hide()
	# The bar too: a narrow palette leaves the list little room beside it.
	var bar := _scroll.get_v_scroll_bar()
	for part: Control in [_list, bar, self]:
		var bit := 1 << [_list, bar, self].find(part)
		part.mouse_entered.connect(_set_hovered.bind(bit, true))
		part.mouse_exited.connect(_set_hovered.bind(bit, false))
	_list.gui_input.connect(_on_list_input)
	# A selection change redraws the list.
	_list.draw.connect(_refresh)
	_scroll.get_v_scroll_bar().value_changed.connect(_refresh.unbind(1))


## The popped-out items' indexes and background rects, in global space.
func get_popped_rects() -> Dictionary[int, Rect2]:
	var rects: Dictionary[int, Rect2] = {}
	for popped in _popped:
		rects[popped.index] = Rect2(popped.rect.position + global_position, popped.rect.size)
	return rects


# Deferred: moving from the list onto a popped-out part leaves one as it enters the other.
func _set_hovered(part: int, hovered: bool) -> void:
	_hovered_parts = _hovered_parts | part if hovered else _hovered_parts & ~part
	if not hovered:
		_hovered_item = -1
	_update_shown.call_deferred()


func _update_shown() -> void:
	var shown := _hovered_parts != 0
	if shown == visible:
		return
	if shown:
		_shape_lines()
	visible = shown
	_refresh()


func _on_list_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion:
		_hovered_item = _list.get_item_at_position(motion.position, true)
		_refresh()


func _shape_lines() -> void:
	_lines.clear()
	var font := _list.get_theme_font("font")
	var font_size := _list.get_theme_font_size("font_size")
	for i in _list.item_count:
		var line := TextLine.new()
		line.add_string(_list.get_item_text(i), font, font_size)
		_lines.append(line)


# Spans the scroll's visible rect, widened to the widest popped-out item.
func _refresh() -> void:
	if not visible:
		return
	if _lines.size() != _list.item_count:
		_shape_lines()
	_popped.clear()
	var clip := _scroll.get_global_rect()
	var list_offset := _list.global_position - clip.position
	var half := Vector2(_list.get_theme_constant("h_separation"), _list.get_theme_constant("v_separation")) / 2.0
	var right := clip.size.x
	for i in _list.item_count:
		var item := _list.get_item_rect(i)
		item.position += list_offset
		var width := _lines[i].get_line_width()
		# Within the item's separations of its edge counts as elided: drawing an item the list
		# shows whole changes nothing.
		if item.end.y < 0.0 or item.position.y > clip.size.y or width <= item.size.x - 2.0 * half.x:
			continue
		var rect := Rect2(item.position - half, Vector2(width + half.x * 4.0, item.size.y + half.y * 2.0))
		_popped.append(Popped.new(i, rect))
		right = maxf(right, rect.end.x)
	global_position = clip.position
	size = Vector2(right, clip.size.y)
	queue_redraw()


func _get_popped_at(local: Vector2) -> Popped:
	for popped in _popped:
		if popped.rect.has_point(local):
			return popped
	return null


# Only the popped-out parts take the mouse; over its own rect the list does.
func _has_point(point: Vector2) -> bool:
	return _get_popped_at(point) != null \
			and not _scroll.get_global_rect().has_point(point + global_position)


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion:
		var hovered := _get_popped_at(motion.position)
		_hovered_item = hovered.index if hovered else -1
		_refresh()
		return
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	accept_event()
	if button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		var bar := _scroll.get_v_scroll_bar()
		bar.value += (-1.0 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0) * bar.page / 8.0
		return
	var popped := _get_popped_at(button.position)
	if popped:
		_list.select(popped.index)
		_list.item_clicked.emit(popped.index, button.position + global_position - _list.global_position,
				button.button_index)


func _draw() -> void:
	var background := get_theme_color("base_color", "Editor")
	var list_offset := _list.global_position - global_position
	for popped in _popped:
		var i := popped.index
		var selected := _list.is_selected(i)
		var hovered := i == _hovered_item
		draw_rect(popped.rect, background)
		var style := ""
		if hovered:
			style = "hovered_selected" if selected else "hovered"
		elif selected:
			style = "selected_focus" if _list.has_focus() else "selected"
		if style:
			draw_style_box(_list.get_theme_stylebox(style), popped.rect)
		var color_name := "font_color"
		if hovered:
			color_name = "font_hovered_selected_color" if selected else "font_hovered_color"
		elif selected:
			color_name = "font_selected_color"
		var item := _list.get_item_rect(i, false)
		var line := _lines[i]
		line.draw(get_canvas_item(), list_offset + item.position + Vector2(0.0, (item.size.y - line.get_size().y) / 2.0),
				_list.get_theme_color(color_name))
