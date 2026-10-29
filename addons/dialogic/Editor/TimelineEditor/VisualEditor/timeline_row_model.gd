@tool
class_name DialogicTimelineRowModel
extends RefCounted

## The visual timeline's rows as data: their order, nesting, groups, and what collapses, folds and
## the filter hide. Owned by DialogicVisualTimelineEditor, which edits the order here and builds
## and places entries to follow it. Never touches nodes, so it can be tested and run ahead of what
## is built. Lays the rows out as %Timeline (DialogicTimelineRows) does: each row's top is
## get_offset().

## Emitted when a row's height, span or visibility may have changed; the offsets re-sum on the
## next read.
signal layout_changed

## How the filter shows a row.
enum Filter {
	OFF, ## No filter runs: the row shows unless a collapse or fold hides it.
	MATCH, ## Matches the query: shows at full opacity, even inside a collapse or fold.
	CONTEXT, ## Shown dimmed around a match: its branch or group starter, or a shown branch's end.
	OUT, ## Hidden by the filter.
}

## One row: an event, or the end marker of a branch.
## One flash, shared by the rows it lights so they fade together.
class Flash:
	## Time.get_ticks_msec() the fade counts from.
	var started_msec := Time.get_ticks_msec()
	## Engine.get_process_frames() it was asked for in.
	var frame := Engine.get_process_frames()


