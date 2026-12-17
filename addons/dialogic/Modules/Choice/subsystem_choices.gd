extends DialogicSubsystem

## Subsystem that manages showing and activating of choices.

## Emitted when a choice button was pressed. Info includes the keys 'button_index', 'text', 'event_index'.
signal choice_selected(info:Dictionary)
## Emitted when a set of choices is reached and shown.
## Info includes the keys 'choices' (an array of dictionaries with infos on all the choices)
## and 'cue', the question's opaque cue (empty when it has none).
signal question_shown(info:Dictionary)
## Emitted when a question was reached that has no usable choice (all hidden or disabled).
signal invalid_question_reached
## Emitted when the player hovers or focuses a choice button by mouse, keyboard or
## controller; the automatic focus of the first choice does not count. Info is the
## choice's (see [method get_current_question_info]); its 'hover_cue' is the event's.
signal choice_hovered(info:Dictionary)
## Emitted when the hovered choice button loses focus, including when the choices hide.
signal choice_unhovered(info:Dictionary)
## Emitted when a choice button shows as the current one: the autofocused first choice, or one
## the player hovers or focuses. Info is the choice's, like choice_hovered's.
signal choice_highlighted(info:Dictionary)
## Emitted when the highlighted choice button loses focus, including when the choices hide.
signal choice_unhighlighted(info:Dictionary)

## Contains information on the latest question. See [method get_current_question_info] for info on content.
var last_question_info := {}

## The delay between the text finishing revealing and the choices appearing
var reveal_delay := 0.0
## If true the player has to click to reveal choices when they are reached
var reveal_by_input := false
## The delay between the choices becoming visible and being clickable. Can prevent accidental selection.
var block_delay := 0.2
## If true, the first (top-most) choice will be focused
var autofocus_first_choice := true
## If true the dialogic input action is used to trigger choices.
## However mouse events will be ignored no matter what.
var use_input_action := false

enum FalseBehaviour {HIDE=0, DISABLE=1}
## The behaviour of choices with a false condition and else_action set to DEFAULT.
var default_false_behaviour := FalseBehaviour.HIDE

enum HotkeyBehaviour {NONE, NUMBERS}
## Will add some hotkeys to the choices if different then HotkeyBehaviour.NONE.
var hotkey_behaviour := HotkeyBehaviour.NONE

enum InvalidChoiceBehaviour {NOTHING, AUTO_SKIP}
var invalid_choice_behaviour := InvalidChoiceBehaviour.AUTO_SKIP

## What questions whose visited_action is DEFAULT show for choices picked before.
var visited_behaviour := DialogicQuestionEvent.VisitedActions.SHOW

## Who says picked choices (DialogicChoiceEvent.SAID_SPEAKER_SETTING); null leaves them unsaid.
var said_speaker: DialogicCharacter = null
## A said choice's share of an ordinary line's time (DialogicChoiceEvent.SAID_PACE_RATIO_SETTING).
var said_pace_ratio := 0.3
### INTERNALS

## The button choice_hovered was last emitted for, so a mouse entering a button that
## takes focus reports it once.
var _hovered_button: DialogicNode_ChoiceButton = null
## The button choice_highlighted was last emitted for.
var _highlighted_button: DialogicNode_ChoiceButton = null

## Used to block choices from being clicked for a couple of seconds (if delay is set in settings).
var _choice_blocker := Timer.new()

#region STATE
####################################################################################################

func _clear_state(_clear_flag:=DialogicGameHandler.ClearFlags.FULL_CLEAR) -> void:
	hide_all_choices()


