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

## Height given to a row whose block was never laid out, in unscaled pixels.
const ESTIMATED_ROW_HEIGHT := 40.0


## One row's bar, in map space before the map's own scroll offset.
class Bar:
	var rect: Rect2
	var color: Color

	func _init(bar_rect: Rect2, bar_color: Color) -> void:
		rect = bar_rect
		color = bar_color


## What the map draws for one event, measured from its block once and kept until that block
## reports a change. Keyed by the event, not the block, so it outlives the block.
class Descriptor:
	## Last measured block height, in timeline pixels. A hidden block keeps its last size;
	## get_offsets() gives it no room.
	var height := 0.0
	var visible := true
	var indent := 0
	## Bar color before selection.
	var color := Color.WHITE
	var selected := false
	var is_end_marker := false
	## The bar's horizontal extent, in timeline pixels from the timeline's left edge.
	var span := Vector2.ZERO
	## A collapsed branch or folded group, which marks the rows it hides.
	var hides_contents := false


var _timeline_area: DialogicTimelineArea
var _timeline: VBoxContainer
var _scroll_bar: VScrollBar
var _dragging := false
var _hovered := false
var _bar_style := StyleBoxFlat.new()
# A scroll only moves the box; the bars redraw only when the map offset moves with it.
var _viewport_box := ColorRect.new()
var _drawn_offset := NAN
var _descriptors: Dictionary[DialogicEvent, Descriptor] = {}
# The rows in %Timeline order, and the prefix sums of their heights: _offsets[i] is row i's top.
var _order: Array[Descriptor] = []
var _offsets := PackedFloat32Array([0.0])
var _separation := 0.0
var _order_dirty := true
# Entries that reported a change since the last draw; keyed by instance id, a freed key poisons
# a typed Dictionary.
var _dirty_entries: Dictionary[int, DialogicTimelineEntry] = {}


func setup(timeline_area: DialogicTimelineArea, timeline: VBoxContainer) -> void:
	_timeline_area = timeline_area
	_timeline = timeline
	_scroll_bar = timeline_area.get_v_scroll_bar()
	_bar_style.set_corner_radius_all(int(CORNER_RADIUS * DialogicUtil.get_editor_scale()))
	_bar_style.anti_aliasing = true
	clip_contents = true
	_viewport_box.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_viewport_box)
	_scroll_bar.value_changed.connect(_place_viewport.unbind(1))
	_scroll_bar.changed.connect(_place_viewport)
	_timeline.child_entered_tree.connect(_watch_entry)
	_timeline.child_order_changed.connect(_invalidate_order)
	# Row spacing is a setting; it re-sorts the timeline without resizing any row.
	_timeline.sort_children.connect(_check_separation)
	for child in _timeline.get_children():
		_watch_entry(child)
	resized.connect(queue_redraw)
	resized.connect(_place_viewport)
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))


## Recolors the bars of entries whose selection changed; the visual editor calls it on selection.
func update_selection() -> void:
	for child in _timeline.get_children():
		var entry := child as DialogicTimelineEntry
		var descriptor: Descriptor = _descriptors.get(entry.resource) if entry and entry.resource else null
		if descriptor and descriptor.selected != entry.selected:
			descriptor.selected = entry.selected
			queue_redraw()


## Measures entry for the map. An entry not laid out yet gets ESTIMATED_ROW_HEIGHT.
static func measure(entry: DialogicTimelineEntry, timeline: Control) -> Descriptor:
	var descriptor := Descriptor.new()
	descriptor.visible = entry.visible
	descriptor.height = entry.size.y if entry.size.y > 0.0 else ESTIMATED_ROW_HEIGHT * DialogicUtil.get_editor_scale()
	descriptor.indent = maxi(entry.current_indent_level, 0)
	descriptor.selected = entry.selected
	var end_marker := entry as DialogicBranchEndBlock
	if end_marker != null:
		var parent_color := end_marker.parent_node.resource.event_color
		descriptor.color = Color(parent_color, parent_color.a * END_MARKER_ALPHA)
		descriptor.is_end_marker = true
		return descriptor
	var block := entry as DialogicEventBlock
	descriptor.color = block.resource.event_color
	descriptor.span = block.get_content_span() - Vector2.ONE * timeline.global_position.x
	descriptor.hides_contents = block.is_group_folded() or block.end_node != null and block.collapsed
	return descriptor


## The y of each row's top: rows stack with separation between them, hidden rows take no room.
static func get_offsets(rows: Array[Descriptor], separation: float) -> PackedFloat32Array:
	var offsets := PackedFloat32Array()
	offsets.resize(rows.size() + 1)
	var y := 0.0
	for i in rows.size():
		offsets[i] = y
		if rows[i].visible:
			y += rows[i].height + separation
	offsets[rows.size()] = y
	return offsets


## The bars of rows first to last - 1, at map_scale, fitting map_width; timeline_width scales the
## spans across. Hidden rows (collapsed or folded away) get none.
static func stitch_bars(rows: Array[Descriptor], offsets: PackedFloat32Array, first: int, last: int,
		map_width: float, timeline_width: float, map_scale: float) -> Array[Bar]:
	var _scale := DialogicUtil.get_editor_scale()
	var padding := PADDING * _scale
	var gap := BAR_GAP * _scale
	var usable := maxf(map_width - 2.0 * padding, 0.0)
	var to_map := usable / timeline_width if timeline_width > 0.0 else 0.0
	var bars: Array[Bar] = []
	for i in range(first, last):
		var row := rows[i]
		if not row.visible:
			continue
		var y := offsets[i] * map_scale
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
		if row.hides_contents and i + 1 < rows.size() and not rows[i + 1].visible:
			var line := maxf(COLLAPSED_LINE_HEIGHT * _scale, 1.0)
			bars.append(Bar.new(Rect2(indent_x, y + height - line, map_width - indent_x, line), color))
	return bars


