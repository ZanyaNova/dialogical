@tool
class_name DialogicChipContext
extends RefCounted

## Where a chip sits in its timeline, so providers can resolve what holds at that point (the
## speaker, the cast so far) and validate against it.

## Timeline resource being edited; null when the host has none.
var timeline: DialogicTimeline = null
## The timeline's events in order as currently edited, end-branch events included. The text
## editor parses them from its text, so they are fresh resources, not the timeline's own.
var events: Array[DialogicEvent] = []
## Index in events of the event holding the chip; -1 when its line is no event.
var event_index := -1
## The event property of the chip field the chip is in (e.g. "text", "hover_cue", a question's "cue");
## empty in the text editor, whose lines hold whole events.
var property := ""
## Raw shortcode of the chip the popup was opened on; empty when inserting a new one.
var editing_shortcode := ""
## The query's leading word the popup scoped its search to, lower case (a command such as
## "em", or a group name's start); empty for an unscoped search. Lets a provider keep
## deliberate rows, such as create rows, to scoped queries.
var scope := ""
## What the writer picked so far, through rows with DialogicChipSearchRow.continues: a whole, valid
## shortcode. search() then returns only the next choice's rows, each with its full shortcode.
## Empty on the first choice.
var partial_shortcode := ""


func _init(chip_timeline: DialogicTimeline = null, chip_events: Array[DialogicEvent] = [], index := -1) -> void:
	timeline = chip_timeline
	events = chip_events
	event_index = index


## The event holding the chip; null when there is none.
func get_event() -> DialogicEvent:
	return events[event_index] if event_index >= 0 and event_index < events.size() else null
