@tool
class_name DialogicTextEvent
extends DialogicEvent

## Event that stores text. Can be said by a character.
## Should be shown by a DialogicNode_DialogText.


### Settings

## This is the content of the text event.
## It is supposed to be displayed by a DialogicNode_DialogText node.
## That means you can use bbcode, but also some custom commands.
@export var text := ""
## If this is not null, the given character (as a resource) will be associated with this event.
## The DialogicNode_NameLabel will show the characters display_name. If a typing sound is setup,
## it will play.
@export var character: DialogicCharacter = null
## If a character is set, this setting can change the portrait of that character.
## If a runtime-character is created, the portrait can instead be a color (hex or color name).
@export var portrait := ""
## How a bubble layout draws this line. Saved as [bubble=thought] before the colon, only when
## not Speech.
@export var bubble_style := BubbleStyle.SPEECH
## The line's recorded voice, as an opaque reference the game resolves (nlr1: a VoiceLineData
## uid). Saved as [voice=...] before the colon. A voiced line advances on its own once its
## voice ends; a press completes the reveal, the next press cuts the voice. Clear it to
## make the line wait for input again.
@export var voice := ""
## Share of an ordinary line's time this line's reveal and auto-advance hold take, at the
## player's own settings, for a line the player has already read (a said choice). Not saved.
## A voiced line ignores it and plays at its voice's pace.
var pace_ratio := 1.0

### Helpers

## Used to set the character resource from the unique name identifier and vice versa
var character_identifier: String:
	get:
		if character and not "{" in character_identifier:
			var identifier := character.get_identifier()
			if not identifier.is_empty():
				return identifier
		return character_identifier
	set(value):
		character_identifier = value
		character = DialogicResourceUtil.get_character_resource(value)
		if Engine.is_editor_hint() and ((not character) or (character and not portrait in character.portraits)) and not (not character and (character_identifier or character_identifier.begins_with("{"))):
			portrait = ""
			ui_update_needed.emit()

var regex := RegEx.create_from_string(r'\s*((")?(?<name>(?(2)[^"\n]*|[^(:\[ \n]*))(?(2)"|)(\W*(?<portrait>\(.*\)))?(\s*\[bubble=(?<bubble>\w+)\])?(\s*\[voice=(?<voice>[^\]\s]+)\])?\s*(?<!\\):)?(?<text>(.|\n)*)')
var split_regex := RegEx.create_from_string(r"((\[n\]|\[n\+\])?((?!(\[n\]|\[n\+\]))(.|\n))+)")

## Typed in spoken text, a pause: the line waits for input, then continues in the same box, as
## [n+] does. Inside [tags] and <random/words> it keeps its usual meaning.
## The [aa] and [ns] effects, which turn auto-advance on for their line unless their
## argument ends with "?".
static var _auto_advance_effect_regex := RegEx.create_from_string(r"\[(aa|ns)(=(?<argument>[^\]]*))?\]")

const PAUSE_MARK := "/"
## Opacity of a pause or beat mark in the editor, relative to the text around it.
const PAUSE_MARK_OPACITY := 0.35
## Typed between words for a timed beat that waits for no input: a run of n marks holds the
## reveal for the beat letters setting, plus the extra letters setting per mark after the
## first, at the line's letter speed. Voiced lines ignore it. Kept as [hold=n] in the text.
const BEAT_MARK := "|"
## Typed at the end of a line for an interruption: the line advances the moment it is written
## out, so the next line cuts in. Kept as typed; it plays as [aa=0].
const INTERRUPT_MARK := ">>"
## Letters of the line's letter speed a single BEAT_MARK holds the reveal for.
const BEAT_LETTERS_SETTING := 'dialogic/text/beat_letters'
## Letters each BEAT_MARK after the first in a run adds.
const BEAT_EXTRA_LETTERS_SETTING := 'dialogic/text/beat_extra_letters'
## A line's bubble look. Values match zanya_game_core's QuipData.BubbleStyleType.
enum BubbleStyle {SPEECH = 0, THOUGHT = 1, YELL = 2}
## bubble_style's names in timeline text, indexed by value.
const BUBBLE_STYLE_NAMES: PackedStringArray = ["speech", "thought", "yell"]
## Seconds a voiced line holds after its reveal before it advances, when its voice has already
## ended; a voice still playing holds it longer.
const VOICED_LINE_ADVANCE_DELAY := 0.4
## While a section of a sliced voiced line holds, the voice position the next section starts
## at; -1 otherwise.
var _next_section_start := -1.0

enum States {REVEALING, IDLE, DONE}
var state := States.IDLE
signal advance


