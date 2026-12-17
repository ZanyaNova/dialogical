@tool
class_name DialogicTimelineMinimap
extends Control

## Code-editor style overview of the timeline, in place of its vertical scroll bar. Each visible
## row is a rounded bar in its event color; a box marks the viewport. A click centers the view on
## the row under it, for local hops; the scroll bar beside it is for long moves. A rule across the
## map marks each row that hides rows (a collapsed branch or folded group), and label_strip names
## the jump targets (a label or a named choice group) and jumps to them.
## Reads rows, offsets and spans from the row model, never from blocks.

## Width of the minimap, in unscaled pixels.
const WIDTH := 90.0
## Map pixels per timeline pixel, vertically, at full scale. A timeline taller than the map at this
## scale shrinks the scale to fit, down to min_compression of it; past that the map scrolls to keep
## the view at its center.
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
## A group's full-width strip draws at this fraction of its row's opacity, so it reads apart from
## the event bars of the same color.
const GROUP_BAR_ALPHA := 0.5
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
## The rule across the map under each row that hides rows (a collapsed branch or folded group): its
## thickness, in unscaled pixels, and its opacity.
const HIDDEN_RULE_HEIGHT := 1.0
const HIDDEN_RULE_ALPHA := 0.3
## Label icons on label_strip, in unscaled pixels: half the timeline's icon, and the room either side.
const LABEL_ICON_SIZE := DialogicUtil.EVENT_ICON_SIZE / 2.0
const LABEL_STRIP_PADDING := 5.0
## Most columns label_strip widens to. Unpinned it covers the rows while hovered and pinned it
## narrows them, so it stays no wider than the map itself.
const MAX_LABEL_COLUMNS := 4
## Font size of the label names running down label_strip under their icons, in unscaled pixels:
## its line fits a column. Names draw white at LABEL_NAME_ALPHA.
const LABEL_NAME_FONT_SIZE := 13
const LABEL_NAME_ALPHA := 0.8
## The lane down label_strip's right edge for the jump links line, in unscaled pixels: the columns
## of icons and names end left of it, so the line never crosses them. The line runs down the
## lane's middle, its notches out to the strip's edge beside the map; LINK_LINE_WIDTH is its thickness.
const LINK_LANE_WIDTH := 4.0
const LINK_LINE_WIDTH := 1.0
## Radius of the dot that ends the target's notch, in unscaled pixels.
const LINK_TARGET_DOT := 1.5
## The span line, in unscaled pixels from the map's left edge (inside its padding), and its thickness.
const SPAN_LINE_INSET := 2.0
const SPAN_LINE_WIDTH := 2.0
## Opacity of the span line.
const SPAN_LINE_ALPHA := 0.7
## Side of the target icon drawn left of the jump target's bar, and its gap to the bar, in unscaled
## pixels. It is the block's jump target button icon, so the two read as one.
const TARGET_ICON_SIZE := 8.0
const TARGET_ICON_GAP := 1.0
## The issue dot on a bar's top right corner, in unscaled pixels, and its color. Its white outline
## keeps it apart from red bars.
const ISSUE_DOT_RADIUS := 2.5
const ISSUE_DOT_OUTLINE := 1.0
const ISSUE_DOT_COLOR := Color(0.9, 0.2, 0.2)


## What the map and label_strip draw for the selected row, in map pixels: its jump links (the
## target's notch first, on label_strip) and the span of what it contains (on the map).
class Highlight:
	var link_ys := PackedFloat32Array()
	var link_color := Color.WHITE
	## The target icon left of the target's bar, on the map; zero size for none.
	var target_icon_rect := Rect2()
	## The span line's top and bottom; NAN for none.
	var span := Vector2(NAN, NAN)
	var span_color := Color.WHITE

	func matches(other: Highlight) -> bool:
		return other != null and other.link_ys == link_ys and other.link_color == link_color \
				and other.target_icon_rect == target_icon_rect and other.span_color == span_color \
				and (other.span == span or is_nan(span.x) and is_nan(other.span.x))

	func is_empty() -> bool:
		return link_ys.is_empty() and is_nan(span.x)


## One row's bar, in map space before the map's own scroll offset.
class Bar:
	var rect: Rect2
	var color: Color
	## Whether its row shows an issue: a dot marks its corner.
	var has_issue := false
	## Whether it is the line marking the rows its row hides: a rule crosses the map there.
	var marks_hidden := false

	func _init(bar_rect: Rect2, bar_color: Color) -> void:
		rect = bar_rect
		color = bar_color


