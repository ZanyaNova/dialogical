@tool
class_name DialogicChipContext
extends RefCounted

## Where a chip sits, for providers whose labels, rows or validation depend on it.

## Timeline being edited; null when the host doesn't know it.
var timeline: DialogicTimeline = null
## Event the chip belongs to. The text editor parses it from the chip's line, so it is a fresh
## resource, not the timeline's; null when the line isn't an event.
var event: DialogicEvent = null
## Raw shortcode of the chip the popup was opened on; empty when inserting a new one.
var editing_shortcode := ""


func _init(chip_timeline: DialogicTimeline = null, chip_event: DialogicEvent = null, editing := "") -> void:
	timeline = chip_timeline
	event = chip_event
	editing_shortcode = editing
