@tool
class_name DialogicStickyHeaders
extends VBoxContainer

## Context rows pinned over the top of the visual timeline: one row per branch the topmost
## visible event sits inside. A grouped branch (a Choice) shows its group's pill and its own
## header side by side. Each part is a real DialogicEventBlock mirroring its timeline block, so it
## looks the same and its fields stay editable. Clicks, drops and reveals always resolve to the
## timeline block, so nothing else knows rows exist.

## A row part was dragged: block is its timeline block, whole_group when it was a pill.
signal drag_requested(block: DialogicEventBlock, whole_group: bool)

## Most rows shown; the innermost context is kept.
const MAX_ROWS := 4
## A row leaving the context is hidden and kept for this many row-set changes, so scrolling back
## shows it again without rebuilding its copies, which costs tens of milliseconds.
const CACHE_CHANGES := 16
## Height of the shadow fading out below the rows, in unscaled pixels.
const SHADOW_HEIGHT := 8.0
## Shadow opacity where it meets the rows; it fades to 0 at the bottom.
const SHADOW_OPACITY := 0.20
## Thickness of the drop line drawn over the rows, in unscaled pixels.
const DROP_LINE_WIDTH := DialogicTimelineArea.DROP_LINE_WIDTH
## Background gap between the last row and the shadow, in unscaled pixels.
const BOTTOM_MARGIN := 2.0
## Opacity of the spoken-line preview after a row's header.
const PREVIEW_OPACITY := 0.4
## Gap between a row's header and its preview, and after the preview, in unscaled pixels.
const PREVIEW_MARGIN := 12.0
const PREVIEW_SEPARATOR := "  ·  "

## One sticky row. A branch row shows branch's header, after its group's pill when it is a
## grouped event. A group row shows only the pill of starter's group, for when the run's own
## members are at the top.
class Row:
	## The branch whose header this row shows, or null for a group row.
	var branch: DialogicEventBlock
	## The starter of the group whose pill this row shows, or null.
	var starter: DialogicEventBlock
	var container: HBoxContainer
	var header_copy: DialogicEventBlock
	var bar_copy: DialogicEventBlock
	## On a branch row: draws preview_text, the branch's lines scrolled under the rows.
	var preview: Control
	var preview_text := ""
	## The row-set change that last showed or hid this row; see CACHE_CHANGES.
	var last_used := 0

	func _init(branch_block: DialogicEventBlock, group_starter: DialogicEventBlock) -> void:
		branch = branch_block
		starter = group_starter


var _timeline_area: DialogicTimelineArea
var _timeline: VBoxContainer
var _event_block_scene: PackedScene
var _settings: DialogicVisualEditorSettings
## Shown rows, outermost first.
var _rows: Array[Row] = []
# Shown and cached rows, by their block. Keyed by instance id: a freed key poisons a typed
# Dictionary.
var _branch_rows: Dictionary[int, Row] = {}
var _group_rows: Dictionary[int, Row] = {}
var _change_count := 0
# The stack height the background was last queued at; see refresh().
var _drawn_stack_height := 0.0
var _drop_line: ColorRect
# A left press on a row part that is still a click: no drag yet, not released.
var _press_armed := false
var _press_position := Vector2.ZERO


func setup(timeline_area: DialogicTimelineArea, timeline: VBoxContainer, event_block_scene: PackedScene,
		settings: DialogicVisualEditorSettings) -> void:
	_timeline_area = timeline_area
	_timeline = timeline
	_event_block_scene = event_block_scene
	_settings = settings
	_timeline_area.get_v_scroll_bar().value_changed.connect(_queue_refresh.unbind(1))
	_timeline_area.resized.connect(_queue_refresh)

	_drop_line = ColorRect.new()
	_drop_line.top_level = true
	_drop_line.mouse_filter = MOUSE_FILTER_IGNORE
	_drop_line.color = get_theme_color("accent_color", "Editor")
	_drop_line.hide()
	add_child(_drop_line)
	set_process(false)


## Rebuilds the rows for the current scroll position. Skipped while a row is being edited, so
## the row under the caret never disappears.
func refresh() -> void:
	if _timeline_area == null or _has_focused_row():
		return
	# Rows span the timeline's content: the scroll area less its scroll bar, whatever sits beside it.
	var scroll_bar := _timeline_area.get_v_scroll_bar()
	offset_right = _timeline_area.get_rect().end.x - get_parent_control().size.x \
			- (scroll_bar.size.x if scroll_bar.visible else 0.0)
	# The rows cover what is under them, so the context is that of the first entry below them.
	# One retry settles it: the new rows' height decides which entry that is.
	var top_entry: DialogicTimelineEntry = null
	var changed := false
	for _pass in 2:
		var stack_bottom := _timeline_area.global_position.y + get_stack_height()
		top_entry = _get_top_entry(stack_bottom)
		if _apply(_get_context(top_entry, stack_bottom)):
			changed = true
		if is_equal_approx(stack_bottom, _timeline_area.global_position.y + get_stack_height()):
			break
	_update_previews(top_entry)
	# The background spans the stack, which a new row set or a re-wrapped header (a resize, an
	# edit) changes; a resize alone doesn't redraw this node.
	var stack_height := get_stack_height()
	if changed or stack_height != _drawn_stack_height:
		_drawn_stack_height = stack_height
		queue_redraw()