#region EXECUTION
################################################################################

func _clear_state() -> void:
	dialogic.Text.text_sub_index = -1
	_disconnect_signals()


func _execute() -> void:
	if text.is_empty():
		finish()
		return

	## If the speaker is provided as an expression, parse it now.
	if "{" in character_identifier:
		character = null
		var character_name: String = dialogic.Expressions.execute_string(character_identifier)
		get_or_create_character(character_name)

	## Change Portrait and Active Speaker
	if dialogic.has_subsystem("Portraits"):
		if character:
			dialogic.Portraits.change_speaker(character, portrait)

			if portrait and dialogic.Portraits.is_character_joined(character):
				dialogic.Portraits.change_character_portrait(character, portrait)
		else:
			dialogic.Portraits.change_speaker(null)

	## Change and Type Sound Mood
	if character:
		dialogic.Text.update_name_label(character)

		var current_portrait: String = portrait
		if portrait.is_empty():
			current_portrait = dialogic.Portraits.portraits.get(character.get_identifier(), {}).get("portrait", "")

		var current_portrait_sound_mood: String = character.portraits.get(current_portrait, {}).get("sound_mood", "")
		dialogic.Text.update_typing_sound_mood_from_character(character, current_portrait_sound_mood)

	else:
		dialogic.Text.update_name_label(null)
		dialogic.Text.update_typing_sound_mood()


	## Handle style changes
	if dialogic.has_subsystem("Styles"):
		var current_base_style: String = dialogic.Styles.base_style
		var current_style: String = dialogic.Styles.style
		var character_style: String = "" if not character else character.custom_info.get("style", "")

		## Change back to base style, if another characters style is currently used
		if character_style.is_empty() and current_base_style != current_style:
			dialogic.Styles.change_style(current_base_style)
			await dialogic.get_tree().process_frame

		## Change to the characters style if this character has one
		elif character and not character_style.is_empty():
			dialogic.Styles.change_style(character_style, false)
			await dialogic.get_tree().process_frame

	_connect_signals()

	if waits_for_input():
		dialogic.Inputs.auto_skip.reach_input_wait()

	var character_name_text := dialogic.Text.get_character_name_parsed(character)
	var final_text: String = expand_beat_marks(expand_pause_marks(
			expand_interrupt_mark(get_property_translated('text'))))
	if ProjectSettings.get_setting('dialogic/text/split_at_new_lines', false):
		match ProjectSettings.get_setting('dialogic/text/split_at_new_lines_as', 0):
			0:
				final_text = final_text.replace('\n', '[n]')
			1:
				final_text = final_text.replace('\n', '[n+][br]')

	var split_text := []
	for i in split_regex.search_all(final_text):
		split_text.append([i.get_string().trim_prefix('[n]').trim_prefix('[n+]')])
		split_text[-1].append(i.get_string().begins_with('[n+]'))

	var reveal_next_segment: bool = dialogic.Text.text_sub_index == -1
	# The [n+] sections after the one revealing, parsed and laid out with it, next first.
	var laid_out: Array[ParsedSection] = []

	for section_idx in range(min(max(0, dialogic.Text.text_sub_index), len(split_text)-1), len(split_text)):
		dialogic.Inputs.block_input(ProjectSettings.get_setting('dialogic/text/text_reveal_skip_delay', 0.1))

		if reveal_next_segment:
			dialogic.Text.hide_next_indicators()

			dialogic.Text.text_sub_index = section_idx

			var is_append: bool = split_text[section_idx][1]
			var section: ParsedSection
			var laid_out_after := PackedStringArray()
			if not laid_out.is_empty():
				section = laid_out.pop_front()
			else:
				section = _parse_section(split_text, section_idx)
				# A run resumed mid-way after a load, or a line opening on [n+], appends as it goes.
				if not is_append:
					laid_out = _parse_run_after(split_text, section_idx)
					for later in laid_out:
						if not later.text.is_empty():
							laid_out_after.append(later.text)

			final_text = section.text
			if final_text.is_empty():
				continue

			dialogic.Text.bubble_style = bubble_style
			dialogic.Text.about_to_show_text.emit({"text":final_text, "character":character, "portrait":portrait, "append": is_append, "bubble_style": bubble_style})

			await dialogic.Text.textbox_handle_auto_visibility(final_text)

			state = States.REVEALING
			_try_play_current_line_voice()
			dialogic.Text.parsed_text_effect_info = section.effects
			final_text = dialogic.Text.update_dialog_text(final_text, false, is_append, dialogic.Text.active_textbox, laid_out_after,
					1.0 if _is_voiced() else pace_ratio)
			# After update_dialog_text(), which resets this line's auto-advance and starts its
			# voice. A voiced line whose voice isn't playing waits for input.
			_next_section_start = -1.0
			if not voice.is_empty() and dialogic.has_subsystem('Voice') and dialogic.Voice.is_running():
				if section_idx < len(split_text) - 1:
					_next_section_start = _get_next_section_start()
				else:
					dialogic.Inputs.auto_advance.enabled_until_next_event = true
					dialogic.Inputs.auto_advance.override_delay_for_current_event = VOICED_LINE_ADVANCE_DELAY

			dialogic.Text.text_started.emit({"text":final_text, "character":character, "portrait":portrait, "append": is_append, "bubble_style": bubble_style})

			_mark_as_read(character_name_text, final_text)

			# We must skip text animation before we potentially return when there
			# is a Choice event.
			if dialogic.Inputs.auto_skip.enabled:
				dialogic.Text.skip_text_reveal()
			else:
				await dialogic.Text.text_finished

			state = States.IDLE
		else:
			reveal_next_segment = true

		# Handling potential Choice Events. A question that will be passed over leaves this line waiting.
		if section_idx == len(split_text)-1 and dialogic.has_subsystem('Choices') and dialogic.Choices.is_open_question(dialogic.current_event_idx):
			dialogic.Text.show_next_indicators(true)

			finish()
			return

		elif dialogic.Inputs.auto_advance.is_enabled():
			dialogic.Text.show_next_indicators(false, true)
			dialogic.Inputs.auto_advance.start()
		else:
			dialogic.Text.show_next_indicators()

		if section_idx == len(split_text)-1:
			state = States.DONE

		# If Auto-Skip is enabled and there are multiple parts of this text
		# we need to skip the text after the defined time per event.
		if dialogic.Inputs.auto_skip.enabled:
			await dialogic.Inputs.start_autoskip_timer()

			# Check if Auto-Skip is still enabled.
			if not dialogic.Inputs.auto_skip.enabled:
				await advance

		elif _next_section_start >= 0:
			await _hold_voiced_section()
		else:
			await advance


	finish()