class Row:
	extends RefCounted

	var event: DialogicEvent
	## The block built for the row, or null until it is built. Set through set_entry().
	var entry: DialogicTimelineEntry = null
	## Position in timeline order.
	var index := -1
	## Indent level the row is laid out at.
	var depth := 0
	## The innermost branch around this row, or null at the top level. An end row's parent is its
	## own opener.
	var parent: Row = null
	## On a branch opener: its end row.
	var end: Row = null
	## On an end row: the branch it closes.
	var opener: Row = null
	## The first row of this row's group run (events with wants_to_group, e.g. Choices), or null.
	var group_starter: Row = null
	## On a group starter: every row in its run, in timeline order.
	var group_members: Array[Row] = []
	## Whether the row's content is collapsed: a branch's contents, or a content body.
	var collapsed := false
	## On a group starter: whether the run is folded into its group bar.
	var group_folded := false
	## Whether a collapsed branch or folded group around it hides this row.
	var hidden := false
	var filter := Filter.OFF
	## Whether the row is selected; its entry, when built, draws to match.
	var selected := false
	# has_issue()'s answer, and the model's issue_epoch it was judged in.
	var _issue := false
	var _issue_epoch := -1
	## Whether the properties panel is open (see DialogicEventBlock.properties_open). Held here so
	## a block freed out of view and built again opens it again.
	var properties_open := false
	## The row's last flash (see DialogicEventBlock.flash_rows()), or null. Held here so a block
	## built during the fade continues it.
	var flash: Flash = null
	## On a branch opener: the events directly inside it, nested end events included.
	var contained_events: Array[DialogicEvent] = []
	## Whether a line (a text event's) shows in the header rather than the body. Starts true, so a
	## row's first decision only asks whether the line fits; DialogicRowMetrics.decide_inline().
	var text_inline := true
	## Whether the line, in the body, wraps to one row: slimmed to its one-row preview it would
	## look the same, so the chevron leaves it alone. Settled like text_inline.
	var line_one_row := false
	## What the row's block last showed of its own layout, for predicting it once freed.
	var shape: DialogicRowMetrics.RowShape = null
	## The row's last height prediction and its inputs; see DialogicRowMetrics.predict().
	var memo: DialogicRowMetrics.Memo = null
	## Height predict_heights() gave the row, shown or not; -1 until predicted.
	var predicted_height := -1.0
	## The built block's height, or -1 without one.
	var measured_height := -1.0
	## The height a block with its properties panel open last measured, kept once that block is
	## freed: prediction can't know the panel. -1 when none; forgotten once anything it depends on
	## changes (see forget_kept_heights()).
	var kept_height := -1.0
	## The row's minimap span (see DialogicEventBlock.get_content_span()) from the timeline's left
	## edge, as predict_heights() gave it and as the built block last showed it; -1 until set.
	var predicted_span := -Vector2.ONE
	var measured_span := -Vector2.ONE
	# What this row looked like when take_changed_rows() last returned; see _signature().
	var _taken_signature := []

	func _init(row_event: DialogicEvent) -> void:
		event = row_event

	func is_group_starter() -> bool:
		return group_starter == self

	## A folded group starter stands in for its whole run.
	func is_group_folded() -> bool:
		return is_group_starter() and group_folded

	## On a group starter: the last row of its run, the final member's end row.
	func get_group_end() -> Row:
		var last := group_members[-1]
		return last.end if last.end else last

	func is_end() -> bool:
		return event is DialogicEndBranchEvent

	## Whether the chevron collapses contained events rather than a content body.
	func collapses_branch() -> bool:
		return end != null and not contained_events.is_empty()

	## Whether the event's body holds content for the chevron to slim; see EventFields.has_content.
	func has_content_body() -> bool:
		return not is_end() and DialogicTimelineRowModel.get_event_fields(event).has_content

	## Whether the chevron has anything to collapse: contained events, or a content body that shows
	## (a line in the header or one row long has nothing to slim). DialogicEventBlock.can_collapse()
	## reads this.
	func can_collapse() -> bool:
		return collapses_branch() or not is_end() and DialogicTimelineRowModel.get_event_fields(event) \
				.shows_content(event, text_inline or line_one_row, is_group_starter())

	## Whether one of the event's issue fields shows (DialogicTimelineRowModel.EventFields.has_issue()),
	## judged once per epoch, since the minimap asks for every row it draws.
	func has_issue(epoch: int) -> bool:
		if _issue_epoch != epoch:
			_issue_epoch = epoch
			_issue = not is_end() and DialogicTimelineRowModel.get_event_fields(event).has_issue(event)
		return _issue

	## Height the row takes in the timeline: its block's when built, else kept_height, else
	## predicted, else DialogicRowMetrics.ESTIMATED_ROW_HEIGHT; 0 hidden.
	func get_height() -> float:
		if not is_shown():
			return 0.0
		if entry and measured_height >= 0.0:
			return measured_height
		if entry == null and kept_height >= 0.0:
			return kept_height
		if predicted_height >= 0.0:
			return predicted_height
		return DialogicRowMetrics.ESTIMATED_ROW_HEIGHT * DialogicUtil.get_editor_scale()

	## The row's minimap span: its block's when built and measured, else predicted.
	func get_span() -> Vector2:
		return measured_span if entry and measured_span.y >= 0.0 else predicted_span

	## Whether the row shows: the filter decides while it runs, collapses and folds otherwise.
	func is_shown() -> bool:
		match filter:
			Filter.OFF:
				return not hidden
			Filter.OUT:
				return false
		return true

	# Everything that changes how the row's entry is laid out; a collapsed branch draws an icon per
	# contained event. An end row also shows the row after it (a condition's end offers Else only
	# when no Elif or Else follows).
	func _signature(next: Row) -> Array:
		return [depth, hidden, filter, parent, group_starter, group_members, group_folded,
				collapsed, contained_events.duplicate(),
				next.event if next and is_end() else null]

	# Rows link to each other in cycles; a row leaving the model drops its links so it can free.
	func _clear_links() -> void:
		parent = null
		end = null
		opener = null
		group_starter = null
		group_members = []
		_taken_signature = []
		selected = false


