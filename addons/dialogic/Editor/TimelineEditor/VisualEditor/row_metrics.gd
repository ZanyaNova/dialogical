@tool
class_name DialogicRowMetrics
extends RefCounted

## Row heights without built blocks, for the scroll extent, the minimap and Collapse. The layout
## decisions a block makes about its line (header or body, how wide, whether it rises) are the
## static helpers here, so a block's live layout and a prediction can't disagree. What fonts can't
## give (a type's header, panel and body chrome) is learned from built blocks, keyed by the row
## state that changes it; see learn(). Cleared when settings or the theme change.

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


## A text editor's font and the room it takes around its text, read from a built editor.
class TextStyle:
	extends RefCounted

	var font: Font
	var font_size := 0
	## Width the editor takes beyond its text's advance.
	var padding := 0.0
	## Width TextEdit takes from its own width before it wraps; body editors only.
	var wrap_inset := 0.0
	var line_spacing := 0.0
	## The stylebox's top and bottom margins.
	var style_height := 0.0
	var _paragraph: TextParagraph = null

	## The one-line header editor's style.
	static func of_line_edit(edit: LineEdit) -> TextStyle:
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
		var rows := 0
		if _paragraph == null:
			_paragraph = TextParagraph.new()
		var line_height := font.get_height(font_size)
		for line in text.split("\n"):
			_paragraph.clear()
			_paragraph.break_flags = BREAK_FLAGS
			_paragraph.width = maxf(width - wrap_inset, 1.0)
			_paragraph.add_string(line, font, font_size)
			var count := maxi(_paragraph.get_line_count(), 1)
			rows += count
			for i in _paragraph.get_line_count():
				line_height = maxf(line_height, _paragraph.get_line_size(i).y)
		return rows * maxf(line_height + line_spacing, 1.0) + style_height


## What a built block shows of its row's layout; see DialogicEventBlock.sample_metrics().
class Sample:
	extends RefCounted

	## The block's height.
	var height := 0.0
	## Row width less indent less the line's header room, unclipped; -1 without a header line.
	var header_offset := -1.0
	## Row width less indent less the body editor's room, unclipped; -1 while the line's body is hidden.
	var body_offset := -1.0
	## Width right of the header and the body, which the view's edge clips first in a row wider than
	## the view.
	var right_margin := 0.0
	## Height the body line adds to the row, its rise subtracted; 0 while it isn't in the body.
	var text_height := 0.0
	## Height a rising line takes back: the header and the separation under it.
	var rise := 0.0
	## The header's minimum height, which a line must reach to rise.
	var header_height := 0.0
	var inline_style: TextStyle = null
	var body_style: TextStyle = null
	## The property the line edits.
	var property := ""
	## The body editor's buffer: the line with its chips as placeholder runs as wide as their labels.
	var layout_text := ""


## What a built block showed of one row that its type doesn't share: its header fields' widths
## and its line's chip widths. Kept on the row after its block is freed.
class RowShape:
	extends RefCounted

	var header_offset := -1.0
	var body_offset := -1.0
	## The raw line layout_text was taken for: a later edit outdates it.
	var raw_text := ""
	var layout_text := ""


# A row's last prediction and the inputs it came from; see predict().
class Memo:
	extends RefCounted

	var inputs := []
	var height := 0.0
	## The raw line layout_text was built for.
	var raw_text := ""
	var layout_text := ""


# What one event type shows of its layout, from its blocks.
class TypeShape:
	extends RefCounted

	## Height less the body line, per state key; see _get_key().
	var base_heights: Dictionary[String, float] = {}
	## Offsets of the latest block, for rows of the type never built.
	var header_offset := -1.0
	var body_offset := -1.0
	var right_margin := 0.0
	var rise := 0.0
	var header_height := 0.0
	var inline_style: TextStyle = null
	var body_style: TextStyle = null
	var property := ""


var _types: Dictionary[String, TypeShape] = {}
# Per event script, its fields' visibility conditions, parsed: Array[Expression].
var _conditions: Dictionary[Script, Array] = {}
# Per row instance id: an id keeps a removed row's freed memo harmless, and the inputs check
# catches a reused id.
var _memos: Dictionary[int, Memo] = {}
# Bumped by everything learned, which outdates every memo.
var _generation := 0


#region SHARED LAYOUT DECISIONS
################################################################################

