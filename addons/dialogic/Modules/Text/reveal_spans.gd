class_name DialogicRevealSpans
extends RefCounted

## Finds which letters of a line each DialogicRevealEffect tag covers, hands every
## letter to its innermost tag, and paces tags that set their own letter interval.

## Placed after each reveal tag before parsing; its parsed position is the tag's letter index.
const MARKER := "\uE000"


## One reveal tag's letters, in parsed-text indices [start, end).
class Span:
	extends RefCounted
	var effect: DialogicRevealEffect
	var start: int
	var end: int

	func _init(p_effect: DialogicRevealEffect, p_start: int, p_end: int) -> void:
		effect = p_effect
		start = p_start
		end = p_end


## bbcode_text with [outline_size] and [outline_color] inside each tag of an effect that
## overrides its outline, since a RichTextEffect can fade an outline but not draw one.
static func add_outlines(bbcode_text: String, effects: Array[DialogicRevealEffect]) -> String:
	for effect in effects:
		if not effect.overrides_outline:
			continue
		var opening := RegEx.create_from_string("(\\[%s(?: [^\\]]*)?\\])" % effect.bbcode)
		var outline := "[outline_size=%d][outline_color=#%s]" % [effect.outline_size, effect.outline_color.to_html()]
		bbcode_text = opening.sub(bbcode_text, "$1" + outline, true)
		bbcode_text = bbcode_text.replace("[/%s]" % effect.bbcode, "[/outline_color][/outline_size][/%s]" % effect.bbcode)
	return bbcode_text


## The reveal tags in bbcode_text, outer before inner. parser parses the text the way the
## DialogText would: same custom_effects, bbcode enabled.
static func find_spans(bbcode_text: String, parser: RichTextLabel, effects: Array[DialogicRevealEffect]) -> Array[Span]:
	var spans: Array[Span] = []
	var effect_by_tag: Dictionary[String, DialogicRevealEffect] = {}
	for effect in effects:
		effect_by_tag[effect.bbcode] = effect
	if effect_by_tag.is_empty():
		return spans

	# Custom effects take only space-separated parameters: [shout], [shout speed=2].
	var tag_regex := RegEx.create_from_string("\\[(/?)(%s)(?: [^\\]]*)?\\]" % "|".join(effect_by_tag.keys()))
	var matches := tag_regex.search_all(bbcode_text)
	if matches.is_empty():
		return spans
	var marked := ""
	var copied_to := 0
	for found in matches:
		marked += bbcode_text.substr(copied_to, found.get_end() - copied_to) + MARKER
		copied_to = found.get_end()
	marked += bbcode_text.substr(copied_to)

	parser.text = marked
	var tag_indices := PackedInt32Array()
	var parsed := parser.get_parsed_text()
	for i in parsed.length():
		if parsed[i] == MARKER:
			tag_indices.append(i - tag_indices.size())
	if tag_indices.size() != matches.size():
		push_error("[Dialogic] Reveal tags in '%s' did not parse as tags; their letters reveal plainly." % bbcode_text)
		return spans
	var letter_count := parsed.length() - tag_indices.size()

	# Spans go in as their tags open, so an outer span always comes before its inner ones.
	for i in matches.size():
		var effect := effect_by_tag[matches[i].get_string(2)]
		if matches[i].get_string(1).is_empty():
			spans.append(Span.new(effect, tag_indices[i], -1))
			continue
		for open_index in range(spans.size() - 1, -1, -1):
			if spans[open_index].effect == effect and spans[open_index].end < 0:
				spans[open_index].end = tag_indices[i]
				break
	for span in spans:
		if span.end < 0:
			span.end = letter_count
	return spans


## Sets each effect's owned_characters: a letter belongs to the innermost span over it,
## else to line_effect (may be null).
static func assign_owners(spans: Array[Span], effects: Array[DialogicRevealEffect], line_effect: DialogicRevealEffect, letter_count: int) -> void:
	var owners: Array[DialogicRevealEffect] = []
	owners.resize(letter_count)
	owners.fill(line_effect)
	for span in spans:
		for i in range(span.start, mini(span.end, letter_count)):
			owners[i] = span.effect
	for effect in effects:
		var owned := PackedByteArray()
		owned.resize(letter_count)
		for i in letter_count:
			owned[i] = 1 if owners[i] == effect else 0
		effect.owned_characters = owned


## times (see DialogicNode_DialogText.reveal_times) for letters [section_start, section_end)
## with the gaps between each span's letters scaled by its letter_pace_scale, measured from
## the span's first letter; the letter after the span keeps its time. Empty times mean one
## letter per letter_seconds.
static func pace(times: PackedFloat32Array, spans: Array[Span], section_start: int, section_end: int, letter_seconds: float) -> PackedFloat32Array:
	var paced := PackedFloat32Array()
	for span in spans:
		var start := maxi(span.start, section_start)
		var end := mini(span.end, section_end)
		if span.effect.letter_pace_scale >= 1.0 or start >= end:
			continue
		if paced.is_empty():
			paced = times.duplicate()
			if paced.is_empty():
				paced.resize(section_end - section_start + 1)
				for i in paced.size():
					paced[i] = (i + 1) * letter_seconds
		var first := paced[start - section_start]
		for letter in range(start + 1, end):
			var i := letter - section_start
			paced[i] = first + (paced[i] - first) * span.effect.letter_pace_scale
	return times if paced.is_empty() else paced
