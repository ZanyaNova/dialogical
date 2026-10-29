@tool
class_name DialogicRowMetrics
extends RefCounted

## Row heights without built blocks, for the scroll extent, the minimap and Collapse. The layout
## decisions a block makes about its line (header or body, how wide, whether it rises) are the
## static helpers here, so a block's live layout and a prediction can't disagree. What fonts can't
## give (a type's header, panel and body chrome) is learned from built blocks, keyed by the row
## state that changes it; see learn(). Cleared when a layout setting or the theme changes.

## The settings that change a row's size; any other only changes how it draws.
const LAYOUT_SETTINGS: Array[StringName] = [&"dialogue_right_justified", &"choices_right_justified",
		&"dialogue_max_width", &"bold_dialogue"]

## Room a line in the body must gain over its width before it moves to the header, in unscaled
## pixels, so a line at the edge doesn't flip at every pixel of resizing.
const INLINE_HYSTERESIS := 12.0
## Room past its longest line the body editor gets, in unscaled pixels: short of it, the line
## wraps a word early.
const BODY_TEXT_SLACK := 8.0
## TextEdit's own inset of its wrap width (wrap_right_offset in TextEdit), past its stylebox and
## gutters.
const TEXT_EDIT_WRAP_OFFSET := 10.0
## Height of a row whose type and state no built block has shown yet, in unscaled pixels: about a
## one-line header.
const ESTIMATED_ROW_HEIGHT := 38.0
## How TextEdit breaks a wrapped line (its AUTOWRAP_WORD_SMART).
const BREAK_FLAGS := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
## Widest a single-line field grows with its text, in unscaled pixels; longer text scrolls inside it.
## One long note would otherwise outgrow a header line, which wrapping the header can't shorten.
const GROWN_FIELD_MAX_WIDTH := 320.0
## Space under a branch opener whose branch is open and empty, or collapsed over events, in pixels;
## see has_end_margin().
const END_MARGIN := 30.0


## A text editor's font and the room it takes around its text, read from a built editor.
class TextStyle:
	extends RefCounted

	var font: Font
	var font_size := 0
	## Width the editor takes beyond its text's advance.
	var padding := 0.0
	## The one-line editor's minimum width, which a very short line can't go below.
	var min_width := 0.0
	## Width TextEdit takes from its own width before it wraps; body editors only.
	var wrap_inset := 0.0
	var line_spacing := 0.0
	## The stylebox's top and bottom margins.
	var style_height := 0.0
	var _paragraph: TextParagraph = null

	## The one-line header editor's style.
	static func of_line_edit(edit: LineEdit) -> TextStyle:
		var style := _of_single_line(edit)
		style.min_width = edit.get_combined_minimum_size().x
		return style

	## The style of a single-line field that grows with its text: its minimum is its own, not the
	## width its text set.
	static func of_grown_field(edit: LineEdit) -> TextStyle:
		var style := _of_single_line(edit)
		style.min_width = edit.get_minimum_size().x
		return style

	static func _of_single_line(edit: LineEdit) -> TextStyle:
		var style := TextStyle.new()
		style.font = edit.get_theme_font("font")
		style.font_size = edit.get_theme_font_size("font_size")
		style.padding = edit.get_theme_stylebox("normal").get_minimum_size().x + edit.get_theme_constant("caret_width") + 2.0
		return style

	## The body editor's style, everything TextEdit takes from its width before it wraps included.
	static func of_text_edit(edit: TextEdit) -> TextStyle:
		var style := TextStyle.new()
		var stylebox := edit.get_theme_stylebox("normal")
		style.font = edit.get_theme_font("font")
		style.font_size = edit.get_theme_font_size("font_size")
		style.wrap_inset = stylebox.get_minimum_size().x + edit.get_total_gutter_width() + TEXT_EDIT_WRAP_OFFSET
		style.padding = style.wrap_inset + edit.get_theme_constant("caret_width") \
				+ BODY_TEXT_SLACK * DialogicUtil.get_editor_scale()
		style.line_spacing = edit.get_theme_constant("line_spacing")
		style.style_height = stylebox.get_minimum_size().y
		return style

	func get_values() -> Array:
		return [font, font_size, padding, min_width, wrap_inset, line_spacing, style_height]

	func get_text_width(text: String) -> float:
		return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x

	## Width the one-line editor needs to show text whole, its caret included.
	func get_inline_width(text: String) -> float:
		return get_text_width(text) + padding

	## The body editor's width for text: its longest line, at most room.
	func get_body_width(text: String, room: float) -> float:
		var longest := 0.0
		for line in text.split("\n"):
			longest = maxf(longest, get_text_width(line))
		return minf(longest + padding, room)

	## Least room a body line rises into the header with: a few characters beside the name.
	func get_min_rise_room() -> float:
		return padding + get_text_width("MMMM")

	## Height the body editor fits text in at width, wrapped as TextEdit wraps it.
	func get_body_height(text: String, width: float) -> float:
		var wrapped := _wrap(text, width)
		return wrapped.x * maxf(wrapped.y + line_spacing, 1.0) + style_height

	## Rows the body editor wraps text to at width.
	func get_body_rows(text: String, width: float) -> int:
		return int(_wrap(text, width).x)

	# text wrapped as TextEdit wraps it at width: its row count and tallest row.
	func _wrap(text: String, width: float) -> Vector2:
		var rows := 0
		if _paragraph == null:
			_paragraph = TextParagraph.new()
		var line_height := font.get_height(font_size)
		for line in text.split("\n"):
			_paragraph.clear()
			_paragraph.break_flags = BREAK_FLAGS
			_paragraph.width = maxf(width - wrap_inset, 1.0)
			_paragraph.add_string(line, font, font_size)
			rows += maxi(_paragraph.get_line_count(), 1)
			for i in _paragraph.get_line_count():
				line_height = maxf(line_height, _paragraph.get_line_size(i).y)
		return Vector2(rows, line_height)