## Whether a line hugs the right edge of its row, per the setting for its event's kind.
static func hugs_right(event: DialogicEvent, settings: DialogicVisualEditorSettings) -> bool:
	return settings.choices_right_justified if event is DialogicChoiceEvent else settings.dialogue_right_justified


## Widest a line grows before it wraps.
static func get_line_max_width(settings: DialogicVisualEditorSettings) -> float:
	return settings.dialogue_max_width * DialogicUtil.get_editor_scale()


## Whether a line shows in the header: it may (no line breaks or chips) and is no wider than the
## room, less the hysteresis while it is in the body.
static func decide_inline(may_inline: bool, was_inline: bool, inline_width: float, room: float,
		max_width: float) -> bool:
	var limit := minf(room, max_width) - (0.0 if was_inline else INLINE_HYSTERESIS * DialogicUtil.get_editor_scale())
	return may_inline and inline_width <= limit


## Whether a hugging body line rises into the header row beside the speaker: it needs a few
## characters of room and to be at least as tall as the header.
static func decide_rise(hug: bool, room: float, min_room: float, text_height: float, header_height: float) -> bool:
	return hug and room >= min_room and text_height >= header_height


## Height a body line field_height tall adds to its row when it rises by rise: a one-line box
## rising past its own height would give the body a negative minimum, which clamps to 0.
static func get_body_extent(field_height: float, rise: float) -> float:
	return maxf(field_height - rise, 0.0)


## Indent of a row at depth, in pixels.
static func get_indent_width(depth: int) -> float:
	return DialogicEventBlock.indent_size * depth * DialogicUtil.get_editor_scale()

#endregion


#region LEARNING AND PREDICTION
################################################################################

## Drops everything learned, for when settings, the theme or the editor scale changed.
func clear() -> void:
	_types.clear()
	_memos.clear()
	_generation += 1


## Learns row's type layout from its built block's sample, and the row's own shape. next is the
## row after it, or null.
func learn(row: DialogicTimelineRowModel.Row, next: DialogicTimelineRowModel.Row, sample: Sample) -> void:
	_generation += 1
	var type_key := _get_type_key(row)
	var type: TypeShape = _types.get(type_key)
	if type == null:
		type = TypeShape.new()
		_types[type_key] = type
	type.base_heights[_get_key(row, next)] = sample.height - sample.text_height
	if sample.inline_style:
		type.inline_style = sample.inline_style
		type.property = sample.property
		type.header_offset = sample.header_offset
		type.right_margin = sample.right_margin
		type.rise = sample.rise
		type.header_height = sample.header_height
		if row.shape == null:
			row.shape = RowShape.new()
		row.shape.header_offset = sample.header_offset
		row.shape.raw_text = str(row.event.get(sample.property))
		row.shape.layout_text = row.shape.raw_text
		if sample.body_style:
			type.body_style = sample.body_style
			row.shape.layout_text = sample.layout_text
		if sample.body_offset >= 0.0:
			type.body_offset = sample.body_offset
			row.shape.body_offset = sample.body_offset


## Whether a built block of row's type has shown the state row is in.
func knows(row: DialogicTimelineRowModel.Row, next: DialogicTimelineRowModel.Row) -> bool:
	var type: TypeShape = _types.get(_get_type_key(row))
	return type != null and type.base_heights.has(_get_key(row, next))


## row's height in rows width wide, of which visible_width shows, shown or not. On a row without
## a block it also settles text_inline, as its block would. chips holds the timeline and events
## the row's chips resolve in, its event_index unused. Repeated with the same inputs, it returns
## the memoized height.
func predict(row: DialogicTimelineRowModel.Row, next: DialogicTimelineRowModel.Row, width: float,
		visible_width: float, settings: DialogicVisualEditorSettings, chips: DialogicChipContext) -> float:
	var type_key := _get_type_key(row)
	var type: TypeShape = _types.get(type_key)
	var key := _get_key(row, next)
	var raw: String = str(row.event.get(type.property)) if type and type.inline_style else ""
	var inputs := [_generation, type_key, key, raw, row.shape, row.depth, width, visible_width, row.text_inline,
			row.entry == null, hugs_right(row.event, settings), settings.dialogue_max_width, DialogicUtil.get_editor_scale()]
	var memo: Memo = _memos.get(row.get_instance_id())
	if memo and memo.inputs == inputs:
		return memo.height
	if memo == null:
		memo = Memo.new()
		_memos[row.get_instance_id()] = memo
	var text_height := 0.0
	if type and type.inline_style:
		text_height = _predict_line(row, type, raw, width, visible_width, settings, chips, memo)
	var base: float = type.base_heights.get(key, -1.0) if type else -1.0
	memo.height = base + text_height if base >= 0.0 else ESTIMATED_ROW_HEIGHT * DialogicUtil.get_editor_scale() + text_height
	# Settling text_inline changed an input; the memo keeps the settled one.
	inputs[8] = row.text_inline
	memo.inputs = inputs
	return memo.height


