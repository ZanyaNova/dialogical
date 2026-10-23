@tool
class_name DialogicStickyHeaders
extends VBoxContainer

## Context rows pinned over the top of the visual timeline: copies of the branch headers and
## group bars that the topmost visible event sits inside. A row is a real DialogicEventBlock
## mirroring its timeline block, so it looks the same and its fields stay editable. Clicks,
## drops and reveals always resolve to the timeline block, so nothing else knows rows exist.

## Most rows shown; the innermost context is kept.
const MAX_ROWS := 6
## Thickness of the drop line drawn over the rows, in unscaled pixels.
const DROP_LINE_WIDTH := DialogicTimelineArea.DROP_LINE_WIDTH


## One sticky row: a copy of real, showing its header or only its group bar.
class Row:
	var real: DialogicEventBlock
	var copy: DialogicEventBlock
	var is_group_bar: bool

	func _init(real_block: DialogicEventBlock, group_bar_row: bool) -> void:
		real = real_block
		is_group_bar = group_bar_row


var _timeline_area: DialogicTimelineArea
var _timeline: VBoxContainer
var _event_block_scene: PackedScene
## Shown rows, outermost first.
var _rows: Array[Row] = []
# Rows survive while their block stays in context. Keyed by instance id: a freed key poisons
# a typed Dictionary.
var _header_rows: Dictionary[int, Row] = {}
var _group_rows: Dictionary[int, Row] = {}
var _drop_line: ColorRect


func setup(timeline_area: DialogicTimelineArea, timeline: VBoxContainer, event_block_scene: PackedScene) -> void:
	_timeline_area = timeline_area
	_timeline = timeline
	_event_block_scene = event_block_scene
	_timeline_area.get_v_scroll_bar().value_changed.connect(refresh.unbind(1))
	_timeline_area.resized.connect(refresh)

	_drop_line = ColorRect.new()
	_drop_line.top_level = true
	_drop_line.mouse_filter = MOUSE_FILTER_IGNORE
	_drop_line.color = get_theme_color("accent_color", "Editor")
	_drop_line.hide()
	add_child(_drop_line)


## Rebuilds the rows for the current scroll position. Skipped while a row is being edited, so
## the row under the caret never disappears.
func refresh() -> void:
	if _timeline_area == null or _has_focused_row():
		return
	offset_right = -_timeline_area.get_v_scroll_bar().size.x if _timeline_area.get_v_scroll_bar().visible else 0.0
	# The rows cover what is under them, so the context is that of the first entry below them.
	# One retry settles it: the new rows' height decides which entry that is.
	for _pass in 2:
		var stack_bottom := _timeline_area.global_position.y + get_stack_height()
		_apply(_get_context(_get_top_entry(stack_bottom), stack_bottom))
		if is_equal_approx(stack_bottom, _timeline_area.global_position.y + get_stack_height()):
			break


## Drops every row, as when the timeline is cleared.
func clear_rows() -> void:
	_apply([])


## From minimum sizes: rows added this frame aren't laid out until the container sorts.
func get_stack_height() -> float:
	if _rows.is_empty():
		return 0.0
	var height := get_theme_constant("separation") * (_rows.size() - 1.0)
	for row in _rows:
		height += row.copy.get_combined_minimum_size().y
	return height


## Mirrors each timeline block's selection onto its row.
func sync_selection() -> void:
	for row in _rows:
		# Deleted blocks linger here until the next refresh().
		if not is_instance_valid(row.real):
			continue
		if row.real.selected:
			row.copy.visual_select()
		else:
			row.copy.visual_deselect()


## The row under global_pos, resolved to its timeline block; null when not over a row.
## A group bar row drops at the top of its group, so it has no lower half.
func get_drop_hit(global_pos: Vector2) -> DialogicTimelineArea.DropHit:
	for row in _rows:
		var rect := row.copy.get_global_rect()
		if global_pos.y < rect.position.y or global_pos.y > rect.end.y:
			continue
		var lower_half := not row.is_group_bar and global_pos.y > rect.get_center().y
		var hit := DialogicTimelineArea.DropHit.new(row.real, lower_half)
		hit.from_sticky_row = true
		hit.sticky_group_bar = row.is_group_bar
		hit.line_y = rect.end.y if lower_half else rect.position.y
		return hit
	return null


## Whether global_pos is over the rows, so the timeline under them shouldn't take the drop.
func covers(global_pos: Vector2) -> bool:
	return not _rows.is_empty() and Rect2(global_position, Vector2(size.x, get_stack_height())).has_point(global_pos)


## Shows the drop line at global y over the rows, or hides it for NAN.
func show_drop_line(global_y: float) -> void:
	if is_nan(global_y):
		_drop_line.hide()
		return
	var width := DROP_LINE_WIDTH * DialogicUtil.get_editor_scale()
	_drop_line.global_position = Vector2(global_position.x, global_y - width / 2.0)
	_drop_line.size = Vector2(size.x, width)
	_drop_line.show()


