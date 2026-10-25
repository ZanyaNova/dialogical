@tool
class_name DialogicTimelineAction
extends RefCounted

## A toolbar button the timeline editor shows for a provider, from
## DialogicChipProvider.get_timeline_actions().

var label := ""
var tooltip := ""
## Optional; null shows the label only.
var icon: Texture2D = null
## Called with the open DialogicTimeline, after the editor saved it, and the selected event's
## index (timeline_editor.gd get_selected_event_index(), -1 for none). May await.
var run: Callable


func _init(action_label: String, action_run: Callable, action_tooltip := "", action_icon: Texture2D = null) -> void:
	label = action_label
	run = action_run
	tooltip = action_tooltip
	icon = action_icon
