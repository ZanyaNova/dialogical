@tool
class_name DialogicChoiceEvent
extends DialogicEvent

## One choice of a question (DialogicQuestionEvent, its parent): its text, the condition and
## requirement that allow it, and the events that play when it is picked. What belongs to the
## question as a whole lives on the question.

enum ElseActions {HIDE=0, DISABLE=1, DEFAULT=2}

## Project setting naming the character (by identifier) who says a picked choice, as a line in
## its bubble_style, before its branch plays. Empty leaves picked choices unsaid.
const SAID_SPEAKER_SETTING := 'dialogic/choices/said_speaker'
## Project setting for the share of an ordinary line's time a said choice takes, its reveal and
## its hold both, at the player's own text speed and auto-advance delay. The player has read it.
const SAID_PACE_RATIO_SETTING := 'dialogic/choices/said_pace_ratio'
## Project setting for a game whose choice buttons tell players what unlocked a choice from its
## Requirement: a condition can't be told that way, so it gets a warning badge. Off by default.
const WARN_ON_CONDITIONS_SETTING := 'dialogic/choices/warn_on_conditions'


### Settings
## The text that is displayed on the choice button. One line: the timeline stores a choice on one,
## so line breaks become spaces.
@export var text := "":
	set(value):
		text = value.replace("\n", " ")
## If not empty this condition will determine if this choice is active.
@export var condition := ""
## Determines what happens if  [condition] is false. Default will use the action set in the settings.
@export var else_action := ElseActions.DEFAULT
## The text that is displayed if [condition] is false and [else_action] is Disable.
## If empty [text] will be used for disabled button as well.
@export var disabled_text := ""
## A dictionary that can be filled with arbitrary information
## This can then be interpreted by a custom choice layer
@export var extra_data := {}
## UID of a requirement (a RequirementSet) that must pass, alongside [condition], for this choice
## to be active; DialogicChoiceRequirements judges it. A failing one takes [else_action].
@export var requirement_uid := "":
	set(value):
		requirement_uid = _normalize_to_uid(value)
		requirement_display_name = _get_requirement_label()
		ui_update_needed.emit()
## An opaque cue the game runs while this choice is hovered or focused, handed over by
## the Choices subsystem's choice_hovered signal. Dialogic never reads it; a chip field edits it.
@export var hover_cue := ""
## In an exploring question, moves on past it after this choice's branch instead of asking again.
@export var exits := false
## How the picked choice is said when the Choices subsystem plays it as a line (see
## 'dialogic/choices/said_speaker'), and the label prefix its button shows.
@export var bubble_style := DialogicTextEvent.BubbleStyle.SPEECH
## Whether the picked choice plays as the said_speaker's line. Off for an action the character
## doesn't say or think: it goes straight into its branch.
@export var said := true


## UI helper
var _has_condition := false
var _has_requirement := false:
	set(value):
		_has_requirement = value
		if not value:
			requirement_uid = ""
## File name of the picked RequirementSet, for the opener field. Not serialized.
var requirement_display_name := ""
## The question this choice sits in, set by the visual editor's row model so the choice shows its
## question's mode color. Not serialized.
var editor_question: DialogicQuestionEvent = null


func _get_hue_shift() -> float:
	if editor_question and editor_question.explores:
		return DialogicUtil.get_explore_hue_shift()
	return 0.0

#endregion

## Parses a choice line. Built once per line prefix, so a subclass with its own
## _get_line_prefix() parses its own lines. The shortcode may hold bracketed values: chip fields
## store shortcodes, unescaped.
var regex: RegEx:
	get:
		var prefix := _get_line_prefix()
		if not _regex_by_prefix.has(prefix):
			_regex_by_prefix[prefix] = RegEx.create_from_string(prefix + r' (?<text>(?>\\\||(?(?=.*\|)[^|]|(?!\[if)[^|]))*)\|?\s*(\[if(?<condition>([^\]\[]|\[[^\]]*\])+)\])?\s*(\[(?<shortcode>([^\]\[]|\[[^\]]*\])*)\])?')
		return _regex_by_prefix[prefix]

static var _regex_by_prefix: Dictionary[String, RegEx] = {}

#region EXECUTION
################################################################################

