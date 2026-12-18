@tool
class_name DialogicChipInfo
extends RefCounted

## How a chip draws, as DialogicChipProvider.describe() reports it.

## Text drawn on the chip, emoji included (e.g. "📷ingrid 2").
var label := ""
## Optional icon drawn before the label, at the line's height.
var icon: Texture2D = null
## Chip background. Fully transparent uses the editor's default chip colour.
var color := Color.TRANSPARENT
## Colour of the chip's label and icon (e.g. that of the character it changes).
var text_color := Color.WHITE
## Why the chip can't resolve; non-empty draws it maroon with this as its tooltip.
var problem := ""
## Hover text when the chip has no problem, e.g. what the chip resolves to. Empty shows the raw
## shortcode.
var tooltip := ""
## The chip names content that is planned but not made yet; it draws faded.
var is_planned := false


func _init(chip_label := "", chip_problem := "") -> void:
	label = chip_label
	problem = chip_problem