## One section of a line, parsed, with the effects its parse found.
class ParsedSection:
	var text: String
	var effects: Array[Dictionary]


## The section at section_idx with its prefixes and suffixes, parsed.
func _parse_section(split_text: Array, section_idx: int) -> ParsedSection:
	var section_text: String = split_text[section_idx][0]
	var is_append: bool = split_text[section_idx][1]

	if character:
		var character_prefix: String = character.custom_info.get(DialogicCharacterPrefixSuffixSection.PREFIX_CUSTOM_KEY, DialogicCharacterPrefixSuffixSection.DEFAULT_PREFIX)
		var character_suffix: String = character.custom_info.get(DialogicCharacterPrefixSuffixSection.SUFFIX_CUSTOM_KEY, DialogicCharacterPrefixSuffixSection.DEFAULT_SUFFIX)

		if len(split_text) == 1 or section_idx == 0 or not is_append:
			section_text = character_prefix + section_text
		if len(split_text) == 1 or section_idx == len(split_text)-1 or not split_text[section_idx+1][1]:
			section_text = section_text + character_suffix

	if len(split_text) == 1 or section_idx == 0 or not is_append:
		section_text = ProjectSettings.get_setting("dialogic/text/dialog_text_prefix", "")+section_text

	var section := ParsedSection.new()
	section.text = dialogic.Text.parse_text(section_text, 0)
	section.effects = dialogic.Text.parsed_text_effect_info.duplicate()
	return section


## The [n+] sections that continue the one at section_idx, parsed now so the textbox can lay
## them out with it. A variable changed partway through the line doesn't reach them.
func _parse_run_after(split_text: Array, section_idx: int) -> Array[ParsedSection]:
	var run: Array[ParsedSection] = []
	var later_idx := section_idx + 1
	while later_idx < len(split_text) and split_text[later_idx][1]:
		run.append(_parse_section(split_text, later_idx))
		later_idx += 1
	return run


## Whether this line waits for the player before advancing, decided as it starts: a
## line ends a skip until input when it does. enabled_until_next_event is ignored: it
## still holds the previous line's [aa] until this line's text resets it, and this
## line's own [aa] or [ns] only fires during its reveal, so its text is read instead.
func waits_for_input() -> bool:
	var auto_advance: DialogicAutoAdvance = dialogic.Inputs.auto_advance
	if auto_advance.enabled_until_user_input or auto_advance.enabled_forced or not voice.is_empty():
		return false
	if get_interrupt_mark_column(get_property_translated('text')) >= 0:
		return false
	for found in _auto_advance_effect_regex.search_all(get_property_translated('text')):
		if not found.get_string("argument").ends_with("?"):
			return false
	return true