## Its question shows it and runs its branch from the event after it, so a choice is only reached
## outside a question, which loading the timeline never leaves.
func _execute() -> void:
	push_error("[Dialogic] Choice '%s' was reached outside a question." % text)
	finish()


## The question a run of this choice is wrapped in when it has none (DialogicTimeline.process()).
## A choice kind whose question differs returns its own.
func _create_question() -> DialogicQuestionEvent:
	return DialogicQuestionEvent.new()


## Takes what every choice kind shares from other, when its question swaps kinds.
func copy_choice_from(other: DialogicChoiceEvent) -> void:
	text = other.text
	condition = other.condition
	_has_condition = other._has_condition
	else_action = other.else_action
	disabled_text = other.disabled_text
	extra_data = other.extra_data.duplicate()
	requirement_uid = other.requirement_uid
	hover_cue = other.hover_cue
	bubble_style = other.bubble_style
	said = other.said
	exits = other.exits
	empty_lines_above = other.empty_lines_above


## Called when the player picks this choice, before its branch runs. events are the timeline's,
## end branches included; index is this event's.
func _on_chosen(_events: Array, _index: int) -> void:
	pass


## The text that starts this event's lines. A subclass with its own prefix is told apart from a
## plain choice by it; it must be a regex literal.
func _get_line_prefix() -> String:
	return "-"


## An exploring question asks again once the branch ends, unless this choice exits it.
func _get_branch_return_index(events: Array, index: int) -> int:
	if exits:
		return -1
	var question_index := DialogicQuestionEvent.get_question_index(events, index)
	if question_index >= 0 and (events[question_index] as DialogicQuestionEvent).explores:
		return question_index
	return -1


## A picked choice's branch ends past its siblings: only its question starts the branch.
func _is_branch_starter() -> bool:
	return false


## The picker gives a res:// path; the UID survives the file moving. A file without a UID yet
## keeps its path.
static func _normalize_to_uid(value: String) -> String:
	if not value.begins_with("res://"):
		return value
	var uid := ZUtils.get_resource_uid_from_path(value)
	return value if uid.is_empty() else String(uid)


func _get_requirement_label() -> String:
	if requirement_uid.is_empty():
		return ""
	if requirement_uid.begins_with("res://"):
		return ZUtils.get_file_name_from_path(requirement_uid)
	var id := ResourceUID.text_to_id(requirement_uid)
	if id == ResourceUID.INVALID_ID or not ResourceUID.has_id(id):
		return "(missing!)"
	return ZUtils.get_file_name_from_path(ResourceUID.get_id_path(id))

#endregion


#region INITIALIZE
################################################################################

func _init() -> void:
	event_name = "Choice"
	event_description = "Shows a clickable option. Should be grouped together with other choices. Contains events that are played when chosen. Can have a condition."
	set_default_color('Color3')
	event_category = "Branch"
	event_sorting_index = 1
	can_contain_events = true


# return a control node that should show on the END BRANCH node
func _get_end_branch_control() -> Control:
	var path: String = get_script().resource_path
	if not _end_control_scenes.has(path):
		var scene_path := path.get_base_dir().path_join('ui_choice_end.tscn')
		if not ResourceLoader.exists(scene_path):
			scene_path = CHOICE_END_SCENE_PATH
		_end_control_scenes[path] = load(scene_path)
	return _end_control_scenes[path].instantiate()


const CHOICE_END_SCENE_PATH := "res://addons/dialogic/Modules/Choice/ui_choice_end.tscn"

# Held once loaded, so each end marker doesn't parse the scene again. Keyed by script path: a
# subclass in another folder shares this static and uses its own folder's scene, or this one's.
static var _end_control_scenes: Dictionary[String, PackedScene] = {}


func _get_group_summary() -> String:
	return text.strip_edges()


## Whether the choice at index in events is the first of a run of choices: the event before it
## is not the end of another choice. events include end branches, as a timeline's do.
static func starts_run(events: Array, index: int) -> bool:
	if index <= 0 or not events[index - 1] is DialogicEndBranchEvent:
		return true
	return not events[get_opener_index(events, index - 1)] is DialogicChoiceEvent


## The index of the branching event whose branch holds index; -1 at the top level.
static func get_parent_index(events: Array, index: int) -> int:
	var depth := 0
	for i in range(index - 1, -1, -1):
		if events[i] is DialogicEndBranchEvent:
			depth += 1
		elif events[i].can_contain_events:
			if depth == 0:
				return i
			depth -= 1
	return -1


