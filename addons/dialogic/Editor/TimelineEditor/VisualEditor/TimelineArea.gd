@tool
class_name DialogicTimelineArea
extends ScrollContainer

# Script of the TimelineArea (that contains the event blocks).
# Manages the drawing of the event lines and event dragging.


enum DragTypes {NOTHING, NEW_EVENT, EXISTING_EVENTS, GENERATED_EVENT}

## Distance from the top or bottom edge where a drag starts scrolling, in unscaled pixels.
const AUTO_SCROLL_MARGIN := 48.0
## Scroll speed with the mouse at or past the edge, in unscaled pixels per second.
const AUTO_SCROLL_MAX_SPEED := 1200.0

## Thickness of the hierarchy lines linking headers to their contents, in unscaled pixels.
const LINE_WIDTH := 3.0
## Opacity of a hierarchy line while its event isn't selected.
const UNSELECTED_LINE_ALPHA := 0.4
## Group lines stay fainter than their members' lines in both states, so a choice's own line
## reads apart from its group's. The unselected value also tints the group bar pill.
const UNSELECTED_GROUP_LINE_ALPHA := 0.25
const SELECTED_GROUP_LINE_ALPHA := 0.6
## Radius of the bend where a hierarchy line turns into its end stroke, in unscaled pixels.
const CORNER_RADIUS := 6.0
## Segments per bend and per end cap; more is smoother.
const CORNER_SEGMENTS := 6
## Length of the stroke a branch line ends with along its end marker, in unscaled pixels.
const BRANCH_STROKE_LENGTH := 100.0
## Thickness of the line marking where a dragged event will drop, in unscaled pixels.
const DROP_LINE_WIDTH := 1.5
## Seconds a drag must hover a sticky row before the timeline scrolls to that row's header.
const STICKY_REVEAL_DWELL := 0.4


## The entry a drop point is over, and which half of it.
class DropHit:
	var entry: DialogicTimelineEntry
	var lower_half: bool
	## Over a sticky row rather than the timeline; the row draws the drop line at line_y.
	var from_sticky_row := false
	## That sticky row is a group bar rather than its starter's header.
	var sticky_group_bar := false
	var line_y := NAN

	func _init(hit_entry: DialogicTimelineEntry, is_lower_half: bool) -> void:
		entry = hit_entry
		lower_half = is_lower_half

## Set by the visual editor; null in previews, which have no sticky rows.
var sticky_headers: DialogicStickyHeaders = null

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
# The sticky row a drag is hovering, and for how long.
var _dwell_entry: DialogicTimelineEntry = null
var _dwell_group_bar := false
var _dwell_time := 0.0
var _drop_on_sticky_row := false


signal drag_completed(type, index, data)
signal drag_canceled()


func _ready() -> void:
	if owner.get_parent() is SubViewport:
		return

	resized.connect(add_extra_scroll_area_to_timeline)
	%Timeline.child_entered_tree.connect(add_extra_scroll_area_to_timeline)

	# This prevents the view to turn black if you are editing this scene in Godot
	if find_parent("EditorView"):
		%TimelineArea.get_theme_color("background_color", "CodeEdit")


#region EVENT DRAGGING
################################################################################

func start_dragging(type:DragTypes, data:Variant) -> void:
	dragging = true
	drag_type = type
	drag_data = data
	drag_to_position_updated = false


func _input(event:InputEvent) -> void:
	if !dragging:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if !event.is_pressed():
			finish_dragging()


func _process(delta:float) -> void:
	if !dragging:
		return

	var mouse := get_global_mouse_position()
	_auto_scroll(delta, mouse)

	var hit := get_drop_hit(mouse)
	_drop_on_sticky_row = hit != null and hit.from_sticky_row
	if sticky_headers:
		sticky_headers.show_drop_line(hit.line_y if _drop_on_sticky_row else NAN)
	_dwell_on_sticky_row(delta, hit)
	if hit:
		drag_to_position = get_drop_index(hit.entry, hit.lower_half)
		queue_redraw()
		return

	if get_global_rect().has_point(mouse):
		if %Timeline.get_child_count():
			var last_child := %Timeline.get_child(-1)
			if get_global_mouse_position().y > last_child.global_position.y + last_child.size.y:
				drag_to_position = %Timeline.get_child_count()
				queue_redraw()
				return
		else:
			drag_to_position = 0
			queue_redraw()
			return