## An event script's editor fields as rows read them, parsed once per script: whether its body
## holds content and when that content shows, and the visibility conditions DialogicRowMetrics
## keys heights on. Blocks read the same answers, so a row and its block agree without one built.
class EventFields:
	extends RefCounted

	## A body field holding content.
	class ContentField:
		extends RefCounted
		## The line (inline_when_fits), which shows in the header instead while it fits there.
		var is_line := false
		var group_starter_only := false
		## Its visibility condition, or null for none.
		var condition: Expression = null

	## Whether the body holds content: a line (inline_when_fits) or a field whose display_info has
	## "content". The chevron shows and hides it; the other body fields are properties.
	var has_content := false
	## Every field's visibility condition, parsed, in editor order.
	var conditions: Array[Expression] = []
	var _content: Array[ContentField] = []
	# The conditions of the fields that show an issue (display_info "issue"), such as a missing value.
	var _issues: Array[Expression] = []

	func _init(event: DialogicEvent) -> void:
		for info: Dictionary in event.get_event_editor_info():
			var condition: Expression = null
			if not info.get("condition", "").is_empty():
				condition = Expression.new()
				condition.parse(info.condition)
				conditions.append(condition)
			var display_info: Dictionary = info.get("display_info", {})
			if condition and display_info.get("issue", false):
				_issues.append(condition)
			var is_line: bool = display_info.get("inline_when_fits", false)
			if info.get("location") != DialogicEvent.Location.BODY or not (is_line or display_info.get("content", false)):
				continue
			has_content = true
			var field := ContentField.new()
			field.is_line = is_line
			field.group_starter_only = display_info.get("group_starter_only", false)
			field.condition = condition
			_content.append(field)

	## Whether a content field of event shows: the line unless skip_line, a group-starter-only field
	## only on a starter, a conditioned one while its condition holds.
	func shows_content(event: DialogicEvent, skip_line: bool, group_starter: bool) -> bool:
		for field in _content:
			if field.is_line and skip_line or field.group_starter_only and not group_starter:
				continue
			if field.condition == null or field.condition.execute([], event):
				return true
		return false

	## Whether one of event's issue fields shows.
	func has_issue(event: DialogicEvent) -> bool:
		for condition in _issues:
			if condition.execute([], event):
				return true
		return false

	## Which of event's conditioned fields show, as bits in conditions order.
	func get_shown_conditions(event: DialogicEvent) -> int:
		var bits := 0
		for i in conditions.size():
			if conditions[i].execute([], event):
				bits |= 1 << i
		return bits


# Per event script, its fields. Editor info is fixed per script within a load, but a reloaded
# script or a chip provider registering later (choices add cue fields) can change it.
static var _fields_by_script: Dictionary[Script, EventFields] = {}


## Drops the parsed fields, so the next get_event_fields() reads each script's editor info again.
static func forget_event_fields() -> void:
	_fields_by_script.clear()


## event's fields as rows read them, parsed once per event script.
static func get_event_fields(event: DialogicEvent) -> EventFields:
	var script: Script = event.get_script()
	var fields: EventFields = _fields_by_script.get(script)
	if fields == null:
		fields = EventFields.new(event)
		_fields_by_script[script] = fields
	return fields


## Every row in timeline order.
var rows: Array[Row] = []
## Bumped by every edit (forget_issues()), so rows judge their issues again: one may hang on others,
## as a jump on its target's name.
var issue_epoch := 0
## A choice group's bar height, from DialogicRowMetrics at the last prediction; -1 until learned.
## The minimap draws a group starter's bar this tall across its width.
var group_bar_height := -1.0
## Space between shown rows: %Timeline's separation.
var separation := 0.0:
	set(value):
		if separation != value:
			separation = value
			mark_layout_changed()
var _rows_by_event: Dictionary[DialogicEvent, Row] = {}
# Rows to predict again; see take_rows_to_predict().
var _to_predict: Dictionary[Row, bool] = {}
# Prefix sums of the shown rows' heights and separations: _offsets[i] is row i's top. Re-summed on
# read after mark_layout_changed(); one row's height change shifts those below instead (see
# _shift_offsets()), as a scroll changes a few rows' heights over several layout passes a frame.
var _offsets := PackedFloat32Array([0.0])
var _content_height := 0.0
var _offsets_dirty := true
## Predictions of at most this many rows shift the offsets (see _shift_offsets()) rather than re-sum.
const SHIFTED_PREDICTIONS := 8


func get_row(event: DialogicEvent) -> Row:
	return _rows_by_event.get(event)


## Replaces every row with one per event, in order. A branch the events leave open gets an end
## row at the end.
func load_events(events: Array[DialogicEvent]) -> void:
	clear()
	var order: Array[Row] = []
	var open := 0
	for event in events:
		order.append(Row.new(event))
		if event.can_contain_events:
			open += 1
		elif event is DialogicEndBranchEvent:
			open = maxi(open - 1, 0)
	for i in open:
		order.append(Row.new(DialogicEndBranchEvent.new()))
	set_order(order)


## Inserts a row per event at index at, in order, and rebuilds; an end-branch event makes an end
## row. With close_branches, each branch opener also gets a new end row right after it. Returns
## the new rows in order.
func insert_events(at: int, events: Array[DialogicEvent], close_branches := false) -> Array[Row]:
	var added: Array[Row] = []
	for event in events:
		added.append(Row.new(event))
		if close_branches and event.can_contain_events:
			added.append(Row.new(DialogicEndBranchEvent.new()))
	var order := rows.duplicate()
	for i in added.size():
		order.insert(at + i, added[i])
	set_order(order)
	return added


