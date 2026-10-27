@tool
class_name DialogicRevealEffect
extends RichTextEffect

## Animates each letter as the typewriter reveals it: offset, scale and tilt on curves
## over duration, fading in, its colour starting from a tint and the speaker's colour.
## List one in the dialogic/text/custom_bbcode_effects setting and writers wrap words in
## its tag ([shout]WHAT[/shout]); a DialogText's reveal_effect gives every other letter
## of the line its default reveal.

## Reveal progress of a letter the typewriter has not reached yet.
const NOT_REVEALED := -1.0
## Dialogic player setting (Dialogic.Settings) that turns off reveal motion for readers who
## need still text: no offset, scale or tilt; colour and fades stay.
const REDUCED_MOTION_SETTING := &"reduced_text_motion"

# --- EXPORTED Properties ---

## The tag writers wrap words in, without brackets: shout for [shout]WHAT[/shout].
## Ignored when the effect is a DialogText's reveal_effect.
@export var bbcode := "reveal"
## Seconds each letter takes to settle once revealed.
@export_range(0.0, 3.0, 0.01, "or_greater") var duration := 0.25

@export_group("Pacing")
## Scales the line's time between this tag's letters, so it follows the reader's pacing:
## 0.3 reveals them about three times as fast, 0 all at once, 1 at the line's pace. The
## text after the tag keeps its time, so a quick tag leaves a beat after it.
@export_range(0.0, 1.0, 0.01) var letter_pace_scale := 1.0

@export_group("Motion")
## Vertical offset over the reveal in font sizes (1 is one letter height), negative up.
## End at 0 so letters settle in place. Empty for none.
@export var offset_curve: Curve
## Letter scale around its centre over the reveal. End at 1. Empty for none.
@export var scale_curve: Curve
## Tilt in degrees around the letter's centre over the reveal, positive clockwise.
## End at 0. Set the curve's max and min values to the degree range. Empty for none.
@export var rotation_curve: Curve

@export_group("Colour")
## Letter and outline opacity over the reveal, 0 to 1. End at 1. Empty for fully opaque.
@export var opacity_curve: Curve
## Colour mixed over the letter's own over the reveal; the gradient's alpha is how much.
## Fade its alpha to 0 to settle on the text's own colour. Empty for none.
@export var tint_gradient: Gradient
## How much of the speaker's text colour is mixed over the letter's own over the reveal,
## 0 to 1. Start at 1 and end low to settle most of the way back. Empty ignores it.
@export var speaker_color_curve: Curve
## Gives this tag's letters an outline of outline_color, outline_size wide. Has no effect
## as a DialogText's reveal_effect, whose outline is the textbox's own.
@export var overrides_outline := false
## The outline colour when overrides_outline is on, e.g. red for a shout.
@export var outline_color := Color.RED
## Outline width in pixels when overrides_outline is on.
@export_range(0, 32) var outline_size := 6

# --- PUBLIC Properties ---

## Set by the DialogText: how many letters the typewriter has revealed, -1 for all.
var visible_characters := -1
## Set by the DialogText: font size of the line, which offset_curve and the pivot scale with.
var font_size := 16
## Set by the DialogText: the speaker's text colour, mixed in by speaker_color_curve.
var speaker_color := Color.WHITE
## Set by the DialogText from REDUCED_MOTION_SETTING: letters reveal in place.
var is_motion_reduced := false
## Set by the DialogText: 1 for each letter this effect animates. A letter inside a nested
## reveal tag belongs to the innermost one. Empty animates every letter in this tag.
var owned_characters := PackedByteArray()

# --- PRIVATE Properties ---

## Effect clock time each letter was first drawn revealed, or NOT_REVEALED.
var _revealed_at := PackedFloat32Array()
## Letters below this index skip their reveal; set by skip().
var _skipped_below := 0

# ============================================================================
#  PUBLIC API
# ============================================================================


## Called by the DialogText when a new line replaces the text.
func reset() -> void:
	# Letters drawn before the first update must not count as revealed.
	visible_characters = 0
	_revealed_at.clear()
	_skipped_below = 0
	owned_characters.clear()


