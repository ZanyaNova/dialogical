@tool
class_name DialogicTimelineArea
extends ScrollContainer

# Script of the TimelineArea (that contains the event blocks).
# Manages the drawing of the event lines and event dragging.


enum DragTypes {NOTHING, NEW_EVENT, EXISTING_EVENTS, GENERATED_EVENT}

## Distance the mouse must move with the button down before a drag starts, in unscaled pixels,
## so a click with hand jitter never moves an event.
const DRAG_THRESHOLD := 8.0
## Distance from the top or bottom edge where a drag starts scrolling, in unscaled pixels.
const AUTO_SCROLL_MARGIN := 48.0
## Scroll speed with the mouse at or past the edge, in unscaled pixels per second.
const AUTO_SCROLL_MAX_SPEED := 1200.0

## Group lines stay fainter than their members' lines in both states, so a choice's own line
## reads apart from its group's. The unselected value also tints the group bar pill.
const UNSELECTED_GROUP_LINE_ALPHA := 0.25
## Unselected group lines scale with the line opacity setting by this fraction of it, which keeps
## UNSELECTED_GROUP_LINE_ALPHA at the setting's default of 0.4.
const UNSELECTED_GROUP_LINE_FRACTION := UNSELECTED_GROUP_LINE_ALPHA / 0.4
const SELECTED_GROUP_LINE_ALPHA := 0.6
## Gap between an end marker's buttons and the branch line running on past them, in unscaled
## pixels.
const BRANCH_CONTINUATION_GAP := 8.0
## Length of the stroke a branch line ends with along its end marker, in unscaled pixels.
const BRANCH_STROKE_LENGTH := 100.0
## Thickness of the line marking where a dragged event will drop, in unscaled pixels.
const DROP_LINE_WIDTH := 1.5
## Seconds a drag must hover a sticky row before the timeline scrolls to that row's header, or a
## collapsed branch or folded group before it opens.
const DRAG_DWELL := 0.4
## How far down the room below the sticky rows a jump puts its row's top, from 0 (just below them)
## to 1 (the view's bottom); see scroll_to_row().
const JUMP_FRACTION := 0.3
## scroll_to_row()'s fraction for scrolling the least that shows the row.
const KEEP_VISIBLE := -1.0


## The row a drop point is over, and which half of it. A sticky row's row may have no block.
class DropHit:
	var row: DialogicTimelineRowModel.Row
	var lower_half: bool
	## Over a sticky row rather than the timeline; the row draws the drop line at line_y.
	var from_sticky_row := false
	## That sticky row is a group bar rather than its starter's header.
	var sticky_group_bar := false
	var line_y := NAN

	func _init(hit_row: DialogicTimelineRowModel.Row, is_lower_half: bool) -> void:
		row = hit_row
		lower_half = is_lower_half

	func is_same_target(other: DropHit) -> bool:
		return other != null and row == other.row and from_sticky_row == other.from_sticky_row \
				and sticky_group_bar == other.sticky_group_bar


## A collapsed branch or folded group a drag opened by hovering it. It closes again once the
## drag leaves it, unless the drop lands inside.
class DragOpenedSection:
	## The header row: the branch opener or the group starter.
	var row: DialogicTimelineRowModel.Row
	## Unfolded row's group rather than expanded its branch.
	var is_group: bool

	func _init(opened_row: DialogicTimelineRowModel.Row, opened_group: bool) -> void:
		row = opened_row
		is_group = opened_group

	## Whether the row at index is the header or anything down to the last row.
	func spans(index: int) -> bool:
		return index >= row.index and index <= _get_last_row().index

	## Whether a drop at row index lands inside, below the header.
	func holds_drop(index: int) -> bool:
		return index > row.index and index <= _get_last_row().index

	## Closes it again through editor; the header may have scrolled out of view since.
	func close(editor: DialogicVisualTimelineEditor) -> void:
		if is_group:
			editor.fold_group(row, true)
		else:
			editor.collapse_content(row, true)

	func _get_last_row() -> DialogicTimelineRowModel.Row:
		return row.get_group_end() if is_group else row.end

## Set by the visual editor; null in previews, which have no sticky rows.
var sticky_headers: DialogicStickyHeaders = null
## Set through setup(); null in previews, which draw and hit nothing.
var visual_editor: DialogicVisualTimelineEditor = null
## The timeline's rows, which place everything this area draws and hits; set through setup().
var rows: DialogicTimelineRowModel = null
## Overview of the timeline beside this area, left of scroll_bar; null in previews.
var minimap: DialogicTimelineMinimap = null
## The vertical scroll bar shown right of the minimap, sharing this area's own hidden bar's range;
## null in previews. See _update_scroll_bar().
var scroll_bar: VScrollBar = null
## Injected by the visual editor through set_settings(); previews keep the defaults.
var settings := DialogicVisualEditorSettings.new()