## What a built block shows of its row's layout; see DialogicEventBlock.sample_metrics().
class Sample:
	extends RefCounted

	## The block's height.
	var height := 0.0
	## Row width less indent less the line's header room, unclipped; -1 without a header line.
	var header_offset := -1.0
	## Row width less indent less the body editor's room, unclipped; -1 while the line's body is hidden.
	var body_offset := -1.0
	## Height the body line adds to the row, its rise subtracted; 0 while it isn't in the body.
	var text_height := 0.0
	## The header's fields; null for a block without a header.
	var header_fields: HeaderFields = null
	## Height the header's fields add past one line: 0 unless they wrap.
	var header_extra := 0.0
	## Height a rising line takes back: the header and the separation under it.
	var rise := 0.0
	## The header's minimum height, which a line must reach to rise.
	var header_height := 0.0
	var inline_style: TextStyle = null
	var body_style: TextStyle = null
	## The property the line edits.
	var property := ""
	## The body editor's buffer: the line with its chips as placeholder runs as wide as their labels.
	## Empty while the body is hidden, when it may lag the line.
	var layout_text := ""
	## What the body editor shows while empty.
	var placeholder := ""
	## Whether the properties panel shows, whose height no state key tracks.
	var properties_open := false
	## The row's minimap span; see SpanShape.
	var span := SpanShape.new()
	## The group bar's height on a group starter; 0 on other rows.
	var group_bar_height := 0.0


## A header field that grows with its text (see get_grown_field_width()), as a block showed it, so
## a prediction can size it for another row's text.
class GrownField:
	extends RefCounted

	var property := ""
	var placeholder := ""
	var style: TextStyle = null
	## Its width as shown.
	var width := 0.0
	## Whether it sits left of the shown line in the header, which its width then moves.
	var before_line := false

	## node's growth, or null when it doesn't grow with its text.
	static func of(node: Control, property_name: String) -> GrownField:
		var field := node as DialogicVisualEditorFieldSinglelineText
		if field == null or not field.grows_with_text():
			return null
		var grown := GrownField.new()
		grown.property = property_name
		var edit := node as LineEdit
		grown.placeholder = edit.placeholder_text
		grown.style = TextStyle.of_grown_field(edit)
		grown.width = field.size.x
		return grown

	## Its width showing event's value.
	func get_width(event: DialogicEvent) -> float:
		return DialogicRowMetrics.get_grown_field_width(style, str(event.get(property)), placeholder)


## A header's fields as a built block showed them, so a prediction can wrap them at another width
## the way their HFlowContainer does (see DialogicEventBlock._fit_header_fields()).
class HeaderFields:
	extends RefCounted

	## Each shown field's minimum size, in order, in whole pixels as the container reads it.
	var sizes: Array[Vector2i] = []
	## The fields that grow with their text, by index into sizes; sized for each row's own text.
	var grown: Dictionary[int, GrownField] = {}
	## Whether each field's end can end the minimap span (see SpanShape.header_end).
	var spanned: Array[bool] = []
	var h_separation := 0
	var v_separation := 0
	## Row width less indent less the fields' room.
	var offset := 0.0
	## Where the fields start, past the indent.
	var left := 0.0
	## The tallest of the header's other parts: fields no taller add nothing to it.
	var others_height := 0.0

	## Its values but the grown fields' widths, which each row's text sets.
	func get_values() -> Array:
		var shown := sizes.duplicate()
		for i in grown:
			shown[i].x = 0
		return [shown, grown.keys(), spanned, h_separation, v_separation, offset, left, others_height]

	## The lines event's fields break into at room, as HFlowContainer breaks them, packed one per
	## line: x the line's height, y the end of its last spanned field past left (-1 without one).
	func get_lines(event: DialogicEvent, room: float) -> PackedVector2Array:
		var shown: Array[Vector2i] = []
		for i in sizes.size():
			shown.append(Vector2i(int(grown[i].get_width(event)), sizes[i].y) if grown.has(i) else sizes[i])
		# The container is never narrower than its widest field, and breaks at its own width.
		for size in shown:
			room = maxf(room, size.x)
		var lines := PackedVector2Array()
		var x := 0
		var count := 0
		var height := 0
		var end := -1.0
		for i in shown.size():
			var size := shown[i]
			if count > 0:
				x += h_separation
				if x + size.x > room:
					lines.append(Vector2(height, end))
					x = 0
					count = 0
					height = 0
					end = -1.0
			height = maxi(height, size.y)
			x += size.x
			count += 1
			if spanned[i]:
				end = x
		lines.append(Vector2(height, end))
		return lines

	## Height the header grows by with lines (see get_lines()), past what one line gives it.
	func get_extra_height(lines: PackedVector2Array) -> float:
		var one_line := 0.0
		var total := (lines.size() - 1) * v_separation
		for line in lines:
			one_line = maxf(one_line, line.x)
			total += line.x
		return maxf(others_height, total) - maxf(others_height, one_line)

	## Where the fields' span ends past left with lines: the furthest end of any line's.
	static func get_span_end(lines: PackedVector2Array) -> float:
		var end := -1.0
		for line in lines:
			end = maxf(end, line.y)
		return end


