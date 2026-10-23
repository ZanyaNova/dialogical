@tool
@abstract
class_name DialogicTimelineEntry
extends Container

## A row in the visual timeline editor: an event block or the end marker of a branch.
## Extends Container so both scene roots (MarginContainer, HBoxContainer) can carry it.

var resource: DialogicEvent
## The branch whose contents this entry sits in, or null at the top level.
## An end marker's parent_block is its own branch. Written only by indent_events().
var parent_block: DialogicEventBlock = null
var current_indent_level := 1
var selected := false


@abstract func visual_select() -> void

@abstract func visual_deselect() -> void

@abstract func set_indent(indent: int) -> void


func is_selected() -> bool:
	return selected