var drag_type: DragTypes = DragTypes.NOTHING
var drag_data: Variant
var drag_to_position := 0:
	set(value):
		drag_to_position = value
		drag_to_position_updated = true
var dragging := false
var drag_to_position_updated := false
# scroll_vertical is an int; slow speeds would truncate to zero without carrying the fraction.
var _auto_scroll_remainder := 0.0
# What a drag is hovering that reacts to a dwell, and for how long.
var _dwell_hit: DropHit = null
var _dwell_time := 0.0
var _drop_on_sticky_row := false
# Sections this drag opened, outermost first. Each opened while hovering inside the one before.
var _drag_opened: Array[DragOpenedSection] = []
# The row whose place in the view a change in the heights of rows above it must not move, and its
# top's y in the view; see anchor_row(). Rows built or measured above the view differ from their
# predictions, and the scroll follows them in the same frame.
var _scroll_anchor: DialogicTimelineRowModel.Row = null
var _scroll_anchor_y := 0.0
# Set while update_extent() scrolls to the anchor, so that scroll doesn't move the anchor.
var _anchoring := false
var _extent_queued := false
# The row under the mouse; see _update_hover().
var _hovered_block: DialogicEventBlock = null


## A drop at index; hit is what was under the mouse at release, taken before the drag's opened
## sections close and move the rows, or null.
signal drag_completed(type: int, index: int, data: Variant, hit: DropHit)
signal drag_canceled()


func _ready() -> void:
	if owner.get_parent() is SubViewport:
		return

	# A row wider than the view grows this area rightward only, under the minimap and clipped by its
	# parent, so rows keep their place. Set here: the scene's full-rect preset grows both ways, and
	# the scene can't keep the default it would override that with.
	grow_horizontal = GROW_DIRECTION_END
	resized.connect(_queue_extent_update)
	_add_minimap()
	_add_scroll_bar()
	get_v_scroll_bar().value_changed.connect(_update_hover.unbind(1))
	get_v_scroll_bar().value_changed.connect(_on_scrolled.unbind(1))

	# This prevents the view to turn black if you are editing this scene in Godot
	if find_parent("EditorView"):
		%TimelineArea.get_theme_color("background_color", "CodeEdit")


func set_settings(visual_settings: DialogicVisualEditorSettings) -> void:
	settings = visual_settings
	settings.changed.connect(_apply_settings.unbind(1))
	_apply_settings()


## Minimap or scroll bar, row spacing, and line opacity.
func _apply_settings() -> void:
	var _scale := DialogicUtil.get_editor_scale()
	minimap.visible = settings.minimap
	minimap.min_compression = settings.minimap_min_compression
	minimap.labels_pinned = settings.minimap_labels_pinned
	_update_scroll_bar()
	%Timeline.add_theme_constant_override("separation", int(settings.row_spacing * _scale))
	queue_redraw()


## Width from global_x in the timeline to the view's right edge, where rows end: the area doesn't
## scroll sideways, so the timeline is as wide as the view unless a row's minimum passes it. The
## edge is where the anchors put this area's, which that row can't move: it grows this area past
## the edge, clipped by its parent. The minimap and scroll bar sit beyond the edge.
func get_room_to_edge(global_x: float) -> float:
	return get_parent_control().get_global_rect().end.x + offset_right - global_x


## Redraws what shows selection: the lines, and the minimap's bars, which a scroll never redraws.
func update_selection() -> void:
	queue_redraw()
	if minimap:
		minimap.refresh()


## The visual editor and its rows, which place the lines, drop targets and minimap bars.
func setup(editor: DialogicVisualTimelineEditor, row_model: DialogicTimelineRowModel) -> void:
	visual_editor = editor
	rows = row_model
	rows.layout_changed.connect(_queue_extent_update)
	minimap.setup(self, %Timeline, rows)


## row's top in this area's space, from the row model: its block may not exist.
func get_row_top(row: DialogicTimelineRowModel.Row) -> float:
	return %Timeline.global_position.y - global_position.y + rows.get_offset(row)


## Row offsets' distance below the scrolled content's top: the panel's top margin. A row's top
## shows at its offset plus this, less scroll_vertical, in this area's space.
func get_content_top() -> float:
	return get_theme_stylebox(&"panel").get_margin(SIDE_TOP)