## text with each ":" outside [tags] escaped, so a narrator line never reads as "speaker: text".
## Colons inside tags stay bare: a tag can't open a speaker name, and cue UIDs stay readable.
static func escape_colons_outside_tags(text: String) -> String:
	var result := ""
	var depth := 0
	for c in text:
		if c == "[":
			depth += 1
		elif c == "]" and depth > 0:
			depth -= 1
		elif c == ":" and depth == 0:
			result += "\\"
		result += c
	return result


## Columns of the marks (PAUSE_MARK unless given) in text: those outside [tags] and
## <random/words>.
static func get_pause_mark_columns(text: String, mark := PAUSE_MARK) -> PackedInt32Array:
	var columns := PackedInt32Array()
	var depth := 0
	for i in text.length():
		var c := text[i]
		if c == "[" or c == "<":
			depth += 1
		elif (c == "]" or c == ">") and depth > 0:
			depth -= 1
		elif c == mark and depth == 0:
			columns.append(i)
	return columns


## text with each PAUSE_MARK as [n+]. Spaces around a mark become one, and empty beats (a mark at
## the start or end, or two in a row) are dropped rather than waiting on nothing.
static func expand_pause_marks(text: String) -> String:
	var columns := get_pause_mark_columns(text)
	if columns.is_empty():
		return text
	var beats := PackedStringArray()
	var start := 0
	for column in columns:
		beats.append(text.substr(start, column - start).strip_edges())
		start = column + 1
	beats.append(text.substr(start).strip_edges())
	var kept := PackedStringArray()
	for beat in beats:
		if not beat.is_empty():
			kept.append(beat)
	return "[n+] ".join(kept)


## Column of text's closing INTERRUPT_MARK, or -1 when it ends without one.
static func get_interrupt_mark_column(text: String) -> int:
	var trimmed := text.rstrip(" \t\n")
	return trimmed.length() - INTERRUPT_MARK.length() if trimmed.ends_with(INTERRUPT_MARK) else -1


## text with its closing INTERRUPT_MARK as [aa=0], which advances once the line is written out.
static func expand_interrupt_mark(text: String) -> String:
	var column := get_interrupt_mark_column(text)
	if column < 0:
		return text
	return text.substr(0, column).rstrip(" ") + "[aa=0]"


## text with each run of BEAT_MARKs as [hold=n], n the run's length. The spaces around a
## run become one, so the reveal shows no gap where it was.
static func expand_beat_marks(text: String) -> String:
	var columns := get_pause_mark_columns(text, BEAT_MARK)
	if columns.is_empty():
		return text
	var result := ""
	var copied_to := 0
	var run_start := 0
	while run_start < columns.size():
		var run_end := run_start
		while run_end + 1 < columns.size() and columns[run_end + 1] == columns[run_end] + 1:
			run_end += 1
		var before := text.substr(copied_to, columns[run_start] - copied_to)
		var kept := before.rstrip(" ")
		var after := columns[run_end] + 1
		var is_spaced := kept.length() < before.length() or text.substr(after, 1) == " "
		if is_spaced and not (result + kept).is_empty():
			kept += " "
		result += kept + "[hold=%d]" % (run_end - run_start + 1)
		copied_to = after
		while copied_to < text.length() and text[copied_to] == " ":
			copied_to += 1
		run_start = run_end + 1
	return result + text.substr(copied_to)


func _mark_as_read(character_name_text: String, final_text: String) -> void:
	if dialogic.has_subsystem('History'):
		if character:
			dialogic.History.store_simple_history_entry(final_text, event_name, {'character':character_name_text, 'character_color':character.color})
		else:
			dialogic.History.store_simple_history_entry(final_text, event_name)
		dialogic.History.mark_event_as_visited()


func _connect_signals() -> void:
	if not dialogic.Inputs.dialogic_action.is_connected(_on_dialogic_input_action):
		dialogic.Inputs.dialogic_action.connect(_on_dialogic_input_action)

		dialogic.Inputs.auto_skip.toggled.connect(_on_auto_skip_enable)

	if not dialogic.Inputs.auto_advance.autoadvance.is_connected(_on_dialogic_input_autoadvance):
		dialogic.Inputs.auto_advance.autoadvance.connect(_on_dialogic_input_autoadvance)