## The index of the end branch closing the branching event at opener_index.
static func get_end_index(events: Array, opener_index: int) -> int:
	var depth := 0
	for i in range(opener_index + 1, len(events)):
		if events[i] is DialogicEndBranchEvent:
			if depth == 0:
				return i
			depth -= 1
		elif events[i].can_contain_events:
			depth += 1
	return len(events)


## The index of the branching event the end branch at end_index closes.
static func get_opener_index(events: Array, end_index: int) -> int:
	var depth := 0
	for i in range(end_index, -1, -1):
		if events[i] is DialogicEndBranchEvent:
			depth += 1
		elif events[i].can_contain_events:
			depth -= 1
			if depth == 0:
				return i
	return -1


## The index of the nearest choice whose branch holds index, through any other branching events
## between; -1 at the top level.
static func get_enclosing_choice(events: Array, index: int) -> int:
	var depth := 0
	for i in range(index - 1, -1, -1):
		if events[i] is DialogicEndBranchEvent:
			depth += 1
		elif events[i].can_contain_events:
			if depth > 0:
				depth -= 1
			elif events[i] is DialogicChoiceEvent:
				return i
	return -1
#endregion


#region SAVING/LOADING
################################################################################

func to_text() -> String:
	var result_string := ""

	result_string = _get_line_prefix() + " " + text.strip_edges()
	var shortcode := store_to_shortcode_parameters()
	if (condition and _has_condition) or shortcode or extra_data:
		result_string += " |"
	if condition and _has_condition:
		result_string += " [if " + condition + "]"

	if shortcode or extra_data:
		result_string += " [" + shortcode
		if extra_data:
			var extra_data_string := ""
			for i in extra_data:
				extra_data_string += " " + i + '="' + value_to_string(extra_data[i]) + '"'
			if shortcode:
				result_string += " "
			result_string += extra_data_string.strip_edges()
		result_string += "]"

	return result_string


func from_text(string:String) -> void:
	var result := regex.search(string.strip_edges())
	if result == null:
		return
	text = result.get_string('text').strip_edges()
	condition = result.get_string('condition').strip_edges()
	_has_condition = not condition.is_empty()
	if result.get_string('shortcode'):
		load_from_shortcode_parameters(result.get_string("shortcode"))
		var shortcode := parse_shortcode_parameters(result.get_string('shortcode'))
		# Whatever no parameter claims is extra data; a subclass's own parameters are claimed too.
		for key: String in get_shortcode_parameters():
			shortcode.erase(key)
		# Unescaped as load_from_shortcode_parameters() does, so re-saving keeps the value.
		for key: String in shortcode:
			shortcode[key] = String(shortcode[key]).replace('\\"', '"')
		extra_data = shortcode
	_has_requirement = not requirement_uid.is_empty()


func get_shortcode_parameters() -> Dictionary:
	return {
		"else"			: {"property": "else_action", 		"default": ElseActions.DEFAULT,
									"suggestions": func(): return {
										"Default"	:{'value':ElseActions.DEFAULT, 'text_alt':['default']},
										"Hide"		:{'value':ElseActions.HIDE,'text_alt':['hide'] },
										"Disable"	:{'value':ElseActions.DISABLE,'text_alt':['disable']}}},
		"alt_text"		: {"property": "disabled_text", 	"default": ""},
		"requirement"	: {"property": "requirement_uid", 	"default": ""},
		"hover"			: {"property": "hover_cue", 		"default": ""},
		"exit"			: {"property": "exits", 			"default": false},
		"bubble"		: {"property": "bubble_style", 		"default": DialogicTextEvent.BubbleStyle.SPEECH,
									"suggestions": func(): return {
										"Says"	:{'value':DialogicTextEvent.BubbleStyle.SPEECH, 'text_alt':['speech']},
										"Thinks":{'value':DialogicTextEvent.BubbleStyle.THOUGHT, 'text_alt':['thought']},
										"Yells"	:{'value':DialogicTextEvent.BubbleStyle.YELL, 'text_alt':['yell']}}},
		"said"			: {"property": "said", 				"default": true},
		"extra_data"	: {"property": "extra_data", 		"default": {}, "custom_stored":true},
		}


