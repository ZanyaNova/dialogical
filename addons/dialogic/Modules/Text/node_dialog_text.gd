@tool
@icon("node_dialog_text_icon.svg")
class_name DialogicNode_DialogText
extends RichTextLabel

## Dialogic node that can reveal text at a given (changeable speed).

signal started_revealing_text()
signal continued_revealing_text(new_character : String)
signal finished_revealing_text()
enum Alignment {LEFT, CENTER, RIGHT}

@export var enabled := true
@export var identifier := "main"
@export var alignment := Alignment.LEFT
@export var textbox_root: Node = self


## If true, this node will call [method hide_textbox] on the Text subsystem on ready.
## Note that textbox visiblity is shared by textboxes with the same identifier.
@export var start_hidden := true
## If true, dialogic will automatically call [method textbox_update_visibility] when changing the text.
@export var auto_visibility := true
## The reveal each letter of a line gets unless a reveal tag around it gives its own.
## Textboxes of one look can share one. Empty shows letters as the typewriter reaches them.
@export var reveal_effect: DialogicRevealEffect
## The speaker's text colour, which reveal effects tint letters with; white for none.
## Set by whatever shows the line before it is revealed.
var speaker_color := Color.WHITE

## The tag every line is wrapped in for [member reveal_effect], private to this node.
const LINE_REVEAL_TAG := "dialogic_line_reveal"

var revealing := false
var base_visible_characters := 0
## Parsed-text index the current reveal stops at: the end of its section while later [n+]
## sections of the line sit laid out after it, else -1 for the end of the text.
var reveal_end := -1
## Parsed-text ends of the laid-out [n+] sections still to come, next first. A line's sections
## all take their place when it starts, so continuing never grows or rewraps the box.
var _laid_out_ends := PackedInt32Array()
## Bumped when a reveal starts or finishes, so a reveal step that awaited an effect stops if
## the reveal ended meanwhile.
var _reveal_run := 0

# The used speed per revealed character.
# May be overwritten when syncing reveal speed to voice.
var active_speed: float = 0.01

var speed_counter: float = 0

## Seconds from the reveal's start at which each character shows, from the registered
## DialogicPaceProvider; empty reveals one character per [member active_speed].
var reveal_times := PackedFloat32Array()
## Seconds the current paced reveal has run, not counting effects that hold it ([pause]).
var reveal_elapsed: float = 0
## [member visible_characters] when the current reveal started (an appended [n+] section starts past 0).
var reveal_start_index := 0
## True when the provider fixed this reveal's times (a voice): speed changes leave them.
var _reveal_times_fixed := false
## The provider whose clock times a fixed reveal; null otherwise.
var _pace_provider: DialogicPaceProvider
## Set once a PaceProvider subsystem of the wrong type has been reported.
static var _reported_wrong_provider := false
## True until the paced reveal's first frame: that frame's delta began before the reveal
## (often a hitch from building the textbox), so it is not counted.
var _reveal_clock_waiting := false
## This node's copy of [member reveal_effect], under [constant LINE_REVEAL_TAG].
var _line_reveal: DialogicRevealEffect
## The DialogicRevealEffects among custom_effects, _line_reveal included.
var _reveal_effects: Array[DialogicRevealEffect] = []
## The reveal tags in the current text, outer before inner.
var _reveal_spans: Array[DialogicRevealSpans.Span] = []
## Parses the text again with markers to find where reveal tags fall; created on first use.
var _span_parser: RichTextLabel


func _ready() -> void:
	if Engine.is_editor_hint():
		return

	# add to necessary
	add_to_group('dialogic_dialog_text')
	meta_hover_ended.connect(_on_meta_hover_ended)
	meta_hover_started.connect(_on_meta_hover_started)
	meta_clicked.connect(_on_meta_clicked)
	gui_input.connect(on_gui_input)
	bbcode_enabled = true

	if textbox_root == null:
		textbox_root = self

	if start_hidden:
		textbox_root.hide()

	text = ""

	var custom_bbcode_effects: Array = ProjectSettings.get_setting("dialogic/text/custom_bbcode_effects", "").split(",", false)
	for i in custom_bbcode_effects:
		var x: Resource = load(i.strip_edges())
		if x is RichTextEffect:
			custom_effects.append(x.duplicate())

	if reveal_effect:
		_line_reveal = reveal_effect.duplicate()
		_line_reveal.bbcode = LINE_REVEAL_TAG
		custom_effects.append(_line_reveal)
	for effect in custom_effects:
		if effect is DialogicRevealEffect:
			_reveal_effects.append(effect)