## The indexes of the rows at local_top and local_bottom in this area's space (see
## DialogicTimelineRowModel.get_row_at_y()). Rows needs at least one row.
func get_rows_between(local_top: float, local_bottom: float) -> Vector2i:
	var timeline_y: float = %Timeline.global_position.y - global_position.y
	return Vector2i(rows.get_row_at_y(local_top - timeline_y).index,
			rows.get_row_at_y(local_bottom - timeline_y).index)


## Scrolls row into the room below the sticky rows it will have there, then holds it while rows
## built on the way correct their predicted heights (see anchor_row()). A fraction from 0 to 1 puts
## row's top that far down the room (a jump, JUMP_FRACTION); KEEP_VISIBLE scrolls the least that
## shows row whole, or its top when it is taller than the room.
func scroll_to_row(row: DialogicTimelineRowModel.Row, fraction := KEEP_VISIBLE) -> void:
	# A reveal grows the content before the deferred extent update; the scroll bar would clamp.
	var extent := get_scroll_extent()
	%Timeline.custom_minimum_size.y = extent
	var bar := get_v_scroll_bar()
	bar.max_value = maxf(bar.max_value, extent)
	var max_scroll := maxi(int(extent - size.y), 0)
	var content_top := get_content_top()
	# The scroll as laid out; a scroll set this frame isn't laid out yet.
	var layout_scroll: float = global_position.y - %Timeline.global_position.y + content_top
	var top := rows.get_offset(row) + content_top
	var bottom := top + row.get_height()
	# The sticky rows depend on the scroll, and the scroll on their height; settle in a few passes.
	var target := scroll_vertical
	var fitted := target
	for _pass in 3:
		var stack := sticky_headers.fit_to_scroll(target - layout_scroll) if sticky_headers else 0.0
		fitted = target
		var wanted := scroll_vertical
		if fraction >= 0.0:
			# Rounded up, a row at the room's top is under the stack, not leaving the row above peeking.
			wanted = ceili(top - stack - fraction * (size.y - stack))
		else:
			if bottom > wanted + size.y:
				wanted = ceili(bottom - size.y)
			if top < wanted + stack:
				wanted = floori(top - stack)
		wanted = clampi(wanted, 0, max_scroll)
		if wanted == target:
			break
		target = wanted
	# Unsettled after the passes, the stack shows the rows of the scroll before target.
	if sticky_headers and fitted != target:
		sticky_headers.fit_to_scroll(target - layout_scroll)
	scroll_vertical = target
	anchor_row(row)


## Whether row shows below the sticky rows: whole, or, when it is taller than the room there, from
## a top inside the room or above it down past the room's bottom. Stepping through a long row then
## never jumps back to its top.
func shows_row(row: DialogicTimelineRowModel.Row) -> bool:
	var top := rows.get_offset(row) + get_content_top()
	var bottom := top + row.get_height()
	var stack := sticky_headers.get_stack_height() if sticky_headers else 0.0
	var room_top := scroll_vertical + stack
	var room_bottom := scroll_vertical + size.y
	if bottom - top > room_bottom - room_top:
		return top < room_bottom and bottom >= room_bottom
	return top >= room_top and bottom <= room_bottom


## Highlights the row whose whole rect holds the mouse. Tracked here from every mouse motion,
## since a row's own mouse_entered/exited lose the mouse to fields and popups inside it. Over
## the sticky rows or outside the timeline nothing is hovered.
func _update_hover() -> void:
	var hit := get_drop_hit(get_global_mouse_position())
	var block: DialogicEventBlock = null
	if hit != null and not hit.from_sticky_row:
		block = hit.row.entry as DialogicEventBlock
	if block == _hovered_block:
		return
	if is_instance_valid(_hovered_block):
		_hovered_block.set_hovered(false)
	_hovered_block = block
	if block:
		block.set_hovered(true)


## Forgets entry as the hovered block, as the visual editor takes it out of the timeline.
func forget_hovered(entry: DialogicTimelineEntry) -> void:
	if entry == _hovered_block:
		_hovered_block = null


#region EVENT DRAGGING
################################################################################

static func is_past_drag_threshold(press_position: Vector2, mouse_position: Vector2) -> bool:
	return press_position.distance_to(mouse_position) > DRAG_THRESHOLD * DialogicUtil.get_editor_scale()


