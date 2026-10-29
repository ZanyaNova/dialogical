@tool
class_name DialogicChoiceEvent
extends DialogicEvent

## Event that allows adding choices. Needs to go after a text event (or another choices EndBranch).

enum ElseActions {HIDE=0, DISABLE=1, DEFAULT=2}
## What a question shows for a choice the player already picked once. DEFAULT takes the
## 'dialogic/choices/visited_behaviour' project setting.
enum VisitedActions {DEFAULT=0, SHOW=1, DIM=2, HIDE=3}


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
## A note naming this run of choices in the editor's group bar; empty shows "Choices". Only the
## run's first choice's is shown, and nothing reads it at runtime.
@export var group_name := ""
## An opaque cue the game runs when this run of choices appears (question_shown's 'group_cue'),
## and again when a hovered choice is left. Only the run's first choice's is used; Dialogic never
## reads it.
@export var group_cue := ""
## What this run of choices shows for choices already picked; DialogicChoiceVisits remembers
## them. Only the run's first choice's is used.
@export var visited_action := VisitedActions.DEFAULT


## UI helper
var _has_condition := false
var _has_requirement := false:
	set(value):
		_has_requirement = value
		if not value:
			requirement_uid = ""
## File name of the picked RequirementSet, for the opener field. Not serialized.
var requirement_display_name := ""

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

## A closed question (see _is_question_closed()) is passed over as if its choices weren't there.
func _execute() -> void:
	var index := dialogic.current_event_idx
	if not dialogic.Choices.is_question(index):
		return
	if dialogic.Choices.is_open_question(index):
		dialogic.current_state = dialogic.States.AWAITING_CHOICE
		dialogic.Choices.show_current_question(false)
	else:
		dialogic.Choices.pass_question(index)


## Asked of a question's first choice: whether the question is spent and is passed over without
## showing. events are the timeline's, end branches included; index is this event's.
func _is_question_closed(_events: Array, _index: int) -> bool:
	return false


## Called when the player picks this choice, before its branch runs. events are the timeline's,
## end branches included; index is this event's.
func _on_chosen(_events: Array, _index: int) -> void:
	pass


## The text that starts this event's lines. A subclass with its own prefix is told apart from a
## plain choice by it; it must be a regex literal.
func _get_line_prefix() -> String:
	return "-"


func _is_branch_starter() -> bool:
	return dialogic.Choices.is_question(dialogic.current_timeline_events.find(self))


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
	event_sorting_index = 0
	can_contain_events = true
	wants_to_group = true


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


## Whether the choice at index in events starts its run, the question's first choice: the event
## before it is not the end of another choice. events include end branches, as a timeline's do.
## A named question is a jump target: jumping to its name asks it again.
func _get_jump_target_name(events: Array, index: int) -> String:
	return group_name if starts_group(events, index) else ""


## The run's first choice holds group_name and group_cue.
static func starts_group(events: Array, index: int) -> bool:
	if index <= 0 or not events[index - 1] is DialogicEndBranchEvent:
		return true
	var depth := 0
	for i in range(index - 1, -1, -1):
		if events[i] is DialogicEndBranchEvent:
			depth += 1
		elif events[i].can_contain_events:
			depth -= 1
			if depth == 0:
				return not events[i] is DialogicChoiceEvent
	return true


## The index of the first choice of the question holding the choice at index.
static func get_question_start(events: Array, index: int) -> int:
	while not starts_group(events, index):
		index = get_opener_index(events, index - 1)
	return index


