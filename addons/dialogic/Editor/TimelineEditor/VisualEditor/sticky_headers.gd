@tool
class_name DialogicStickyHeaders
extends VBoxContainer

## Context rows pinned over the top of the visual timeline: one row per branch the topmost
## visible event sits inside. A grouped branch (a Choice) shows its group's pill and its own
## header side by side. Each part is a real DialogicEventBlock copying its timeline row, so it
## looks the same and its fields stay editable. Everything here reads the row model, never the
## timeline's blocks, so a row shows whether or not its block is built. Clicks, drops and reveals
## resolve to the timeline row.

## Most rows shown; the innermost context is kept.
const MAX_ROWS := 4
## A row leaving the context is hidden and kept for this many row-set changes, so scrolling back
## shows it again without building or rebinding its copies.
const CACHE_CHANGES := 16
## A row evicted from the cache is parked hidden, up to this many per kind, and given to the next
## new row of its kind: rebinding its copies costs a fraction of building them.
const POOL_SIZE := 8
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

## refresh() showed other rows or changed the stack's height.
signal stack_changed

## One sticky row. A branch row shows branch's header, after its group's pill when it is a
## grouped event. A group row shows only the pill of starter's group, for when the run's own
## members are at the top.
class Row:
	## The branch whose header this row shows, or null for a group row.
	var branch: DialogicTimelineRowModel.Row
	## The starter of the group whose pill this row shows, or null.
	var starter: DialogicTimelineRowModel.Row
	var container: HBoxContainer
	var header_copy: DialogicEventBlock
	var bar_copy: DialogicEventBlock
	## On a branch row: draws preview_text, the branch's lines scrolled under the rows.
	var preview: Control
	var preview_text := ""
	## The row-set change that last showed or hid this row; see CACHE_CHANGES.
	var last_used := 0

	func _init(branch_row: DialogicTimelineRowModel.Row, group_starter: DialogicTimelineRowModel.Row) -> void:
		branch = branch_row
		starter = group_starter


var _editor: DialogicVisualTimelineEditor
var _timeline_area: DialogicTimelineArea
var _event_block_scene: PackedScene
var _settings: DialogicVisualEditorSettings
## Shown rows, outermost first.
var _rows: Array[Row] = []
# Shown and cached rows, by the timeline row they show.
var _branch_rows: Dictionary[DialogicTimelineRowModel.Row, Row] = {}
var _group_rows: Dictionary[DialogicTimelineRowModel.Row, Row] = {}
var _change_count := 0
# Evicted rows put aside for new rows of their kind; see POOL_SIZE.
class _Pool:
	var rows: Array[Row] = []
# Keyed by _get_kind().
var _pools: Dictionary[Array, _Pool] = {}
# A spoken line's preview, kept while its raw line holds; see forget_preview_lines().
class _PreviewLine:
	var raw := ""
	var shown := ""
var _preview_lines: Dictionary[DialogicEvent, _PreviewLine] = {}
# The stack height the background was last queued at; see refresh().
var _drawn_stack_height := 0.0
var _drop_line: ColorRect
# A left press on a row part that is still a click: no drag yet, not released.
var _press_armed := false
var _press_position := Vector2.ZERO


## The editor whose rows these copy: it selects, drags and builds them and takes the copies' edits.
## Rows are placed through timeline_area, which reads the editor's row model.
func setup(editor: DialogicVisualTimelineEditor, timeline_area: DialogicTimelineArea,
		event_block_scene: PackedScene, settings: DialogicVisualEditorSettings) -> void:
	_editor = editor
	_timeline_area = timeline_area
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
	# The rows cover what is under them, so the context is that of the first row below them.
	# One retry settles it: the new rows' height decides which row that is.
	var top_row: DialogicTimelineRowModel.Row = null
	var changed := false
	for _pass in 2:
		var stack_bottom := get_stack_height()
		top_row = _get_top_row(stack_bottom)
		if _apply(_get_context(top_row, stack_bottom)):
			changed = true
		if is_equal_approx(stack_bottom, get_stack_height()):
			break
	_update_previews(top_row)
	# The background spans the stack, which a new row set or a re-wrapped header (a resize, an
	# edit) changes; a resize alone doesn't redraw this node.
	var stack_height := get_stack_height()
	if changed or stack_height != _drawn_stack_height:
		_drawn_stack_height = stack_height
		queue_redraw()
		stack_changed.emit()


## Scrolling fires before the scroll area moves its content, so measuring then reads stale
## positions; the refresh waits for the next frame, after the layout has caught up.
func _queue_refresh() -> void:
	set_process(true)


