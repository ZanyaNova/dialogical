@tool
class_name DialogicTimelineMinimap
extends Control

## Code-editor style overview of the timeline, in place of its vertical scroll bar. Each visible
## row is a rounded bar in its event color; a box marks the viewport; click or drag to scroll.
## Reads rows, offsets and spans from the row model, never from blocks.

## Width of the minimap, in unscaled pixels.
const WIDTH := 90.0
## Map pixels per timeline pixel, vertically. Smaller fits more rows; a timeline taller than
## the map at this scale scrolls the map along with the view.
const MAP_SCALE := 0.125
## Empty space kept between the map's edges and its bars, in unscaled pixels.
const PADDING := 4.0
## Gap between stacked bars, in unscaled pixels, so neighbouring rows read apart.
const BAR_GAP := 1.0
## Bars never get shorter than this, in unscaled pixels, so short rows stay visible.
const MIN_BAR_HEIGHT := 2.0
## Corner radius of the bars, in unscaled pixels; clamped to half the bar's height.
const CORNER_RADIUS := 2.0
## Narrowest bar, in unscaled pixels, so a row with little content still shows.
const MIN_BAR_WIDTH := 4.0
## Bar opacity for unselected rows, and for selected rows, which draw brighter.
const UNSELECTED_ALPHA := 0.5
const SELECTED_ALPHA := 1.0
## End markers draw as thin bars at this fraction of their parent's opacity and of their height,
## and at this fraction of the map's width.
const END_MARKER_ALPHA := 0.5
const END_MARKER_HEIGHT := 0.4
const END_MARKER_WIDTH := 0.25
## Thickness of the line marking a collapsed branch or folded group, in unscaled pixels.
const COLLAPSED_LINE_HEIGHT := 1.0
## Opacity of the viewport box at rest, and while hovered or dragged.
const VIEWPORT_ALPHA := 0.08
const VIEWPORT_ACTIVE_ALPHA := 0.16


## One row's bar, in map space before the map's own scroll offset.
class Bar:
	var rect: Rect2
	var color: Color

	func _init(bar_rect: Rect2, bar_color: Color) -> void:
		rect = bar_rect
		color = bar_color


## What the map draws for one shown row, in timeline pixels.
class Descriptor:
	## The row's top and height.
	var y := 0.0
	var height := 0.0
	var indent := 0
	## Bar color before selection.
	var color := Color.WHITE
	var selected := false
	var is_end_marker := false
	## The bar's horizontal extent, from the timeline's left edge.
	var span := Vector2.ZERO
	## A collapsed branch or folded group followed by the rows it hides, which it marks.
	var marks_hidden := false


var _timeline_area: DialogicTimelineArea
var _timeline: Control
var _rows: DialogicTimelineRowModel
var _scroll_bar: VScrollBar
var _dragging := false
var _hovered := false
var _bar_style := StyleBoxFlat.new()
# A scroll only moves the box; the bars redraw only when the map offset moves with it.
var _viewport_box := ColorRect.new()
var _drawn_offset := NAN
# The process frame the bars last drew in; see _queue_redraw_once().
var _drawn_frame := -1
# DialogicUtil.get_color_palette(), which reads a file: read again only as the map shows, since the
# palette is edited on the settings page, with the timeline hidden.
var _palette := {}


## rows lays out timeline's rows; the map redraws whenever it reports a change.
func setup(timeline_area: DialogicTimelineArea, timeline: Control, rows: DialogicTimelineRowModel) -> void:
	_timeline_area = timeline_area
	_timeline = timeline
	_rows = rows
	_palette = DialogicUtil.get_color_palette()
	_scroll_bar = timeline_area.get_v_scroll_bar()
	_bar_style.set_corner_radius_all(int(CORNER_RADIUS * DialogicUtil.get_editor_scale()))
	_bar_style.anti_aliasing = true
	clip_contents = true
	_viewport_box.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_viewport_box)
	_scroll_bar.value_changed.connect(_place_viewport.unbind(1))
	_scroll_bar.changed.connect(_place_viewport)
	_rows.layout_changed.connect(_queue_redraw_once)
	resized.connect(queue_redraw)
	resized.connect(_place_viewport)
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))


## The bars of the shown rows from first to last - 1.
func get_bars(first: int, last: int) -> Array[Bar]:
	var shown: Array[Descriptor] = []
	var rows := _rows.rows
	for i in range(first, last):
		if rows[i].is_shown():
			var next: DialogicTimelineRowModel.Row = rows[i + 1] if i + 1 < rows.size() else null
			shown.append(describe(rows[i], next, _rows.get_offset(rows[i]), _palette))
	return stitch_bars(shown, size.x, _timeline.size.x, MAP_SCALE)