## Inserts events at their final indexes, {index: event}, in one rebuild; returns their rows in
## index order.
func insert_events_at(indexed: Dictionary[int, DialogicEvent]) -> Array[Row]:
	var indexes := indexed.keys()
	indexes.sort()
	var order := rows.duplicate()
	var added: Array[Row] = []
	for index: int in indexes:
		added.append(Row.new(indexed[index]))
		order.insert(index, added[-1])
	set_order(order)
	return added


## Removes the rows and rebuilds.
func remove_rows(removed: Array[Row]) -> void:
	var removed_set := {}
	for row in removed:
		removed_set[row] = true
	var order: Array[Row] = []
	for row in rows:
		if not removed_set.has(row):
			order.append(row)
	set_order(order)


## Moves rows by index, moves mapping {from: to}: every moved row leaves first, then each goes in at
## its target in from order. A target past its row's old index counts the moved rows before it.
func move_rows(moves: Dictionary) -> Array[Row]:
	var from_indexes := moves.keys()
	from_indexes.sort()
	var order := rows.duplicate()
	var moved: Array[Row] = []
	var targets: Array[int] = []
	for from: int in from_indexes:
		moved.append(order.pop_at(from - moved.size()))
		var target: int = moves[from]
		if from < target:
			var count := moved.size()
			target -= from_indexes.filter(func(x: int) -> bool: return x <= target - count - 1).size()
		targets.append(target)
	for i in moved.size():
		order.insert(targets[i], moved[i])
	set_order(order)
	return moved


## Replaces the timeline order and rebuilds. Rows not in order leave the model.
func set_order(order: Array[Row]) -> void:
	var old_rows := rows
	rows = order
	rebuild()
	for row in old_rows:
		if _rows_by_event.get(row.event) != row:
			row._clear_links()
			_to_predict.erase(row)


## Drops every row.
func clear() -> void:
	for row in rows:
		row._clear_links()
	rows = []
	_rows_by_event.clear()
	_to_predict.clear()
	mark_layout_changed()


## Attaches entry to row, or with null drops its entry. Either way the row has no measured layout
## until the new block is laid out, and a new block starts unstyled (see take_changed_rows()); a
## dropped one leaves the row to be predicted again. A dropped block with its properties open
## leaves its height as kept_height.
func set_entry(row: Row, entry: DialogicTimelineEntry) -> void:
	var old_height := row.get_height()
	row.kept_height = row.measured_height if entry == null and row.entry and row.properties_open else -1.0
	row.entry = entry
	row.measured_height = -1.0
	row.measured_span = -Vector2.ONE
	if entry:
		row._taken_signature = []
	elif _rows_by_event.get(row.event) == row:
		_to_predict[row] = true
	_shift_offsets(row, old_height)
	layout_changed.emit()


## Sets row's measured_height, its block's laid out height.
func set_measured_height(row: Row, height: float) -> void:
	var old_height := row.get_height()
	row.measured_height = height
	_shift_offsets(row, old_height)
	layout_changed.emit()


## Reports a change that moves no row, only what the minimap draws: a row's span.
func mark_spans_changed() -> void:
	layout_changed.emit()


## Marks row to be predicted again: something its prediction reads changed that no signature tracks,
## such as its chips' context.
func mark_for_prediction(row: Row) -> void:
	_to_predict[row] = true
	_forget_kept_height(row)


# row's height falls back from kept_height to its prediction, so the offsets below it move. Rare
# (only rows put aside with properties open keep a height), so a full re-sum is fine.
func _forget_kept_height(row: Row) -> void:
	if row.kept_height < 0.0:
		return
	row.kept_height = -1.0
	mark_layout_changed()


## Drops every row's kept_height: the width, a setting or the theme changed.
func forget_kept_heights() -> void:
	var forgot := false
	for row in rows:
		if row.kept_height >= 0.0:
			row.kept_height = -1.0
			forgot = true
	if forgot:
		mark_layout_changed()