func _process(_delta: float) -> void:
	set_process(false)
	refresh()


## Frees every row, cached ones too, as when the timeline is cleared or reloaded.
func clear_rows() -> void:
	for rows_by_key: Dictionary[DialogicTimelineRowModel.Row, Row] in [_branch_rows, _group_rows]:
		for row: Row in rows_by_key.values():
			row.container.queue_free()
		rows_by_key.clear()
	_drop_pools()
	forget_preview_lines()
	_rows = []
	queue_redraw()


## Chip labels read the rows around their line, so a structural change or a chip refit outdates
## every kept preview line. An edit to a line's own text or speaker is caught by its raw line.
func forget_preview_lines() -> void:
	_preview_lines.clear()


func _notification(what: int) -> void:
	# Copies theme and colour themselves only when built, so parked ones would keep the old theme.
	if what == NOTIFICATION_THEME_CHANGED:
		_drop_pools()


func _drop_pools() -> void:
	for pool: _Pool in _pools.values():
		for row in pool.rows:
			row.container.queue_free()
	_pools.clear()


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


## Mirrors each timeline row's selection onto its copy.
func sync_selection() -> void:
	for row in _rows:
		for part: Array in [[row.header_copy, row.branch], [row.bar_copy, row.starter]]:
			# Deleted rows linger here until the next refresh().
			if part[0] == null or _is_removed(part[1]):
				continue
			if part[1].selected:
				part[0].visual_select()
			else:
				part[0].visual_deselect()


## The row part under global_pos, resolved to its timeline row; null when not over a row.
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


## Shows the rows the view would have scrolled shift past where it is laid out, settled as
## refresh() settles them, and returns their height. Unchanged while a row is being edited.
func fit_to_scroll(shift: float) -> float:
	if _has_focused_row():
		return get_stack_height()
	for _pass in 2:
		var stack_bottom := get_stack_height()
		_apply(_get_context(_get_top_row(stack_bottom + shift), stack_bottom + shift))
		if is_equal_approx(stack_bottom, get_stack_height()):
			break
	return get_stack_height()


## Scrolls at once so row sits at the view's top under the rows of its own context, where its
## sticky row would unpin. Those rows are shown now, so their height is known before the scroll.
func jump_to(row: DialogicTimelineRowModel.Row) -> void:
	# With row at the top, the stack ends at its top, so the context is read there.
	_apply(_get_context(row, _timeline_area.get_row_top(row)))
	# Rounded up, row's top is under the stack rather than leaving the row above it peeking out.
	_timeline_area.scroll_vertical += ceili(_timeline_area.get_row_top(row) - get_stack_height())
	# Rows built above the view may measure taller than predicted; row stays put.
	_timeline_area.anchor_row(row)
	# A scroll clamped at the end may not move, and only a scroll queues the refresh.
	_queue_refresh()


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


## The first shown timeline row reaching below y in the timeline area's space, by the row model.
func _get_top_row(area_y: float) -> DialogicTimelineRowModel.Row:
	var rows := _timeline_area.rows.rows
	if rows.is_empty():
		return null
	var row := rows[_timeline_area.get_rows_between(area_y, area_y).x]
	if row.is_shown() and _timeline_area.get_row_top(row) + row.get_height() > area_y:
		return row
	# area_y is in the gap below row: the next shown row is the first reaching below it.
	for index in range(row.index + 1, rows.size()):
		if rows[index].is_shown():
			return rows[index]
	return null


## The rows giving top its context, outermost first: one per enclosing branch, plus a group row
## when top is itself a grouped event whose bar has scrolled under the rows (above stack_bottom,
## in the timeline area's space).
func _get_context(top: DialogicTimelineRowModel.Row, stack_bottom: float) -> Array[Row]:
	var context: Array[Row] = []
	if top == null:
		return context
	# Nothing collapsed or folded can be context: you can't be inside it. A folded group's bar is
	# the group itself, and a collapsed branch's end row is the only shown row claiming it.
	var starter := top.group_starter
	if starter and not starter.is_group_folded() and _timeline_area.get_row_top(starter) < stack_bottom:
		context.push_front(Row.new(null, starter))
	var branch := top.parent
	while branch:
		if not branch.collapsed:
			context.push_front(Row.new(branch, branch.group_starter))
		branch = branch.parent
	return context.slice(maxi(context.size() - MAX_ROWS, 0))