## Where a row's minimap span (DialogicEventBlock.get_content_span()) lies, past its indent unless
## said otherwise, so a prediction can place it at another indent, width and line.
class SpanShape:
	extends RefCounted

	## Where the content starts: the icon, or a folded group's bar.
	var start := 0.0
	## Where the icon and the header's fields other than the line end.
	var header_end := 0.0
	## Where the fields outside the header, the line left out, end.
	var other_end := 0.0
	## The header's fields that grow with their text, the line left out; their widths move header_end.
	var grown: Array[GrownField] = []
	## The shown line when it is a field growing with its text (a choice's header field), else null.
	var line_field: GrownField = null
	## The shown line's left, or -1 without one.
	var line_left := -1.0
	## The row's right edge less the shown line's right end.
	var line_inset := 0.0
	## The shown line's width, for a line whose width isn't predicted.
	var line_width := 0.0
	## Whether the span is the hugging line alone.
	var is_line := false
	## On a folded group: the row's right edge less the bar's end; -1 otherwise.
	var end_inset := -1.0

	func get_values() -> Array:
		var fields := []
		for field: GrownField in grown + ([line_field] if line_field else []):
			fields.append_array([field.property, field.width, field.before_line])
		return [start, header_end, other_end, fields, line_left, line_inset, line_width, is_line, end_inset]


## What a built block showed of one row that its type doesn't share: its header fields' widths,
## its line's chip widths and its minimap span. Kept on the row after its block is freed.
class RowShape:
	extends RefCounted

	## The clear() count it was learned in; an older shape was measured in another theme or scale.
	var epoch := 0
	## Moves whenever what was learned changes; see learn().
	var version := 0
	var header_offset := -1.0
	var body_offset := -1.0
	## The header's fields as shown; null once an edit outdated them.
	var header_fields: HeaderFields = null
	## The raw line layout_text was taken for: a later edit outdates it. Empty while the shape has
	## no layout text: the body was hidden, or a chip refit outdated it.
	var raw_text := ""
	var layout_text := ""
	## The span as the block showed it; null once an edit outdated it.
	var span: SpanShape = null
	## The state key the span was shown in (see _get_key()).
	var span_state_key := ""
	## Whether the line showed in the header then.
	var span_inline := true


## A row's last prediction and the inputs it came from; see predict(). Kept on the row, so it goes
## with it.
class Memo:
	extends RefCounted

	var inputs := []
	## The type and state the prediction read, and their versions then; see is_outdated().
	var type_key := ""
	var state_key := ""
	var versions := Vector2i(-1, -1)
	## Whether type_key was the row's own learned type, not a borrowed one or none; see
	## _resolve_type_key().
	var own_type := false
	var height := 0.0
	## The predicted minimap span, from the timeline's left edge, and what it was placed from; see
	## respan().
	var span := Vector2.ZERO
	var width := 0.0
	var visible_width := 0.0
	var line_width := -1.0
	var inline := true
	var hug := false
	## The span shape placed, and its parts sized for the row's own fields, which no width moves;
	## see _size_span().
	var span_shape: SpanShape = null
	var span_header_end := 0.0
	var span_line_left := -1.0
	var span_line_width := 0.0
	## Where the header's fields end past the indent, from their lines at the row's width; -1 when
	## no field shows or none was seen.
	var span_fields_end := -1.0
	## The raw line layout_text was built for; empty when a chip refit outdated it.
	var raw_text := ""
	var layout_text := ""