## The rows to predict again since the last call: those marked, those whose block was dropped, and
## rows without a block whose layout changed (see take_changed_rows()).
func take_rows_to_predict() -> Array[Row]:
	var taken: Array[Row] = []
	taken.assign(_to_predict.keys())
	_to_predict.clear()
	return taken


## Recomputes index, depth, parent, end and opener, groups, contained events and hidden from the
## order and the collapsed and folded flags.
func rebuild() -> void:
	_rows_by_event.clear()
	# Branches still open at the current row, innermost last.
	var open: Array[Row] = []
	var indent := 0
	var previous: Row = null
	for index in rows.size():
		var row := rows[index]
		row.index = index
		_rows_by_event[row.event] = row
		row.parent = open[-1] if open else null
		row.opener = null
		if row.event.can_contain_events:
			row.end = null
			row.contained_events = []
		_assign_group(row, previous)

		# A grouping event sits one level in, under its group bar; the level after a row applies
		# from the next row on.
		var delayed_indent := 0
		if row.event.wants_to_group:
			indent += 1
		if row.is_end():
			delayed_indent -= 1
			var opener: Row = open.pop_back()
			if opener == null:
				push_error("[Dialogic] An end branch event at row %d closes no branch." % index)
			else:
				row.opener = opener
				opener.end = row
				if opener.event.wants_to_group:
					delayed_indent -= 1
		if open:
			open[-1].contained_events.append(row.event)
		if row.event.can_contain_events:
			delayed_indent = 1
			open.append(row)
		row.depth = maxi(indent, 0)
		indent += delayed_indent
		previous = row
	_assign_hidden()
	mark_layout_changed()


# Links a row to its group run. A run continues while the next event of the same kind starts
# right after the previous member's end. Runs nest (a choice inside a choice), so the run is
# found through that end's opener.
func _assign_group(row: Row, previous: Row) -> void:
	var was_starter := row.is_group_starter()
	row.group_starter = null
	row.group_members = []
	if row.event.wants_to_group:
		var starter: Row = previous.opener.group_starter if previous and previous.opener else null
		if starter == null or starter.event.event_name != row.event.event_name:
			starter = row
		row.group_starter = starter
		starter.group_members.append(row)
	# A fold belongs to the run it was set on; a row that stops starting one drops it.
	if not (row.is_group_starter() and was_starter):
		row.group_folded = false


# Rows are hidden up to hidden_until: a collapsed branch keeps its end row shown, a folded group
# hides through its end. Everything inside stays hidden, nested branches and groups included.
func _assign_hidden() -> void:
	var hidden_until: Row = null
	var hide_last := false
	for row in rows:
		if hidden_until:
			row.hidden = row != hidden_until or hide_last
			if row == hidden_until:
				hidden_until = null
			continue
		row.hidden = false
		if row.is_group_folded():
			hidden_until = row.get_group_end()
			hide_last = true
		elif row.end and row.collapsed:
			hidden_until = row.end
			hide_last = false


## Sets each row's filter: matches is func(event: DialogicEvent) -> bool, or an empty Callable to
## show the whole timeline. Branches and group starters around a match show as context.
func apply_filter(matches: Callable) -> void:
	if not matches.is_valid():
		for row in rows:
			row.filter = Filter.OFF
		mark_layout_changed()
		return
	for row in rows:
		row.filter = Filter.OUT
	for row in rows:
		if row.is_end() or not matches.call(row.event):
			continue
		row.filter = Filter.MATCH
		var context := row
		while context:
			if context.filter == Filter.OUT:
				context.filter = Filter.CONTEXT
			# A later group member is drawn under its starter's pill.
			if context.group_starter and context.group_starter.filter == Filter.OUT:
				context.group_starter.filter = Filter.CONTEXT
			context = context.parent
	for row in rows:
		if row.is_end() and row.opener and row.opener.filter != Filter.OUT:
			row.filter = Filter.CONTEXT
	mark_layout_changed()