## Makes the shown rows match wanted, reusing shown and cached rows. Returns whether the shown
## rows changed.
func _apply(wanted: Array[Row]) -> bool:
	var rows: Array[Row] = []
	for want in wanted:
		var is_group_row := want.branch == null
		var rows_by_key := _group_rows if is_group_row else _branch_rows
		var key := want.starter if is_group_row else want.branch
		var row: Row = rows_by_key.get(key)
		# A branch regrouped since its row was built needs a different row.
		if row != null and row.starter != want.starter:
			_park_row(row)
			row = null
		if row == null:
			row = _take_pooled(want.branch, want.starter)
			if row == null:
				row = _create_row(want.branch, want.starter)
			rows_by_key[key] = row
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


## Parks (see _park_row()) cached rows unused for CACHE_CHANGES row-set changes, or whose timeline row was deleted.
func _evict_cached_rows() -> void:
	for rows_by_key: Dictionary[DialogicTimelineRowModel.Row, Row] in [_branch_rows, _group_rows]:
		for key: DialogicTimelineRowModel.Row in rows_by_key.keys():
			var row: Row = rows_by_key[key]
			if row.container.visible:
				continue
			var deleted := row.header_copy != null and _is_removed(row.branch) \
					or row.bar_copy != null and _is_removed(row.starter)
			if deleted or _change_count - row.last_used > CACHE_CHANGES:
				_park_row(row)
				rows_by_key.erase(key)


# A timeline row that left the model, as a deleted event's does.
func _is_removed(timeline_row: DialogicTimelineRowModel.Row) -> bool:
	return _timeline_area.rows.get_row(timeline_row.event) != timeline_row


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


# The event scripts of a row's group pill and header: rows of one kind have the same copies.
static func _get_kind(branch: DialogicTimelineRowModel.Row, starter: DialogicTimelineRowModel.Row) -> Array:
	return [starter.event.get_script() if starter else null, branch.event.get_script() if branch else null]


# Puts a row out of use aside, hidden, for _take_pooled(), or frees it when its pool is full.
func _park_row(row: Row) -> void:
	var kind := _get_kind(row.branch, row.starter)
	if not _pools.has(kind):
		_pools[kind] = _Pool.new()
	var pool := _pools[kind]
	if pool.rows.size() >= POOL_SIZE:
		row.container.queue_free()
		return
	row.container.hide()
	# An edit to its events before it is reused mustn't reach it.
	for copy: DialogicEventBlock in [row.bar_copy, row.header_copy]:
		if copy:
			copy.release()
	pool.rows.append(row)


# A row put aside by _park_row(), rebound to branch and starter, or null.
func _take_pooled(branch: DialogicTimelineRowModel.Row, starter: DialogicTimelineRowModel.Row) -> Row:
	var pool: _Pool = _pools.get(_get_kind(branch, starter))
	if pool == null or pool.rows.is_empty():
		return null
	var bar_info: Array = starter.event.get_event_editor_info() if starter else []
	var header_info: Array = branch.event.get_event_editor_info() if branch else []
	var row: Row = pool.rows.back()
	if row.bar_copy and not row.bar_copy.matches_editor_info(bar_info) \
			or row.header_copy and not row.header_copy.matches_editor_info(header_info):
		# The info changed shape (a setting did); none of these rows fit any more.
		for stale in pool.rows:
			stale.container.queue_free()
		pool.rows.clear()
		return null
	pool.rows.pop_back()
	# Shown first, like the view's pooled blocks: rebind() lays out only what is visible in the tree.
	row.container.show()
	row.branch = branch
	row.starter = starter
	if row.bar_copy:
		_rebind_copy(row.bar_copy, starter, bar_info, true)
	if row.header_copy:
		_rebind_copy(row.header_copy, branch, header_info, false)
		if starter:
			row.header_copy.set_indent(0)
		row.preview_text = ""
		row.preview.queue_redraw()
	return row


func _create_row(branch: DialogicTimelineRowModel.Row, starter: DialogicTimelineRowModel.Row) -> Row:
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
		row.bar_copy.gui_input.connect(_on_part_gui_input.bind(row, true))
	if branch:
		row.header_copy = _create_copy(row, branch, false)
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
## the rows: those before the next row's timeline row, or before top for the innermost row.
func _update_previews(top: DialogicTimelineRowModel.Row) -> void:
	var timeline_rows := _timeline_area.rows.rows
	for i in _rows.size():
		var row := _rows[i]
		if row.preview == null:
			continue
		var limit := top.index
		if i + 1 < _rows.size():
			var next := _rows[i + 1]
			limit = (next.branch if next.branch else next.starter).index
		var lines := PackedStringArray()
		for index in range(row.branch.index + 1, limit):
			var line_row := timeline_rows[index]
			if line_row.parent == row.branch and line_row.event is DialogicTextEvent:
				lines.append(_get_preview_line(row.header_copy, line_row.event))
		var text := PREVIEW_SEPARATOR.join(lines)
		if text != row.preview_text:
			row.preview_text = text
			row.preview.queue_redraw()


