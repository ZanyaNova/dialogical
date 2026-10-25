@tool
class_name DialogicTimelineRowModel
extends RefCounted

## The visual timeline's rows as data: their nesting, groups, and what collapses, folds and the
## filter hide. Owned by DialogicVisualTimelineEditor, which sets the order and applies the rows
## to the built entries. Never touches nodes, so it can be tested and run ahead of what is built.

## How the filter shows a row.
enum Filter {
	OFF, ## No filter runs: the row shows unless a collapse or fold hides it.
	MATCH, ## Matches the query: shows at full opacity, even inside a collapse or fold.
	CONTEXT, ## Shown dimmed around a match: its branch or group starter, or a shown branch's end.
	OUT, ## Hidden by the filter.
}

## One row: an event, or the end marker of a branch.
class Row:
	extends RefCounted

	var event: DialogicEvent
	## The built row. Every row is built for now.
	var entry: DialogicTimelineEntry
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
	## On a branch opener: the events directly inside it, nested end events included.
	var contained_events: Array[DialogicEvent] = []
	# What this row looked like when take_changed_rows() last returned; see _signature().
	var _taken_signature := []

	func _init(row_event: DialogicEvent, row_entry: DialogicTimelineEntry) -> void:
		event = row_event
		entry = row_entry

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
				collapsed, contained_events.duplicate(), next.event if next and is_end() else null]

	# Rows link to each other in cycles; a row leaving the model drops its links so it can free.
	func _clear_links() -> void:
		parent = null
		end = null
		opener = null
		group_starter = null
		group_members = []
		_taken_signature = []


## Every row in timeline order.
var rows: Array[Row] = []
var _rows_by_event: Dictionary[DialogicEvent, Row] = {}


func get_row(event: DialogicEvent) -> Row:
	return _rows_by_event.get(event)


## Replaces the timeline order and rebuilds. Rows not in order leave the model.
func set_order(order: Array[Row]) -> void:
	var old_rows := rows
	rows = order
	rebuild()
	for row in old_rows:
		if _rows_by_event.get(row.event) != row:
			row._clear_links()


## Drops every row.
func clear() -> void:
	for row in rows:
		row._clear_links()
	rows = []
	_rows_by_event.clear()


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


## The rows whose layout changed since the last call (all of them on the first), for applying to
## their entries.
func take_changed_rows() -> Array[Row]:
	var changed: Array[Row] = []
	for index in rows.size():
		var row := rows[index]
		var signature := row._signature(rows[index + 1] if index + 1 < rows.size() else null)
		if signature != row._taken_signature:
			row._taken_signature = signature
			changed.append(row)
	return changed
