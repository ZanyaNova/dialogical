@tool
@abstract
class_name DialogicEndBranchControl
extends HBoxContainer

## Controls on a branch's end marker, returned by DialogicEvent._get_end_branch_control().
## The marker sets parent_resource and visual_editor, then calls refresh().

## The event whose branch this ends.
var parent_resource: DialogicEvent = null
var visual_editor: DialogicVisualTimelineEditor = null


## Called once placed, and whenever the parent block changes.
@abstract func refresh() -> void
