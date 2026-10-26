@tool
class_name DialogicTimelineFormatSaver
extends ResourceFormatSaver


func _get_recognized_extensions(_resource: Resource) -> PackedStringArray:
	return PackedStringArray(["dtl"])


## Return true if this resource should be loaded as a DialogicTimeline
func _recognize(resource: Resource) -> bool:
	# Cast instead of using "is" keyword in case is a subclass
	resource = resource as DialogicTimeline

	if resource:
		return true

	return false


## Save the resource
func _save(resource: Resource, path: String = '', _flags: int = 0) -> Error:
	if resource.get_meta("timeline_not_saved", false):
		if Engine.is_editor_hint():
			_prepare_events(resource as DialogicTimeline)
		var timeline_as_text: String = resource.as_text()

		var file := FileAccess.open(path, FileAccess.WRITE)
		if not file:
			print("[Dialogic] Error opening file:", FileAccess.get_open_error())
			return ERR_CANT_OPEN
		file.store_string(timeline_as_text)
		file.close()

	return OK


## Runs each event's _prepare_save(). A timeline saved from the text editor holds raw lines, kept
## as typed: its events are parsed into a copy, so their side effects (such as content files they
## create) happen, and what they would settle in the text is settled on the next visual save.
func _prepare_events(timeline: DialogicTimeline) -> void:
	var processed := timeline
	if not timeline.events_processed:
		processed = DialogicTimeline.new()
		processed.from_text(timeline.as_text())
		processed.process()
	for index in len(processed.events):
		var event: DialogicEvent = processed.events[index]
		if event._prepare_save(processed.events, index) and processed == timeline:
			event.update_text_version()