func _ready() -> void:
	_choice_blocker.one_shot = true
	DialogicUtil.update_timer_process_callback(_choice_blocker)
	add_child(_choice_blocker)

	reveal_delay = float(ProjectSettings.get_setting('dialogic/choices/reveal_delay', reveal_delay))
	reveal_by_input = ProjectSettings.get_setting('dialogic/choices/reveal_by_input', reveal_by_input)
	block_delay = ProjectSettings.get_setting('dialogic/choices/delay', block_delay)
	autofocus_first_choice = ProjectSettings.get_setting('dialogic/choices/autofocus_first', autofocus_first_choice)
	use_input_action = ProjectSettings.get_setting('dialogic/choices/use_input_action', use_input_action)
	hotkey_behaviour = ProjectSettings.get_setting('dialogic/choices/hotkey_behaviour', hotkey_behaviour)
	default_false_behaviour = ProjectSettings.get_setting('dialogic/choices/def_false_behaviour', default_false_behaviour)
	visited_behaviour = ProjectSettings.get_setting('dialogic/choices/visited_behaviour', visited_behaviour)
	if visited_behaviour == DialogicQuestionEvent.VisitedActions.DEFAULT:
		push_error("[Dialogic] 'dialogic/choices/visited_behaviour' can't be Default; showing visited choices.")
		visited_behaviour = DialogicQuestionEvent.VisitedActions.SHOW
	said_pace_ratio = ProjectSettings.get_setting(DialogicChoiceEvent.SAID_PACE_RATIO_SETTING, said_pace_ratio)
	if said_pace_ratio < 0:
		push_error("[Dialogic] '%s' can't be negative (%s)." % [DialogicChoiceEvent.SAID_PACE_RATIO_SETTING, said_pace_ratio])
	var said_speaker_identifier: String = ProjectSettings.get_setting(DialogicChoiceEvent.SAID_SPEAKER_SETTING, "")
	if not said_speaker_identifier.is_empty():
		said_speaker = DialogicResourceUtil.get_character_resource(said_speaker_identifier)
		if not said_speaker:
			push_error("[Dialogic] '%s' names no character: '%s'." % [DialogicChoiceEvent.SAID_SPEAKER_SETTING, said_speaker_identifier])


func _post_install() -> void:
	dialogic.Inputs.dialogic_action.connect(_on_dialogic_action)

#endregion


#region MAIN METHODS
####################################################################################################

## Hides all choice buttons.
func hide_all_choices() -> void:
	for node in get_tree().get_nodes_in_group('dialogic_choice_button'):
		node.hide()
		if node.choice_selected.is_connected(_on_choice_selected):
			node.choice_selected.disconnect(_on_choice_selected)
		_disconnect_hover(node)
	_hovered_button = null
	_highlighted_button = null


## Collects information on all the choices of the current question.
## The result is a dictionary like this:
## {'choices':
##	[
##		{'event_index':10, 'button_index':1, 'disabled':false, 'text':"My Choice", 'visible':true},
##		{'event_index':15, 'button_index':2, 'disabled':false, 'text':"My Choice2", 'visible':true},
##	]
## 'invalid':false # is true if all choices are either invisible or disabled
## 'exhausted':false # is true if no choice is usable and some are hidden for being picked before
## 'cue':"" # the question's cue, opaque to Dialogic
## }
## Each choice also has 'visited_before' and 'dimmed' (picked before, and the question dims those),
## and 'requirement_uid', so a game's button can explain the choice's RequirementSet.
## 'said' is whether picking it plays it as said_speaker's line (see [method is_said]).
## An exploring question's last entry is its Continue: 'continue' true, 'event_index' the question's.
func get_current_question_info() -> Dictionary:
	return get_question_info(dialogic.current_event_idx)