## A shown named jump target row, which has an icon on label_strip.
class LabelMark:
	var row: DialogicTimelineRowModel.Row
	## The name jumps aim at.
	var name: String
	## The row's top, in map pixels.
	var y: float
	## Its column on label_strip, from the left; -1 for none free (see assign_columns()).
	var column := 0

	func _init(mark_row: DialogicTimelineRowModel.Row, mark_name: String, mark_y: float) -> void:
		row = mark_row
		name = mark_name
		y = mark_y


## The jump targets' icons in columns left of the map, at their rows' heights, each named by its
## tooltip; a click on it or its name jumps to its target, and the wheel scrolls scroll_bar. Each
## icon's name runs down under it, rotated to read top to bottom, elided before the next icon in its
## column. DialogicTimelineMinimap.assign_columns() picks the columns.
class LabelStrip extends Control:
	signal label_pressed(row: DialogicTimelineRowModel.Row)

	class Icon:
		var rect: Rect2
		var column: int
		var row: DialogicTimelineRowModel.Row
		var name: String
		var color: Color
		## The target's name, elided to the room under the icon; null without room.
		var name_line: TextLine
		## What a click or tooltip reaches: rect, down to the end of the drawn name.
		var hit_rect: Rect2

	## The timeline's scroll bar, set by the map.
	var scroll_bar: VScrollBar
	## The selected row's links and span, set by the map.
	var highlight: Highlight = null
	var _icons: Array[Icon] = []

	## Lays out the icons of marks, top to bottom, colored as the map's bars. An icon that keeping
	## whole at the strip's ends pushes onto the one above in its column is skipped.
	func set_marks(marks: Array[LabelMark]) -> void:
		_icons.clear()
		var side := LABEL_ICON_SIZE * DialogicUtil.get_editor_scale()
		var bottoms := _new_column_ys(-INF)
		for mark in marks:
			if mark.column < 0:
				continue
			# Kept whole at the strip's ends.
			var top := clampf(mark.y - side / 2.0, 0.0, maxf(size.y - side, 0.0))
			if top < bottoms[mark.column]:
				continue
			bottoms[mark.column] = top + side
			var icon := Icon.new()
			icon.column = mark.column
			icon.rect = Rect2(_get_column_center(mark.column) - side / 2.0, top, side, side)
			icon.row = mark.row
			icon.name = mark.name
			icon.color = mark.row.event.event_color
			_icons.append(icon)
		_lay_out_names()
		queue_redraw()

	# Each name runs from LABEL_STRIP_PADDING below its icon to LABEL_STRIP_PADDING above the
	# next icon in its column, or the strip's bottom.
	func _lay_out_names() -> void:
		var _scale := DialogicUtil.get_editor_scale()
		var padding := LABEL_STRIP_PADDING * _scale
		var font := get_theme_font("main", "EditorFonts")
		var font_size := int(LABEL_NAME_FONT_SIZE * _scale)
		var ends := _new_column_ys(size.y)
		for i in range(_icons.size() - 1, -1, -1):
			var icon := _icons[i]
			var room := ends[icon.column] - icon.rect.end.y - padding
			ends[icon.column] = icon.rect.position.y - padding
			icon.name_line = null
			icon.hit_rect = icon.rect
			if room < font_size:
				continue
			icon.name_line = TextLine.new()
			icon.name_line.add_string(icon.name, font, font_size)
			icon.name_line.width = room
			icon.name_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			# Turned, the line's height is its width on the strip, kept in its own column.
			var name_width := minf(icon.name_line.get_size().y, DialogicTimelineMinimap.get_label_column_width())
			icon.hit_rect = icon.rect.merge(Rect2(icon.rect.get_center().x - name_width / 2.0,
					icon.rect.end.y + padding, name_width, icon.name_line.get_line_width()))

	# One y per column a label can be in.
	func _new_column_ys(y: float) -> PackedFloat32Array:
		var ys := PackedFloat32Array()
		ys.resize(MAX_LABEL_COLUMNS)
		ys.fill(y)
		return ys

	## Where each drawn name starts and runs to, top to bottom, in the strip's space: x is the
	## center of its column, y its start and end.
	func get_name_spans() -> Array[Vector3]:
		var spans: Array[Vector3] = []
		var padding := LABEL_STRIP_PADDING * DialogicUtil.get_editor_scale()
		for icon in _icons:
			if icon.name_line:
				var top := icon.rect.end.y + padding
				spans.append(Vector3(icon.rect.get_center().x, top, top + icon.name_line.get_line_width()))
		return spans

	## The target row whose icon or drawn name is at local, or null.
	func get_label_at(local: Vector2) -> DialogicTimelineRowModel.Row:
		var icon := _get_icon_at(local)
		return icon.row if icon else null

	func _get_icon_at(local: Vector2) -> Icon:
		for icon in _icons:
			if icon.hit_rect.has_point(local):
				return icon
		return null

	## The drawn icons' rects, top to bottom.
	func get_icon_rects() -> Array[Rect2]:
		var rects: Array[Rect2] = []
		for icon in _icons:
			rects.append(icon.rect)
		return rects

	func _get_tooltip(at_position: Vector2) -> String:
		var icon := _get_icon_at(at_position)
		return icon.name if icon else ""

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), get_theme_color("base_color", "Editor"))
		_draw_highlight()
		for icon in _icons:
			var event := icon.row.event
			draw_texture_rect(DialogicUtil.get_event_icon(event), icon.rect, false,
					DialogicUtil.get_event_icon_tint(event, icon.color))
		# Turned a quarter clockwise, the line's top faces right: its box spans its icon's center.
		var padding := LABEL_STRIP_PADDING * DialogicUtil.get_editor_scale()
		var name_color := Color(1, 1, 1, LABEL_NAME_ALPHA)
		for icon in _icons:
			if icon.name_line:
				var origin := Vector2(icon.rect.get_center().x + icon.name_line.get_size().y / 2.0, icon.rect.end.y + padding)
				draw_set_transform(origin, PI / 2.0)
				icon.name_line.draw(get_canvas_item(), Vector2.ZERO, name_color)
		draw_set_transform_matrix(Transform2D.IDENTITY)

	# One line joins the jumps and their target, notched out to the map at each, kept on the strip
	# at its ends.
	func _draw_highlight() -> void:
		if highlight == null:
			return
		var _scale := DialogicUtil.get_editor_scale()
		if not highlight.link_ys.is_empty():
			var width := maxf(LINK_LINE_WIDTH * _scale, 1.0)
			var x := roundf(size.x - LINK_LANE_WIDTH * _scale / 2.0)
			var top := clampf(Array(highlight.link_ys).min(), 0.0, size.y)
			var bottom := clampf(Array(highlight.link_ys).max(), 0.0, size.y)
			draw_line(Vector2(x, top), Vector2(x, bottom), highlight.link_color, width)
			for y in highlight.link_ys:
				if y >= 0.0 and y <= size.y:
					draw_line(Vector2(x, y), Vector2(size.x, y), highlight.link_color, width)
			var target_y := highlight.link_ys[0]
			if target_y >= 0.0 and target_y <= size.y:
				draw_circle(Vector2(size.x - LINK_TARGET_DOT * _scale, target_y), LINK_TARGET_DOT * _scale,
						highlight.link_color)

	# The center of column's icons and names.
	func _get_column_center(column: int) -> float:
		return (LABEL_STRIP_PADDING + LABEL_ICON_SIZE / 2.0) * DialogicUtil.get_editor_scale() \
				+ column * DialogicTimelineMinimap.get_label_column_width()

	func _gui_input(event: InputEvent) -> void:
		var button := event as InputEventMouseButton
		if button == null or not button.pressed:
			return
		if DialogicTimelineMinimap.scroll_by_wheel(scroll_bar, button):
			accept_event()
			return
		var row := get_label_at(button.position) if button.button_index == MOUSE_BUTTON_LEFT else null
		if row:
			accept_event()
			label_pressed.emit(row)


