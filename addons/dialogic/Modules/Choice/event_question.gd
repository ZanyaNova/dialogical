@tool
class_name DialogicQuestionEvent
extends DialogicEvent

## A question: the choices the player picks from, as its children. It holds what belongs to the
## question as a whole (its name, cue and Picked before), so no choice stands in for the rest.
## Reached, it shows its choices; a closed or exhausted question is passed over.
## A run of choices with no question line (upstream's format) is wrapped in one when the timeline
## loads (DialogicTimeline.process()), so every choice has a question.

## What a question shows for a choice the player already picked once. DEFAULT takes the
## 'dialogic/choices/visited_behaviour' project setting.
enum VisitedActions {DEFAULT=0, SHOW=1, DIM=2, HIDE=3}

const LINE_PREFIX := "?"
## The bar's Mode field. Picking a kind there swaps the question and its choices for that kind
## (DialogicVisualTimelineEditor.set_question_kind()), so it never sets a property.
const KIND_PROPERTY := "kind_word"


### Settings
## Names the question in the editor and makes it a jump target: jumping to it asks it again.
@export var name := ""
## An opaque cue the game runs when the choices appear (question_shown's 'cue'), and again when a
## hovered choice is left. Dialogic never reads it; a chip field edits it.
@export var cue := ""
## What this question shows for choices already picked; DialogicChoiceVisits remembers them.
@export var visited_action := VisitedActions.DEFAULT
## The kind the Mode field shows: _get_mode_word().
var kind_word: String:
	get:
		return _get_mode_word()

## Parses a question line: "?", then an optional name, then an optional shortcode after "|".
## The shortcode may hold bracketed values: chip fields store shortcodes, unescaped.
static var _regex := RegEx.create_from_string(r'^\?(?<name>[^|\[]*)\|?\s*(\[(?<shortcode>([^\]\[]|\[[^\]]*\])*)\])?\s*$')


#region EXECUTION
################################################################################

func _execute() -> void:
	var index := dialogic.current_event_idx
	if dialogic.Choices.is_open_question(index):
		dialogic.current_state = dialogic.States.AWAITING_CHOICE
		dialogic.Choices.show_current_question(false)
	else:
		dialogic.Choices.pass_question(index)


## Whether the question is spent and is passed over without showing. events are the timeline's,
## end branches included; index is this event's.
func _is_question_closed(_events: Array, _index: int) -> bool:
	return false


func _is_branch_starter() -> bool:
	return true

#endregion


#region STRUCTURE
################################################################################

## The indexes of the choices of the question at question_index, in order.
static func get_choices(events: Array, question_index: int) -> Array[int]:
	var choices: Array[int] = []
	var index := question_index + 1
	while index < len(events) and events[index] is DialogicChoiceEvent:
		choices.append(index)
		index = DialogicChoiceEvent.get_end_index(events, index) + 1
	return choices


## The index of the question holding the choice at choice_index; -1 for a choice outside one.
static func get_question_index(events: Array, choice_index: int) -> int:
	var parent := DialogicChoiceEvent.get_parent_index(events, choice_index)
	return parent if parent >= 0 and events[parent] is DialogicQuestionEvent else -1


func _get_jump_target_name(_events: Array, _index: int) -> String:
	return name


## A new choice for this question, as the editor adds one. A question kind whose choices differ
## returns its own.
func _create_choice() -> DialogicChoiceEvent:
	return DialogicChoiceEvent.new()


## The registered question kinds, a plain question first: one of each script in the event cache.
static func get_kinds() -> Array[DialogicQuestionEvent]:
	var kinds: Array[DialogicQuestionEvent] = []
	for event: DialogicEvent in DialogicResourceUtil.get_event_cache():
		if event is DialogicQuestionEvent:
			kinds.append(event as DialogicQuestionEvent)
	kinds.sort_custom(func(a: DialogicQuestionEvent, b: DialogicQuestionEvent) -> bool:
			return a._get_mode_word().is_empty() and not b._get_mode_word().is_empty())
	return kinds


## Takes what every question kind shares from other, when one kind is swapped for another.
func copy_question_from(other: DialogicQuestionEvent) -> void:
	name = other.name
	cue = other.cue
	visited_action = other.visited_action
	empty_lines_above = other.empty_lines_above


## The mode word saved as mode="…"; empty for a plain question. A subclass that is a mode of its
## own returns its word, and claims the lines that carry it (is_valid_event()).
func _get_mode_word() -> String:
	return ""

#endregion


#region INITIALIZE
################################################################################