## Called by the DialogText when the player skips the reveal: letters out now settle at once.
func skip() -> void:
	_skipped_below = visible_characters if visible_characters >= 0 else 1 << 30


# ============================================================================
#  ENGINE CALLBACKS
# ============================================================================


func _process_custom_fx(char_fx: CharFXTransform) -> bool:
	var index := char_fx.range.x
	if index < owned_characters.size() and owned_characters[index] == 0:
		return true
	var progress := _get_progress(index, char_fx.elapsed_time)
	if progress < 0.0:
		return true

	# The outline pass draws in the outline's own colour and only takes the effect's alpha.
	if not char_fx.outline:
		var color := char_fx.color
		if speaker_color_curve:
			color = color.lerp(Color(speaker_color, color.a), speaker_color_curve.sample(progress))
		if tint_gradient:
			var tint := tint_gradient.sample(progress)
			color = color.lerp(Color(tint, color.a), tint.a)
		char_fx.color = color
	if opacity_curve:
		char_fx.color.a *= opacity_curve.sample(progress)

	if progress < 1.0 and not is_motion_reduced and char_fx.font.is_valid():
		char_fx.transform *= _get_letter_transform(char_fx, progress)
	return true


# ============================================================================
#  PRIVATE API
# ============================================================================


## 0 to 1 through the letter's reveal, or NOT_REVEALED before the typewriter reaches it.
func _get_progress(index: int, now: float) -> float:
	if index < _skipped_below:
		return 1.0
	if visible_characters >= 0 and index >= visible_characters:
		return NOT_REVEALED
	if index >= _revealed_at.size():
		var old_size := _revealed_at.size()
		_revealed_at.resize(index + 1)
		for i in range(old_size, index + 1):
			_revealed_at[i] = NOT_REVEALED
	if _revealed_at[index] == NOT_REVEALED:
		_revealed_at[index] = now
	if duration <= 0.0:
		return 1.0
	return clampf((now - _revealed_at[index]) / duration, 0.0, 1.0)


## Offset, scale and tilt at progress, around the letter's centre.
func _get_letter_transform(char_fx: CharFXTransform, progress: float) -> Transform2D:
	var text_server := TextServerManager.get_primary_interface()
	var advance := text_server.font_get_glyph_advance(char_fx.font, font_size, char_fx.glyph_index).x
	var pivot := Vector2(advance * 0.5, -text_server.font_get_ascent(char_fx.font, font_size) * 0.5)
	var offset := Vector2(0.0, offset_curve.sample(progress) * font_size) if offset_curve else Vector2.ZERO
	var tilt := deg_to_rad(rotation_curve.sample(progress)) if rotation_curve else 0.0
	var size := scale_curve.sample(progress) if scale_curve else 1.0
	var around_pivot := Transform2D(tilt, Vector2(size, size), 0.0, Vector2.ZERO)
	return Transform2D(0.0, pivot + offset) * around_pivot * Transform2D(0.0, -pivot)


# ============================================================================
#  DEBUG & VALIDATION
# ============================================================================


func validate() -> PackedStringArray:
	var warnings := PackedStringArray()
	var label := "DialogicRevealEffect '%s'" % resource_path.get_file()
	if not RegEx.create_from_string("^[a-z_][a-z0-9_]*$").search(bbcode):
		warnings.append("%s: bbcode '%s' must be a lowercase identifier" % [label, bbcode])
	if opacity_curve and not is_equal_approx(opacity_curve.sample(1.0), 1.0):
		warnings.append("%s: opacity_curve should end at 1" % label)
	if offset_curve and not is_zero_approx(offset_curve.sample(1.0)):
		warnings.append("%s: offset_curve should end at 0" % label)
	if scale_curve and not is_equal_approx(scale_curve.sample(1.0), 1.0):
		warnings.append("%s: scale_curve should end at 1" % label)
	if rotation_curve and not is_zero_approx(rotation_curve.sample(1.0)):
		warnings.append("%s: rotation_curve should end at 0" % label)
	return warnings