## This is called by the [subsytem Text] to set text and play the reveal animation according to [member active_speed].
## laid_out_after holds the line's later [n+] sections: they go in hidden now, and each
## later keep_previous call reveals the next of them instead of appending.
func reveal_text(_text: String, keep_previous:=false, laid_out_after := PackedStringArray()) -> void:
	if not enabled:
		return

	show()
	_reveal_run += 1

	if keep_previous and not _laid_out_ends.is_empty():
		base_visible_characters = reveal_end
		visible_characters = reveal_end
		reveal_end = _laid_out_ends[0]
		_laid_out_ends.remove_at(0)
		custom_fx_update()
		# Auto-Skip finishes the section right after this.
		if DialogicUtil.autoload().Inputs.auto_skip.enabled:
			return

	elif not keep_previous:
		custom_fx_reset()
		text = _prepare_section(_text)
		base_visible_characters = 0

		if alignment == Alignment.CENTER:
			text = '[center]'+text
		elif alignment == Alignment.RIGHT:
			text = '[right]'+text

		_laid_out_ends.clear()
		reveal_end = -1
		if not laid_out_after.is_empty():
			reveal_end = len(get_parsed_text())
			for section in laid_out_after:
				text += _prepare_section(section)
				_laid_out_ends.append(len(get_parsed_text()))
		visible_characters = 0
		_update_reveal_spans()

	else:
		reveal_end = -1
		# Effect indices count parsed characters, so bbcode in earlier sections must not shift them.
		base_visible_characters = len(get_parsed_text())
		visible_characters = base_visible_characters
		custom_fx_update()
		text = text + _prepare_section(_text)
		_update_reveal_spans()

		# If Auto-Skip is enabled and we append the text (keep_previous),
		# we can skip revealing the text and just show it all at once.
		if DialogicUtil.autoload().Inputs.auto_skip.enabled:
			visible_characters = 1
			return

	revealing = true
	speed_counter = 0
	reveal_start_index = visible_characters
	reveal_elapsed = 0
	_reveal_clock_waiting = true
	reveal_times = DialogicRevealSpans.pace(_get_paced_reveal_times(), _reveal_spans,
			reveal_start_index, _get_reveal_end(), active_speed)
	started_revealing_text.emit()


## section with its reveal tags' outlines, inside [member reveal_effect]'s tag.
func _prepare_section(section: String) -> String:
	if _reveal_effects.is_empty():
		return section
	section = DialogicRevealSpans.add_outlines(section, _reveal_effects)
	if not _line_reveal:
		return section
	return "[%s]%s[/%s]" % [LINE_REVEAL_TAG, section, LINE_REVEAL_TAG]


## Finds the reveal tags in the new text and gives each letter to its innermost one.
func _update_reveal_spans() -> void:
	if _reveal_effects.is_empty():
		return
	if not _span_parser:
		_span_parser = RichTextLabel.new()
		_span_parser.bbcode_enabled = true
		_span_parser.visible = false
		_span_parser.custom_effects = custom_effects
		add_child(_span_parser, false, INTERNAL_MODE_BACK)
	var font_size := get_theme_font_size(&"normal_font_size")
	var is_motion_reduced: bool = DialogicUtil.autoload().Settings.get_setting(DialogicRevealEffect.REDUCED_MOTION_SETTING, false)
	var tag_effects: Array[DialogicRevealEffect] = []
	for effect in _reveal_effects:
		effect.font_size = font_size
		effect.speaker_color = speaker_color
		effect.is_motion_reduced = is_motion_reduced
		if effect != _line_reveal:
			tag_effects.append(effect)
	_reveal_spans = DialogicRevealSpans.find_spans(text, _span_parser, tag_effects)
	DialogicRevealSpans.assign_owners(_reveal_spans, _reveal_effects, _line_reveal, len(get_parsed_text()))


## Per-character times for the text being revealed, from the registered DialogicPaceProvider.
## Empty when none is registered or it declines the line.
func _get_paced_reveal_times() -> PackedFloat32Array:
	_pace_provider = null
	_reveal_times_fixed = false
	var dialogic := DialogicUtil.autoload()
	if not dialogic or not dialogic.has_subsystem(DialogicPaceProvider.SUBSYSTEM_NAME):
		return PackedFloat32Array()
	var provider := dialogic.get_subsystem(DialogicPaceProvider.SUBSYSTEM_NAME) as DialogicPaceProvider
	if not provider:
		if not _reported_wrong_provider:
			_reported_wrong_provider = true
			push_error("[Dialogic] The %s subsystem does not extend DialogicPaceProvider; revealing at the letter speed." % DialogicPaceProvider.SUBSYSTEM_NAME)
		return PackedFloat32Array()
	var spoken_text := get_parsed_text().substr(reveal_start_index, _get_reveal_end() - reveal_start_index)
	var times := provider.get_reveal_times(spoken_text, active_speed)
	_reveal_times_fixed = provider.are_reveal_times_fixed(spoken_text)
	_pace_provider = provider if _reveal_times_fixed else null
	if not times.is_empty() and times.size() != spoken_text.length() + 1:
		push_error("[Dialogic] PaceProvider returned %d reveal times for %d characters; revealing at the letter speed." % [times.size(), spoken_text.length()])
		return PackedFloat32Array()
	return times