# What a type's blocks showed in one state (see _get_key()): its fixed height and line geometry.
class StateShape:
	extends RefCounted

	## Moves whenever what was learned changes; see learn().
	var version := 0
	## Whether the state shows END_MARGIN, which a row borrowing it adds or takes away.
	var end_margin := false
	## Height less the body line by the event's layout units (see _get_units()), with the line in the
	## header and in the body.
	var bases_inline: Dictionary[int, float] = {}
	var bases_body: Dictionary[int, float] = {}
	var header_offset := -1.0
	var body_offset := -1.0
	var rise := 0.0
	var header_height := 0.0
	## The header's fields of the last block seen; each row's grown fields resize them. Not among
	## get_values(): its pickers fit their text, so each new row's would move the version as rows
	## scroll in. A row's own shape has its exact sizes.
	var header_fields: HeaderFields = null
	## The span with the line in the header (or without a line), and in the body; null until seen.
	var span_inline: SpanShape = null
	var span_body: SpanShape = null
	# By (inline, units): the instance id of the row that set each base, and bases a sample from
	# another row disagreed with; see learn_base().
	var _base_rows: Dictionary[Vector2i, int] = {}
	var _doubted: Dictionary[Vector2i, float] = {}

	## The values whose change outdates predictions. Not the spans or header_fields: they vary per
	## row with its fields' widths, and only place the minimap's bars or stand in for unseen rows.
	func get_values() -> Array:
		return [bases_inline.duplicate(), bases_body.duplicate(), header_offset, body_offset, rise,
				header_height, span_inline != null, span_body != null]

	## Takes height, shown by the row with instance id row_id, as the base for units. A row's own new
	## sample replaces the base it set at once: an edit to it, or a stray first read. One from another
	## row that disagrees replaces it only once a second sample agrees: a block read mid-change
	## (sub-nodes freed at the frame's end) shows one stray height, which would move every prediction
	## reading it, twice.
	func learn_base(inline: bool, units: int, height: float, row_id: int) -> void:
		var bases := bases_inline if inline else bases_body
		var key := Vector2i(int(inline), units)
		if bases.has(units) and bases[units] != height and _base_rows.get(key, 0) != row_id \
				and _doubted.get(key, NAN) != height:
			_doubted[key] = height
			return
		bases[units] = height
		_base_rows[key] = row_id
		_doubted.erase(key)

	## The base for units: as seen, else along the line through the two nearest counts of at least one
	## seen, or the nearest one at step a unit (NAN: none known); -1 while none was seen. An empty
	## body need not differ from one unit by a unit's step: an unseen 0 takes the smallest count's
	## base, and with only 0 seen, one unit is taken as tall as none and each more adds a step.
	func get_base(inline: bool, units: int, step: float) -> float:
		var bases := bases_inline if inline else bases_body
		if bases.has(units) or bases.is_empty():
			return bases.get(units, -1.0)
		var counts := bases.keys().filter(func(count: int) -> bool: return count >= 1)
		if counts.is_empty():
			return bases[0] + (0.0 if is_nan(step) else (units - 1) * step)
		counts.sort_custom(func(a: int, b: int) -> bool: return absi(a - units) < absi(b - units))
		var near: int = counts[0]
		if units == 0:
			return bases[near]
		if counts.size() > 1:
			step = (bases[counts[1]] - bases[near]) / (counts[1] - near)
		return bases[near] + (units - near) * (0.0 if is_nan(step) else step)

	## Height a unit adds, from two counts of at least one seen; NAN before.
	func get_step(inline: bool) -> float:
		var bases := bases_inline if inline else bases_body
		var counts := bases.keys().filter(func(count: int) -> bool: return count >= 1)
		if counts.size() < 2:
			return NAN
		return (bases[counts[1]] - bases[counts[0]]) / (counts[1] - counts[0])


# What one event type shows of its layout, from its blocks.
class TypeShape:
	extends RefCounted

	## Moves whenever what was learned changes; see learn().
	var version := 0
	var states: Dictionary[String, StateShape] = {}
	## Height a layout unit adds, from a state that showed two counts, for states that showed one;
	## NAN until seen.
	var unit_step := NAN
	# The state standing in for each state key never seen; see _get_stand_in().
	var stand_ins: Dictionary[String, StateShape] = {}
	## The first body offset seen, for states whose line never showed in the body; the first for the
	## same reason.
	var body_offset := -1.0
	var inline_style: TextStyle = null
	var body_style: TextStyle = null
	var property := ""
	## What the body editor shows while the line is empty.
	var placeholder := ""

	func get_values() -> Array:
		# NAN never equals itself, so the step goes in as whether it is known and its value.
		return [states.size(), is_nan(unit_step), 0.0 if is_nan(unit_step) else unit_step, body_offset,
				inline_style.get_values() if inline_style else null, body_style.get_values() if body_style else null,
				property, placeholder]


## Height of a choice group's bar, the smallest any built group starter showed; -1 until one is.
## The minimap draws it across the map's width. A bar a cue makes taller would otherwise, as the
## latest sample, swallow every other starter's own bar under it.
var group_bar_height := -1.0

var _types: Dictionary[String, TypeShape] = {}
# Each learned event script's type name, so a type never built can borrow the type it extends (see
# _resolve_type_key()).
var _names_by_script: Dictionary[Script, String] = {}
# Source of every version: bumped by each change learned, so no version is reused, not even across
# clear().
var _version := 0
# Bumped by clear(), which outdates every row's shape.
var _epoch := 0


#region SHARED LAYOUT DECISIONS
################################################################################

## Whether a line hugs the right edge of its row, per the setting for its event's kind.
static func hugs_right(event: DialogicEvent, settings: DialogicVisualEditorSettings) -> bool:
	return settings.choices_right_justified if event is DialogicChoiceEvent else settings.dialogue_right_justified


## Widest a line grows before it wraps.
static func get_line_max_width(settings: DialogicVisualEditorSettings) -> float:
	return settings.dialogue_max_width * DialogicUtil.get_editor_scale()


## Whether a line shows in the header: it may (no line breaks or chips), has room (header fields
## that wrap leave it none) and is no wider than the room, less the hysteresis while it is in the body.
static func decide_inline(may_inline: bool, was_inline: bool, inline_width: float, room: float,
		max_width: float) -> bool:
	var limit := minf(room, max_width) - (0.0 if was_inline else INLINE_HYSTERESIS * DialogicUtil.get_editor_scale())
	return may_inline and room > 0.0 and inline_width <= limit


## Whether a hugging body line rises into the header row beside the speaker: it needs a few
## characters of room and to be at least as tall as the header.
static func decide_rise(hug: bool, room: float, min_room: float, text_height: float, header_height: float) -> bool:
	return hug and room >= min_room and text_height >= header_height


