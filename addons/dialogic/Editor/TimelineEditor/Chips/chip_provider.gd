@tool
@abstract
class_name DialogicChipProvider
extends RefCounted

## Supplies the chips for some shortcode commands: their labels, validation and search rows.
## A game registers its providers through DialogicIndexer._get_chip_providers(), so Dialogic
## never references game classes. Without one, shortcodes stay plain text.


## Commands this provider draws as chips, without brackets (e.g. "cam", "pause").
@abstract func get_commands() -> PackedStringArray


## Describes one chip. shortcode is the whole raw shortcode, brackets included.
@abstract func describe(command: String, shortcode: String, context: DialogicChipContext) -> DialogicChipInfo


## Rows for the search popup, in the order shown within each group. The popup only filters them by
## label (create rows always stay); query is given so the provider can narrow them itself.
@abstract func search(query: String, context: DialogicChipContext) -> Array[DialogicChipSearchRow]


## Preview for a row that has no thumbnail yet; null shows none.
func get_row_thumbnail(_row: DialogicChipSearchRow) -> Texture2D:
	return null


## Makes the content a create row stands for and returns its shortcode. May await a dialog;
## an empty string means the writer cancelled.
func create(_row: DialogicChipSearchRow) -> String:
	return ""


## Chip text to start a new event's chip field with (its first multiline text field), e.g. a camera
## cue. Asked when the visual editor adds the event, again while that field still holds only the
## answer and another of its fields changes (e.g. the speaker), and when the text editor finishes a
## new line. context places event and names the field (context.property, e.g. a question's
## "cue"); empty adds nothing.
func get_new_event_prefill(_event: DialogicEvent, _context: DialogicChipContext) -> String:
	return ""


## Events to add right before the chip's event after shortcode, one of this provider's commands,
## was inserted or edited there (e.g. a Join for a character not cast yet). Added in order, in the
## same undo step as the chip.
func get_events_before(_shortcode: String, _context: DialogicChipContext) -> Array[DialogicEvent]:
	return []


## Ctrl+click on a chip of this provider (e.g. open what it names). False leaves the click to
## open the chip's popup, as a plain click does.
func activate(_shortcode: String, _context: DialogicChipContext) -> bool:
	return false


## Whether this provider's chips change a character's portrait. Text lines then hide their
## portrait picker, which would be a second way to do it.
func changes_portraits() -> bool:
	return false


## Toolbar buttons the timeline editor shows beside Play, in both editor modes (e.g. refreshing
## previews, playing from the selected event). Asked once, when the editor registers.
func get_timeline_actions() -> Array[DialogicTimelineAction]:
	return []


## A problem with event's property, shown on that field's glyph in the visual editor (a stale voice
## draws its voice icon maroon); null or an empty problem when there is none. Asked on every change of the
## event, so it should be cheap.
func get_field_problem(_event: DialogicEvent, _property: String) -> DialogicChipInfo:
	return null


## Whether event can change how chips on later rows describe themselves (e.g. a Join that casts
## who a camera frames). An edit that adds, moves or removes only events where this is false
## refits just the changed rows. Asked on every structural edit, so it should be cheap.
func affects_chip_context(_event: DialogicEvent) -> bool:
	return true


## The characters in the conversation at context's event, as identifiers, nearest first (e.g. the
## joined cast and earlier speakers). The speaker dropdown lists them above a separator.
func get_cast_at(_context: DialogicChipContext) -> PackedStringArray:
	return PackedStringArray()


## Whether a question's cue and a choice's hover cue mean something to this provider's game. The
## rows show those fields when any provider says so.
func has_choice_cues() -> bool:
	return true


## Whether this provider binds recordings to lines through bind_voice(). The first that does
## gets an audio file dropped on a text block, and the block's "Add voicing…" menu item.
func handles_voices() -> bool:
	return false


## Binds the recording at audio_path to event, a text line, and returns the reference for its
## voice field; the editor sets the field, undoably. Empty when binding failed, the provider
## having told the writer why (e.g. a toast).
func bind_voice(_event: DialogicEvent, _audio_path: String) -> String:
	return ""