## A subclass is tested before this event (DialogicResourceUtil.update_event_cache()), so its
## own prefix claims its lines first.
func is_valid_event(string:String) -> bool:
	return string.strip_edges().begins_with(_get_line_prefix())

#endregion

#region TRANSLATIONS
################################################################################

func _get_translatable_properties() -> Array:
	return ['text', 'disabled_text']


func _get_property_original_translation(property:String) -> String:
	match property:
		'text':
			return text
		'disabled_text':
			return disabled_text
	return ''
#endregion


#region EDITOR REPRESENTATION
################################################################################

func build_event_editor() -> void:
	# The cue field only means something to a game whose chip provider says so; others never see it.
	var has_cues := DialogicChipRegistry.has_choice_cues()
	# A line, as a text event's: in the header while it fits there, wrapping in the body beyond.
	add_body_edit("text", ValueType.MULTILINE_TEXT, {'autofocus':true, 'inline_when_fits':true, 'dialogue':true,
			'no_line_breaks':true})
	add_body_edit("", ValueType.LABEL, {"text":"Condition:"})
	add_body_edit("_has_condition", ValueType.BOOL_BUTTON, {"editor_icon":["Add", "EditorIcons"], "tooltip":"Add Condition"}, "not _has_condition")
	add_body_edit("condition", ValueType.CONDITION, {"indicator": "?"}, "_has_condition")
	add_body_edit("condition", ValueType.CUSTOM, {
			"path": "res://addons/zanya_game_core/dialogue/dialogic/field_warning_badge.tscn",
			"tooltip": "Players can't be shown why a condition unlocked this choice. Gate it with a Requirement instead, whose relationship and flag lines the choice's unlock icon lists."},
			"warns_on_condition()")
	add_body_edit("_has_condition", ValueType.BOOL_BUTTON, {"editor_icon":["Remove", "EditorIcons"], "tooltip":"Remove Condition"}, "_has_condition")
	add_body_line_break()
	add_body_edit("", ValueType.LABEL, {"text":"Requirement:"})
	add_body_edit("_has_requirement", ValueType.BOOL_BUTTON, {"editor_icon":["Add", "EditorIcons"], "tooltip":"Add RequirementSet"}, "not _has_requirement")
	add_body_edit("requirement_uid", ValueType.FILE, {
			"file_filter": "*.tres",
			"placeholder": "Pick a RequirementSet .tres",
			"indicator": "!",
			"indicator_label": "Requirement"}, "_has_requirement")
	add_body_edit("requirement_display_name", ValueType.CUSTOM, {
			"path": "res://addons/zanya_game_core/dialogue/dialogic/field_resource_opener.tscn"},
			"not requirement_uid.is_empty()")
	add_body_edit("_has_requirement", ValueType.BOOL_BUTTON, {"editor_icon":["Remove", "EditorIcons"], "tooltip":"Remove RequirementSet"}, "_has_requirement")
	add_body_line_break()
	add_body_edit("else_action", ValueType.FIXED_OPTIONS, {'left_text':'Else:', 'indicator':'¬',
		'options': [
			{
				'label': 'Default',
				'value': ElseActions.DEFAULT,
			},
			{
				'label': 'Hide',
				'value': ElseActions.HIDE,
			},
			{
				'label': 'Disable',
				'value': ElseActions.DISABLE,
			}
		]}, '_has_condition or _has_requirement')
	add_body_edit("disabled_text", ValueType.SINGLELINE_TEXT, {
			'left_text':'Disabled text:',
			'indicator':'"',
			'placeholder':'(Empty for same)'}, 'allow_alt_text()')
	add_body_line_break()
	if has_cues:
		add_body_edit("hover_cue", ValueType.MULTILINE_TEXT, {
				"single_line": true,
				"left_text": "Hover:",
				"indicator": "~",
				"placeholder": "(None)",
				"tooltip": "A cue the game runs while this choice is hovered or focused (e.g. a camera)."})
		add_body_line_break()
	add_body_edit("said", ValueType.BOOL, {"left_text":"Said:", "indicator":"∅",
			"tooltip":"Plays the picked choice as the player character's line before its branch. Off for an action they don't say or think."},
			"has_said_speaker()")
	add_body_edit("bubble_style", ValueType.FIXED_OPTIONS, {'left_text':'as:' if has_said_speaker() else 'Said as:', 'indicator':'»', 'indicator_label':'Said as',
		'tooltip':"How the picked choice is said, when the project plays picked choices as lines.",
		'options': [
			{'label': 'Says', 'value': DialogicTextEvent.BubbleStyle.SPEECH},
			{'label': 'Thinks', 'value': DialogicTextEvent.BubbleStyle.THOUGHT},
			{'label': 'Yells', 'value': DialogicTextEvent.BubbleStyle.YELL},
		]})
	add_body_line_break()
	add_body_edit("exits", ValueType.BOOL, {"left_text":"Exits:", "indicator":"⇥",
			"tooltip":"In an Explore question: moves on past the question after this choice instead of asking again."})
	add_body_line_break()
	add_body_edit("extra_data", ValueType.DICTIONARY, {"left_text":"Extra Data:", "indicator":"+"})