func _init() -> void:
	event_name = "Question"
	event_description = "Asks the player to pick one of its choices; each choice holds what plays when picked."
	set_default_color('Color3')
	event_category = "Branch"
	event_sorting_index = 0
	can_contain_events = true


## By path, so a subclass in another folder shows it too.
func _get_icon() -> Resource:
	return load("res://addons/dialogic/Modules/Choice/icon_choice_group.svg")

#endregion


#region SAVING/LOADING
################################################################################

func to_text() -> String:
	var result := LINE_PREFIX
	if not name.strip_edges().is_empty():
		result += " " + name.strip_edges()
	var shortcode := store_to_shortcode_parameters()
	if not _get_mode_word().is_empty():
		shortcode = ('mode="%s" %s' % [_get_mode_word(), shortcode]).strip_edges()
	if shortcode:
		result += " | [" + shortcode + "]"
	return result


func from_text(string: String) -> void:
	var result := _regex.search(string.strip_edges())
	if result == null:
		return
	name = result.get_string('name').strip_edges()
	if result.get_string('shortcode'):
		load_from_shortcode_parameters(result.get_string('shortcode'))


func get_shortcode_parameters() -> Dictionary:
	return {
		"cue"		: {"property": "cue", 				"default": ""},
		"visited"	: {"property": "visited_action", 	"default": VisitedActions.DEFAULT,
									"suggestions": func(): return {
										"Default"	:{'value':VisitedActions.DEFAULT, 'text_alt':['default']},
										"Show"		:{'value':VisitedActions.SHOW, 'text_alt':['show']},
										"Dim"		:{'value':VisitedActions.DIM, 'text_alt':['dim']},
										"Hide"		:{'value':VisitedActions.HIDE, 'text_alt':['hide']}}},
		}


## "?" alone, or followed by a space or "|": a speakerless line like "?!" stays text. A subclass is
## tested first (DialogicResourceUtil.update_event_cache()) and claims its mode's lines.
func is_valid_event(string: String) -> bool:
	var stripped := string.strip_edges()
	return stripped == LINE_PREFIX or stripped.begins_with(LINE_PREFIX + " ") or stripped.begins_with(LINE_PREFIX + "|")


## Whether string is a question line saved with mode="word".
static func has_mode_word(string: String, word: String) -> bool:
	var result := _regex.search(string.strip_edges())
	return result != null and ('mode="%s"' % word) in result.get_string('shortcode')

#endregion


#region EDITOR REPRESENTATION
################################################################################

## Every field sits in the bar, the question's whole row (DialogicEventBlock.update_group_bar()).
func build_event_editor() -> void:
	add_group_edit("name", ValueType.SINGLELINE_TEXT, {
			"placeholder": "Choices",
			"autofocus": true,
			"jump_target": true,
			"tooltip": "A name for this question. Jumps can target it to ask the question again."})
	# The cue field only means something to a game that registers chip providers; others never see it.
	if DialogicChipRegistry.has_providers():
		add_group_edit("cue", ValueType.MULTILINE_TEXT, {
				"single_line": true,
				"placeholder": "📷",
				"tooltip": "A cue the game runs when these choices appear (e.g. a camera); leaving a hovered choice returns to it."})
	var kind_options := []
	for kind in get_kinds():
		var word := kind._get_mode_word()
		kind_options.append({'label': "Branch" if word.is_empty() else word.capitalize(), 'value': word})
	if kind_options.size() > 1:
		add_group_edit(KIND_PROPERTY, ValueType.FIXED_OPTIONS, {
			'tooltip': "Mode: how this question plays. Branch plays the picked choice and moves on; another kind swaps this question and its choices for that kind.",
			'options': kind_options})
	add_group_edit("visited_action", ValueType.FIXED_OPTIONS, {
		'tooltip': "Picked before: what these choices show for one the player already picked. Default follows the Choices settings.",
		'options': [
			{'label': 'Picked: Default', 'value': VisitedActions.DEFAULT},
			{'label': 'Picked: Show', 'value': VisitedActions.SHOW},
			{'label': 'Picked: Dim', 'value': VisitedActions.DIM},
			{'label': 'Picked: Hide', 'value': VisitedActions.HIDE},
		]})

#endregion


#region SYNTAX HIGHLIGHTING
################################################################################

func _get_syntax_highlighting(highlighter:SyntaxHighlighter, dict:Dictionary, line:String) -> Dictionary:
	dict[0] = {'color':event_color}
	var shortcode_begin := line.find('[')
	if shortcode_begin > 0:
		dict = highlighter.color_shortcode_content(dict, line, shortcode_begin, 0, event_color)
	return dict

#endregion