## Set while the visual editor is filtered. A drag still starts (a palette press always begins one),
## but finds no drop target, and releasing over the timeline warns instead of dropping.
var reorder_locked := false


func start_dragging(type:DragTypes, data:Variant) -> void:
	dragging = true
	drag_type = type
	drag_data = data
	drag_to_position_updated = false


func _input(event:InputEvent) -> void:
	if event is InputEventMouseMotion:
		_update_hover()
	if !dragging:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if !event.is_pressed():
			finish_dragging(get_global_mouse_position())


func _process(delta:float) -> void:
	if !dragging or reorder_locked:
		return

	var mouse := get_global_mouse_position()
	_auto_scroll(delta, mouse)

	var hit := get_drop_hit(mouse)
	_drop_on_sticky_row = hit != null and hit.from_sticky_row
	if sticky_headers:
		sticky_headers.show_drop_line(hit.line_y if _drop_on_sticky_row else NAN)
	_close_left_sections(hit)
	_dwell(delta, hit)
	if hit:
		drag_to_position = get_drop_index(hit.row, hit.lower_half)
		queue_redraw()
		return

	if get_global_rect().has_point(mouse):
		if rows.rows.is_empty():
			drag_to_position = 0
			queue_redraw()
		elif mouse.y - %Timeline.global_position.y > rows.get_content_height():
			drag_to_position = rows.rows.size()
			queue_redraw()


## Ends the drag released at the global position release_at: a drop there when inside this area.
func finish_dragging(release_at: Vector2) -> void:
	dragging = false
	_drop_on_sticky_row = false
	_dwell_hit = null
	anchor_row(null)
	if sticky_headers:
		sticky_headers.show_drop_line(NAN)
	var dropped := drag_to_position_updated and get_global_rect().has_point(release_at)
	var hit := get_drop_hit(release_at) if dropped else null
	if reorder_locked and get_global_rect().has_point(release_at):
		push_warning("Dialogic: events can't be dragged while the timeline is filtered. Close the filter bar first.")
	# Innermost first; indexes don't change until the drop is applied.
	for i in range(_drag_opened.size() - 1, -1, -1):
		if not dropped or not _drag_opened[i].holds_drop(drag_to_position):
			_drag_opened[i].close(visual_editor)
	_drag_opened.clear()
	if dropped:
		drag_completed.emit(drag_type, drag_to_position, drag_data, hit)
	else:
		drag_canceled.emit()
	queue_redraw()


## The shown row under global_pos, placed by the row model; null over the gap between rows, empty
## space or outside the scroll area. Sticky rows cover the timeline under them, so over them only a
## sticky row can be hit.
func get_drop_hit(global_pos: Vector2) -> DropHit:
	if not get_global_rect().has_point(global_pos):
		return null
	if sticky_headers and sticky_headers.covers(global_pos):
		return sticky_headers.get_drop_hit(global_pos)
	if rows == null or rows.rows.is_empty():
		return null
	var local_y := global_pos.y - global_position.y
	var row := rows.rows[get_rows_between(local_y, local_y).x]
	var top := get_row_top(row)
	var bottom := top + row.get_height()
	if row.entry == null or not row.is_shown() or local_y <= top or local_y >= bottom:
		return null
	return DropHit.new(row, local_y > (top + bottom) / 2.0)


## The %Timeline index a drop on row inserts at: above it for the upper half, below it for the
## lower. A collapsed branch hides what is below its header, so the whole header drops above.
## A folded group stands in for its run, so its lower half drops after the run.
static func get_drop_index(row: DialogicTimelineRowModel.Row, lower_half: bool) -> int:
	if row.is_group_folded():
		return row.get_group_end().index + 1 if lower_half else row.index
	var is_collapsed_branch := row.end != null and row.collapsed
	if lower_half and not is_collapsed_branch:
		return row.index + 1
	return row.index


## Hovering one target for DRAG_DWELL acts on it: a sticky row scrolls the timeline to its header,
## a collapsed branch or folded group opens. A starter whose branch is also collapsed opens its
## group first, then its branch after a second dwell.
func _dwell(delta: float, hit: DropHit) -> void:
	# What is being dragged is never a target, so a drag from a sticky row doesn't reveal its source.
	var is_dragged: bool = drag_type == DragTypes.EXISTING_EVENTS and hit != null and hit.row in drag_data
	if hit == null or is_dragged or not (hit.from_sticky_row or _opens_on_dwell(hit.row)):
		_dwell_hit = null
		return
	if not hit.is_same_target(_dwell_hit):
		_dwell_hit = hit
		_dwell_time = 0.0
		return
	_dwell_time += delta
	if _dwell_time < DRAG_DWELL:
		return
	_dwell_hit = null
	var row := hit.row
	if hit.from_sticky_row:
		scroll_to_row(row)
	elif row.is_group_folded():
		visual_editor.fold_group(row, false)
		_drag_opened.append(DragOpenedSection.new(row, true))
	else:
		visual_editor.collapse_content(row, false)
		_drag_opened.append(DragOpenedSection.new(row, false))