## A shown row's bar at y; next is the row after it, or null. palette is
## DialogicUtil.get_color_palette(), read ahead: DialogicEvent.event_color reads it per call.
static func describe(row: DialogicTimelineRowModel.Row, next: DialogicTimelineRowModel.Row, y: float,
		palette: Dictionary) -> Descriptor:
	var descriptor := Descriptor.new()
	descriptor.y = y
	descriptor.height = row.get_height()
	descriptor.indent = row.depth
	descriptor.selected = row.selected
	if row.is_end():
		var parent_color := _get_event_color(row.opener.event if row.opener else row.event, palette)
		descriptor.color = Color(parent_color, parent_color.a * END_MARKER_ALPHA)
		descriptor.is_end_marker = true
		return descriptor
	descriptor.color = _get_event_color(row.event, palette)
	descriptor.span = row.get_span()
	descriptor.marks_hidden = (row.is_group_folded() or row.end != null and row.collapsed) \
			and next != null and not next.is_shown()
	return descriptor


static func _get_event_color(event: DialogicEvent, palette: Dictionary) -> Color:
	return palette[event.dialogic_color_name] if event.dialogic_color_name else event.event_color


## A shown entry's bar at y, measured from its block; next is the entry after it, or null. For
## build_bars().
static func measure(entry: DialogicTimelineEntry, next: DialogicTimelineEntry, timeline: Control, y: float) -> Descriptor:
	var descriptor := Descriptor.new()
	descriptor.y = y
	descriptor.height = entry.size.y
	descriptor.indent = maxi(entry.current_indent_level, 0)
	descriptor.selected = entry.selected
	var end_marker := entry as DialogicBranchEndBlock
	if end_marker != null:
		var parent_color := end_marker.parent_event.event_color
		descriptor.color = Color(parent_color, parent_color.a * END_MARKER_ALPHA)
		descriptor.is_end_marker = true
		return descriptor
	var block := entry as DialogicEventBlock
	descriptor.color = block.resource.event_color
	descriptor.span = block.get_content_span() - Vector2.ONE * timeline.global_position.x
	descriptor.marks_hidden = (block.is_group_folded() or block.end_node != null and block.collapsed) \
			and next != null and not next.visible
	return descriptor


## The bars of rows at map_scale, fitting map_width; timeline_width scales the spans across.
static func stitch_bars(rows: Array[Descriptor], map_width: float, timeline_width: float, map_scale: float) -> Array[Bar]:
	var _scale := DialogicUtil.get_editor_scale()
	var padding := PADDING * _scale
	var gap := BAR_GAP * _scale
	var usable := maxf(map_width - 2.0 * padding, 0.0)
	var to_map := usable / timeline_width if timeline_width > 0.0 else 0.0
	var bars: Array[Bar] = []
	for row in rows:
		var y := row.y * map_scale
		var height := maxf(row.height * map_scale - gap, MIN_BAR_HEIGHT * _scale)
		var color := Color(row.color, row.color.a * (SELECTED_ALPHA if row.selected else UNSELECTED_ALPHA))
		var indent_x := padding + row.indent * DialogicEventBlock.indent_size * _scale * to_map
		if row.is_end_marker:
			var thin := maxf(height * END_MARKER_HEIGHT, 1.0)
			bars.append(Bar.new(Rect2(indent_x, y + (height - thin) / 2.0, usable * END_MARKER_WIDTH, thin), color))
			continue
		var width := maxf((row.span.y - row.span.x) * to_map, MIN_BAR_WIDTH * _scale)
		bars.append(Bar.new(Rect2(padding + row.span.x * to_map, y, width, height), color))
		# Rows hidden under a collapsed branch or folded group are marked by a line along the bar's
		# bottom from its indent to the map's edge. A collapsed body hides no rows, so no line; nor
		# does a branch whose rows a filter shows anyway.
		if row.marks_hidden:
			var line := maxf(COLLAPSED_LINE_HEIGHT * _scale, 1.0)
			bars.append(Bar.new(Rect2(indent_x, y + height - line, map_width - indent_x, line), color))
	return bars


