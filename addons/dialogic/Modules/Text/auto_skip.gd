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

## The amount of seconds each event may take.
## This is not enforced, each event must implement this behaviour.
var time_per_event: float = 0.1


## Setting up Auto-Skip.
func _init() -> void:
	time_per_event = ProjectSettings.get_setting('dialogic/text/autoskip_time_per_event', time_per_event)

	if DialogicUtil.autoload().has_subsystem("History") and not DialogicUtil.autoload().History.visited_event.is_connected(_handle_seen_event):
		DialogicUtil.autoload().History.visited_event.connect(_handle_seen_event)
		DialogicUtil.autoload().History.unvisited_event.connect(_handle_unseen_event)


## Called when Auto-Skip is enabled or disabled.
## Emits [signal autoskip_changed] if the state changed.
func _set_enabled(is_enabled: bool) -> void:
	var previous_enabled := enabled
	enabled = is_enabled
	if not enabled:
		until_input_wait = false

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