func finish_dragging() -> void:
	dragging = false
	_drop_on_sticky_row = false
	_dwell_entry = null
	if sticky_headers:
		sticky_headers.show_drop_line(NAN)
	if drag_to_position_updated and get_global_rect().has_point(get_global_mouse_position()):
		drag_completed.emit(drag_type, drag_to_position, drag_data)
	else:
		drag_canceled.emit()
	queue_redraw()


## The visible entry under global_pos, or null over empty space or outside the scroll area.
## Sticky rows cover the timeline under them, so over them only a row can be hit.
func get_drop_hit(global_pos: Vector2) -> DropHit:
	if not get_global_rect().has_point(global_pos):
		return null
	if sticky_headers and sticky_headers.covers(global_pos):
		return sticky_headers.get_drop_hit(global_pos)
	for child in %Timeline.get_children():
		# Collapsed contents keep stale rects that overlap the visible blocks below.
		if not child is DialogicTimelineEntry or not child.visible:
			continue
		var rect: Rect2 = child.get_global_rect()
		if global_pos.y > rect.position.y and global_pos.y < rect.end.y:
			return DropHit.new(child, global_pos.y > rect.get_center().y)
	return null


## The %Timeline index a drop on entry inserts at: above it for the upper half, below it for
## the lower. A collapsed branch hides what is below its header, so the whole header drops above.
## A folded group stands in for its run, so its lower half drops after the run.
static func get_drop_index(entry: DialogicTimelineEntry, lower_half: bool) -> int:
	var block := entry as DialogicEventBlock
	if block != null and block.is_group_folded():
		return block.get_group_end().get_index() + 1 if lower_half else block.get_index()
	var is_collapsed_branch := block != null and block.end_node != null and block.collapsed
	if lower_half and not is_collapsed_branch:
		return entry.get_index() + 1
	return entry.get_index()


## Hovering one sticky row for STICKY_REVEAL_DWELL scrolls the timeline to its header.
func _dwell_on_sticky_row(delta: float, hit: DropHit) -> void:
	if hit == null or not hit.from_sticky_row:
		_dwell_entry = null
		return
	# A group's starter has two rows, its bar and its header, so both identify the row.
	if hit.entry != _dwell_entry or hit.sticky_group_bar != _dwell_group_bar:
		_dwell_entry = hit.entry
		_dwell_group_bar = hit.sticky_group_bar
		_dwell_time = 0.0
		return
	_dwell_time += delta
	if _dwell_time >= STICKY_REVEAL_DWELL:
		sticky_headers.reveal(hit.entry as DialogicEventBlock, hit.sticky_group_bar)
		_dwell_entry = null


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
	var line_width := LINE_WIDTH * _scale
	var horizontal_line_length := BRANCH_STROKE_LENGTH * _scale

	## Draw Event Lines
	for idx in range($Timeline.get_child_count()):
		var block := $Timeline.get_child(idx) as DialogicEventBlock

		if block == null or not block.visible:
			continue

		if block.is_group_starter() and not block.is_group_folded():
			_draw_group_line(block, line_width)

		# A folded group shows only its bar; its lines would hang off a hidden icon.
		if block.is_group_folded():
			continue

		if not (block.has_any_enabled_body_content or block.resource.can_contain_events):
			continue

		var icon_panel: Control = block.get_node("%IconPanel")
		# The line tucks a little under the icon, so its square origin never shows.
		var origin := icon_panel.global_position - global_position \
				+ Vector2(line_width * 1.5, icon_panel.size.y - 4)
		var selected: bool = block.is_selected() or block.end_node and block.end_node.is_selected()
		var color := _line_color(block.resource.event_color, selected)

		if block.expanded and not block.resource.can_contain_events:
			var body_bottom := block.global_position.y + block.size.y - line_width / 2 - global_position.y
			_draw_hierarchy_line(origin, body_bottom, 0.0, line_width, color)

		## If the indentation has not changed, nothing else happens
		if idx >= $Timeline.get_child_count()-1 or block.current_indent_level >= $Timeline.get_child(idx+1).current_indent_level:
			continue

		## Draw connection between opening and end branch events
		if block.resource.can_contain_events and block.end_node != null:
			var end_node := block.end_node
			var bottom_y := end_node.global_position.y + end_node.size.y / 2 - line_width / 2 - global_position.y
			_draw_hierarchy_line(origin, bottom_y, horizontal_line_length, line_width, color)

	## Draw line that indicates the dragging position
	if dragging and not _drop_on_sticky_row and get_global_rect().has_point(get_global_mouse_position()):
		var height: int = 0
		if drag_to_position == %Timeline.get_child_count():
			if drag_to_position == 0:
				height = 0
			else:
				height = %Timeline.get_child(-1).global_position.y+%Timeline.get_child(-1).size.y-global_position.y-(line_width/2.0)
		else:
			height = %Timeline.get_child(drag_to_position).global_position.y-global_position.y-(line_width/2.0)

		# Start the line at the depth the event lands at: the indent of the entry it will precede.
		var indent_level := 0
		if drag_to_position < %Timeline.get_child_count():
			indent_level = (%Timeline.get_child(drag_to_position) as DialogicTimelineEntry).current_indent_level
		var line_start: float = %Timeline.global_position.x - global_position.x \
				+ indent_level * DialogicEventBlock.indent_size * DialogicUtil.get_editor_scale()

		var line_end: float = %Timeline.global_position.x + %Timeline.size.x - global_position.x
		draw_line(Vector2(line_start, height), Vector2(line_end, height), get_theme_color("accent_color", "Editor"), DROP_LINE_WIDTH * _scale)