## Every bar of timeline, measured afresh from its blocks and stacked as the VBox stacks them. The
## probe compares the map's bars against it, as the oracle that the row model is fresh.
static func build_bars(timeline: Container, map_width: float, map_scale: float) -> Array[Bar]:
	var separation := timeline.get_theme_constant("separation")
	var children := timeline.get_children()
	var rows: Array[Descriptor] = []
	var y := 0.0
	for i in children.size():
		var entry := children[i] as DialogicTimelineEntry
		if entry == null or not entry.visible:
			continue
		var next: DialogicTimelineEntry = children[i + 1] if i + 1 < children.size() else null
		# A parked pool block is no row's.
		if next and next.row == null:
			next = null
		rows.append(measure(entry, next, timeline, y))
		y += entry.size.y + separation
	return stitch_bars(rows, map_width, timeline.size.x, map_scale)


## How far the map is scrolled: none while the content fits, else in step with the view so the
## top and bottom of the content line up with the map's top and bottom at the scroll extremes.
static func get_map_offset(scroll: float, max_scroll: float, content_height: float, map_height: float, map_scale: float) -> float:
	var overflow := content_height * map_scale - map_height
	if overflow <= 0.0 or max_scroll <= 0.0:
		return 0.0
	return clampf(scroll / max_scroll, 0.0, 1.0) * overflow


## The scroll that centers the viewport box on map_y. The map offset moves with the scroll,
## so this solves (scroll + page / 2) * map_scale - offset(scroll) = map_y for scroll.
static func get_scroll_for_map_y(map_y: float, page: float, max_scroll: float, content_height: float, map_height: float, map_scale: float) -> float:
	if max_scroll <= 0.0:
		return 0.0
	var overflow := maxf(content_height * map_scale - map_height, 0.0)
	var offset_per_scroll := overflow / max_scroll
	var scroll := (map_y - page / 2.0 * map_scale) / (map_scale - offset_per_scroll)
	return clampf(scroll, 0.0, max_scroll)


## Only the rows within the map's visible range, found by bisecting the model's offsets.
func _draw() -> void:
	var map_offset := _get_map_offset()
	_drawn_offset = map_offset
	_drawn_frame = Engine.get_process_frames()
	if _rows.rows.is_empty():
		return
	var first := _rows.get_row_at_y(map_offset / MAP_SCALE).index
	var last := _rows.get_row_at_y((map_offset + size.y) / MAP_SCALE).index + 1
	for bar in get_bars(first, last):
		_bar_style.bg_color = bar.color
		draw_style_box(_bar_style, Rect2(bar.rect.position - Vector2(0, map_offset), bar.rect.size))


# Redraws at most once a frame: a scroll lays rows out over several passes in its frame, and each
# draw walks every bar in the map. A change after this frame's draw shows on the next one.
func _queue_redraw_once() -> void:
	if Engine.get_process_frames() != _drawn_frame:
		queue_redraw()
	elif is_inside_tree() and not get_tree().process_frame.is_connected(queue_redraw):
		get_tree().process_frame.connect(queue_redraw, CONNECT_ONE_SHOT)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		_palette = DialogicUtil.get_color_palette()
		queue_redraw()


func _place_viewport() -> void:
	var map_offset := _get_map_offset()
	# Content taller than the map scrolls the map with the view, which moves the bars.
	if map_offset != _drawn_offset:
		_queue_redraw_once()
	_viewport_box.position = Vector2(0, _scroll_bar.value * MAP_SCALE - map_offset)
	_viewport_box.size = Vector2(size.x, _scroll_bar.page * MAP_SCALE)
	_viewport_box.color = Color(1, 1, 1, VIEWPORT_ACTIVE_ALPHA if _hovered or _dragging else VIEWPORT_ALPHA)


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		if button.button_index == MOUSE_BUTTON_LEFT:
			_dragging = button.pressed
			if _dragging:
				_scroll_to(button.position.y)
			_place_viewport()
			accept_event()
		elif button.pressed and (button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			# Wheel over the map scrolls the timeline like wheel over the timeline does.
			var direction := -1.0 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
			_scroll_bar.value += direction * _scroll_bar.page / 8.0
			accept_event()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		_scroll_to(motion.position.y)
		accept_event()


func _scroll_to(map_y: float) -> void:
	_timeline_area.scroll_vertical = int(get_scroll_for_map_y(map_y, _scroll_bar.page, _get_max_scroll(),
			_timeline_area.get_scroll_extent(), size.y, MAP_SCALE))


func _get_map_offset() -> float:
	return get_map_offset(_scroll_bar.value, _get_max_scroll(), _timeline_area.get_scroll_extent(), size.y, MAP_SCALE)


# The extent comes from the row model, not the scroll bar, which only knows what is built.
func _get_max_scroll() -> float:
	return maxf(_timeline_area.get_scroll_extent() - _scroll_bar.page, 0.0)


func _set_hovered(hovered: bool) -> void:
	_hovered = hovered
	_place_viewport()