## A collapsed branch or folded group.
func _opens_on_dwell(row: DialogicTimelineRowModel.Row) -> bool:
	return row.is_group_folded() or row.end != null and row.collapsed


## Closes the opened sections the mouse has left, innermost first. Over a gap nothing changes.
## Closing a section above the mouse pulls the content under it up, so the scroll follows at once,
## before the shorter content can clamp it.
func _close_left_sections(hit: DropHit) -> void:
	if hit == null:
		return
	var row := hit.row
	var offset := rows.get_offset(row)
	var closed := false
	while not _drag_opened.is_empty() and not _drag_opened[-1].spans(row.index):
		_drag_opened.pop_back().close(visual_editor)
		closed = true
	if closed:
		scroll_vertical += int(rows.get_offset(row) - offset)
		# The closed blocks' heights catch up a frame later; the row under the mouse stays put.
		anchor_row(row)


## Scrolls while the mouse is near or past the top or bottom edge, faster the deeper it is.
## The top zone starts below the sticky rows, so hovering a row to drop on it doesn't scroll.
func _auto_scroll(delta: float, mouse: Vector2) -> void:
	var rect := get_global_rect()
	if mouse.x < rect.position.x or mouse.x > rect.end.x:
		return
	var margin := AUTO_SCROLL_MARGIN * DialogicUtil.get_editor_scale()
	var top := rect.position.y + (sticky_headers.get_stack_height() if sticky_headers else 0.0)
	var depth := 0.0
	if mouse.y < rect.position.y:
		depth = -1.0
	elif mouse.y >= top and mouse.y < top + margin:
		depth = -(top + margin - mouse.y) / margin
	elif mouse.y > rect.end.y - margin:
		depth = minf((mouse.y - (rect.end.y - margin)) / margin, 1.0)
	if depth == 0.0:
		_auto_scroll_remainder = 0.0
		return
	_auto_scroll_remainder += depth * AUTO_SCROLL_MAX_SPEED * DialogicUtil.get_editor_scale() * delta
	var step := int(_auto_scroll_remainder)
	scroll_vertical += step
	_auto_scroll_remainder -= step

#endregion


#region LINE DRAWING
################################################################################