# text_event's spoken line as copy shows it, chips as their labels.
func _get_preview_line(copy: DialogicEventBlock, text_event: DialogicTextEvent) -> String:
	var raw := get_spoken_line(text_event)
	var line: _PreviewLine = _preview_lines.get(text_event)
	if line == null or line.raw != raw:
		line = _PreviewLine.new()
		line.raw = raw
		line.shown = copy.get_display_text(raw, text_event)
		_preview_lines[text_event] = line
	return line.shown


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


# A copy of real's header or group bar, built from its row and event alone. Its fields edit the
# event itself; the editor passes each edit on to real's block, if built.
func _create_copy(row: Row, real: DialogicTimelineRowModel.Row, group_bar_only: bool) -> DialogicEventBlock:
	var copy: DialogicEventBlock = _event_block_scene.instantiate()
	copy.resource = real.event
	copy.mirror_of = real
	copy.settings = _settings
	# Its header wraps at the view's edge, as the row's does.
	copy.timeline_area = _timeline_area
	copy.chip_context_source = _editor.get_chip_context
	row.container.add_child(copy)
	copy.build_editor(true, false)
	copy.show_as_mirror(group_bar_only)
	# Through mirror_of, which _rebind_copy() changes.
	copy.content_changed.connect(func() -> void: _editor.on_row_edited_elsewhere(copy.mirror_of))
	copy.chip_context_changed.connect(func() -> void: _editor.on_row_chip_context_edited_elsewhere(copy.mirror_of))
	return copy


# Gives a copy put aside by _park_row() real's event; info is its editor info, which
# matches_editor_info() accepted.
func _rebind_copy(copy: DialogicEventBlock, real: DialogicTimelineRowModel.Row, info: Array, group_bar_only: bool) -> void:
	copy.resource = real.event
	copy.mirror_of = real
	copy.rebind(info)
	copy.show_as_mirror(group_bar_only)


## Only text editing counts: clicking a row also focuses its block, and that must not freeze it.
func _has_focused_row() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return (focus is LineEdit or focus is TextEdit) and is_ancestor_of(focus)


## A click selects the timeline row a part stands for and jumps to it (see jump_to()); pressing
## and moving past DRAG_THRESHOLD drags it instead. A right-click opens its context menu.
func _on_part_gui_input(event: InputEvent, row: Row, on_pill: bool) -> void:
	var timeline_row := row.starter if on_pill else row.branch
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if event.pressed:
			_press_position = get_global_mouse_position()
			_press_armed = true
		elif _press_armed:
			# Only the chevrons collapse; a click elsewhere selects and jumps. A selected row stays
			# selected: select_row() would toggle a lone selection off.
			_press_armed = false
			if not timeline_row.selected:
				_editor.select_row(timeline_row, false)
			jump_to(timeline_row)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		accept_event()
		# The menu acts on a block, which ensure_entry() gives the row.
		(_editor.ensure_entry(timeline_row) as DialogicEventBlock).open_context_menu()
	elif event is InputEventMouseMotion and _press_armed \
			and DialogicTimelineArea.is_past_drag_threshold(_press_position, get_global_mouse_position()):
		_press_armed = false
		_editor.drag_row(timeline_row, on_pill)


func _on_pill_fold_toggled(_folded: bool, row: Row) -> void:
	_close_and_reveal(row, true)


func _on_header_collapse_toggled(_collapsed: bool, row: Row) -> void:
	_close_and_reveal(row, false)


func _close_and_reveal(row: Row, on_pill: bool) -> void:
	var timeline_row := row.starter if on_pill else row.branch
	var with_siblings := Input.is_key_pressed(KEY_CTRL)
	if on_pill:
		_editor.fold_group(timeline_row, true, with_siblings)
	else:
		_editor.collapse_content(timeline_row, true, with_siblings)
	# indent_events() lays the timeline out over the next two frames.
	await get_tree().process_frame
	await get_tree().process_frame
	# Scrolls the closed row back out from under the rows, as if its sticky row slid into the timeline.
	_timeline_area.scroll_to_row(timeline_row)
