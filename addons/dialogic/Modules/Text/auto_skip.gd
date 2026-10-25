class_name DialogicAutoSkip
extends RefCounted
## This class holds the settings for the Auto-Skip feature.
## Changing the variables will alter the behaviour of Auto-Skip.
##
## Auto-Skip must be implemented per event.

## Emitted whenever the Auto-Skip state changes, from `true` to `false` or
## vice-versa.
signal toggled(is_enabled: bool)

## Whether Auto-Skip is enabled or not.
## If Auto-Skip is referred to be [i]disabled[/i], it refers to setting this
## this variable to `false`.
## This variable will automatically emit [signal autoskip_changed] when changed.
var enabled := false : set = _set_enabled

## If `true`, Auto-Skip will be disabled when the user presses a recognised
## input action.
var disable_on_user_input := true

## If `true`, Auto-Skip will be disabled when the timeline advances to a
## unread Text event or an event requesting user input.
var disable_on_unread_text := false

## If `true`, Auto-Skip will be enabled when the timeline advances to a
## previously visited Text event.
## Useful if the player always wants to skip already-visited Text events.
var enable_on_visited := false

## If `true`, Auto-Skip will skip Voice events instead of playing them.
var skip_voice := true

## If `true`, Auto-Skip disables itself at the next event that waits for player
## input (a choice, or a Text line that does not auto-advance), which then plays as
## watched: "skip until input". Resets whenever Auto-Skip disables.
## Set it through [method enable_until_input_wait].
var until_input_wait := false

## The event of [member until_event_timeline] a skip started by [method enable_until_event]
## runs up to; -1 for none. Choices whose branch holds it are taken on the way
## ([method is_on_path]). Resets whenever Auto-Skip disables, and when the timeline ends.
var until_event_index := -1
## The timeline [member until_event_index] belongs to. Other timelines (a Jump's sub-timeline)
## keep skipping, and their questions wait for the player.
var until_event_timeline: DialogicTimeline = null

# The target enable_until_event() holds until its timeline starts.
var _pending_event_timeline: DialogicTimeline = null
var _pending_event_index := -1

## The amount of seconds each event may take.
## This is not enforced, each event must implement this behaviour.
var time_per_event: float = 0.1


## Setting up Auto-Skip.
func _init() -> void:
	time_per_event = ProjectSettings.get_setting('dialogic/text/autoskip_time_per_event', time_per_event)

	var dialogic := DialogicUtil.autoload()
	# None in the editor, where only the settings are read.
	if dialogic == null:
		return
	if not dialogic.timeline_started.is_connected(_on_timeline_started):
		dialogic.timeline_started.connect(_on_timeline_started)
	if not dialogic.timeline_ended.is_connected(_on_timeline_ended):
		dialogic.timeline_ended.connect(_on_timeline_ended)

	if dialogic.has_subsystem("History") and not dialogic.History.visited_event.is_connected(_handle_seen_event):
		dialogic.History.visited_event.connect(_handle_seen_event)
		dialogic.History.unvisited_event.connect(_handle_unseen_event)


## Called when Auto-Skip is enabled or disabled.
## Emits [signal autoskip_changed] if the state changed.
func _set_enabled(is_enabled: bool) -> void:
	var previous_enabled := enabled
	enabled = is_enabled
	if not enabled:
		until_input_wait = false
		until_event_index = -1
		until_event_timeline = null

	if enabled != previous_enabled:
		toggled.emit(enabled)


## Skips auto-advancing content up to the next event that waits for player input.
func enable_until_input_wait() -> void:
	until_input_wait = true
	enabled = true


## Called by events that wait for player input, before they start: ends a skip
## started by [method enable_until_input_wait].
func reach_input_wait() -> void:
	if enabled and until_input_wait:
		enabled = false


## Skips everything before event_index of timeline, choosing the choices on the way to it,
## so that event plays as watched with the state the path leaves ("play from here" in a real
## scene). Call it before starting timeline: the skip arms when timeline starts, so the
## events it runs at once are skipped too. A choice row stands for its question.
func enable_until_event(timeline: DialogicTimeline, event_index: int) -> void:
	_pending_event_timeline = timeline
	_pending_event_index = event_index


## Ends a targeted skip, until input or until an event, armed or still pending; a plain
## Auto-Skip the player turned on stays.
func end_targeted_skip() -> void:
	_pending_event_timeline = null
	_pending_event_index = -1
	_warn_unreached()
	if enabled and (until_input_wait or until_event_index >= 0):
		enabled = false


## Called by [method DialogicGameHandler.handle_event] before an event of timeline runs: ends
## a skip started by [method enable_until_event] at its event, or past it, warning, when a
## branch the path did not choose (a failed condition, an else) or a jump went over it.
func reach_event(timeline: DialogicTimeline, event_index: int) -> void:
	if not enabled or until_event_index < 0 or timeline != until_event_timeline:
		return
	if event_index > until_event_index:
		push_warning("[Dialogic] Auto-skip passed its target %s without reaching it, at %s; playing on from there." % [
				_describe_event(timeline, until_event_index), _describe_event(timeline, event_index)])
	if event_index >= until_event_index:
		enabled = false


## Whether a skip started by [method enable_until_event] takes the choice of timeline at
## choice_index, whose branch ends at end_branch_index: its event lies inside.
func is_on_path(timeline: DialogicTimeline, choice_index: int, end_branch_index: int) -> bool:
	return (enabled and timeline == until_event_timeline
			and choice_index < until_event_index and until_event_index < end_branch_index)


## The target event, for warnings: its index, timeline and text.
func describe_target() -> String:
	return _describe_event(until_event_timeline, until_event_index)


func _on_timeline_started() -> void:
	if _pending_event_timeline == null:
		return
	var dialogic := DialogicUtil.autoload()
	var timeline := _pending_event_timeline
	var event_index := _pending_event_index
	_pending_event_timeline = null
	_pending_event_index = -1
	if dialogic.current_timeline != timeline:
		push_warning("[Dialogic] Auto-skip until an event of %s: %s started instead; not skipping." % [
				timeline.resource_path.get_file(), dialogic.current_timeline.resource_path.get_file()])
		return
	# A choice row stands for its question: the skip ends as its choices appear.
	while (event_index > 0 and timeline.events[event_index] is DialogicChoiceEvent
			and not dialogic.Choices.is_question(event_index)):
		event_index = (timeline.events[event_index - 1] as DialogicEndBranchEvent).get_opening_index()
	until_event_timeline = timeline
	until_event_index = event_index
	enabled = true


# An earlier timeline whose end lands after the target's timeline started leaves it skipping.
func _on_timeline_ended() -> void:
	if until_event_index >= 0 and DialogicUtil.autoload().current_timeline != until_event_timeline:
		_warn_unreached()
		enabled = false


func _warn_unreached() -> void:
	if until_event_index >= 0:
		push_warning("[Dialogic] Auto-skip ended before reaching its target %s." % describe_target())


static func _describe_event(timeline: DialogicTimeline, event_index: int) -> String:
	return "event %d of %s ('%s')" % [event_index, timeline.resource_path.get_file(),
			timeline.events[event_index].to_text().strip_edges().left(60)]


func _handle_seen_event() -> void:
	# If Auto-Skip is disabled but reacts to seen events, we
	# enable Auto-Skip.
	if not enabled and enable_on_visited:
		enabled = true


func _handle_unseen_event() -> void:
	if not enabled:
		return

	if disable_on_unread_text:
		enabled = false