## If the event is done, this method can clean-up signal connections.
func _disconnect_signals() -> void:
	if dialogic.Inputs.dialogic_action.is_connected(_on_dialogic_input_action):
		dialogic.Inputs.dialogic_action.disconnect(_on_dialogic_input_action)
	if dialogic.Inputs.auto_advance.autoadvance.is_connected(_on_dialogic_input_autoadvance):
		dialogic.Inputs.auto_advance.autoadvance.disconnect(_on_dialogic_input_autoadvance)
	if dialogic.Inputs.auto_skip.toggled.is_connected(_on_auto_skip_enable):
		dialogic.Inputs.auto_skip.toggled.disconnect(_on_auto_skip_enable)


## The pace provider's start of the section after this one, or -1 without a provider.
func _get_next_section_start() -> float:
	if not dialogic.has_subsystem(DialogicPaceProvider.SUBSYSTEM_NAME):
		return -1.0
	var provider := dialogic.get_subsystem(DialogicPaceProvider.SUBSYSTEM_NAME) as DialogicPaceProvider
	return provider.get_next_section_start() if provider else -1.0


## Holds a finished section of a sliced voiced line until the voice reaches the next
## section or a press advances. A voice that stops first leaves the line waiting for input.
func _hold_voiced_section() -> void:
	var held := [true]
	var release := func() -> void: held[0] = false
	advance.connect(release, CONNECT_ONE_SHOT)
	while held[0] and dialogic.Voice.is_running() and dialogic.Voice.voice_player.get_playback_position() < _next_section_start:
		await dialogic.get_tree().process_frame
	if advance.is_connected(release):
		advance.disconnect(release)
		if not dialogic.Voice.is_running():
			await advance


## A press past a voiced section: a sliced line's voice seeks to the next section, any other
## voiced line's voice stops.
func _cut_voice() -> void:
	if voice.is_empty() or not dialogic.has_subsystem('Voice'):
		return
	if _next_section_start >= 0:
		if dialogic.Voice.voice_player.playing:
			dialogic.Voice.voice_player.seek(_next_section_start)
	else:
		dialogic.Voice.stop_audio()


## Whether the line has a voice, by its own reference or a Voice event before it.
func _is_voiced() -> bool:
	if not voice.is_empty():
		return true
	return dialogic.has_subsystem('Voice') and dialogic.Voice.is_voiced(dialogic.current_event_idx)


## Tries to play the voice clip for the current line.
func _try_play_current_line_voice() -> void:
	# If Auto-Skip is enabled and we skip voice clips, we don't want to play.
	if (dialogic.Inputs.auto_skip.enabled
	and dialogic.Inputs.auto_skip.skip_voice):
		return

	# Plays the audio region for the current line.
	if (dialogic.has_subsystem('Voice')
	and dialogic.Voice.is_voiced(dialogic.current_event_idx)):
		dialogic.Voice.play_voice()


func _on_dialogic_input_action() -> void:
	match state:
		States.REVEALING:
			if dialogic.Text.is_text_reveal_skippable():
				# A voiced line's first press completes the section; its voice plays on.
				dialogic.Text.skip_text_reveal(not voice.is_empty())
				dialogic.Inputs.stop_timers()
		_:
			if dialogic.Inputs.manual_advance.is_enabled():
				_cut_voice()
				advance.emit()
				dialogic.Inputs.stop_timers()


func _on_dialogic_input_autoadvance() -> void:
	if state == States.IDLE or state == States.DONE:
		advance.emit()


func _on_auto_skip_enable(enabled: bool) -> void:
	if not enabled:
		return

	match state:
		States.DONE:
			await dialogic.Inputs.start_autoskip_timer()

			# If Auto-Skip is still enabled, advance the text.
			if dialogic.Inputs.auto_skip.enabled:
				advance.emit()

		States.REVEALING:
			dialogic.Text.skip_text_reveal()

#endregion


#region INITIALIZE
################################################################################

func _init() -> void:
	event_name = "Text"
	event_description = "Displays text. Can be said by a character. Can contain all kinds of bbcode, text effects or variables."
	set_default_color('Color1')
	event_category = "Write"
	event_sorting_index = 0
	help_page_path = "https://docs.dialogic.pro/writing-texts.html"



#region SAVING/LOADING
################################################################################