func _draw() -> void:
	var _scale := DialogicUtil.get_editor_scale()
	var line_width := settings.line_width * _scale
	var horizontal_line_length := BRANCH_STROKE_LENGTH * _scale

	if rows == null or rows.rows.is_empty():
		return

	## Draw Event Lines
	# Only lines reaching into the view draw, placed by the row model. A row without a block (an
	# ancestor above the view) draws its branch and group lines only: its body is out of view.
	var line_rows := _get_line_rows()
	_learn_line_insets(line_rows)
	for row in line_rows:
		if row.is_end() or not row.is_shown():
			continue
		var block := row.entry as DialogicEventBlock

		var top := get_row_top(row)
		if settings.group_lines and row.is_group_starter() and not row.is_group_folded():
			var group_end := row.get_group_end()
			if is_line_in_view(top, get_row_top(group_end) + group_end.get_height(), size.y):
				_draw_group_line(row, line_width)

		# A folded group shows only its bar; its lines would hang off a hidden icon.
		if row.is_group_folded():
			continue

		if not (row.event.can_contain_events or block and block.has_any_enabled_body_content):
			continue

		var lines_bottom := top + row.get_height()
		if row.end != null:
			lines_bottom = maxf(lines_bottom, get_row_top(row.end) + row.end.get_height())
		if not is_line_in_view(top, lines_bottom, size.y):
			continue

		var origin := get_line_origin(row, line_width)
		var selected: bool = row.selected or row.end != null and row.end.selected
		var color := _line_color(row.event.event_color, selected)

		if block and draws_body_line(block):
			var body_bottom := top + row.get_height() - line_width / 2
			# A list's line ends in a stroke under it, like a branch.
			var stroke := horizontal_line_length if row.event.body_shows_list else 0.0
			DialogicHierarchyLine.draw(self, origin, body_bottom, stroke, line_width, color)

		## If the indentation has not changed, nothing else happens
		var next: DialogicTimelineRowModel.Row = rows.rows[row.index + 1] if row.index + 1 < rows.rows.size() else null
		if next == null or row.depth >= next.depth:
			continue

		## Draw connection between opening and end branch events
		if row.event.can_contain_events and row.end != null:
			var bottom_y := get_row_top(row.end) + row.end.get_height() / 2 - line_width / 2
			DialogicHierarchyLine.draw(self, origin, bottom_y, horizontal_line_length, line_width, color)
			# Past the marker's buttons the line runs on to the right edge, so the end of a branch
			# reads across the whole timeline.
			var end_node := row.end.entry as DialogicBranchEndBlock
			if end_node == null:
				continue
			var continue_x := end_node.get_content_end_x() - global_position.x + BRANCH_CONTINUATION_GAP * _scale
			var line_end := minf(get_branch_line_end(row), size.x)
			if continue_x < line_end:
				draw_line(Vector2(continue_x, bottom_y), Vector2(line_end, bottom_y), color, line_width, true)

	## Draw line that indicates the dragging position
	if dragging and not _drop_on_sticky_row and get_global_rect().has_point(get_global_mouse_position()):
		# Above the row the event will precede, or below the last; at the depth it lands at.
		var height := 0.0
		var indent_level := 0
		if drag_to_position < rows.rows.size():
			height = get_row_top(rows.rows[drag_to_position]) - line_width / 2.0
			indent_level = rows.rows[drag_to_position].depth
		elif drag_to_position > 0:
			height = %Timeline.global_position.y - global_position.y + rows.get_content_height() - line_width / 2.0
		var line_start: float = %Timeline.global_position.x - global_position.x \
				+ indent_level * DialogicEventBlock.indent_size * DialogicUtil.get_editor_scale()

		var line_end: float = %Timeline.global_position.x + %Timeline.size.x - global_position.x
		draw_line(Vector2(line_start, height), Vector2(line_end, height), get_theme_color("accent_color", "Editor"), DROP_LINE_WIDTH * _scale)


## Where, in this area's space, the line past opener's end marker ends: where the content of the
## rows it closes ends, from their minimap spans, so built or not they place it alike.
func get_branch_line_end(opener: DialogicTimelineRowModel.Row) -> float:
	var end := 0.0
	for index in range(opener.index, opener.end.index):
		var row := rows.rows[index]
		if row.is_shown():
			end = maxf(end, row.get_span().y)
	return _get_timeline_x() + end


# Where a row's icon sits past its indent, and a group line past its bar's left edge, learned from
# built blocks: neither changes with depth, so a row without a block places its lines by depth.
var _icon_inset := 0.0
var _group_line_inset := 0.0


func _learn_line_insets(line_rows: Array[DialogicTimelineRowModel.Row]) -> void:
	var icon_learned := false
	for row in line_rows:
		var block := row.entry as DialogicEventBlock
		if block == null or not block.is_visible_in_tree():
			continue
		if not icon_learned:
			_icon_inset = block.get_node("%IconPanel").global_position.x - block.get_node("%PanelContainer").global_position.x
			icon_learned = true
		var bar := block.get_group_bar()
		if bar.visible:
			_group_line_inset = bar.get_line_origin().x - bar.global_position.x
			return


## Where row's line leaves its icon, in this area's space; it tucks a little under the icon, so its
## square origin never shows. x follows the row's depth, so an ancestor whose block isn't built
## still draws. y is the icon's when built, else the row's top: such a row lies above the view,
## where any start draws the same.
func get_line_origin(row: DialogicTimelineRowModel.Row, line_width: float) -> Vector2:
	var x := _get_timeline_x() + DialogicRowMetrics.get_indent_width(row.depth, row.is_group_starter()) \
			+ _icon_inset + line_width * 1.5
	var block := row.entry as DialogicEventBlock
	if block == null:
		return Vector2(x, get_row_top(row))
	var icon_panel: Control = block.get_node("%IconPanel")
	return Vector2(x, icon_panel.global_position.y - global_position.y + icon_panel.size.y - 4)


## Where a group starter's line leaves its bar's pill, in this area's space, placed as
## get_line_origin() places a row's: the bar sits one indent level left of its run.
func get_group_line_origin(starter: DialogicTimelineRowModel.Row) -> Vector2:
	var x := _get_timeline_x() + DialogicRowMetrics.get_indent_width(maxi(starter.depth - 1, 0), false) \
			+ _group_line_inset
	var block := starter.entry as DialogicEventBlock
	if block == null:
		return Vector2(x, get_row_top(starter))
	return Vector2(x, block.get_group_bar().get_line_origin().y - global_position.y)