func allow_alt_text() -> bool:
	return (_has_condition or _has_requirement) and (
		else_action == ElseActions.DISABLE or
		(else_action == ElseActions.DEFAULT and
		ProjectSettings.get_setting("dialogic/choices/def_false_behaviour", 0) == 1))


## Whether the project plays picked choices as lines, so [member said] means something.
func has_said_speaker() -> bool:
	return not str(ProjectSettings.get_setting(SAID_SPEAKER_SETTING, "")).is_empty()


func warns_on_condition() -> bool:
	return _has_condition and ProjectSettings.get_setting(WARN_ON_CONDITIONS_SETTING, false)
#endregion


#region  CODE COMPLETION
################################################################################

func _get_code_completion(CodeCompletionHelper:Node, TextNode:TextEdit, line:String, _word:String, symbol:String) -> void:
	line = CodeCompletionHelper.get_line_untill_caret(line)

	if !'[if' in line:
		if symbol == '{':
			CodeCompletionHelper.suggest_variables(TextNode)
		return

	if symbol == '[':
		if !'[if' in line and line.count('[') - line.count(']') == 1:
			TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, 'if', 'if ', TextNode.syntax_highlighter.code_flow_color)
		elif '[if' in line:
			TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, 'else', 'else="', TextNode.syntax_highlighter.code_flow_color)
	if symbol == ' ' and '[else' in line:
		TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, 'alt_text', 'alt_text="', event_color.lerp(TextNode.syntax_highlighter.normal_color, 0.5))
	elif symbol == '{':
		CodeCompletionHelper.suggest_variables(TextNode)
	if (symbol == '=' or symbol == '"') and line.count('[') > 1 and !'" ' in line:
		TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, 'default', "default", event_color.lerp(TextNode.syntax_highlighter.normal_color, 0.5), null, '"')
		TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, 'hide', "hide", event_color.lerp(TextNode.syntax_highlighter.normal_color, 0.5), null, '"')
		TextNode.add_code_completion_option(CodeEdit.KIND_MEMBER, 'disable', "disable", event_color.lerp(TextNode.syntax_highlighter.normal_color, 0.5), null, '"')
#endregion


#region  SYNTAX HIGHLIGHTING
################################################################################

func _get_syntax_highlighting(Highlighter:SyntaxHighlighter, dict:Dictionary, line:String) -> Dictionary:
	var result := regex.search(line)

	dict[0] = {'color':event_color}

	if not result:
		return dict

	var condition_begin := result.get_start("condition")
	var condition_end := result.get_end("condition")

	var shortcode_begin := result.get_start("shortcode")

	dict = Highlighter.color_region(dict, event_color.lerp(Highlighter.variable_color, 0.5), line, '{','}', 0, condition_begin, event_color)

	if condition_begin > 0:
		var from := line.find('[if')
		dict[from] = {"color":Highlighter.normal_color}
		dict[from+1] = {"color":Highlighter.code_flow_color}
		dict[condition_begin] = {"color":Highlighter.normal_color}
		dict = Highlighter.color_condition(dict, line, condition_begin, condition_end)
	if shortcode_begin:
		dict = Highlighter.color_shortcode_content(dict, line, shortcode_begin, 0, event_color)
	return dict
#endregion