func to_text() -> String:
	var result := text.replace('\n', '\\\n').strip_edges(false).trim_suffix("\\")
	result = escape_colons_outside_tags(result)
	if result.is_empty():
		result = "<Empty Text Event>"

	var bubble := ""
	if bubble_style != BubbleStyle.SPEECH:
		bubble = " [bubble=" + BUBBLE_STYLE_NAMES[bubble_style] + "]"
	if not voice.is_empty():
		bubble += " [voice=" + voice + "]"
	if character or character_identifier:
		var name := character_identifier
		if character:
			name = character.get_identifier()
		if name.count(" ") > 0:
			name = '"' + name + '"'
		if not portrait.is_empty():
			result =  name+" ("+portrait+")"+bubble+": "+result
		else:
			result = name+bubble+": "+result
	elif not bubble.is_empty():
		result = "_"+bubble+": "+result
	for event in DialogicResourceUtil.get_event_cache():
		if not event is DialogicTextEvent and event.is_valid_event(result):
			result = '\\'+result
			break

	return result


func from_text(string:String) -> void:
	# Load default character
	# This is only of relevance if the default has been overriden (usually not)
	character = DialogicResourceUtil.get_character_resource(character_identifier)

	var result := regex.search(string.trim_prefix('\\'))

	if result.get_string('portrait'):
		portrait = result.get_string('portrait').strip_edges().trim_prefix('(').trim_suffix(')')

	bubble_style = BubbleStyle.SPEECH
	var bubble_name := result.get_string('bubble').to_lower()
	if not bubble_name.is_empty():
		var style_index := BUBBLE_STYLE_NAMES.find(bubble_name)
		if style_index == -1:
			push_error("[Dialogic] Unknown bubble style '%s' in text event; use one of %s." % [bubble_name, ", ".join(BUBBLE_STYLE_NAMES)])
		else:
			bubble_style = style_index as BubbleStyle
	voice = result.get_string('voice')

	if result and not result.get_string('name').is_empty():
		var name := result.get_string('name').strip_edges()

		if name == '_':
			character = null
		elif "{" in name:
			## If it's an expression, we load the character in _execute.
			character_identifier = name
			character = null
		else:
			get_or_create_character(name)

	if not result:
		return

	text = result.get_string('text').replace("\\\n", "\n").replace('\\:', ':').strip_edges().trim_prefix('\\')
	if text == '<Empty Text Event>':
		text = ""


func get_or_create_character(name:String) -> void:
	character = DialogicResourceUtil.get_character_resource(name)

	if character == null:
		if Engine.is_editor_hint() == false:
			character = DialogicCharacter.new()
			character.display_name = name
			character.set_identifier(name)
			if portrait:
				if "{" in portrait:
					character.color = Color(dialogic.Expressions.execute_string(portrait))
				else:
					character.color = Color(portrait)
		else:
			character_identifier = name


func is_valid_event(_string:String) -> bool:
	return true


func is_string_full_event(string:String) -> bool:
	return !string.ends_with('\\')


# this is only here to provide a list of default values
# this way the module manager can add custom default overrides to this event.
func get_shortcode_parameters() -> Dictionary:
	return {
		#param_name 	: property_info
		"character"		: {"property": "character_identifier", "default": "", "ext_file":true},
		"portrait"		: {"property": "portrait", 				"default": ""},
	}
#endregion


#region TRANSLATIONS
################################################################################

func _get_translatable_properties() -> Array:
	return ['text']


func _get_property_original_translation(property:String) -> String:
	match property:
		'text':
			return text
	return ''


#endregion


#region EVENT EDITOR
################################################################################

# Called each time a block is built for this event; the visual editor frees and builds blocks as
# they scroll in and out of view, so the connection is made once.
func _enter_visual_editor(editor:DialogicEditor):
	if not editor.opened.is_connected(_on_editor_opened):
		editor.opened.connect(_on_editor_opened)


func _on_editor_opened() -> void:
	ui_update_needed.emit()


# The portrait picker's icon, held so each block's editor info doesn't parse it again.
static var _portrait_icon: Texture2D = null


func build_event_editor() -> void:
	if _portrait_icon == null:
		_portrait_icon = load("res://addons/dialogic/Editor/Images/Resources/portrait.svg")
	add_header_edit('character_identifier', ValueType.DYNAMIC_OPTIONS,
			{'file_extension' 	: '.dch',
			'mode'				: 2,
			'suggestions_func' 	: get_character_suggestions,
			'display_func'		: DialogicUtil.get_character_label,
			'character'			: true,
			'autofocus'			: true,
			'placeholder' 		: '(No one)'}, 'do_any_characters_exist()')
	add_header_edit('portrait', ValueType.DYNAMIC_OPTIONS,
			{'suggestions_func' : get_portrait_suggestions,
			'placeholder' 		: "(Don't change)",
			'icon' 				: _portrait_icon,
			'collapse_when_empty': true,},
			'should_show_portrait_selector()')
	add_header_edit('bubble_style', ValueType.FIXED_OPTIONS,
			{'options': [
				{'label': 'Says', 'value': BubbleStyle.SPEECH},
				{'label': 'Thinks', 'value': BubbleStyle.THOUGHT},
				{'label': 'Yells', 'value': BubbleStyle.YELL},
			]})
	# A new line focuses its speaker, so typing filters the characters; with none, its text.
	add_body_edit('text', ValueType.MULTILINE_TEXT, {'autofocus':not do_any_characters_exist(), 'inline_when_fits':true, 'dialogue':true})
	add_body_edit('voice', ValueType.SINGLELINE_TEXT, {'left_text':'Voice:', 'indicator_icon':'AudioStreamPlayer', 'indicator_leads':true,
			'placeholder':'(Unvoiced)'}, '!voice.is_empty()')