func _get_timeline_x() -> float:
	return %Timeline.global_position.x - global_position.x


# The rows whose lines can reach into the view, in timeline order: the branches and groups around
# the view's first row, whose lines run down into it from above, then the rows in the view.
func _get_line_rows() -> Array[DialogicTimelineRowModel.Row]:
	var in_view := get_rows_between(0.0, size.y)
	var first := rows.rows[in_view.x]
	var around: Dictionary[DialogicTimelineRowModel.Row, bool] = {}
	var context := first
	while context:
		if context.group_starter and context.group_starter != first:
			around[context.group_starter] = true
		context = context.parent
		if context:
			around[context] = true
	var line_rows: Array[DialogicTimelineRowModel.Row] = []
	line_rows.assign(around.keys())
	line_rows.sort_custom(func(a: DialogicTimelineRowModel.Row, b: DialogicTimelineRowModel.Row) -> bool: return a.index < b.index)
	line_rows.append_array(rows.rows.slice(in_view.x, in_view.y + 1))
	return line_rows


## Whether a line from top down to bottom, in this area's space, shows in a view view_height tall.
static func is_line_in_view(top: float, bottom: float, view_height: float) -> bool:
	return bottom >= 0.0 and top <= view_height


## Whether block's shown body gets a line down from its icon: a list's always, any other event's
## only with the branch lines setting. Branches draw theirs to the end marker instead.
func draws_body_line(block: DialogicEventBlock) -> bool:
	if not block.is_body_shown() or block.resource.can_contain_events:
		return false
	return settings.branch_lines or block.resource.body_shows_list


func _line_color(event_color: Color, selected: bool) -> Color:
	return event_color if selected else Color(event_color, event_color.a * settings.line_opacity)


## Opacity of a group's line.
static func get_group_line_alpha(visual_settings: DialogicVisualEditorSettings, group_selected: bool) -> float:
	if group_selected:
		return SELECTED_GROUP_LINE_ALPHA
	return visual_settings.line_opacity * UNSELECTED_GROUP_LINE_FRACTION


## The line from a group bar down past its last member's end marker, ending in a branch stroke.
func _draw_group_line(starter: DialogicTimelineRowModel.Row, line_width: float) -> void:
	var group_end := starter.get_group_end()
	var origin := get_group_line_origin(starter)
	var bottom_y := get_row_top(group_end) + group_end.get_height() - line_width
	var event_color := starter.event.event_color
	var group_selected := starter.group_members.all(
			func(member: DialogicTimelineRowModel.Row) -> bool: return member.selected)
	var alpha := get_group_line_alpha(settings, group_selected)
	var color := Color(event_color, event_color.a * alpha)
	DialogicHierarchyLine.draw(self, origin, bottom_y, BRANCH_STROKE_LENGTH * DialogicUtil.get_editor_scale(), line_width, color)


#endregion


#region MINIMAP
################################################################################

## Puts the minimap beside this area, left of scroll_bar, and its label strip left of it, over
## this area. _apply_settings() hides it when the minimap setting is off; setup() gives it its rows.
func _add_minimap() -> void:
	minimap = DialogicTimelineMinimap.new()
	minimap.name = "Minimap"
	minimap.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	minimap.resized.connect(_update_scroll_bar)
	minimap.label_strip.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	get_parent().add_child.call_deferred(minimap.label_strip)
	get_parent().add_child.call_deferred(minimap)


# The area's own bar would sit at its right edge, left of the minimap, so it never shows and
# scroll_bar, at the far right, shares its range. The wheel still scrolls the area.
func _add_scroll_bar() -> void:
	vertical_scroll_mode = SCROLL_MODE_SHOW_NEVER
	scroll_bar = VScrollBar.new()
	scroll_bar.name = "ScrollBar"
	scroll_bar.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	scroll_bar.share(get_v_scroll_bar())
	scroll_bar.hide()
	_style_scroll_bar()
	get_parent().add_child.call_deferred(scroll_bar)


## Share of the map's height the timeline must shrink by, once the scroll bar shows, before it hides.
const SCROLL_BAR_HIDE_MARGIN := 0.05