## The info get_current_question_info() describes, for the question at question_index.
func get_question_info(question_index: int) -> Dictionary:
	var question_info := {'choices':[], 'cue':"", 'invalid':true, 'exhausted':false}
	var events: Array = dialogic.current_timeline_events
	if question_index < 0 or question_index >= len(events) or not events[question_index] is DialogicQuestionEvent:
		return question_info
	var question: DialogicQuestionEvent = events[question_index]
	question_info['cue'] = question.cue
	var visited_action := _get_visited_action(question)

	var button_idx := 1
	var any_valid := false
	var any_hidden_as_visited := false
	for choice_index in DialogicQuestionEvent.get_choices(events, question_index):
		var choice_event: DialogicChoiceEvent = events[choice_index]
		var choice_info := {}
		choice_info['event_index'] = choice_index
		choice_info['button_index'] = button_idx

		var visited := _is_choice_visited(choice_index)
		choice_info['visited_before'] = visited
		choice_info['dimmed'] = visited and visited_action == DialogicQuestionEvent.VisitedActions.DIM
		var hidden_as_visited := visited and visited_action == DialogicQuestionEvent.VisitedActions.HIDE

		# Check Condition and RequirementSet; both must pass.
		var condition: String = choice_event.condition
		var condition_met: bool = condition.is_empty() or dialogic.Expressions.execute_condition(condition)

		if hidden_as_visited:
			any_hidden_as_visited = true
			choice_info['disabled'] = true
			choice_info['text'] = choice_event.get_property_translated('text')
			choice_info['visible'] = false
		elif condition_met and _is_requirement_met(choice_event):
			any_valid = true
			choice_info['disabled'] = false
			choice_info['text'] = choice_event.get_property_translated('text')
			choice_info['visible'] = true
			button_idx += 1
		else:
			choice_info['disabled'] = true
			if not choice_event.disabled_text.is_empty():
				choice_info['text'] = choice_event.get_property_translated('disabled_text')
			else:
				choice_info['text'] = choice_event.get_property_translated('text')

			var hide := choice_event.else_action == DialogicChoiceEvent.ElseActions.HIDE
			hide = hide or choice_event.else_action == DialogicChoiceEvent.ElseActions.DEFAULT and default_false_behaviour == DialogicChoiceEvent.ElseActions.HIDE
			choice_info['visible'] = not hide

			if not hide:
				button_idx += 1

		choice_info.text = dialogic.Text.parse_text(choice_info.text, 1)

		choice_info['hover_cue'] = choice_event.hover_cue
		choice_info['bubble_style'] = choice_event.bubble_style
		choice_info['said'] = is_said(choice_event)
		choice_info['requirement_uid'] = choice_event.requirement_uid
		choice_info.merge(choice_event.extra_data)

		question_info['choices'].append(choice_info)

	# An exploring question always offers to move on, so it's never invalid or exhausted.
	if question.explores:
		question_info['choices'].append({'event_index': question_index, 'button_index': button_idx,
				'disabled': false, 'visible': true, 'visited_before': false, 'dimmed': false,
				'continue': true, 'hover_cue': "", 'bubble_style': DialogicTextEvent.BubbleStyle.SPEECH, 'said': false, 'text': dialogic.Text.parse_text(question.get_continue_text(), 1)})
		any_valid = true
	question_info["invalid"] = not any_valid
	question_info["exhausted"] = not any_valid and any_hidden_as_visited
	return question_info


## Lists all current choices and shows buttons.
## A requirement without a registered DialogicChoiceRequirements subsystem is a setup error,
## and the choice fails.
func _is_requirement_met(choice_event: DialogicChoiceEvent) -> bool:
	if choice_event.requirement_uid.is_empty():
		return true
	var subsystem_name := DialogicChoiceRequirements.SUBSYSTEM_NAME
	if not dialogic.has_subsystem(subsystem_name):
		push_error("[Dialogic] Choice '%s' has a requirement, but no %s subsystem is registered." % [
				choice_event.text, subsystem_name])
		return false
	var requirements := dialogic.get_subsystem(subsystem_name) as DialogicChoiceRequirements
	return requirements.is_met(choice_event.requirement_uid)


## Whether the question at index (or the one after the text line at index) shows when reached.
## A closed question (DialogicQuestionEvent._is_question_closed()) and an exhausted one (every
## choice hidden for being picked before) are passed over; the text before them then waits for
## input like any line.
func is_open_question(index: int) -> bool:
	if not is_question(index):
		return false
	var events: Array = dialogic.current_timeline_events
	var question_index := index if events[index] is DialogicQuestionEvent else index + 1
	var question: DialogicQuestionEvent = events[question_index]
	if question._is_question_closed(events, question_index):
		return false
	return not get_question_info(question_index).exhausted


## Continues after the question at question_index without showing it.
func pass_question(question_index: int) -> void:
	dialogic.current_state = dialogic.States.IDLE
	_continue_after(question_index)


# Runs the question's end branch next, which moves on past it.
func _continue_after(question_index: int) -> void:
	var events: Array = dialogic.current_timeline_events
	dialogic.current_event_idx = DialogicChoiceEvent.get_end_index(events, question_index) - 1
	dialogic.handle_next_event()


## The question's own visited action, or the project's when it says DEFAULT.
func _get_visited_action(question: DialogicQuestionEvent) -> DialogicQuestionEvent.VisitedActions:
	if question.visited_action == DialogicQuestionEvent.VisitedActions.DEFAULT:
		return visited_behaviour
	return question.visited_action


