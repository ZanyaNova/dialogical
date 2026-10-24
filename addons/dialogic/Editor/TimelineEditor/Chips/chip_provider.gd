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


## Rows for the search popup; the popup fuzzy-filters them by label, except create rows.
@abstract func search(query: String, context: DialogicChipContext) -> Array[DialogicChipSearchRow]


## Preview for a row that has no thumbnail yet; null shows none.
func get_row_thumbnail(_row: DialogicChipSearchRow) -> Texture2D:
	return null


## Makes the content a create row stands for and returns its shortcode. May await a dialog;
## an empty string means the writer cancelled.
func create(_row: DialogicChipSearchRow) -> String:
	return ""