## What the map draws for one shown row, in timeline pixels.
class Descriptor:
	## The row's top and height.
	var y := 0.0
	var height := 0.0
	var indent := 0
	## Bar color before selection.
	var color := Color.WHITE
	var selected := false
	var has_issue := false
	var is_end_marker := false
	## The bar's horizontal extent, from the timeline's left edge.
	var span := Vector2.ZERO
	## A collapsed branch or folded group followed by the rows it hides, which it marks.
	var marks_hidden := false
	## Height of the top part drawn from the indent to the map's edge, so questions stand out: a
	## question's whole row, which is its bar. 0 otherwise.
	var group_bar_height := 0.0


## label_columns changed, and with it the width label_strip needs.
signal label_columns_changed

## Fraction of MAP_SCALE the map may shrink to before it scrolls; set from
## DialogicVisualEditorSettings.minimap_min_compression.
var min_compression := 1.0:
	set(value):
		# A hand-edited setting above 1 would scale the map past MAP_SCALE.
		min_compression = clampf(value, 0.1, 1.0)
		refresh()
		_place_viewport()

## Whether label_strip shows always rather than only while it or the map is hovered; set from
## DialogicVisualEditorSettings.minimap_labels_pinned. DialogicTimelineArea lays the strip out.
var labels_pinned := false:
	set(value):
		labels_pinned = value
		_update_label_strip()
## The labels' icons beside the map; DialogicTimelineArea adds it and places it left of the map.
var label_strip := LabelStrip.new()
## Columns label_strip has room for: what all the timeline's shown labels need, in view or not, so a
## scroll doesn't change it; see _update_label_columns().
var label_columns := 1