## Scrolls so block's header sits just under the rows outside it, as if its row slid back into
## the timeline. Used for a drag that dwells on a row, and after collapsing or folding from one.
func reveal(block: DialogicEventBlock, is_group_bar: bool) -> void:
	var row := _find_row(block, is_group_bar)
	if row == null:
		return
	var rows_above := row.copy.position.y
	_timeline_area.scroll_vertical = int(block.position.y - rows_above)


func _gui_input(event: InputEvent) -> void:
	# The rows sit beside the scroll area, not in it, so wheel scrolling is handed over.
	if event is InputEventMouseButton and event.pressed:
		var scroll_bar := _timeline_area.get_v_scroll_bar()
		var step: float = scroll_bar.page / 8.0 * event.factor
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll_bar.value -= step
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			scroll_bar.value += step
			accept_event()


## The first visible timeline entry reaching below global y.
func _get_top_entry(global_y: float) -> DialogicTimelineEntry:
	for child in _timeline.get_children():
		if child is DialogicTimelineEntry and child.visible and child.get_global_rect().end.y > global_y:
			return child
	return null


## The rows giving entry its context, outermost first: each enclosing branch header, preceded by
## its group bar when the branch is a grouped event such as a Choice.
func _get_context(entry: DialogicTimelineEntry, stack_bottom: float) -> Array[Row]:
	var context: Array[Row] = []
	if entry == null:
		return context
	# A group's own members get its bar once the bar has scrolled under the rows.
	var own_block := entry as DialogicEventBlock
	if own_block and own_block.group_starter and own_block.group_starter.get_global_rect().position.y < stack_bottom:
		context.push_front(Row.new(own_block.group_starter, true))
	var branch := entry.parent_block
	while branch:
		context.push_front(Row.new(branch, false))
		if branch.group_starter:
			context.push_front(Row.new(branch.group_starter, true))
		branch = branch.parent_block
	return context.slice(maxi(context.size() - MAX_ROWS, 0))


## Makes the shown rows match wanted, reusing rows whose block is still in context.
func _apply(wanted: Array[Row]) -> void:
	var kept_header_ids: Array[int] = []
	var kept_group_ids: Array[int] = []
	var rows: Array[Row] = []
	for want in wanted:
		var rows_by_id := _group_rows if want.is_group_bar else _header_rows
		var id := want.real.get_instance_id()
		var row: Row = rows_by_id.get(id)
		if row == null:
			row = _create_row(want.real, want.is_group_bar)
			rows_by_id[id] = row
		(kept_group_ids if want.is_group_bar else kept_header_ids).append(id)
		rows.append(row)
	_free_rows_except(_header_rows, kept_header_ids)
	_free_rows_except(_group_rows, kept_group_ids)
	_rows = rows
	for i in _rows.size():
		move_child(_rows[i].copy, i)
	move_child(_drop_line, -1)
	sync_selection()


func _free_rows_except(rows_by_id: Dictionary[int, Row], kept_ids: Array[int]) -> void:
	for id in rows_by_id.keys():
		if not id in kept_ids:
			rows_by_id[id].copy.queue_free()
			rows_by_id.erase(id)


func _create_row(real: DialogicEventBlock, is_group_bar: bool) -> Row:
	var row := Row.new(real, is_group_bar)
	row.copy = _event_block_scene.instantiate()
	row.copy.resource = real.resource
	row.copy.mirror_of = real
	add_child(row.copy)
	row.copy.build_editor(true, false)
	row.copy.show_as_mirror(is_group_bar)
	row.copy.gui_input.connect(_on_row_gui_input.bind(row))
	if is_group_bar:
		row.copy.get_group_bar().fold_toggled.connect(_on_row_fold_toggled.bind(row))
	else:
		row.copy.content_changed.connect(real.refresh_from_resource)
	return row


func _find_row(block: DialogicEventBlock, is_group_bar: bool) -> Row:
	for row in _rows:
		if row.real == block and row.is_group_bar == is_group_bar:
			return row
	return null


func _has_focused_row() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus != null and is_ancestor_of(focus)


## A click on a row collapses its branch, or folds its group, and lands on it.
func _on_row_gui_input(event: InputEvent, row: Row) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_close_and_reveal(row)


func _on_row_fold_toggled(_folded: bool, row: Row) -> void:
	_close_and_reveal(row)


func _close_and_reveal(row: Row) -> void:
	var rows_above := row.copy.position.y
	var block := row.real
	if row.is_group_bar:
		block.set_group_folded(true)
	else:
		block.set_collapsed(true)
	# indent_events() lays the timeline out over the next two frames.
	await get_tree().process_frame
	await get_tree().process_frame
	_timeline_area.scroll_vertical = int(block.position.y - rows_above)