## Predicts the height and span of every row, or of only those given, in a timeline width wide;
## see DialogicRowMetrics.predict().
func predict_heights(metrics: DialogicRowMetrics, width: float, visible_width: float,
		settings: DialogicVisualEditorSettings, timeline: DialogicTimeline, only: Array[Row] = []) -> void:
	group_bar_height = metrics.group_bar_height
	var events: Array[DialogicEvent] = []
	for row in rows:
		events.append(row.event)
	var chips := DialogicChipContext.new(timeline, events)
	# Shifting costs a pass over the rows below each one; past a few rows one re-sum is cheaper.
	var shift := only.size() > 0 and only.size() <= SHIFTED_PREDICTIONS
	var changed := false
	for row in only if only else rows:
		var height := metrics.predict(row, width, visible_width, settings, chips)
		changed = changed or height != row.predicted_height or row.memo.span != row.predicted_span
		var old_height := row.get_height()
		row.predicted_height = height
		row.predicted_span = row.memo.span
		if shift:
			_shift_offsets(row, old_height)
	if changed and shift:
		layout_changed.emit()
	elif changed:
		mark_layout_changed()


## Places every predicted row's span again in a timeline width wide, its height kept: the width
## moved alone, past where it reaches any line; see DialogicRowMetrics.respan().
func respan(metrics: DialogicRowMetrics, width: float) -> void:
	for row in rows:
		if row.memo and row.memo.width != width:
			metrics.respan(row, width)
			row.predicted_span = row.memo.span
	mark_spans_changed()


## Marks the offsets for a re-sum: a row's height or visibility changed, or the separation.
func mark_layout_changed() -> void:
	_offsets_dirty = true
	layout_changed.emit()


## The y of row's top in the timeline. A hidden row gets the top of the next shown one.
func get_offset(row: Row) -> float:
	_update_offsets()
	return _offsets[row.index]


## Height of every shown row and the separations between them: %Timeline's minimum height.
func get_content_height() -> float:
	_update_offsets()
	return _content_height


## The row at y in the timeline: the last shown row whose top is at or above it, or the first row
## for y above the first. Null without rows.
func get_row_at_y(y: float) -> Row:
	if rows.is_empty():
		return null
	_update_offsets()
	# Hidden rows share the next shown row's top, and the bisect lands past them.
	return rows[clampi(_offsets.bsearch(y, false) - 1, 0, rows.size() - 1)]


# Moves the offsets below row by its height's change from old_height. Offsets already due a re-sum,
# or a row no longer in rows, are left to the re-sum.
func _shift_offsets(row: Row, old_height: float) -> void:
	if _offsets_dirty or _offsets.size() != rows.size() + 1:
		return
	if row.index >= rows.size() or rows[row.index] != row:
		_offsets_dirty = true
		return
	var delta := row.get_height() - old_height
	if delta == 0.0:
		return
	for i in range(row.index + 1, _offsets.size()):
		_offsets[i] += delta
	_content_height += delta


func _update_offsets() -> void:
	if not _offsets_dirty and _offsets.size() == rows.size() + 1:
		return
	_offsets_dirty = false
	_offsets.resize(rows.size() + 1)
	var y := 0.0
	var shown := 0
	for i in rows.size():
		_offsets[i] = y
		if rows[i].is_shown():
			y += rows[i].get_height() + separation
			shown += 1
	_offsets[rows.size()] = y
	_content_height = y - separation if shown > 0 else 0.0


## The selected rows, in timeline order.
func get_selected() -> Array[Row]:
	var selection: Array[Row] = []
	for row in rows:
		if row.selected:
			selection.append(row)
	return selection


## Selects selection, alone or, with additive, on top of the current selection.
func select(selection: Array[Row], additive := false) -> void:
	if not additive:
		deselect_all()
	for row in selection:
		row.selected = true


func forget_issues() -> void:
	issue_epoch += 1


func deselect_all() -> void:
	for row in rows:
		row.selected = false


## The built rows whose layout changed since the last call (all of them on the first), for
## applying to their entries. A row without an entry whose layout changed is left for
## take_rows_to_predict() instead.
func take_changed_rows() -> Array[Row]:
	var changed: Array[Row] = []
	for index in rows.size():
		var row := rows[index]
		var signature := row._signature(rows[index + 1] if index + 1 < rows.size() else null)
		if signature == row._taken_signature:
			continue
		row._taken_signature = signature
		if row.entry:
			changed.append(row)
		else:
			_to_predict[row] = true
			_forget_kept_height(row)
	return changed


## Marks row's layout as applied to its new entry, as take_changed_rows() does for the rows it
## returns.
func mark_applied(row: Row) -> void:
	row._taken_signature = row._signature(rows[row.index + 1] if row.index + 1 < rows.size() else null)