var _timeline_area: DialogicTimelineArea
var _timeline: Control
var _rows: DialogicTimelineRowModel
var _scroll_bar: VScrollBar
var _dragging := false
# A drag past the threshold while the map scrolls; see _gui_input().
var _panning := false
var _press_position := Vector2.ZERO
var _pan_scroll := 0.0
var _restore_mouse_mode := Input.MOUSE_MODE_VISIBLE
var _hovered := false
var _strip_hovered := false
# Every named jump target row, shown or not, in timeline order; see set_label_rows().
var _label_rows: Array[DialogicTimelineRowModel.Row] = []
# The shown label rows in the map's visible range; see _refresh().
var _label_marks: Array[LabelMark] = []
# What label_columns was last counted afresh for; see _update_label_columns().
var _label_columns_key := []
# The selected row's jump links and span, in rows (see set_highlight()), and as last drawn.
var _link_target: DialogicTimelineRowModel.Row = null
var _link_sources: Array[DialogicTimelineRowModel.Row] = []
var _span_top: DialogicTimelineRowModel.Row = null
var _span_bottom: DialogicTimelineRowModel.Row = null
var _highlight: Highlight = null
var _bar_style := StyleBoxFlat.new()
var _target_icon: Texture2D = load(DialogicEventBlock.TARGET_ICON_PATH)
# A scroll only moves the box; the bars redraw only when the map offset moves with it.
var _viewport_box := ColorRect.new()
# What _draw() draws, offset by the map's scroll, and that offset; see _refresh().
var _drawn_bars: Array[Bar] = []
var _drawn_offset := NAN
# The process frame the bars were last rebuilt in, drawn or not; see refresh().
var _refreshed_frame := -1
var _refresh_queued := false


## rows lays out timeline's rows; the map redraws whenever it reports a change.
func setup(timeline_area: DialogicTimelineArea, timeline: Control, rows: DialogicTimelineRowModel) -> void:
	_timeline_area = timeline_area
	_timeline = timeline
	_rows = rows
	_scroll_bar = timeline_area.get_v_scroll_bar()
	_bar_style.set_corner_radius_all(int(CORNER_RADIUS * DialogicUtil.get_editor_scale()))
	_bar_style.anti_aliasing = true
	clip_contents = true
	_viewport_box.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_viewport_box)
	_scroll_bar.value_changed.connect(_place_viewport.unbind(1))
	_scroll_bar.changed.connect(_place_viewport)
	_rows.layout_changed.connect(refresh)
	resized.connect(refresh)
	resized.connect(_place_viewport)
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))
	label_strip.name = "MinimapLabels"
	label_strip.mouse_entered.connect(_set_strip_hovered.bind(true))
	label_strip.mouse_exited.connect(_set_strip_hovered.bind(false))
	label_strip.resized.connect(_place_label_icons)
	label_strip.scroll_bar = _scroll_bar
	label_strip.label_pressed.connect(timeline_area.visual_editor.jump_to_label_row)
	_update_label_strip()


## The timeline's named jump target rows, in order. The visual editor sets them on every content
## update, so a refresh walks the labels, not the timeline.
func set_label_rows(label_rows: Array[DialogicTimelineRowModel.Row]) -> void:
	_label_rows = label_rows
	refresh()


## Shows the jumps in sources joined to target, with a target icon left of target's bar, and a
## span line from span_top's top to span_bottom's bottom; null and empty for none. The visual editor sets it as the
## selection changes.
func set_highlight(target: DialogicTimelineRowModel.Row, sources: Array[DialogicTimelineRowModel.Row],
		span_top: DialogicTimelineRowModel.Row, span_bottom: DialogicTimelineRowModel.Row) -> void:
	_link_target = target
	_link_sources = sources
	_span_top = span_top
	_span_bottom = span_bottom
	refresh()


# The highlight's geometry at the map's scale and scroll; rows read through the model's offsets, so
# it costs the links' count, not the timeline's.
func _get_highlight(map_scale: float, map_offset: float) -> Highlight:
	var highlight := Highlight.new()
	if _link_target and _rows.get_row(_link_target.event) == _link_target:
		var top := _rows.get_offset(_link_target) * map_scale - map_offset
		var height := maxf(_link_target.get_height() * map_scale, MIN_BAR_HEIGHT)
		highlight.link_color = _link_target.event.event_color
		highlight.link_ys.append(top + height / 2.0)
		highlight.target_icon_rect = _get_target_icon_rect(_link_target, top + height / 2.0)
		for source in _link_sources:
			if _rows.get_row(source.event) == source:
				highlight.link_ys.append((_rows.get_offset(source) + source.get_height() / 2.0) * map_scale - map_offset)
	if _span_top and _span_bottom and _rows.get_row(_span_top.event) == _span_top \
			and _rows.get_row(_span_bottom.event) == _span_bottom:
		highlight.span = Vector2(_rows.get_offset(_span_top) * map_scale - map_offset,
				(_rows.get_offset(_span_bottom) + _span_bottom.get_height()) * map_scale - map_offset)
		highlight.span_color = _span_top.event.event_color
	return highlight