# Settles where row's line shows and returns the height it adds in the body.
func _predict_line(row: DialogicTimelineRowModel.Row, type: TypeShape, raw: String, width: float,
		visible_width: float, settings: DialogicVisualEditorSettings, chips: DialogicChipContext, memo: Memo) -> float:
	var shape := row.shape
	var header_offset := shape.header_offset if shape else type.header_offset
	var body_offset := shape.body_offset if shape and shape.body_offset >= 0.0 else type.body_offset
	var has_chips := DialogicChipRegistry.has_chips(raw)
	var text := raw
	if shape and shape.raw_text == raw:
		text = shape.layout_text
	elif has_chips and type.body_style:
		if memo.raw_text != raw or memo.layout_text.is_empty():
			memo.raw_text = raw
			memo.layout_text = DialogicChipEditing.collapse_for_layout(raw,
					DialogicChipContext.new(chips.timeline, chips.events, row.index), type.body_style.font, type.body_style.font_size)
		text = memo.layout_text
	var indent := get_indent_width(row.depth)
	var header_room := _get_room(width, visible_width, indent + header_offset, type.right_margin)
	var max_width := get_line_max_width(settings)
	var inline := row.text_inline
	if header_room > 0.0:
		var may_inline := not "\n" in raw and not has_chips
		inline = decide_inline(may_inline, inline and may_inline, type.inline_style.get_inline_width(raw), header_room, max_width)
		if row.entry == null:
			row.text_inline = inline
	if inline or row.collapsed or type.body_style == null:
		return 0.0
	var hug := hugs_right(row.event, settings)
	var room := _get_room(width, visible_width, indent + body_offset, type.right_margin)
	if hug:
		room = minf(room, header_room)
	var field_width := type.body_style.get_body_width(text, minf(room, max_width))
	var field_height := type.body_style.get_body_height(text, field_width)
	var rises := decide_rise(hug, room, type.body_style.get_min_rise_room(), field_height, type.header_height)
	return get_body_extent(field_height, type.rise if rises else 0.0)


# A line's room offset from a row's left, as DialogicEventBlock._get_line_room() gives it: cut at
# the view's edge, which lies right_margin further right than the room's end in a row as wide as
# the view.
static func _get_room(width: float, visible_width: float, offset: float, right_margin: float) -> float:
	return maxf(minf(width - offset, visible_width - offset + right_margin), 0.0)


func _get_type_key(row: DialogicTimelineRowModel.Row) -> String:
	if row.is_end():
		return "end " + (row.opener.event.event_name if row.opener else "")
	return row.event.event_name


# The row state that changes its type's fixed parts: group bar and fold, collapse, the empty
# branch margin, where the line shows; and an end marker's controls, which offer what the next
# row allows.
func _get_key(row: DialogicTimelineRowModel.Row, next: DialogicTimelineRowModel.Row) -> String:
	if row.is_end():
		return "next " + (next.event.event_name if next else "")
	var contained := not row.contained_events.is_empty()
	var end_margin := row.end != null and (contained == row.collapsed)
	return "%d%d%d%d%d %d" % [int(row.is_group_starter()), int(row.is_group_folded()), int(row.collapsed),
			int(end_margin), int(row.text_inline), _get_shown_fields(row.event)]


# Which of event's conditional fields show, as bits: a speaker field, say, sets the header height.
func _get_shown_fields(event: DialogicEvent) -> int:
	var script: Script = event.get_script()
	if not _conditions.has(script):
		var expressions: Array[Expression] = []
		for info: Dictionary in event.get_event_editor_info():
			if not info.get("condition", "").is_empty():
				var expression := Expression.new()
				expression.parse(info.condition)
				expressions.append(expression)
		_conditions[script] = expressions
	var bits := 0
	var expressions: Array = _conditions[script]
	for i in expressions.size():
		if (expressions[i] as Expression).execute([], event):
			bits |= 1 << i
	return bits

#endregion