## Every bar of timeline, measured afresh; the map itself only re-measures what changed. The probe
## compares the map's bars against it, as the oracle that the cached descriptors are fresh.
static func build_bars(timeline: Container, map_width: float, map_scale: float) -> Array[Bar]:
	var rows: Array[Descriptor] = []
	for child in timeline.get_children():
		if child is DialogicTimelineEntry:
			rows.append(measure(child, timeline))
	var offsets := get_offsets(rows, timeline.get_theme_constant("separation"))
	return stitch_bars(rows, offsets, 0, rows.size(), map_width, timeline.size.x, map_scale)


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


## A block reports its own changes, so only it is re-measured: content edits, the visibility a
## collapse or fold flips, and re-layouts, which a resize or an indent change both cause.
## Re-entering the tree after a move connects once.
func _watch_entry(node: Node) -> void:
	var entry := node as DialogicTimelineEntry
	if entry == null:
		return
	var mark := mark_dirty.bind(entry)
	if entry.sort_children.is_connected(mark):
		return
	entry.sort_children.connect(mark)
	entry.visibility_changed.connect(mark)
	var block := entry as DialogicEventBlock
	if block:
		block.content_changed.connect(mark)


## Re-measures entry and the headers whose markers it changes on the next draw. The visual editor
## also calls it on a collapse or fold: when a filter already hides every row it hides, no row
## reports a change, yet the header's marker does.
func mark_dirty(entry: DialogicTimelineEntry) -> void:
	_dirty_entries[entry.get_instance_id()] = entry
	# A collapse or fold changes its header's marker as well as the visibility of what it hides.
	var headers: Array[DialogicEventBlock] = [entry.parent_block]
	if entry is DialogicEventBlock:
		headers.append(entry.group_starter)
	for header in headers:
		if header:
			_dirty_entries[header.get_instance_id()] = header
	queue_redraw()


func _invalidate_order() -> void:
	_order_dirty = true
	queue_redraw()


func _check_separation() -> void:
	if _timeline.get_theme_constant("separation") != _separation:
		_invalidate_order()


## Brings the descriptors up to date: re-measures only what reported a change, then re-sums the
## offsets once if anything was measured, O(rows) however many rows changed.
func _flush() -> void:
	if _order_dirty:
		_order_dirty = false
		_separation = _timeline.get_theme_constant("separation")
		var descriptors: Dictionary[DialogicEvent, Descriptor] = {}
		_order.clear()
		for child in _timeline.get_children():
			# _order's index is the child's index; the timeline only ever holds entries.
			var entry := child as DialogicTimelineEntry
			if entry == null or entry.resource == null:
				push_error("[Dialogic] Timeline child '%s' isn't an event entry with a resource; the minimap's rows no longer match the timeline's." % child.name)
				continue
			var descriptor: Descriptor = _descriptors.get(entry.resource)
			if descriptor == null or _dirty_entries.has(entry.get_instance_id()):
				descriptor = measure(entry, _timeline)
			descriptors[entry.resource] = descriptor
			_order.append(descriptor)
		_descriptors = descriptors
		_offsets = get_offsets(_order, _separation)
		_dirty_entries.clear()
		return
	var measured := false
	for entry: DialogicTimelineEntry in _dirty_entries.values():
		if not is_instance_valid(entry) or entry.resource == null or entry.get_parent() != _timeline:
			continue
		var fresh := measure(entry, _timeline)
		_descriptors[entry.resource] = fresh
		_order[entry.get_index()] = fresh
		measured = true
	if measured:
		_offsets = get_offsets(_order, _separation)
	_dirty_entries.clear()


## Only the rows within the map's visible range, found by bisecting the offsets.
func _draw() -> void:
	_flush()
	var map_offset := _get_map_offset()
	_drawn_offset = map_offset
	var top := map_offset / MAP_SCALE
	var bottom := (map_offset + size.y) / MAP_SCALE
	var first := maxi(_offsets.bsearch(top) - 1, 0)
	var last := mini(_offsets.bsearch(bottom), _order.size())
	for bar in stitch_bars(_order, _offsets, first, last, size.x, _timeline.size.x, MAP_SCALE):
		_bar_style.bg_color = bar.color
		draw_style_box(_bar_style, Rect2(bar.rect.position - Vector2(0, map_offset), bar.rect.size))


func _place_viewport() -> void:
	var map_offset := _get_map_offset()
	# Content taller than the map scrolls the map with the view, which moves the bars.
	if map_offset != _drawn_offset:
		queue_redraw()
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
			_scroll_bar.max_value, size.y, MAP_SCALE))


func _get_map_offset() -> float:
	return get_map_offset(_scroll_bar.value, _get_max_scroll(), _scroll_bar.max_value, size.y, MAP_SCALE)


func _get_max_scroll() -> float:
	return maxf(_scroll_bar.max_value - _scroll_bar.page, 0.0)


func _set_hovered(hovered: bool) -> void:
	_hovered = hovered
	_place_viewport()