## Room a hugging body line takes: no wider than the header's free room, so it can rise beside the
## speaker, unless that room is too narrow to rise into (header fields that wrap leave none).
static func get_hug_room(room: float, header_room: float, min_rise_room: float) -> float:
	return minf(room, header_room) if header_room >= min_rise_room else room


## Height a body line field_height tall adds to its row when it rises by rise: a one-line box
## rising past its own height would give the body a negative minimum, which clamps to 0.
static func get_body_extent(field_height: float, rise: float) -> float:
	return maxf(field_height - rise, 0.0)


## Width a single-line field that grows with its text takes: the text, or the placeholder while
## empty, whole up to GROWN_FIELD_MAX_WIDTH, and no less than the field's own minimum. In whole
## pixels: a box container rounds a fraction up and a flow container down.
static func get_grown_field_width(style: TextStyle, text: String, placeholder: String) -> float:
	var shown := text if not text.is_empty() else placeholder
	return ceilf(maxf(minf(style.get_inline_width(shown), GROWN_FIELD_MAX_WIDTH * DialogicUtil.get_editor_scale()),
			style.min_width))


## Whether row's block shows END_MARGIN under it: its branch is open and empty, or collapsed over
## events. A folded group shows only its bar.
static func has_end_margin(row: DialogicTimelineRowModel.Row) -> bool:
	return row.end != null and not row.is_group_folded() and row.contained_events.is_empty() != row.collapsed


## Indent of a row at depth, in whole pixels as DialogicEventBlock.set_indent() applies it: a group
## starter's bar takes one level of it, and each part truncates on its own.
static func get_indent_width(depth: int, group_starter: bool) -> float:
	var bar := 1 if group_starter and depth > 0 else 0
	var unit := DialogicEventBlock.indent_size * DialogicUtil.get_editor_scale()
	return int(unit * (depth - bar)) + int(unit * bar)

#endregion


#region LEARNING AND PREDICTION
################################################################################

## Drops everything learned, for when settings, the theme or the editor scale changed.
func clear() -> void:
	_types.clear()
	_names_by_script.clear()
	group_bar_height = -1.0
	_version += 1
	_epoch += 1


## Moves whenever anything learned changes, and only then.
func get_version() -> int:
	return _version


## Learns row's type layout from its built block's sample, and the row's own shape. A block with
## its properties panel open teaches only the row's shape: the panel's height belongs to no state.
## Each shape's version moves only when its values change, so a settle that teaches nothing new
## outdates no prediction.
func learn(row: DialogicTimelineRowModel.Row, sample: Sample) -> void:
	var key := _get_key(row)
	_learn_row_shape(row, sample, key)
	if sample.group_bar_height > 0.0 and (group_bar_height < 0.0 or sample.group_bar_height < group_bar_height):
		group_bar_height = sample.group_bar_height
		_version += 1
	if sample.properties_open:
		return
	var type_key := _get_type_key(row)
	var named := _get_type_event(row)
	if named and named.get_script():
		_names_by_script[named.get_script()] = named.event_name
	var type: TypeShape = _types.get(type_key)
	if type == null:
		type = TypeShape.new()
		_types[type_key] = type
	var state: StateShape = type.states.get(key)
	var type_before := type.get_values()
	if state == null:
		state = StateShape.new()
		state.end_margin = has_end_margin(row)
		type.states[key] = state
		type.stand_ins.clear()
	var state_before := state.get_values()
	_learn_state(type, state, row, sample)
	if state.get_values() != state_before:
		_version += 1
		state.version = _version
	if type.get_values() != type_before:
		_version += 1
		type.version = _version


# A changed span outdates only row's own prediction, not the version: no other row reads it.
func _learn_row_shape(row: DialogicTimelineRowModel.Row, sample: Sample, key: String) -> void:
	if row.shape == null or row.shape.epoch != _epoch:
		row.shape = RowShape.new()
		row.shape.epoch = _epoch
	var shape := row.shape
	var span_before := [shape.span_state_key, shape.span_inline, shape.span.get_values() if shape.span else null]
	shape.span = sample.span
	shape.span_state_key = key
	shape.span_inline = sample.inline_style == null or row.text_inline
	if row.memo and [shape.span_state_key, shape.span_inline, shape.span.get_values()] != span_before:
		row.memo.inputs = []
	var before := _get_row_shape_values(shape)
	shape.header_offset = sample.header_offset
	shape.header_fields = sample.header_fields
	shape.raw_text = str(row.event.get(sample.property)) if sample.body_offset >= 0.0 else ""
	shape.layout_text = sample.layout_text
	if sample.body_offset >= 0.0:
		shape.body_offset = sample.body_offset
	if _get_row_shape_values(shape) != before:
		_version += 1
		shape.version = _version


# The row's own values a prediction reads; its grown fields' widths come from its text instead.
static func _get_row_shape_values(shape: RowShape) -> Array:
	return [shape.header_offset, shape.body_offset, shape.raw_text, shape.layout_text,
			shape.header_fields.get_values() if shape.header_fields else null]