# Centered on center_y, ending TARGET_ICON_GAP left of row's leftmost bar as stitch_bars() places
# it: a group's bar at its indent, else the row's own bar. Kept on the map, over the bar's start
# when there's no room.
func _get_target_icon_rect(row: DialogicTimelineRowModel.Row, center_y: float) -> Rect2:
	var _scale := DialogicUtil.get_editor_scale()
	var padding := PADDING * _scale
	var to_map := maxf(size.x - 2.0 * padding, 0.0) / _timeline.size.x if _timeline.size.x > 0.0 else 0.0
	var bar_x := padding + row.get_span().x * to_map
	if row.is_group_starter() or row.is_group_folded():
		bar_x = padding + row.depth * DialogicEventBlock.indent_size * _scale * to_map
	var side := TARGET_ICON_SIZE * _scale
	var x := maxf(bar_x - TARGET_ICON_GAP * _scale - side, 0.0)
	return Rect2(x, center_y - side / 2.0, side, side)


## The bars of the shown rows from first to last - 1.
func get_bars(first: int, last: int) -> Array[Bar]:
	var shown: Array[Descriptor] = []
	var rows := _rows.rows
	for i in range(first, last):
		if rows[i].is_shown():
			var next: DialogicTimelineRowModel.Row = rows[i + 1] if i + 1 < rows.size() else null
			shown.append(describe(rows[i], next, _rows.get_offset(rows[i]), _rows.issue_epoch))
	return stitch_bars(shown, size.x, _timeline.size.x, get_map_scale())


## The map's vertical scale now: see fit_map_scale().
func get_map_scale() -> float:
	return fit_map_scale(_timeline_area.get_scroll_extent(), size.y, min_compression)


## Whether the timeline is too tall for the map even at its smallest scale, so the map scrolls.
## margin, in map pixels, shifts the threshold: the scroll bar uses it so it doesn't flip on and
## off while predicted heights are corrected around it.
func is_scrolling(margin := 0.0) -> bool:
	return _timeline_area.get_scroll_extent() * MAP_SCALE * min_compression > size.y + 0.01 + margin


## A shown row's bar at y; next is the row after it, or null.
static func describe(row: DialogicTimelineRowModel.Row, next: DialogicTimelineRowModel.Row, y: float,
		issue_epoch := -1) -> Descriptor:
	var descriptor := Descriptor.new()
	descriptor.has_issue = issue_epoch >= 0 and row.has_issue(issue_epoch)
	descriptor.y = y
	descriptor.height = row.get_height()
	descriptor.indent = row.depth
	descriptor.selected = row.selected
	if row.is_end():
		var parent_color := (row.opener.event if row.opener else row.event).event_color
		descriptor.color = Color(parent_color, parent_color.a * END_MARKER_ALPHA)
		descriptor.is_end_marker = true
		return descriptor
	descriptor.color = row.event.event_color
	descriptor.span = row.get_span()
	if row.is_group_starter():
		descriptor.group_bar_height = descriptor.height
	descriptor.marks_hidden = (row.is_group_folded() or row.end != null and row.collapsed) \
			and next != null and not next.is_shown()
	return descriptor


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
	if block.is_group_starter():
		descriptor.group_bar_height = descriptor.height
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
		# A group's bar runs from the indent to the map's edge; the row's own bar sits under it.
		var bar_y := y
		var bar_height := height
		if row.group_bar_height > 0.0:
			var strip := minf(row.group_bar_height * map_scale, height)
			bars.append(Bar.new(Rect2(indent_x, y, padding + usable - indent_x, strip),
					Color(color, color.a * GROUP_BAR_ALPHA)))
			bar_y = y + strip + gap
			bar_height = height - strip - gap
		if bar_height >= MIN_BAR_HEIGHT * _scale:
			var width := maxf((row.span.y - row.span.x) * to_map, MIN_BAR_WIDTH * _scale)
			bars.append(Bar.new(Rect2(padding + row.span.x * to_map, bar_y, width, bar_height), color))
			bars[-1].has_issue = row.has_issue
		# Rows hidden under a collapsed branch or folded group are marked by a line along the bar's
		# bottom from its indent to the map's edge. A collapsed body hides no rows, so no line; nor
		# does a branch whose rows a filter shows anyway.
		if row.marks_hidden:
			var line := maxf(COLLAPSED_LINE_HEIGHT * _scale, 1.0)
			bars.append(Bar.new(Rect2(indent_x, y + height - line, map_width - indent_x, line), color))
			bars[-1].marks_hidden = true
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


