@tool
class_name DialogicChipSearchRow
extends RefCounted

## One row of the chip search popup, as DialogicChipProvider.search() returns it.

## Heading the row is listed under (e.g. "Camera", "Emote").
var group := ""
## Text the popup shows and matches the query against.
var label := ""
## Short remark the popup shows dimmed after the label (e.g. "no clip"); empty shows none.
var note := ""
## Raw shortcode the row inserts (e.g. [cam subject="ingrid" slot=2]). Unused by create rows.
var shortcode := ""
## Preview shown beside the label. Null asks DialogicChipProvider.get_row_thumbnail().
var thumbnail: Texture2D = null
## Lists content that is planned but not made yet; the popup shows the row faded.
var is_planned := false
## Confirming the row calls DialogicChipProvider.create() instead of inserting shortcode.
var is_create_row := false
## Confirming the row keeps the popup open on a next choice: the query clears and the provider's
## search() is asked again with shortcode as DialogicChipContext.partial_shortcode. Closing the popup
## then inserts shortcode as it stands, so every step after the first is optional.
var continues := false


func _init(row_group := "", row_label := "", row_shortcode := "") -> void:
	group = row_group
	label = row_label
	shortcode = row_shortcode