func _line_color(event_color: Color, selected: bool) -> Color:
	return event_color if selected else Color(event_color, event_color.a * UNSELECTED_LINE_ALPHA)


## The line from a group bar down past its last member's end marker, ending in a branch stroke.
func _draw_group_line(starter: DialogicEventBlock, line_width: float) -> void:
	var group_end := starter.get_group_end()
	var origin: Vector2 = starter.get_node("%GroupBar").get_line_origin() - global_position
	var bottom_y := group_end.global_position.y + group_end.size.y - line_width - global_position.y
	var event_color := starter.resource.event_color
	var alpha := SELECTED_GROUP_LINE_ALPHA if starter.is_group_selected() else UNSELECTED_GROUP_LINE_ALPHA
	var color := Color(event_color, event_color.a * alpha)
	_draw_hierarchy_line(origin, bottom_y, BRANCH_STROKE_LENGTH * DialogicUtil.get_editor_scale(), line_width, color)


## Draws a hierarchy line straight down from origin, its square end hidden under the header it
## leaves, rounding into a horizontal stroke of h_length at bottom_y. With h_length 0 it just ends.
## One polyline, so translucent lines don't darken where pieces would overlap.
func _draw_hierarchy_line(origin: Vector2, bottom_y: float, h_length: float, width: float, color: Color) -> void:
	if bottom_y <= origin.y:
		return
	var points := PackedVector2Array([origin])
	var radius := minf(CORNER_RADIUS * DialogicUtil.get_editor_scale(), minf(bottom_y - origin.y, h_length))
	if radius <= 0.0:
		points.append(Vector2(origin.x, bottom_y))
		draw_polyline(points, color, width, true)
		_draw_round_cap(points[-1], Vector2.DOWN, width, color)
		return
	# Quarter circle from heading down (angle PI, left of center) to heading right (PI/2, below it).
	var center := Vector2(origin.x + radius, bottom_y - radius)
	for i in range(CORNER_SEGMENTS + 1):
		var angle := PI - (PI / 2.0) * i / CORNER_SEGMENTS
		points.append(center + Vector2.from_angle(angle) * radius)
	points.append(Vector2(origin.x + h_length, bottom_y))
	draw_polyline(points, color, width, true)
	_draw_round_cap(points[-1], Vector2.RIGHT, width, color)


## A half disc past a line's end, so it covers no part of the line itself.
func _draw_round_cap(end: Vector2, direction: Vector2, width: float, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(CORNER_SEGMENTS + 1):
		var angle := direction.angle() - PI / 2.0 + PI * i / CORNER_SEGMENTS
		points.append(end + Vector2.from_angle(angle) * width / 2.0)
	draw_colored_polygon(points, color)

#endregion


#region SPACE BELOW
################################################################################

func add_extra_scroll_area_to_timeline(_fake_arg:Variant=null) -> void:
	if %Timeline.get_children().size() > 4:
		%Timeline.custom_minimum_size.y = 0
		%Timeline.size.y = 0
		if %Timeline.size.y + 200 > %TimelineArea.size.y:
			%Timeline.custom_minimum_size = Vector2(0, %Timeline.size.y + 200)

#endregion