## Asks the registered DialogicChoiceVisits, else Dialogic's History (whose visits are keyed by
## event index, so they drift when the timeline is edited).
func _is_choice_visited(choice_index: int) -> bool:
	if dialogic.has_subsystem(DialogicChoiceVisits.SUBSYSTEM_NAME):
		var visits := dialogic.get_subsystem(DialogicChoiceVisits.SUBSYSTEM_NAME) as DialogicChoiceVisits
		return visits.is_visited(get_choice_visit_key(choice_index))
	if dialogic.has_subsystem('History'):
		return dialogic.History.has_event_been_visited(choice_index)
	return false


## A key naming the choice at index by its place in the story, not its index: its timeline, and
## for it and each choice enclosing it, its text and the line before its question. Edits elsewhere
## keep the key; rewording the choice, its prompt or an enclosing choice starts it fresh.
func get_choice_visit_key(index: int) -> String:
	var events: Array = dialogic.current_timeline_events
	var parts: PackedStringArray = []
	var choice_index := index
	while choice_index >= 0:
		parts.append((events[choice_index] as DialogicChoiceEvent).text)
		var question_index := DialogicQuestionEvent.get_question_index(events, choice_index)
		parts.append(events[question_index - 1].event_node_as_text if question_index > 0 else "")
		choice_index = DialogicChoiceEvent.get_enclosing_choice(events, question_index)
	var timeline_path: String = dialogic.current_timeline.resource_path
	var timeline_uid := String(ZUtils.get_resource_uid_from_path(timeline_path))
	var timeline_key := timeline_path if timeline_uid.is_empty() else timeline_uid
	return "%s/%s" % [timeline_key, "\n".join(parts).md5_text().substr(0, 16)]


func show_current_question(instant:=true) -> void:
	hide_all_choices()
	_choice_blocker.stop()
	last_question_info = get_current_question_info()

	# Before any reveal gate: under reveal_by_input the press that reveals would end the skip.
	var path_choice := _get_path_choice(last_question_info)
	if not path_choice.is_empty():
		_take_path_choice(path_choice)
		return

	if !instant and (reveal_delay != 0 or reveal_by_input):
		if reveal_delay != 0:
			_choice_blocker.start(reveal_delay)
			_choice_blocker.timeout.connect(show_current_question)
		if reveal_by_input:
			dialogic.Inputs.dialogic_action.connect(show_current_question)
		return

	if _choice_blocker.timeout.is_connected(show_current_question):
		_choice_blocker.timeout.disconnect(show_current_question)
	if dialogic.Inputs.dialogic_action.is_connected(show_current_question):
		dialogic.Inputs.dialogic_action.disconnect(show_current_question)

	var missing_button := false

	var question_info := get_current_question_info()
	dialogic.Inputs.auto_skip.reach_input_wait()

	for choice in question_info.choices:
		var node: DialogicNode_ChoiceButton = get_choice_button(choice.button_index)

		if not node:
			missing_button = true
			continue

		node._load_info(choice)


		if choice.button_index == 1 and autofocus_first_choice:
			node.grab_focus()

		match hotkey_behaviour:
			## Add 1 to 9 as shortcuts if it's enabled
			HotkeyBehaviour.NUMBERS:
				if choice.button_index > 0 or choice.button_index < 10:
					var shortcut: Shortcut
					if node.shortcut != null:
						shortcut = node.shortcut
					else:
						shortcut = Shortcut.new()

					var input_key := InputEventKey.new()
					input_key.keycode = OS.find_keycode_from_string(str(choice.button_index))
					shortcut.events.append(input_key)
					node.shortcut = shortcut

		if node.choice_selected.is_connected(_on_choice_selected):
			node.choice_selected.disconnect(_on_choice_selected)
		node.choice_selected.connect(_on_choice_selected.bind(choice))
		# After the autofocus above, so the first choice is not hovered until the player is there.
		_connect_hover(node, choice)
		if node.has_focus():
			_highlight(node, choice)

	_choice_blocker.start(block_delay)
	question_shown.emit(question_info)
	if question_info.invalid:
		invalid_question_reached.emit()
		printerr("[Dialogic] An invalid question was reached (all choices disabled or invisible).")
		dialogic.print_debug_moment()
		if invalid_choice_behaviour == InvalidChoiceBehaviour.AUTO_SKIP:
			skip_question()

	# TODO Investigate how to hide choices when jumping somewhere while they are visible.
	# Same problem probably applies to text input event

	if missing_button:
		printerr("[Dialogic] The layout you are using doesn't have enough Choice Buttons for the choices you are trying to display.")



