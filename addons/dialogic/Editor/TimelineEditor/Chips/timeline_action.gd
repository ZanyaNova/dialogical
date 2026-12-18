@tool
class_name DialogicTimelineAction
extends RefCounted

## A toolbar button the timeline editor shows for a provider, from
## DialogicChipProvider.get_timeline_actions().

enum Placement {AFTER_PLAY, START}

## Leads the tooltip; shown as text only when there is no icon.
var label := ""
var tooltip := ""
## Optional; null shows the label only.
var icon: Texture2D = null
## Tints the icon (e.g. Godot's 3D red for an action that runs a 3D scene).
var icon_color := Color.WHITE
## Called with the open DialogicTimeline, after the editor saved it, and the selected event's
## index (timeline_editor.gd get_selected_event_index(), -1 for none). May await.
var run: Callable
## Where the button sits: START follows the timeline's name and Collapse/Expand all, AFTER_PLAY is
## right of the play button.
var placement := Placement.AFTER_PLAY
## Optional; called with the open DialogicTimeline as the pointer enters the button. A
## non-empty String it returns is added to the tooltip, such as how much work is waiting.
var status: Callable
## Optional; called with the open DialogicTimeline when it opens, when it is saved and after
## run. A non-empty String it returns replaces label on a button without an icon, such as a
## count of what is waiting.
var label_source: Callable
## When true, the editor reloads the timeline after run, since run rewrote its events.
var changes_timeline := false


func _init(action_label: String, action_run: Callable, action_tooltip := "", action_icon: Texture2D = null, action_icon_color := Color.WHITE) -> void:
	label = action_label
	run = action_run
	tooltip = action_tooltip
	icon = action_icon
	icon_color = action_icon_color