## MAP_SCALE while content_height fits map_height at it, else the scale that fits it, but no smaller
## than min_compression of MAP_SCALE.
static func fit_map_scale(content_height: float, map_height: float, min_compression: float) -> float:
	if content_height <= 0.0:
		return MAP_SCALE
	return clampf(map_height / content_height, MAP_SCALE * min_compression, MAP_SCALE)


## Whether every bar of a lies within a pixel of b's, in the same color: drawing a would show
## no change.
static func bars_match(a: Array[Bar], b: Array[Bar]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		var from := a[i].rect
		var to := b[i].rect
		var moved := maxf(maxf(absf(from.position.x - to.position.x), absf(from.position.y - to.position.y)),
				maxf(absf(from.size.x - to.size.x), absf(from.size.y - to.size.y)))
		if moved >= 1.0 or a[i].color != b[i].color or a[i].has_issue != b[i].has_issue:
			return false
	return true


## How far the map is scrolled: none while the content fits, else so the view's center sits at the
## map's center, clamped so the content's ends stay on the map's ends.
static func get_map_offset(scroll: float, page: float, content_height: float, map_height: float, map_scale: float) -> float:
	var overflow := content_height * map_scale - map_height
	if overflow <= 0.0:
		return 0.0
	return clampf((scroll + page / 2.0) * map_scale - map_height / 2.0, 0.0, overflow)


## The scroll that centers the view on the content drawn at map_y, under map_offset.
static func get_scroll_for_map_y(map_y: float, map_offset: float, page: float, max_scroll: float, map_scale: float) -> float:
	return clampf((map_y + map_offset) / map_scale - page / 2.0, 0.0, max_scroll)


## Rebuilds the bars on the next refresh pass, and redraws only if one moved by a pixel or more, or
## changed color: a scroll or a height correction of under a pixel at map scale draws nothing.
## Refreshes at most once a frame: a scroll lays rows out over several passes in its frame, and each
## refresh walks every bar in the map. A change after this frame's draw shows on the next one.
func refresh() -> void:
	if _refresh_queued or _rows == null or not is_inside_tree():
		return
	_refresh_queued = true
	if Engine.get_process_frames() != _refreshed_frame:
		_refresh.call_deferred()
	else:
		get_tree().process_frame.connect(_refresh, CONNECT_ONE_SHOT | CONNECT_DEFERRED)


# Only the rows within the map's visible range, found by bisecting the model's offsets.
func _refresh() -> void:
	_refresh_queued = false
	if not is_visible_in_tree():
		return
	_refreshed_frame = Engine.get_process_frames()
	var map_scale := get_map_scale()
	var map_offset := _get_map_offset()
	var bars: Array[Bar] = []
	var marks: Array[LabelMark] = []
	if not _rows.rows.is_empty():
		var first := _rows.get_row_at_y(map_offset / map_scale).index
		var last := _rows.get_row_at_y((map_offset + size.y) / map_scale).index + 1
		bars = get_bars(first, last)
		for bar in bars:
			bar.rect.position.y -= map_offset
		var all_marks := get_label_marks()
		_update_label_columns(all_marks)
		for mark in all_marks:
			if mark.row.index >= first and mark.row.index < last:
				mark.y -= map_offset
				marks.append(mark)
	var highlight := _get_highlight(map_scale, map_offset)
	var highlight_changed := not highlight.matches(_highlight)
	if highlight_changed:
		_highlight = highlight
		label_strip.highlight = highlight
		label_strip.queue_redraw()
	if bars_match(bars, _drawn_bars) and marks_match(marks, _label_marks):
		if highlight_changed:
			queue_redraw()
			_update_label_strip()
		return
	_drawn_bars = bars
	_label_marks = marks
	_drawn_offset = map_offset
	queue_redraw()
	_place_label_icons()
	_update_label_strip()


## Every shown named jump target row, at its map y before the map's scroll offset, in its column.
## Names come from the visual editor's jump_links, indexed on the same content updates.
func get_label_marks() -> Array[LabelMark]:
	var map_scale := get_map_scale()
	var jump_links := _timeline_area.visual_editor.jump_links
	var marks: Array[LabelMark] = []
	for row in _label_rows:
		# A removed row stays listed until the next content update.
		if row.is_shown() and _rows.get_row(row.event) == row:
			marks.append(LabelMark.new(row, jump_links.get_target_name(row), _rows.get_offset(row) * map_scale))
	assign_columns(marks, LABEL_ICON_SIZE * DialogicUtil.get_editor_scale(),
			maxf(_timeline_area.get_scroll_extent() * map_scale, size.y))
	return marks


## Gives marks, top to bottom, their columns: the more inset a row among the marks' distinct
## indents, the further right. An icon, side tall and kept whole within content_height, that would
## overlap the one above in its column moves to the next column right that is free there. Past
## MAX_LABEL_COLUMNS the deepest indents share the last column, and a label with none free gets no
## icon: only its row's bar shows it.
static func assign_columns(marks: Array[LabelMark], side: float, content_height: float) -> void:
	var depths: Array[int] = []
	for mark in marks:
		if not mark.row.depth in depths:
			depths.append(mark.row.depth)
	depths.sort()
	var bottoms := PackedFloat32Array()
	bottoms.resize(MAX_LABEL_COLUMNS)
	bottoms.fill(-INF)
	for mark in marks:
		var top := clampf(mark.y - side / 2.0, 0.0, maxf(content_height - side, 0.0))
		mark.column = mini(depths.find(mark.row.depth), MAX_LABEL_COLUMNS - 1)
		while mark.column < MAX_LABEL_COLUMNS and top < bottoms[mark.column]:
			mark.column += 1
		if mark.column == MAX_LABEL_COLUMNS:
			mark.column = -1
		else:
			bottoms[mark.column] = top + side


# Counts the columns marks use. Until the labels, their indents or the view's size change the count
# only grows: rows measured as they scroll in shift the labels, and pinned, the strip's width itself
# changes the rows' heights, so a count free to shrink could flip back and forth.
func _update_label_columns(marks: Array[LabelMark]) -> void:
	var key := [get_parent_area_size(), min_compression]
	var columns := 1
	for mark in marks:
		key.append(mark.row)
		key.append(mark.row.depth)
		columns = maxi(columns, mark.column + 1)
	if key == _label_columns_key:
		columns = maxi(columns, label_columns)
	_label_columns_key = key
	if columns != label_columns:
		label_columns = columns
		label_columns_changed.emit()


## Whether a and b mark the same rows within a pixel: drawing a would show no change.
static func marks_match(a: Array[LabelMark], b: Array[LabelMark]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i].row != b[i].row or a[i].name != b[i].name or a[i].column != b[i].column \
				or absf(a[i].y - b[i].y) >= 1.0:
			return false
	return true


## label_strip's width with columns columns, in pixels: the icons with padding either side of each,
## and the link lane.
static func get_label_strip_width(columns: int) -> float:
	return (LABEL_STRIP_PADDING + LINK_LANE_WIDTH) * DialogicUtil.get_editor_scale() + columns * get_label_column_width()


## From one label column to the next, in pixels: an icon and the padding between two.
static func get_label_column_width() -> float:
	return (LABEL_ICON_SIZE + LABEL_STRIP_PADDING) * DialogicUtil.get_editor_scale()


func _draw() -> void:
	for bar in _drawn_bars:
		_bar_style.bg_color = bar.color
		draw_style_box(_bar_style, bar.rect)
	# Over the bars, along the bottom of each row that hides rows, kept on the map at its ends.
	var thick := maxf(HIDDEN_RULE_HEIGHT * DialogicUtil.get_editor_scale(), 1.0)
	var rule_color := Color(1, 1, 1, HIDDEN_RULE_ALPHA)
	for bar in _drawn_bars:
		if bar.marks_hidden:
			draw_rect(Rect2(0.0, clampf(bar.rect.position.y, 0.0, size.y - thick), size.x, thick), rule_color)
	# Last, so no bar covers a dot; it pokes out past its bar's corner.
	var radius := ISSUE_DOT_RADIUS * DialogicUtil.get_editor_scale()
	var outline := ISSUE_DOT_OUTLINE * DialogicUtil.get_editor_scale()
	for bar in _drawn_bars:
		if bar.has_issue:
			var at := Vector2(minf(bar.rect.end.x, size.x - radius - outline), bar.rect.position.y)
			draw_circle(at, radius + outline, Color.WHITE)
			draw_circle(at, radius, ISSUE_DOT_COLOR)
	if _highlight and _highlight.target_icon_rect.has_area():
		draw_texture_rect(_target_icon, _highlight.target_icon_rect, false, _highlight.link_color)
	# The selected row's span, along the map's left edge and kept on the map at its ends.
	if _highlight and not is_nan(_highlight.span.x):
		var top := clampf(_highlight.span.x, 0.0, size.y)
		var bottom := clampf(_highlight.span.y, 0.0, size.y)
		if bottom > top:
			var x := SPAN_LINE_INSET * DialogicUtil.get_editor_scale()
			draw_line(Vector2(x, top), Vector2(x, bottom), Color(_highlight.span_color, SPAN_LINE_ALPHA),
					SPAN_LINE_WIDTH * DialogicUtil.get_editor_scale())


func _notification(what: int) -> void:
	# Never leave the cursor captured; warping it back would pull it from another window.
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_EXIT_TREE \
			or what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_end_drag(false)
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree():
		# Event colors may have changed on the settings page with no bar moving.
		_drawn_bars.clear()
		refresh()
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_update_label_strip()


func _place_viewport() -> void:
	if _rows == null:
		return
	var map_scale := get_map_scale()
	var map_offset := _get_map_offset()
	# Content taller than the map scrolls the map with the view, which moves the bars.
	if not absf(map_offset - _drawn_offset) < 1.0:
		refresh()
	_viewport_box.position = Vector2(0, _scroll_bar.value * map_scale - map_offset)
	_viewport_box.size = Vector2(size.x, _scroll_bar.page * map_scale)
	_viewport_box.color = Color(1, 1, 1, VIEWPORT_ACTIVE_ALPHA if _hovered or _dragging else VIEWPORT_ALPHA)


# A press jumps at once to the row under it. While the map scrolls, a drag past
# DialogicTimelineArea.is_past_drag_threshold() then pans: the cursor hides and the content slides
# under the box, 1 map pixel per mouse pixel; release puts the cursor back where it pressed. While
# the map fits, a drag moves the box with the cursor.
func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null:
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				_dragging = true
				_press_position = button.position
				_scroll_to(button.position.y)
			else:
				_end_drag(true)
			_place_viewport()
			accept_event()
		elif button.pressed and scroll_by_wheel(_scroll_bar, button):
			accept_event()
		return
	var motion := event as InputEventMouseMotion
	if motion == null or not _dragging:
		return
	accept_event()
	# A release this control never saw, such as one outside the window.
	if not motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_end_drag(true)
		_place_viewport()
	elif _panning:
		_pan(motion.relative.y)
	elif not is_scrolling():
		_scroll_to(motion.position.y)
	elif DialogicTimelineArea.is_past_drag_threshold(_press_position, motion.position):
		_panning = true
		_pan_scroll = _scroll_bar.value
		_restore_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_pan(motion.position.y - _press_position.y)


## Scrolls scroll_bar for a wheel press, as wheel over the timeline does; returns whether button
## was one.
static func scroll_by_wheel(scroll_bar: VScrollBar, button: InputEventMouseButton) -> bool:
	if button.button_index != MOUSE_BUTTON_WHEEL_UP and button.button_index != MOUSE_BUTTON_WHEEL_DOWN:
		return false
	var direction := -1.0 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
	scroll_bar.value += direction * scroll_bar.page / 8.0
	return true


func _scroll_to(map_y: float) -> void:
	_timeline_area.scroll_vertical = roundi(get_scroll_for_map_y(map_y, _get_map_offset(), _scroll_bar.page,
			_get_max_scroll(), get_map_scale()))


# _pan_scroll keeps the fraction scroll_vertical drops, so slow pans don't drift.
func _pan(map_dy: float) -> void:
	_pan_scroll = clampf(_pan_scroll + map_dy / get_map_scale(), 0.0, _get_max_scroll())
	_timeline_area.scroll_vertical = roundi(_pan_scroll)


# Ends a press; a pan gives back the cursor, at the press when warp is set.
func _end_drag(warp: bool) -> void:
	_dragging = false
	if not _panning:
		return
	_panning = false
	Input.mouse_mode = _restore_mouse_mode
	if warp:
		warp_mouse(_press_position)


func _get_map_offset() -> float:
	return get_map_offset(_scroll_bar.value, _scroll_bar.page, _timeline_area.get_scroll_extent(), size.y, get_map_scale())


# The extent comes from the row model, not the scroll bar, which only knows what is built.
func _get_max_scroll() -> float:
	return maxf(_timeline_area.get_scroll_extent() - _scroll_bar.page, 0.0)


func _set_hovered(hovered: bool) -> void:
	_hovered = hovered
	_place_viewport()
	_update_label_strip.call_deferred()


# Deferred like _set_hovered(): leaving the map onto the strip keeps the strip shown.
func _set_strip_hovered(hovered: bool) -> void:
	_strip_hovered = hovered
	_update_label_strip.call_deferred()


# Shown wherever DialogicTimelineArea reserves its width: with the map, while pinned, labels or
# none. Unpinned, a strip with no labels in the map's range stays hidden, off the rows under it.
func _update_label_strip() -> void:
	label_strip.visible = visible and (labels_pinned
			or (_hovered or _strip_hovered) and (not _label_marks.is_empty() or _highlight and not _highlight.link_ys.is_empty()))


func _place_label_icons() -> void:
	label_strip.set_marks(_label_marks)