func _learn_state(type: TypeShape, state: StateShape, row: DialogicTimelineRowModel.Row, sample: Sample) -> void:
	var inline := sample.inline_style == null or row.text_inline
	state.learn_base(inline, _get_units(row), sample.height - sample.text_height - sample.header_extra,
			row.get_instance_id())
	if not is_nan(state.get_step(inline)):
		type.unit_step = state.get_step(inline)
	if inline:
		state.span_inline = sample.span
	else:
		state.span_body = sample.span
	if sample.header_fields:
		state.header_fields = sample.header_fields
	if sample.inline_style == null:
		return
	type.inline_style = sample.inline_style
	type.property = sample.property
	# Varies per row with its other fields' widths, so the first seen stands in: taking each row's
	# would move the version at every row learned.
	if state.header_offset < 0.0:
		state.header_offset = sample.header_offset
	state.rise = sample.rise
	state.header_height = sample.header_height
	if sample.body_style:
		type.body_style = sample.body_style
		type.placeholder = sample.placeholder
	if sample.body_offset >= 0.0:
		state.body_offset = sample.body_offset
		if type.body_offset < 0.0:
			type.body_offset = sample.body_offset


## Whether row's last prediction read a type or state whose learned values changed since. A change to
## the row's own state isn't seen here; see DialogicTimelineRowModel.take_rows_to_predict().
func is_outdated(row: DialogicTimelineRowModel.Row) -> bool:
	return row.memo == null or row.memo.inputs.is_empty() \
			or _get_versions(row.memo.type_key, row.memo.state_key) != row.memo.versions \
			or not row.memo.own_type and row.memo.type_key != _resolve_type_key(row)


# The versions a prediction for a row of type_key in state key reads: its type's, and its state's or,
# for a state never seen, its stand-in's.
func _get_versions(type_key: String, key: String) -> Vector2i:
	var type: TypeShape = _types.get(type_key)
	if type == null:
		return Vector2i(-1, -1)
	var geometry := _get_stand_in(type, key)
	return Vector2i(type.version, geometry.version if geometry else -1)


# type's state key, or for a key never seen the state nearest it: the fewest flags differing (see
# _get_key(); each adds or drops a whole part, a group bar or a body), then the fewest shown fields,
# which mostly shift a few pixels. Null while the type has none.
static func _get_stand_in(type: TypeShape, key: String) -> StateShape:
	if type.states.has(key):
		return type.states[key]
	if type.stand_ins.has(key):
		return type.stand_ins[key]
	var best: StateShape = null
	var best_score := 0
	for other: String in type.states:
		var score := _get_key_distance(key, other)
		if best == null or score < best_score:
			best = type.states[other]
			best_score = score
	type.stand_ins[key] = best
	return best


# How far apart two state keys are: each flag differing outweighs every shown field.
static func _get_key_distance(a: String, b: String) -> int:
	var a_parts := a.split(" ")
	var b_parts := b.split(" ")
	if a_parts.size() != 2 or b_parts.size() != 2:
		return 0
	var fields := a_parts[1].to_int() ^ b_parts[1].to_int()
	var distance := 0
	while fields:
		distance += fields & 1
		fields >>= 1
	for i in mini(a_parts[0].length(), b_parts[0].length()):
		distance += 64 * int(a_parts[0][i] != b_parts[0][i])
	return distance


## Drops the chip layout row keeps, for when its chips' context changed (a speaker or cast before
## it), so labels and widths change while its text does not.
func forget_chip_layout(row: DialogicTimelineRowModel.Row) -> void:
	if row.shape:
		row.shape.raw_text = ""
	if row.memo:
		row.memo.raw_text = ""
		row.memo.inputs = []


## Drops the minimap span row keeps, for an edit made while it has no block: its fields' widths
## may have changed.
func forget_row_span(row: DialogicTimelineRowModel.Row) -> void:
	if row.shape:
		row.shape.span = null
		row.shape.header_fields = null
	if row.memo:
		row.memo.inputs = []


## row's height in rows width wide, of which visible_width shows, shown or not. On a row without
## a block it first settles text_inline, as its block would. chips holds the timeline and events
## the row's chips resolve in, its event_index unused. Repeated with the same inputs, it returns
## the memoized height.
func predict(row: DialogicTimelineRowModel.Row, width: float, visible_width: float,
		settings: DialogicVisualEditorSettings, chips: DialogicChipContext) -> float:
	var type_key := _resolve_type_key(row)
	var type: TypeShape = _types.get(type_key)
	var key := _get_key(row)
	var units := _get_units(row)
	var has_line := type != null and type.inline_style != null
	var raw: String = str(row.event.get(type.property)) if has_line else ""
	var shape := row.shape if row.shape and row.shape.epoch == _epoch else null
	var versions := _get_versions(type_key, key)
	# Past the visible edge the width reaches no part (see _get_room()): the timeline's width only
	# passes the view's for a row whose minimum does, and that changes no height.
	var line_bound := minf(width, visible_width)
	var hug := hugs_right(row.event, settings)
	var inputs := [versions, type_key, key, raw, shape.version if shape else -1, row.depth, row.is_group_starter(),
			line_bound, visible_width, row.text_inline, row.entry == null, hug, settings.dialogue_max_width,
			DialogicUtil.get_editor_scale(), units]
	var geometry := _get_stand_in(type, key) if type else null
	if row.memo and row.memo.inputs == inputs:
		if row.memo.width != width:
			respan(row, width)
		return row.memo.height
	if row.memo == null:
		row.memo = Memo.new()
	# The line's width and the height it adds in the body.
	var line := Vector2(-1.0, 0.0)
	if has_line:
		line = _predict_line(row, type, geometry, shape, raw, line_bound, settings, chips)
	var base := -1.0
	if geometry:
		var inline := row.text_inline or not has_line
		base = geometry.get_base(inline, units, type.unit_step)
		if base < 0.0:
			base = geometry.get_base(not inline, units, type.unit_step)
		if base >= 0.0:
			base += END_MARGIN * (int(has_end_margin(row)) - int(geometry.end_margin))
	row.memo.height = (base if base >= 0.0 else ESTIMATED_ROW_HEIGHT * DialogicUtil.get_editor_scale()) + line.y
	row.memo.span_fields_end = -1.0
	# A folded group shows its bar instead.
	var fields := shape.header_fields if shape and shape.header_fields else (geometry.header_fields if geometry else null)
	if fields and not row.is_group_folded():
		var room := _get_room(line_bound, get_indent_width(row.depth, row.is_group_starter()) + fields.offset)
		var lines := fields.get_lines(row.event, room)
		row.memo.height += fields.get_extra_height(lines)
		var fields_end := HeaderFields.get_span_end(lines)
		if fields_end >= 0.0:
			row.memo.span_fields_end = fields.left + fields_end
	row.memo.visible_width = visible_width
	row.memo.line_width = line.x
	row.memo.inline = row.text_inline or not has_line
	row.memo.hug = hug
	row.memo.span_shape = _get_span_shape(row, geometry, key, row.memo.inline)
	_size_span(row)
	row.memo.span = _place_span(row, width)
	row.memo.width = width
	# Settling text_inline changed an input; the memo keeps the settled one.
	inputs[9] = row.text_inline
	row.memo.inputs = inputs
	row.memo.type_key = type_key
	row.memo.own_type = _types.has(type_key) and type_key == _get_type_key(row)
	row.memo.state_key = key
	row.memo.versions = versions
	return row.memo.height