## Scrolling fires before the scroll area moves its content, so measuring then reads stale
## positions; the refresh waits for the next frame, after the layout has caught up.
func _queue_refresh() -> void:
	set_process(true)


func _process(_delta: float) -> void:
	set_process(false)
	refresh()


## Frees every row, cached ones too, as when the timeline is cleared or reloaded.
func clear_rows() -> void:
	for rows_by_id: Dictionary[int, Row] in [_branch_rows, _group_rows]:
		for row: Row in rows_by_id.values():
			row.container.queue_free()
		rows_by_id.clear()
	_rows = []
	queue_redraw()


## From minimum sizes: rows added this frame aren't laid out until the container sorts.
## Includes BOTTOM_MARGIN, so the background, shadow and drop blocking all cover it.
func get_stack_height() -> float:
	if _rows.is_empty():
		return 0.0
	var height := get_theme_constant("separation") * (_rows.size() - 1.0) \
			+ BOTTOM_MARGIN * DialogicUtil.get_editor_scale()
	for row in _rows:
		height += row.container.get_combined_minimum_size().y
	return height


## Mirrors each timeline block's selection onto its row.
func sync_selection() -> void:
	for row in _rows:
		for part: Array in [[row.header_copy, row.branch], [row.bar_copy, row.starter]]:
			# Deleted blocks linger here until the next refresh().
			if part[0] == null or not is_instance_valid(part[1]):
				continue
			if part[1].selected:
				part[0].visual_select()
			else:
				part[0].visual_deselect()


## The row part under global_pos, resolved to its timeline block; null when not over a row.
## A pill drops at the top of its group, so it has no lower half.
func get_drop_hit(global_pos: Vector2) -> DialogicTimelineArea.DropHit:
	for row in _rows:
		var rect := row.container.get_global_rect()
		if global_pos.y < rect.position.y or global_pos.y > rect.end.y:
			continue
		var on_pill := false
		if row.bar_copy:
			on_pill = row.branch == null or global_pos.x < row.bar_copy.get_global_rect().end.x
		var lower_half := not on_pill and global_pos.y > rect.get_center().y
		var hit := DialogicTimelineArea.DropHit.new(row.starter if on_pill else row.branch, lower_half)
		hit.from_sticky_row = true
		hit.sticky_group_bar = on_pill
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


## Scrolls so block is the first thing under the rows, as if its row slid back into the
## timeline. Used for a drag that dwells on a row and after collapsing or folding from one.
func reveal(block: DialogicEventBlock) -> void:
	# Each scroll changes which rows show, and so their height; settle in a few rounds.
	# The rows reposition on the next frame, so measure after it.
	for _round in 3:
		var height := get_stack_height()
		var block_offset := block.global_position.y - _timeline_area.global_position.y
		_timeline_area.scroll_vertical += int(block_offset - height)
		await get_tree().process_frame
		refresh()
		if is_equal_approx(height, get_stack_height()):
			return


func _draw() -> void:
	if _rows.is_empty():
		return
	# Rows lie over the timeline, which must not show through them.
	var height := get_stack_height()
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x, height)), get_theme_color("base_color", "Editor"))
	# The shadow hangs below the control's rect, so it never takes clicks or drops.
	var shadow_bottom := height + SHADOW_HEIGHT * DialogicUtil.get_editor_scale()
	var top_color := Color(0, 0, 0, SHADOW_OPACITY)
	var bottom_color := Color(0, 0, 0, 0)
	draw_polygon(
		PackedVector2Array([Vector2(0, height), Vector2(size.x, height), Vector2(size.x, shadow_bottom), Vector2(0, shadow_bottom)]),
		PackedColorArray([top_color, top_color, bottom_color, bottom_color]))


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