## Skips to the end of the current question.
func skip_question() -> void:
	if not last_question_info:
		return
	hide_all_choices()
	dialogic.current_state = dialogic.States.IDLE
	var events: Array = dialogic.current_timeline_events
	_continue_after(DialogicQuestionEvent.get_question_index(events, last_question_info.choices[0].event_index))


func focus_choice(button_index:int) -> void:
	var node: DialogicNode_ChoiceButton = get_choice_button(button_index)
	if node:
		node.grab_focus()


func select_choice(button_index:int) -> void:
	var node: DialogicNode_ChoiceButton = get_choice_button(button_index)
	if node:
		node.choice_selected.emit()


func select_focused_choice() -> void:
	if get_viewport().gui_get_focus_owner() is DialogicNode_ChoiceButton:
		(get_viewport().gui_get_focus_owner() as DialogicNode_ChoiceButton).choice_selected.emit()


func get_choice_button(button_index:int) -> DialogicNode_ChoiceButton:
	var idx := 1
	for node: DialogicNode_ChoiceButton in get_tree().get_nodes_in_group('dialogic_choice_button'):
		if !node.get_parent().is_visible_in_tree():
			continue
		if node.choice_index == button_index or (node.choice_index == -1 and idx == button_index):
			return node

		if node.choice_index > 0:
			idx = node.choice_index
		idx += 1
	return null


func _on_choice_selected(choice_info := {}) -> void:
	if dialogic.paused or not _choice_blocker.is_stopped():
		return
	if choice_info.get('continue', false):
		choice_selected.emit(choice_info)
		hide_all_choices()
		dialogic.current_state = dialogic.States.IDLE
		_continue_after(choice_info.event_index)
		return

	var events: Array = dialogic.current_timeline_events
	var choice_event: DialogicChoiceEvent = events[choice_info.event_index]
	# A said choice is recorded by its line.
	if dialogic.has_subsystem('History') and not is_said(choice_event):
		var all_choices: Array = last_question_info['choices']
		if dialogic.has_subsystem('VAR'):
			dialogic.History.store_simple_history_entry(dialogic.VAR.parse_variables(choice_info.text), "Choice", {'all_choices': all_choices})
		else:
			dialogic.History.store_simple_history_entry(choice_info.text, "Choice", {'all_choices': all_choices})
	if dialogic.has_subsystem("History"):
		dialogic.History.mark_event_as_visited(choice_info.event_index)
	if dialogic.has_subsystem(DialogicChoiceVisits.SUBSYSTEM_NAME):
		var visits := dialogic.get_subsystem(DialogicChoiceVisits.SUBSYSTEM_NAME) as DialogicChoiceVisits
		visits.mark_visited(get_choice_visit_key(choice_info.event_index))

	choice_event._on_chosen(events, choice_info.event_index)

	choice_selected.emit(choice_info)
	hide_all_choices()
	dialogic.current_state = dialogic.States.IDLE
	if is_said(choice_event):
		_say_choice(choice_event, choice_info.event_index)
	else:
		dialogic.handle_event(choice_info.event_index + 1)


## Whether picking choice_event plays it as said_speaker's line.
func is_said(choice_event: DialogicChoiceEvent) -> bool:
	return said_speaker != null and choice_event.said


## Plays the picked choice as said_speaker's line at said_pace_ratio, advancing on its own, then
## its branch. The line runs as the choice's event, so a save during it resumes at the choice,
## which moves on into the branch without the line.
func _say_choice(choice_event: DialogicChoiceEvent, choice_index: int) -> void:
	var line := DialogicTextEvent.new()
	line.character = said_speaker
	line.bubble_style = choice_event.bubble_style
	line.pace_ratio = said_pace_ratio
	line.text = "[aa]" + choice_event.get_property_translated('text')
	# Stands in for the choice's event as handle_event() would run it, so the next one cleans it up.
	dialogic._cleanup_previous_event()
	dialogic.current_event_idx = choice_index
	dialogic.set_meta("previous_event", line)
	line.event_finished.connect(dialogic.handle_next_event)
	line.execute(dialogic)