## Hidden by the project setting dialogic/text/hide_portrait_selector, for a game that changes
## portraits another way; a line that already has a portrait still shows it.
func should_show_portrait_selector() -> bool:
	if portrait.is_empty() and ProjectSettings.get_setting('dialogic/text/hide_portrait_selector', false):
		return false
	return (character and not character.portraits.is_empty() and not character.portraits.size() == 1) or \
		(not character and (character_identifier.begins_with("{") or not character_identifier.is_empty()))


func do_any_characters_exist() -> bool:
	return not DialogicResourceUtil.get_character_directory().is_empty()


func get_character_suggestions(search_text:String) -> Dictionary:
	var suggestions := DialogicUtil.get_character_suggestions(search_text, character, true, false, editor_node)
	if search_text and not search_text in suggestions:
		suggestions[search_text] = {
			"value":search_text,
			"tooltip": "A temporary character, created on the spot.",
			"editor_icon":["GuiEllipsis", "EditorIcons"]}
	return suggestions


func get_portrait_suggestions(search_text:String) -> Dictionary:
	return DialogicUtil.get_portrait_suggestions(search_text, character, true, "Don't change", true)

#endregion


#region CODE COMPLETION
################################################################################

var completion_text_character_getter_regex := RegEx.new()
var completion_text_effects := {}
func _get_code_completion(CodeCompletionHelper:Node, TextNode:TextEdit, line:String, _word:String, symbol:String) -> void:
	var line_until_caret: String = CodeCompletionHelper.get_line_untill_caret(line)

	if completion_text_character_getter_regex.get_pattern().is_empty():
		completion_text_character_getter_regex.compile("(\"[^\"]*\"|[^\\s:]*)")

	if completion_text_effects.is_empty():
		for idx in DialogicUtil.get_indexers():
			for effect in idx._get_text_effects():
				completion_text_effects[effect['command']] = effect

	if not ':' in line.substr(0, TextNode.get_caret_column()) and symbol == '(':
		var completion_character := completion_text_character_getter_regex.search(line).get_string().trim_prefix('"').trim_suffix('"')
		CodeCompletionHelper.suggest_portraits(TextNode, completion_character)

	if symbol == '[':
		suggest_bbcode(TextNode)
		for effect in completion_text_effects.values():
			if effect.get('arg', false):
				TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, effect.command, effect.command+'=', TextNode.syntax_highlighter.normal_color, TextNode.get_theme_icon("RichTextEffect", "EditorIcons"))
			else:
				TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, effect.command, effect.command, TextNode.syntax_highlighter.normal_color, TextNode.get_theme_icon("RichTextEffect", "EditorIcons"), ']')

	if line_until_caret.count("{") > line_until_caret.count("}") and symbol != " ":

		CodeCompletionHelper.suggest_variables(TextNode)

	if symbol == '=':
		if CodeCompletionHelper.get_line_untill_caret(line).ends_with('[portrait='):
			var completion_character := completion_text_character_getter_regex.search(line).get_string('name')
			CodeCompletionHelper.suggest_portraits(TextNode, completion_character, ']')


func _get_start_code_completion(CodeCompletionHelper:Node, TextNode:TextEdit) -> void:
	CodeCompletionHelper.suggest_characters(TextNode, CodeEdit.KIND_CLASS, ":?")


func suggest_bbcode(TextNode:CodeEdit):
	for i in [['b (bold)', 'b'], ['i (italics)', 'i'], ['color', 'color='], ['font size','font_size=']]:
		TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, i[0], i[1],  TextNode.syntax_highlighter.normal_color, TextNode.get_theme_icon("RichTextEffect", "EditorIcons"),)
		TextNode.add_code_completion_option(CodeEdit.KIND_CLASS, 'end '+i[0], '/'+i[1],  TextNode.syntax_highlighter.normal_color, TextNode.get_theme_icon("RichTextEffect", "EditorIcons"), ']')
	for i in [['new event', 'n'],['new event (same box)', 'n+']]:
		TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, i[0], i[1],  TextNode.syntax_highlighter.normal_color, TextNode.get_theme_icon("ArrowRight", "EditorIcons"),)