## The rows giving entry its context, outermost first: one per enclosing branch, plus a group
## row when entry is itself a grouped event whose bar has scrolled under the rows.
func _get_context(entry: DialogicTimelineEntry, stack_bottom: float) -> Array[Row]:
	var context: Array[Row] = []
	if entry == null:
		return context
	# Nothing collapsed or folded can be context: you can't be inside it. A folded group's bar is
	# the group itself, and a collapsed branch's end marker is the only visible entry claiming it.
	var own_block := entry as DialogicEventBlock
	if own_block and own_block.group_starter and not own_block.group_starter.is_group_folded() \
			and own_block.group_starter.get_global_rect().position.y < stack_bottom:
		context.push_front(Row.new(null, own_block.group_starter))
	var branch := entry.parent_block
	while branch:
		if not branch.collapsed:
			context.push_front(Row.new(branch, branch.group_starter))
		branch = branch.parent_block
	return context.slice(maxi(context.size() - MAX_ROWS, 0))


## Makes the shown rows match wanted, reusing shown and cached rows. Returns whether the shown
## rows changed.
func _apply(wanted: Array[Row]) -> bool:
	var rows: Array[Row] = []
	for want in wanted:
		var is_group_row := want.branch == null
		var rows_by_id := _group_rows if is_group_row else _branch_rows
		var id := (want.starter if is_group_row else want.branch).get_instance_id()
		var row: Row = rows_by_id.get(id)
		# A branch regrouped since its row was built needs a different row.
		if row != null and row.starter != want.starter:
			row.container.queue_free()
			row = null
		if row == null:
			row = _create_row(want.branch, want.starter)
			rows_by_id[id] = row
		elif not row.container.visible:
			_sync_cached_row(row)
		rows.append(row)
	if rows == _rows:
		return false
	_change_count += 1
	for row in _rows:
		if not row in rows:
			row.container.hide()
			row.last_used = _change_count
	for row in rows:
		row.container.show()
		row.last_used = _change_count
	_evict_cached_rows()
	_rows = rows
	for i in _rows.size():
		move_child(_rows[i].container, i)
	move_child(_drop_line, -1)
	sync_selection()
	return true


## Frees cached rows unused for CACHE_CHANGES row-set changes, or whose block was deleted.
func _evict_cached_rows() -> void:
	for rows_by_id: Dictionary[int, Row] in [_branch_rows, _group_rows]:
		for id: int in rows_by_id.keys():
			var row: Row = rows_by_id[id]
			if row.container.visible:
				continue
			var deleted := row.header_copy != null and not is_instance_valid(row.branch) \
					or row.bar_copy != null and not is_instance_valid(row.starter)
			if deleted or _change_count - row.last_used > CACHE_CHANGES:
				row.container.queue_free()
				rows_by_id.erase(id)


## A cached row's event may have been edited, re-indented or regrouped while it was hidden.
func _sync_cached_row(row: Row) -> void:
	if row.bar_copy:
		row.bar_copy.sync_mirror()
		row.bar_copy.show_as_mirror(true)
	if row.header_copy:
		row.header_copy.sync_mirror()
		row.header_copy.show_as_mirror(false)
		if row.starter:
			row.header_copy.set_indent(0)


func _create_row(branch: DialogicEventBlock, starter: DialogicEventBlock) -> Row:
	var row := Row.new(branch, starter)
	row.container = HBoxContainer.new()
	row.container.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(row.container)
	if starter:
		row.bar_copy = _create_copy(row, starter, true)
		# Alone, the pill row spans the width so its chevron ends it; beside a header, the header's
		# chevron ends the row and clicking the pill still folds the group.
		row.bar_copy.size_flags_horizontal = SIZE_SHRINK_BEGIN if branch else SIZE_EXPAND_FILL
		if branch:
			row.bar_copy.get_group_bar().show_pill_only()
		row.bar_copy.get_group_bar().fold_toggled.connect(_on_pill_fold_toggled.bind(row))
		row.bar_copy.content_changed.connect(starter.refresh_from_resource)
		row.bar_copy.gui_input.connect(_on_part_gui_input.bind(row, true))
	if branch:
		row.header_copy = _create_copy(row, branch, false)
		row.header_copy.content_changed.connect(branch.refresh_from_resource)
		row.header_copy.gui_input.connect(_on_part_gui_input.bind(row, false))
		row.header_copy.get_collapse_button().toggled.connect(_on_header_collapse_toggled.bind(row))
		row.header_copy.size_flags_horizontal = SIZE_EXPAND_FILL
		# Beside a pill the header follows it rather than sitting at its own indent.
		if starter:
			row.header_copy.set_indent(0)
		row.preview = Control.new()
		row.preview.mouse_filter = MOUSE_FILTER_IGNORE
		row.preview.clip_contents = true
		row.preview.draw.connect(_draw_preview.bind(row))
		# Inside the header, before its chevron, so the chevron ends the row as on timeline rows.
		row.header_copy.add_header_filler(row.preview)
	return row


