@tool
## Which jumps reach which targets, for the visual editor's go-to buttons and the target's list of
## jumps: the open timeline's from its rows, other timelines' from their files when it opens. Also
## remembers, per target, the jump the writer last arrived from, so the target's button returns there.
class_name DialogicJumpLinks
extends RefCounted

## One jump into a target: in timeline path, the ordinal-th jump there aiming at target_name in
## target_identifier's timeline. Ordinals survive the timeline being reloaded; rows don't.
class Source:
	extends RefCounted

	var path := ""
	var ordinal := 0
	var target_identifier := ""
	var target_name := ""
	## What the list shows for it.
	var label := ""

	func is_same(other: Source) -> bool:
		return other != null and other.path == path and other.ordinal == ordinal \
				and other.target_identifier == target_identifier and other.target_name == target_name


# A line jumping into another timeline, `jump <timeline>/<label>`.
const _CROSS_JUMP_PATTERN := r"(?m)^[ \t]*jump +%s/(?<label>[^\n]*?)[ \t]*$"

## The open timeline's identifier and file.
var identifier := ""
var path := ""

# Target name to its row, the first of that name.
var _targets := {}
# Row to its target name, for rows that are targets.
var _names_by_row := {}
# Target name to the jump rows in this timeline aiming at it, in order.
var _local := {}
# Target name to Sources in other timelines aiming at it.
var _external := {}
# "<path>|<target name>" to the Source the writer last arrived from.
var _arrived := {}


## Indexes the open timeline's targets and the jumps among its rows. events are the rows' events.
func index_rows(rows: Array[DialogicTimelineRowModel.Row], events: Array) -> void:
	_targets.clear()
	_names_by_row.clear()
	_local.clear()
	for row in rows:
		var name := row.event._get_jump_target_name(events, row.index)
		if not name.is_empty():
			_names_by_row[row] = name
			if not _targets.has(name):
				_targets[name] = row
		var jump := row.event as DialogicJumpEvent
		if jump and aims_here(jump):
			if not _local.has(jump.label_name):
				_local[jump.label_name] = []
			_local[jump.label_name].append(row)


## Indexes the jumps other timelines make into this one, from their files.
func index_other_timelines() -> void:
	_external.clear()
	if identifier.is_empty():
		return
	var pattern := RegEx.create_from_string(_CROSS_JUMP_PATTERN % DialogicJumpTargetRename._escape(identifier))
	var directory := DialogicResourceUtil.get_timeline_directory()
	for other_identifier: String in directory:
		var other_path: String = directory[other_identifier]
		if other_path == path:
			continue
		var file := FileAccess.open(other_path, FileAccess.READ)
		if file == null:
			continue
		var counts := {}
		for found in pattern.search_all(file.get_as_text()):
			var name := found.get_string("label")
			if name.is_empty():
				continue
			var source := Source.new()
			source.path = other_path
			source.ordinal = counts.get(name, 0)
			source.target_identifier = identifier
			source.target_name = name
			source.label = "%s · jump %d" % [other_identifier, source.ordinal + 1]
			counts[name] = source.ordinal + 1
			if not _external.has(name):
				_external[name] = []
			_external[name].append(source)


## Whether jump aims at a target in this timeline.
func aims_here(jump: DialogicJumpEvent) -> bool:
	return not jump.label_name.is_empty() and jump.timeline_identifier in ["", identifier]


## The target name row is, or "" when it is none.
func get_target_name(row: DialogicTimelineRowModel.Row) -> String:
	return _names_by_row.get(row, "")


## Whether any jump aims at name, here or from another timeline.
func has_sources(name: String) -> bool:
	return not name.is_empty() and (_local.has(name) or _external.has(name))


## The first row named name, or null.
func get_target_row(name: String) -> DialogicTimelineRowModel.Row:
	return _targets.get(name)


## The jump rows in this timeline aiming at name.
func get_local_jumps(name: String) -> Array:
	return _local.get(name, [])


## Every jump aiming at name: this timeline's, labelled by describe, then other timelines'.
func get_sources(name: String, describe: Callable) -> Array[Source]:
	var sources: Array[Source] = []
	var ordinal := 0
	for jump_row: DialogicTimelineRowModel.Row in get_local_jumps(name):
		sources.append(make_local_source(name, ordinal, describe.call(jump_row)))
		ordinal += 1
	for source: Source in _external.get(name, []):
		sources.append(source)
	return sources


func make_local_source(name: String, ordinal: int, label: String) -> Source:
	var source := Source.new()
	source.path = path
	source.ordinal = ordinal
	source.target_identifier = identifier
	source.target_name = name
	source.label = label
	return source


## The ordinal of jump_row among this timeline's jumps aiming where it aims, target_identifier being
## the timeline it lands in; -1 for a row that isn't such a jump.
func get_ordinal(jump_row: DialogicTimelineRowModel.Row, rows: Array[DialogicTimelineRowModel.Row],
		target_identifier: String) -> int:
	var jump := jump_row.event as DialogicJumpEvent
	if jump == null:
		return -1
	var ordinal := 0
	for row in rows:
		if row == jump_row:
			return ordinal
		var other := row.event as DialogicJumpEvent
		if other and other.label_name == jump.label_name and resolve_identifier(other) == target_identifier:
			ordinal += 1
	return -1


## The timeline jump lands in: its own identifier, or this timeline's when it names none.
func resolve_identifier(jump: DialogicJumpEvent) -> String:
	return jump.timeline_identifier if not jump.timeline_identifier.is_empty() else identifier


## The ordinal-th jump among rows aiming at target_name in target_identifier's timeline, or null.
func find_source_row(rows: Array[DialogicTimelineRowModel.Row], source: Source) -> DialogicTimelineRowModel.Row:
	var ordinal := 0
	for row in rows:
		var jump := row.event as DialogicJumpEvent
		if jump and jump.label_name == source.target_name and resolve_identifier(jump) == source.target_identifier:
			if ordinal == source.ordinal:
				return row
			ordinal += 1
	return null


## Remembers that the writer jumped from source to target_name in target_path.
func remember_arrival(target_path: String, target_name: String, source: Source) -> void:
	_arrived["%s|%s" % [target_path, target_name]] = source


## The Source the writer last arrived from at name in this timeline, or null.
func get_arrival(name: String) -> Source:
	return _arrived.get("%s|%s" % [path, name])