#endregion


#region SYNTAX HIGHLIGHTING
################################################################################

var text_effects := ""
var text_effects_regex := RegEx.new()
func load_text_effects() -> void:
	if text_effects.is_empty():
		for idx in DialogicUtil.get_indexers():
			for effect in idx._get_text_effects():
				text_effects+= effect['command']+'|'
		text_effects += "b|i|u|s|code|p|center|left|right|fill|n\\+|n|indent|url|img|font|font_size|opentype_features|color|bg_color|fg_color|outline_size|outline_color|table|cell|ul|ol|lb|rb|br"
	if text_effects_regex.get_pattern().is_empty():
		# The runtime's effect regex (subsystem_text.gd) plus closing tags, so [command key=value] colours too.
		text_effects_regex.compile("(?<!\\\\)\\[\\s*/?(?<command>"+text_effects+")(\\s*=\\s*(?<value>.+?)|\\s+(?<arguments>[^\\]]+?))?\\s*\\]")


var text_random_word_regex := RegEx.new()
var text_effect_color := Color('#898276')
func _get_syntax_highlighting(Highlighter:SyntaxHighlighter, dict:Dictionary, line:String) -> Dictionary:
	load_text_effects()
	if text_random_word_regex.get_pattern().is_empty():
		text_random_word_regex.compile(r"(?<!\\)\<[^\>]+(\/[^\>]*)\>")

	var result := regex.search(line)
	if not result:
		return dict
	if Highlighter.mode == Highlighter.Modes.FULL_HIGHLIGHTING:
		if result.get_string('name'):
			dict[result.get_start('name')] = {"color":Highlighter.character_name_color}
			dict[result.get_end('name')] = {"color":Highlighter.normal_color}
		if result.get_string('portrait'):
			dict[result.get_start('portrait')] = {"color":Highlighter.character_portrait_color}
			dict[result.get_end('portrait')] = {"color":Highlighter.normal_color}
		if result.get_string('bubble'):
			dict[result.get_start('bubble')] = {"color":Highlighter.character_portrait_color}
			dict[result.get_end('bubble')] = {"color":Highlighter.normal_color}
	if result.get_string('text'):

		## Color the random selection modifier
		for replace_mod_match in text_random_word_regex.search_all(result.get_string('text')):
			var color: Color = Highlighter.string_color
			color = color.lerp(Highlighter.normal_color, 0.4)
			dict[replace_mod_match.get_start()+result.get_start('text')] = {'color':Highlighter.string_color}
			var offset := 1
			for b:RegExMatch in RegEx.create_from_string(r"(\[[^\]]*\]|[^\/]|\/\/)+").search_all(replace_mod_match.get_string().trim_prefix("<").trim_suffix(">")):
				color.h = wrap(color.h+0.2, 0, 1)
				dict[replace_mod_match.get_start()+result.get_start('text')+offset] = {'color':color}
				offset += len(b.get_string())
				dict[replace_mod_match.get_start()+result.get_start('text')+offset] = {'color':Highlighter.string_color}
				offset += 1
			dict[replace_mod_match.get_end()+result.get_start('text')] = {'color':Highlighter.normal_color}

		## Color bbcode and text effects
		var effects_result := text_effects_regex.search_all(line)
		for eff in effects_result:
			var prev_color: Color = Highlighter.dict_get_color_at_column(dict, eff.get_start())
			dict[eff.get_start()] = {"color":text_effect_color.lerp(prev_color, 0.4)}
			dict[eff.get_end()] = {"color":prev_color}
		dict = Highlighter.color_region(dict, Highlighter.variable_color, line, '{', '}', result.get_start('text'))

		## Dim pause, beat and interrupt marks, so they read as beats rather than text
		var mark_columns := get_pause_mark_columns(result.get_string('text'))
		mark_columns.append_array(get_pause_mark_columns(result.get_string('text'), BEAT_MARK))
		var interrupt_column := get_interrupt_mark_column(result.get_string('text'))
		if interrupt_column >= 0:
			for i in INTERRUPT_MARK.length():
				mark_columns.append(interrupt_column + i)
		for column in mark_columns:
			var at := result.get_start('text') + column
			var prev_color: Color = Highlighter.dict_get_color_at_column(dict, at)
			dict[at] = {"color": Color(prev_color, prev_color.a * PAUSE_MARK_OPACITY)}
			dict[at + 1] = {"color": prev_color}

	return dict

#endregion
