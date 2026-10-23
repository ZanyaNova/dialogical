@tool
class_name DialogicTimelineMinimap
extends Control

## Code-editor style overview of the timeline, in place of its vertical scroll bar. Each visible
## row is a rounded bar in its event color; a box marks the viewport; click or drag to scroll.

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


var _timeline_area: DialogicTimelineArea
var _timeline: VBoxContainer
var _scroll_bar: VScrollBar
var _dragging := false
var _hovered := false
var _bar_style := StyleBoxFlat.new()


func setup(timeline_area: DialogicTimelineArea, timeline: VBoxContainer) -> void:
	_timeline_area = timeline_area
	_timeline = timeline
	_scroll_bar = timeline_area.get_v_scroll_bar()
	_bar_style.set_corner_radius_all(int(CORNER_RADIUS * DialogicUtil.get_editor_scale()))
	_bar_style.anti_aliasing = true
	_scroll_bar.value_changed.connect(queue_redraw.unbind(1))
	_scroll_bar.changed.connect(queue_redraw)
	_timeline.sort_children.connect(queue_redraw)
	# The area redraws on selection, indent and resize changes; the map follows.
	_timeline_area.draw.connect(queue_redraw)
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))


## The bar for each visible entry of timeline, at map_scale, fitting map_width. A bar spans its
## row's visible content (DialogicEventBlock.get_content_span()), scaled from the timeline's width.
## Hidden entries (collapsed or folded away) get none.
static func build_bars(timeline: Container, map_width: float, map_scale: float) -> Array[Bar]:
	var _scale := DialogicUtil.get_editor_scale()
	var padding := PADDING * _scale
	var gap := BAR_GAP * _scale
	var usable := maxf(map_width - 2.0 * padding, 0.0)
	var to_map := usable / timeline.size.x if timeline.size.x > 0.0 else 0.0
	var bars: Array[Bar] = []
	for child in timeline.get_children():
		var entry := child as DialogicTimelineEntry
		if entry == null or not entry.visible:
			continue
		var y := entry.position.y * map_scale
		var height := maxf(entry.size.y * map_scale - gap, MIN_BAR_HEIGHT * _scale)
		var end_marker := entry as DialogicBranchEndBlock
		if end_marker != null:
			var x := padding + maxf(entry.current_indent_level, 0) * DialogicEventBlock.indent_size * _scale * to_map
			var parent_color := end_marker.parent_node.resource.event_color
			var color := Color(parent_color, parent_color.a * END_MARKER_ALPHA * _alpha(end_marker))
			var thin := maxf(height * END_MARKER_HEIGHT, 1.0)
			bars.append(Bar.new(Rect2(x, y + (height - thin) / 2.0, usable * END_MARKER_WIDTH, thin), color))
			continue
		var block := entry as DialogicEventBlock
		if block == null:
			continue
		var span := block.get_content_span() - Vector2.ONE * timeline.global_position.x
		var width := maxf((span.y - span.x) * to_map, MIN_BAR_WIDTH * _scale)
		var event_color := block.resource.event_color
		var color := Color(event_color, event_color.a * _alpha(block))
		bars.append(Bar.new(Rect2(padding + span.x * to_map, y, width, height), color))
		# Rows hidden under a collapsed branch or folded group are marked by a line along the bar's
		# bottom from its indent to the map's edge. A collapsed body hides no rows, so no line; nor
		# does a branch whose rows a filter shows anyway.
		var next_index := block.get_index() + 1
		var hides_next: bool = next_index < timeline.get_child_count() and not timeline.get_child(next_index).visible
		if hides_next and (block.is_group_folded() or block.end_node != null and block.collapsed):
			var line := maxf(COLLAPSED_LINE_HEIGHT * _scale, 1.0)
			var x := padding + maxf(block.current_indent_level, 0) * DialogicEventBlock.indent_size * _scale * to_map
			bars.append(Bar.new(Rect2(x, y + height - line, map_width - x, line), color))
	return bars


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


static func _alpha(entry: DialogicTimelineEntry) -> float:
	return SELECTED_ALPHA if entry.selected else UNSELECTED_ALPHA


func _draw() -> void:
	var map_offset := _get_map_offset()
	for bar in build_bars(_timeline, size.x, MAP_SCALE):
		var rect := Rect2(bar.rect.position - Vector2(0, map_offset), bar.rect.size)
		if rect.end.y < 0.0 or rect.position.y > size.y:
			continue
		_bar_style.bg_color = bar.color
		draw_style_box(_bar_style, rect)
	var viewport_alpha := VIEWPORT_ACTIVE_ALPHA if _hovered or _dragging else VIEWPORT_ALPHA
	var viewport_rect := Rect2(0, _scroll_bar.value * MAP_SCALE - map_offset, size.x, _scroll_bar.page * MAP_SCALE)
	draw_rect(viewport_rect, Color(1, 1, 1, viewport_alpha))


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		if button.button_index == MOUSE_BUTTON_LEFT:
			_dragging = button.pressed
			if _dragging:
				_scroll_to(button.position.y)
			queue_redraw()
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
			_scroll_bar.max_value, size.y, MAP_SCALE))


func _get_map_offset() -> float:
	return get_map_offset(_scroll_bar.value, _get_max_scroll(), _scroll_bar.max_value, size.y, MAP_SCALE)


func _get_max_scroll() -> float:
	return maxf(_scroll_bar.max_value - _scroll_bar.page, 0.0)


func _set_hovered(hovered: bool) -> void:
	_hovered = hovered
	queue_redraw()