## Each branch row previews the lines spoken directly inside its branch that have scrolled under
## the rows: those before the next row's block, or before top_entry for the innermost row.
func _update_previews(top_entry: DialogicTimelineEntry) -> void:
	for i in _rows.size():
		var row := _rows[i]
		if row.preview == null:
			continue
		var limit := top_entry.get_index()
		if i + 1 < _rows.size():
			var next := _rows[i + 1]
			limit = (next.branch if next.branch else next.starter).get_index()
		var lines := PackedStringArray()
		for index in range(row.branch.get_index() + 1, limit):
			var entry := _timeline.get_child(index) as DialogicTimelineEntry
			if entry.parent_block == row.branch and entry.resource is DialogicTextEvent:
				lines.append((entry as DialogicEventBlock).get_display_text(get_spoken_line(entry.resource)))
		var text := PREVIEW_SEPARATOR.join(lines)
		if text != row.preview_text:
			row.preview_text = text
			row.preview.queue_redraw()


## "Speaker: line" on one line, or just the line when no one speaks it.
static func get_spoken_line(text_event: DialogicTextEvent) -> String:
	var line := text_event.text.replace("\n", " ").strip_edges()
	var character := text_event.character
	if character == null:
		return line
	var speaker := character.display_name if not character.display_name.is_empty() \
			else character.get_character_name()
	return "%s: %s" % [speaker, line]


## The end of text that fits in width, led by an ellipsis when its start is cut.
static func fit_from_right(text: String, font: Font, font_size: int, width: float) -> String:
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
		return text
	# The fewest leading characters to cut so the rest fits.
	var low := 1
	var high := text.length()
	while low < high:
		var cut := (low + high) / 2
		var rest := "…" + text.substr(cut)
		if font.get_string_size(rest, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
			high = cut
		else:
			low = cut + 1
	return "…" + text.substr(low) if low < text.length() else ""


## Right-aligned, so the newest line stays in view and older ones give way on the left.
func _draw_preview(row: Row) -> void:
	if row.preview_text.is_empty():
		return
	var margin := PREVIEW_MARGIN * DialogicUtil.get_editor_scale()
	var width := row.preview.size.x - margin * 2.0
	var font := get_theme_font("font", "Label")
	var font_size := get_theme_font_size("font_size", "Label")
	var text := fit_from_right(row.preview_text, font, font_size, width)
	var color := get_theme_color("font_color", "Editor")
	color.a = PREVIEW_OPACITY
	var baseline := (row.preview.size.y + font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0
	row.preview.draw_string(font, Vector2(margin, baseline), text, HORIZONTAL_ALIGNMENT_RIGHT, width, font_size, color)


func _create_copy(row: Row, real: DialogicEventBlock, group_bar_only: bool) -> DialogicEventBlock:
	var copy: DialogicEventBlock = _event_block_scene.instantiate()
	copy.resource = real.resource
	copy.mirror_of = real
	copy.settings = _settings
	row.container.add_child(copy)
	copy.build_editor(true, false)
	copy.show_as_mirror(group_bar_only)
	return copy


## Only text editing counts: clicking a row also focuses its block, and that must not freeze it.
func _has_focused_row() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return (focus is LineEdit or focus is TextEdit) and is_ancestor_of(focus)


## A click on a header collapses its branch, a click on a pill folds its group; either lands on it.
## Pressing and moving past DRAG_THRESHOLD drags the timeline block instead.
func _on_part_gui_input(event: InputEvent, row: Row, on_pill: bool) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if event.pressed:
			_press_position = get_global_mouse_position()
			_press_armed = true
		elif _press_armed:
			# Only the chevrons collapse; a click elsewhere selects the block the row stands for.
			_press_armed = false
			var block := row.starter if on_pill else row.branch
			block.select_requested.emit(block)
	elif event is InputEventMouseMotion and _press_armed \
			and DialogicTimelineArea.is_past_drag_threshold(_press_position, get_global_mouse_position()):
		_press_armed = false
		drag_requested.emit(row.starter if on_pill else row.branch, on_pill)


func _on_pill_fold_toggled(_folded: bool, row: Row) -> void:
	_close_and_reveal(row, true)


func _on_header_collapse_toggled(_collapsed: bool, row: Row) -> void:
	_close_and_reveal(row, false)


func _close_and_reveal(row: Row, on_pill: bool) -> void:
	var block := row.starter if on_pill else row.branch
	var with_siblings := Input.is_key_pressed(KEY_CTRL)
	if on_pill:
		block.set_group_folded(true, with_siblings)
	else:
		block.set_collapsed(true, with_siblings)
	# indent_events() lays the timeline out over the next two frames.
	await get_tree().process_frame
	await get_tree().process_frame
	reveal(block)