# The scroll bar shows when the timeline outgrows the view, and with the minimap on only once it
# outgrows the map at its smallest scale and the map scrolls. Its width narrows the rows,
# re-predicting their heights, so near the threshold it hides again only once the map fits with
# SCROLL_BAR_HIDE_MARGIN to spare. Then lays out, left to right: this area, the minimap's label
# strip, the minimap, the bar. The strip overlaps this area unless pinned.
func _update_scroll_bar() -> void:
	var margin := -minimap.size.y * SCROLL_BAR_HIDE_MARGIN if scroll_bar.visible else 0.0
	var map_fits := settings.minimap and (rows == null or not minimap.is_scrolling(margin))
	scroll_bar.visible = not map_fits and rows != null and get_scroll_extent() > size.y
	var bar_width := scroll_bar.get_combined_minimum_size().x if scroll_bar.visible else 0.0
	var map_width := DialogicTimelineMinimap.WIDTH * DialogicUtil.get_editor_scale() if settings.minimap else 0.0
	scroll_bar.offset_left = -bar_width
	var strip_width := DialogicTimelineMinimap.get_label_strip_width() if settings.minimap else 0.0
	minimap.offset_right = -bar_width
	minimap.offset_left = -bar_width - map_width
	minimap.label_strip.offset_right = minimap.offset_left
	minimap.label_strip.offset_left = minimap.offset_left - strip_width
	offset_right = minimap.label_strip.offset_left if settings.minimap_labels_pinned else minimap.offset_left


## Shortest the vertical scroll bar's grabber gets, in unscaled pixels. The grabber is as tall as
## the view's share of the timeline plus its stylebox's minimum height, which in the editor theme
## leaves a faint pill of a few pixels on a timeline long enough to need the bar.
const MIN_GRABBER_HEIGHT := 48.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_style_scroll_bar()


# Gives scroll_bar's grabbers MIN_GRABBER_HEIGHT. The styles come from this area's theme, as the
# bar's own lookup would return these overrides and miss a theme change.
func _style_scroll_bar() -> void:
	if scroll_bar == null:
		return
	var half := MIN_GRABBER_HEIGHT * DialogicUtil.get_editor_scale() / 2.0
	for style_name: StringName in [&"grabber", &"grabber_highlight", &"grabber_pressed"]:
		var style := get_theme_stylebox(style_name, &"VScrollBar").duplicate() as StyleBox
		style.content_margin_top = maxf(style.get_margin(SIDE_TOP), half)
		style.content_margin_bottom = maxf(style.get_margin(SIDE_BOTTOM), half)
		scroll_bar.add_theme_stylebox_override(style_name, style)

#endregion


#region SPACE BELOW
################################################################################

## Room kept below the last row, so it can scroll up from the bottom edge, in unscaled pixels.
const SPACE_BELOW := 200.0


## Height the view scrolls through: the rows' content height, plus SPACE_BELOW once the content
## outgrows the view. %Timeline is kept this tall, so the minimap maps scroll from the model alone.
func get_scroll_extent() -> float:
	var content := rows.get_content_height()
	var below := SPACE_BELOW * DialogicUtil.get_editor_scale()
	return content + below if content + below > size.y else content


func _queue_extent_update() -> void:
	if rows and not _extent_queued:
		_extent_queued = true
		_update_extent.call_deferred()


func _update_extent() -> void:
	_extent_queued = false
	update_extent()


## Keeps %Timeline as tall as get_scroll_extent(), then scrolls so the anchor row stays where it was
## in the view (see anchor_row()).
func update_extent() -> void:
	var extent := get_scroll_extent()
	%Timeline.custom_minimum_size.y = extent
	_update_scroll_bar()
	var anchor := _scroll_anchor
	if anchor == null or rows.get_row(anchor.event) != anchor or not anchor.is_shown():
		return
	var target := roundi(rows.get_offset(anchor) - _scroll_anchor_y)
	if target == scroll_vertical:
		return
	# The scroll bar takes the new extent on the next sort; until then it would clamp the scroll.
	var bar := get_v_scroll_bar()
	bar.max_value = maxf(bar.max_value, extent)
	_anchoring = true
	scroll_vertical = target
	_anchoring = false


## Holds row where it is in the view while rows above it change height, until the next scroll; null
## holds the row at the view's top. A scroll anchors the row at the view's top.
func anchor_row(row: DialogicTimelineRowModel.Row) -> void:
	if row == null:
		row = rows.get_row_at_y(scroll_vertical) if rows else null
	_scroll_anchor = row
	if row:
		_scroll_anchor_y = rows.get_offset(row) - scroll_vertical


func _on_scrolled() -> void:
	if not _anchoring:
		anchor_row(null)

#endregion