## The indexes of the choices of the question starting at first_index.
static func get_question_choices(events: Array, first_index: int) -> Array[int]:
	var choices: Array[int] = []
	var index := first_index
	while index < len(events) and events[index] is DialogicChoiceEvent:
		choices.append(index)
		index = get_end_index(events, index) + 1
	return choices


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
		"group_name"	: {"property": "group_name", 		"default": ""},
		"group_cue"		: {"property": "group_cue", 		"default": ""},
		"else"			: {"property": "else_action", 		"default": ElseActions.DEFAULT,
									"suggestions": func(): return {
										"Default"	:{'value':ElseActions.DEFAULT, 'text_alt':['default']},
										"Hide"		:{'value':ElseActions.HIDE,'text_alt':['hide'] },
										"Disable"	:{'value':ElseActions.DISABLE,'text_alt':['disable']}}},
		"alt_text"		: {"property": "disabled_text", 	"default": ""},
		"requirement"	: {"property": "requirement_uid", 	"default": ""},
		"hover"			: {"property": "hover_cue", 		"default": ""},
		"visited"		: {"property": "visited_action", 	"default": VisitedActions.DEFAULT,
									"suggestions": func(): return {
										"Default"	:{'value':VisitedActions.DEFAULT, 'text_alt':['default']},
										"Show"		:{'value':VisitedActions.SHOW, 'text_alt':['show']},
										"Dim"		:{'value':VisitedActions.DIM, 'text_alt':['dim']},
										"Hide"		:{'value':VisitedActions.HIDE, 'text_alt':['hide']}}},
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
	add_group_edit("group_name", ValueType.SINGLELINE_TEXT, {
			"placeholder": "Choices",
			"autofocus": true,
			"enter_focuses": "text",
			"jump_target": true,
			"tooltip": "A name for this group of choices. Jumps can target it to ask the question again."})
	# The cue fields only mean something to a game that registers chip providers; others never see them.
	var has_cues := DialogicChipRegistry.has_providers()
	if has_cues:
		# Shown in the bar only when set; edited in the run's first choice's properties.
		add_group_edit("group_cue", ValueType.MULTILINE_TEXT, {
				"single_line": true,
				"read_only": true,
				"tooltip": "A cue the game runs when these choices appear (e.g. a camera); leaving a hovered choice returns to it."},
				"!group_cue.is_empty()")
	# A line, as a text event's: in the header while it fits there, wrapping in the body beyond.
	add_body_edit("text", ValueType.MULTILINE_TEXT, {'autofocus':true, 'inline_when_fits':true, 'dialogue':true,
			'no_line_breaks':true})
	add_body_edit("", ValueType.LABEL, {"text":"Condition:"})
	add_body_edit("_has_condition", ValueType.BOOL_BUTTON, {"editor_icon":["Add", "EditorIcons"], "tooltip":"Add Condition"}, "not _has_condition")
	add_body_edit("condition", ValueType.CONDITION, {"indicator": "?"}, "_has_condition")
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
	add_body_edit("visited_action", ValueType.FIXED_OPTIONS, {'left_text':'Picked before:',
		'group_starter_only': true,
		'tooltip': "What these choices show for one the player already picked. Default follows the Choices settings.",
		'options': [
			{'label': 'Default', 'value': VisitedActions.DEFAULT},
			{'label': 'Show', 'value': VisitedActions.SHOW},
			{'label': 'Dim', 'value': VisitedActions.DIM},
			{'label': 'Hide', 'value': VisitedActions.HIDE},
		]})
	add_body_line_break()
	if has_cues:
		add_body_edit("group_cue", ValueType.MULTILINE_TEXT, {
				"single_line": true,
				"left_text": "Group cue:",
				"indicator": "📷",
				"group_starter_only": true,
				"tooltip": "A cue the game runs when these choices appear (e.g. a camera); leaving a hovered choice returns to it."})
		add_body_line_break()
		add_body_edit("hover_cue", ValueType.MULTILINE_TEXT, {
				"single_line": true,
				"left_text": "Hover:",
				"indicator": "~",
				"placeholder": "(None)",
				"tooltip": "A cue the game runs while this choice is hovered or focused (e.g. a camera)."})
		add_body_line_break()
	add_body_edit("extra_data", ValueType.DICTIONARY, {"left_text":"Extra Data:", "indicator":"+"})


func allow_alt_text() -> bool:
	return (_has_condition or _has_requirement) and (
		else_action == ElseActions.DISABLE or
		(else_action == ElseActions.DEFAULT and
		ProjectSettings.get_setting("dialogic/choices/def_false_behaviour", 0) == 1))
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