func set_speed(delay_per_character:float) -> void:
	var previous_speed := active_speed
	if DialogicUtil.autoload().Text.is_text_voice_synced() and DialogicUtil.autoload().Voice.is_running():
		var total_characters := _get_reveal_end() as float
		var remaining_time: float = DialogicUtil.autoload().Voice.get_remaining_time()
		var synced_speed :=  remaining_time / total_characters
		active_speed = synced_speed

	else:
		active_speed = delay_per_character
	_rescale_reveal_times(previous_speed)


## Under a paced reveal, stretches the times still to come by the change in seconds per
## character, as the letter speed would ([speed], [lspeed], the reader's text speed).
## Times the provider fixed keep theirs, and a reveal sped to 0 cannot be slowed again.
func _rescale_reveal_times(previous_speed: float) -> void:
	if reveal_times.is_empty() or _reveal_times_fixed or previous_speed <= 0 or is_equal_approx(previous_speed, active_speed):
		return
	var ratio := active_speed / previous_speed
	for index in reveal_times.size():
		if reveal_times[index] > reveal_elapsed:
			reveal_times[index] = reveal_elapsed + (reveal_times[index] - reveal_elapsed) * ratio


## Reveals one additional character.
func continue_reveal() -> void:
	revealing = false
	var run := _reveal_run

	var current_index := visible_characters - base_visible_characters
	await DialogicUtil.autoload().Text.execute_effects(current_index, self, false)

	if run != _reveal_run:
		return

	# At the end the effects there have run, so the section is out.
	if visible_characters >= _get_reveal_end():
		finish_text(true)
		# if the text finished organically, add a small input block
		# this prevents accidental skipping when you expected the text to be longer
		DialogicUtil.autoload().Inputs.block_input(ProjectSettings.get_setting('dialogic/text/advance_delay', 0.1))
		return

	revealing = true
	visible_characters += 1
	if visible_characters <= len(get_parsed_text()):
		continued_revealing_text.emit(get_parsed_text()[visible_characters-1])
	custom_fx_update()


## Reveals the entire text instantly, or up to [member reveal_end] while later sections wait.
func finish_text(is_organic := false) -> void:
	_reveal_run += 1
	if reveal_end >= 0:
		visible_characters = reveal_end
	else:
		visible_ratio = 1
	custom_fx_update()
	if not is_organic:
		custom_fx_skip()
	DialogicUtil.autoload().Text.execute_effects(-1, self, true)
	revealing = false
	DialogicUtil.autoload().current_state = DialogicGameHandler.States.IDLE

	finished_revealing_text.emit()


## True when the pace provider fixed this reveal's times (a voice), so effects must not hold it.
func has_fixed_reveal_times() -> bool:
	return _reveal_times_fixed


## Where the current reveal stops: [member reveal_end], or the end of the text.
func _get_reveal_end() -> int:
	return reveal_end if reveal_end >= 0 else get_total_character_count()


## Checks if the next character in the text can be revealed.
func _process(delta: float) -> void:
	if !revealing or DialogicUtil.autoload().paused:
		return

	if not reveal_times.is_empty():
		_continue_paced_reveal(delta)
		return

	speed_counter += delta

	while speed_counter > active_speed and revealing and !DialogicUtil.autoload().paused:
		speed_counter -= active_speed
		continue_reveal()


## Reveals every character whose time in [member reveal_times] has come. An effect that
## holds the reveal (a [pause]) clears [member revealing], which stops the clock with it.
func _continue_paced_reveal(delta: float) -> void:
	var clock := _pace_provider.get_reveal_clock() if _pace_provider else -1.0
	if clock >= 0:
		reveal_elapsed = clock
	elif _reveal_clock_waiting:
		_reveal_clock_waiting = false
	else:
		reveal_elapsed += delta
	while revealing and !DialogicUtil.autoload().paused:
		var index := mini(visible_characters - reveal_start_index, reveal_times.size() - 1)
		if reveal_times[index] > reveal_elapsed:
			return
		continue_reveal()


func _on_meta_hover_started(_meta:Variant) -> void:
	DialogicUtil.autoload().Inputs.action_was_consumed = true

func _on_meta_hover_ended(_meta:Variant) -> void:
	DialogicUtil.autoload().Inputs.action_was_consumed = false

func _on_meta_clicked(_meta:Variant) -> void:
	DialogicUtil.autoload().Inputs.action_was_consumed = true


## Handle mouse input
func on_gui_input(event:InputEvent) -> void:
	DialogicUtil.autoload().Inputs.handle_node_gui_input(event)


func custom_fx_update() -> void:
	for effect:RichTextEffect in custom_effects:
		if "visible_characters" in effect:
			effect.visible_characters = visible_characters


func custom_fx_reset() -> void:
	for effect in custom_effects:
		if effect.has_method("reset"):
			effect.reset()


func custom_fx_skip() -> void:
	for effect in custom_effects:
		if effect.has_method("skip"):
			effect.skip()
