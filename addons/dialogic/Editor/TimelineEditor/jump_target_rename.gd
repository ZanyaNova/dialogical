@tool
## Keeps jumps pointing at a target (a label, a named choice group) when it is renamed: the open
## timeline's jumps through its rows, every other timeline's on disk. Names are unique per timeline,
## so a rename that would collide takes a number instead.
class_name DialogicJumpTargetRename
extends RefCounted

# A line jumping into another timeline: `jump <timeline>/<label>`, indent kept.
const _CROSS_JUMP_PATTERN := r"(?m)^(?<indent>[ \t]*)jump +%s/%s[ \t]*$"


## name, or name with the lowest number from 2 up that no other target in taken uses.
static func get_unique_name(name: String, taken: Dictionary) -> String:
	if name.is_empty() or not taken.has(name):
		return name
	var number := 2
	while taken.has("%s %d" % [name, number]):
		number += 1
	return "%s %d" % [name, number]


## Rewrites the jumps other timelines make into timeline_identifier's from_name to to_name, on disk.
## current_path, the open timeline, is left to its rows. Returns how many timelines changed.
static func rewrite_other_timelines(timeline_identifier: String, from_name: String, to_name: String,
		current_path: String) -> int:
	if timeline_identifier.is_empty() or from_name.is_empty() or to_name.is_empty():
		return 0
	var pattern := RegEx.create_from_string(_CROSS_JUMP_PATTERN % [_escape(timeline_identifier), _escape(from_name)])
	var changed := 0
	var directory := DialogicResourceUtil.get_timeline_directory()
	for identifier: String in directory:
		var path: String = directory[identifier]
		if path == current_path:
			continue
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			push_error("[Dialogic] Can't read '%s' to update its jumps to '%s'." % [path, from_name])
			continue
		var text := file.get_as_text()
		file.close()
		var updated := pattern.sub(text, "${indent}" + "jump %s/%s" % [timeline_identifier, to_name], true)
		if updated == text:
			continue
		file = FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			push_error("[Dialogic] Can't write '%s' to update its jumps to '%s'." % [path, from_name])
			continue
		file.store_string(updated)
		file.close()
		# A timeline loaded earlier keeps its old events until reloaded, and would save them back.
		if ResourceLoader.has_cached(path):
			ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
		changed += 1
	return changed


static func _escape(text: String) -> String:
	var escaped := ""
	for c in text:
		escaped += "\\" + c if c in "\\^$.|?*+()[]{}" else c
	return escaped