## The choice whose branch holds the event a skip until an event runs to
## (DialogicAutoSkip.enable_until_event()); empty when none does.
func _get_path_choice(question_info: Dictionary) -> Dictionary:
	var auto_skip: DialogicAutoSkip = dialogic.Inputs.auto_skip
	for choice: Dictionary in question_info.choices:
		if choice.get('continue', false):
			continue
		var event: DialogicEvent = dialogic.current_timeline_events[choice.event_index]
		if auto_skip.is_on_path(dialogic.current_timeline, choice.event_index, event.get_end_branch_index()):
			return choice
	return {}


## Picks the choice as the player would, ignoring its condition: the path must reach
## the event, so a failed condition only warns.
func _take_path_choice(choice: Dictionary) -> void:
	var auto_skip: DialogicAutoSkip = dialogic.Inputs.auto_skip
	if choice.disabled:
		push_warning("[Dialogic] Auto-skip took choice '%s' on its way to %s, though its condition fails." % [
				choice.text, auto_skip.describe_target()])
	if dialogic.paused:
		push_warning("[Dialogic] Auto-skip could not take choice '%s' on its way to %s: Dialogic is paused." % [
				choice.text, auto_skip.describe_target()])
	_choice_blocker.stop()
	_on_choice_selected(choice)


func _connect_hover(node: DialogicNode_ChoiceButton, choice_info: Dictionary) -> void:
	_disconnect_hover(node)
	node.focus_entered.connect(_on_choice_hovered.bind(node, choice_info))
	node.mouse_entered.connect(_on_choice_hovered.bind(node, choice_info))
	node.focus_exited.connect(_on_choice_unhovered.bind(node, choice_info))
	node.focus_entered.connect(_highlight.bind(node, choice_info))
	node.focus_exited.connect(_on_choice_unhighlighted.bind(node, choice_info))


func _disconnect_hover(node: DialogicNode_ChoiceButton) -> void:
	if node.focus_entered.is_connected(_on_choice_hovered):
		node.focus_entered.disconnect(_on_choice_hovered)
	if node.mouse_entered.is_connected(_on_choice_hovered):
		node.mouse_entered.disconnect(_on_choice_hovered)
	if node.focus_exited.is_connected(_on_choice_unhovered):
		node.focus_exited.disconnect(_on_choice_unhovered)
	if node.focus_entered.is_connected(_highlight):
		node.focus_entered.disconnect(_highlight)
	if node.focus_exited.is_connected(_on_choice_unhighlighted):
		node.focus_exited.disconnect(_on_choice_unhighlighted)


func _on_choice_hovered(node: DialogicNode_ChoiceButton, choice_info: Dictionary) -> void:
	if node == _hovered_button:
		return
	_hovered_button = node
	choice_hovered.emit(choice_info)


func _on_choice_unhovered(node: DialogicNode_ChoiceButton, choice_info: Dictionary) -> void:
	if node != _hovered_button:
		return
	_hovered_button = null
	choice_unhovered.emit(choice_info)


func _highlight(node: DialogicNode_ChoiceButton, choice_info: Dictionary) -> void:
	if node == _highlighted_button:
		return
	_highlighted_button = node
	choice_highlighted.emit(choice_info)


func _on_choice_unhighlighted(node: DialogicNode_ChoiceButton, choice_info: Dictionary) -> void:
	if node != _highlighted_button:
		return
	_highlighted_button = null
	choice_unhighlighted.emit(choice_info)


## Returns the indexes of the choice events related to the current question.
func get_current_choice_indexes() -> Array:
	return DialogicQuestionEvent.get_choices(dialogic.current_timeline_events, dialogic.current_event_idx)


## Forward the dialogic action to the focused button
func _on_dialogic_action() -> void:
	if use_input_action and not dialogic.Inputs.input_was_mouse_input:
		select_focused_choice()


#endregion


#region HELPERS
####################################################################################################

## Returns `true` if the given index is a question, or a text event right before one.
func is_question(index:int) -> bool:
	var events: Array = dialogic.current_timeline_events
	if events[index] is DialogicQuestionEvent:
		return true
	return events[index] is DialogicTextEvent and index + 1 < len(events) and events[index + 1] is DialogicQuestionEvent

#endregion