## Places row's predicted span again in rows width wide, as its last prediction placed it otherwise:
## for a width that moved alone, past where it reaches any line (see predict()). Only a line hugging
## the row's right edge moves with it.
func respan(row: DialogicTimelineRowModel.Row, width: float) -> void:
	row.memo.width = width
	row.memo.span = _place_span(row, width)


# Settles where row's line shows and returns its width and the height it adds in the body.
# geometry is the row's state, or its stand-in (see _get_stand_in()).
func _predict_line(row: DialogicTimelineRowModel.Row, type: TypeShape, geometry: StateShape, shape: RowShape,
		raw: String, width: float, settings: DialogicVisualEditorSettings, chips: DialogicChipContext) -> Vector2:
	var header_offset := shape.header_offset if shape else geometry.header_offset
	var body_offset := geometry.body_offset if geometry.body_offset >= 0.0 else type.body_offset
	if shape and shape.body_offset >= 0.0:
		body_offset = shape.body_offset
	var has_chips := DialogicChipRegistry.has_chips(raw)
	var indent := get_indent_width(row.depth, row.is_group_starter())
	var header_room := _get_room(width, indent + header_offset)
	var max_width := get_line_max_width(settings)
	var inline := row.text_inline
	# Without a width the timeline isn't laid out yet: the last decision stands.
	if width > 0.0:
		var may_inline := not "\n" in raw and not has_chips
		inline = decide_inline(may_inline, inline and may_inline, type.inline_style.get_inline_width(raw), header_room, max_width)
		if row.entry == null:
			row.text_inline = inline
	var hug := hugs_right(row.event, settings)
	var header_width := minf(header_room, max_width)
	if inline:
		var shown := raw if not raw.is_empty() else type.placeholder
		return Vector2(minf(maxf(type.inline_style.get_inline_width(shown), type.inline_style.min_width), header_width), 0.0)
	if row.collapsed or type.body_style == null:
		# The collapsed preview: as wide as its text hugging the right, else the whole room.
		return Vector2(minf(type.inline_style.get_inline_width(raw), header_width) if hug else header_room, 0.0)
	var text := _get_layout_text(row, type, shape, raw, has_chips, chips)
	var room := _get_room(width, indent + body_offset)
	if hug:
		room = get_hug_room(room, header_room, type.body_style.get_min_rise_room())
	var field_width := type.body_style.get_body_width(text, minf(room, max_width))
	var field_height := type.body_style.get_body_height(text, field_width)
	if row.entry == null:
		row.line_one_row = type.body_style.get_body_rows(text, field_width) <= 1
	var rises := decide_rise(hug, minf(room, header_room), type.body_style.get_min_rise_room(), field_height,
			geometry.header_height)
	return Vector2(field_width, get_body_extent(field_height, geometry.rise if rises else 0.0))


# The span row's prediction in state key places: the row's own while learned in that state and
# line position, else geometry's (the state's or its stand-in), the line in the header if inline.
func _get_span_shape(row: DialogicTimelineRowModel.Row, geometry: StateShape, key: String, inline: bool) -> SpanShape:
	var shape := row.shape
	if shape and shape.epoch == _epoch and shape.span and shape.span_state_key == key and shape.span_inline == inline:
		return shape.span
	if geometry == null:
		return null
	var span := geometry.span_inline if inline else geometry.span_body
	if span == null:
		span = geometry.span_body if inline else geometry.span_inline
	return span


# Sizes row's memo span shape for its own fields: grown header fields from its text, which move
# the header's end and a header line after them, and a line that is a grown field. None depends on
# the width, so respan() only places. The header's box gives a field its minimum width rounded up;
# a hugging line takes the expanding room's end instead, its width as laid out.
static func _size_span(row: DialogicTimelineRowModel.Row) -> void:
	var memo := row.memo
	var span := memo.span_shape
	memo.span_line_width = memo.line_width
	if span == null or span.end_inset >= 0.0:
		return
	var shift := 0.0
	var line_shift := 0.0
	for field in span.grown:
		var delta := ceilf(field.get_width(row.event)) - field.width
		shift += delta
		if field.before_line:
			line_shift += delta
	memo.span_header_end = span.header_end + shift
	# The fields end where their longest line does; hugging a line, they follow it instead.
	if memo.span_fields_end >= 0.0 and not (memo.hug and span.line_left >= 0.0):
		memo.span_header_end = memo.span_fields_end
	memo.span_line_left = span.line_left + line_shift if span.line_left >= 0.0 else -1.0
	if memo.span_line_width < 0.0:
		memo.span_line_width = span.line_field.get_width(row.event) if span.line_field else span.line_width


# row's minimap span from the timeline's left: its memo's span shape placed in a row width wide.
static func _place_span(row: DialogicTimelineRowModel.Row, width: float) -> Vector2:
	var memo := row.memo
	var span := memo.span_shape
	var indent := get_indent_width(row.depth, row.is_group_starter())
	if span == null:
		return Vector2(indent, minf(width, memo.visible_width))
	if span.end_inset >= 0.0:
		return Vector2(indent + span.start, width - span.end_inset)
	# A hugging line ends at the header's end even past the view's edge; only its width is cut there.
	var line_end := width - span.line_inset
	if span.is_line:
		return Vector2(line_end - memo.span_line_width, line_end)
	var end := indent + maxf(memo.span_header_end, span.other_end)
	if memo.span_line_left >= 0.0:
		end = maxf(end, line_end if memo.hug else indent + memo.span_line_left + memo.span_line_width)
	return Vector2(indent + span.start, end)


# What row's body editor lays out: its placeholder while empty, else its buffer, chips as runs as
# wide as their labels. A built block's buffer wins; else the chips are laid out from the registry.
func _get_layout_text(row: DialogicTimelineRowModel.Row, type: TypeShape, shape: RowShape, raw: String,
		has_chips: bool, chips: DialogicChipContext) -> String:
	if raw.is_empty():
		return type.placeholder
	if shape and shape.raw_text == raw:
		return shape.layout_text
	if not has_chips:
		return raw
	if row.memo.raw_text != raw:
		row.memo.raw_text = raw
		row.memo.layout_text = DialogicChipEditing.collapse_for_layout(raw,
				DialogicChipContext.new(chips.timeline, chips.events, row.index), type.property,
				type.body_style.font, type.body_style.font_size)
	return row.memo.layout_text


# A part's room offset from the left of a row width wide (the timeline's, cut at the view's edge),
# as DialogicEventBlock._get_line_room() gives it: in whole pixels.
static func _get_room(width: float, offset: float) -> float:
	return maxf(floorf(width - offset), 0.0)


func _get_type_key(row: DialogicTimelineRowModel.Row) -> String:
	if row.is_end():
		return "end " + (row.opener.event.event_name if row.opener else "")
	return row.event.event_name


# The event whose type names row: its own, or an end marker's opener's.
static func _get_type_event(row: DialogicTimelineRowModel.Row) -> DialogicEvent:
	if row.is_end():
		return row.opener.event if row.opener else null
	return row.event


# row's type key, or while that type was never built, the nearest learned type its event extends
# (an Exclusive Choice reads Choice's), so its rows aren't estimated flat until one shows.
func _resolve_type_key(row: DialogicTimelineRowModel.Row) -> String:
	var type_key := _get_type_key(row)
	if _types.has(type_key):
		return type_key
	var named := _get_type_event(row)
	var script: Script = named.get_script() if named else null
	var prefix := "end " if row.is_end() else ""
	while script:
		script = script.get_base_script()
		var base_name: String = _names_by_script.get(script, "") if script else ""
		if not base_name.is_empty() and _types.has(prefix + base_name):
			return prefix + base_name
	return type_key


# The row state that changes its type's fixed parts: group bar and fold, collapse, the empty
# branch margin. An end marker has one: its controls change with the next row (a condition's end
# offers Else only when no Elif or Else follows), but along the row, never its height. Where the
# line shows is settled per prediction, so it picks between a state's two bases instead.
func _get_key(row: DialogicTimelineRowModel.Row) -> String:
	if row.is_end():
		return ""
	# Which conditional fields show: a speaker field, say, sets the header height.
	var shown_fields := DialogicTimelineRowModel.get_event_fields(row.event).get_shown_conditions(row.event)
	return "%d%d%d%d %d" % [int(row.is_group_starter()), int(row.is_group_folded()), int(row.collapsed),
			int(has_end_margin(row)), shown_fields]


# The repeated parts row's body shows, which its height grows with; see
# DialogicEvent._get_editor_layout_units(). None while collapsed or folded, which hide the body.
static func _get_units(row: DialogicTimelineRowModel.Row) -> int:
	if row.is_end() or row.collapsed or row.is_group_folded():
		return 0
	var units := row.event._get_editor_layout_units()
	if units < 0:
		push_error("[Dialogic] %s._get_editor_layout_units() returned %d; it counts parts, so 0 or more."
				% [row.event.event_name, units])
		return 0
	return units

#endregion
