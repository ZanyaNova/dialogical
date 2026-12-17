@tool
extends DialogicSettingsPage

func _refresh() -> void:
	%Autofocus.button_pressed = ProjectSettings.get_setting('dialogic/choices/autofocus_first', true)
	%UseInputAction.button_pressed = ProjectSettings.get_setting('dialogic/choices/use_input_action', false)
	%Delay.value = ProjectSettings.get_setting('dialogic/choices/delay', 0.2)
	%FalseBehaviour.select(ProjectSettings.get_setting('dialogic/choices/def_false_behaviour', 0))
	%HotkeyType.select(ProjectSettings.get_setting('dialogic/choices/hotkey_behaviour', 0))
	%VisitedBehaviour.select(%VisitedBehaviour.get_item_index(ProjectSettings.get_setting(
			'dialogic/choices/visited_behaviour', DialogicQuestionEvent.VisitedActions.SHOW)))
	_refresh_new_question_mode()
	%ContinueText.text = ProjectSettings.get_setting(DialogicQuestionEvent.CONTINUE_TEXT_SETTING, "")
	%SaidSpeaker.text = ProjectSettings.get_setting(DialogicChoiceEvent.SAID_SPEAKER_SETTING, "")
	%SaidSpeed.value = ProjectSettings.get_setting(DialogicChoiceEvent.SAID_SPEED_SETTING, 0.3)
	%SaidHold.value = ProjectSettings.get_setting(DialogicChoiceEvent.SAID_HOLD_SETTING, 0.3)
	%WarnOnConditions.button_pressed = ProjectSettings.get_setting(DialogicChoiceEvent.WARN_ON_CONDITIONS_SETTING, false)

	var reveal_delay: float = ProjectSettings.get_setting('dialogic/choices/reveal_delay', 0)
	var reveal_by_input: bool = ProjectSettings.get_setting('dialogic/choices/reveal_by_input', false)
	if not reveal_by_input and reveal_delay == 0:
		_on_appear_mode_item_selected(0)
	if not reveal_by_input and reveal_delay != 0:
		_on_appear_mode_item_selected(1)
	if reveal_by_input and reveal_delay == 0:
		_on_appear_mode_item_selected(2)
	if reveal_by_input and reveal_delay != 0:
		_on_appear_mode_item_selected(3)

	%RevealDelay.value = reveal_delay

func _on_Autofocus_toggled(button_pressed: bool) -> void:
	ProjectSettings.set_setting('dialogic/choices/autofocus_first', button_pressed)
	ProjectSettings.save()


func _on_UseInputAction_toggled(button_pressed: bool) -> void:
	ProjectSettings.set_setting('dialogic/choices/use_input_action', button_pressed)
	ProjectSettings.save()


func _on_FalseBehaviour_item_selected(index) -> void:
	ProjectSettings.set_setting('dialogic/choices/def_false_behaviour', index)
	ProjectSettings.save()


func _on_visited_behaviour_item_selected(index: int) -> void:
	ProjectSettings.set_setting('dialogic/choices/visited_behaviour', %VisitedBehaviour.get_item_id(index))
	ProjectSettings.save()


# Every registered kind's modes, as the question bar's Mode field lists them.
func _refresh_new_question_mode() -> void:
	%NewQuestionMode.clear()
	var current := str(ProjectSettings.get_setting(DialogicQuestionEvent.NEW_QUESTION_MODE_SETTING, ""))
	for kind in DialogicQuestionEvent.get_kinds():
		for word in kind._get_mode_words():
			%NewQuestionMode.add_item(DialogicQuestionEvent.get_mode_label(word))
			%NewQuestionMode.set_item_metadata(%NewQuestionMode.item_count - 1, word)
			if word == current:
				%NewQuestionMode.select(%NewQuestionMode.item_count - 1)


func _on_new_question_mode_item_selected(index: int) -> void:
	ProjectSettings.set_setting(DialogicQuestionEvent.NEW_QUESTION_MODE_SETTING, %NewQuestionMode.get_item_metadata(index))
	ProjectSettings.save()


func _on_continue_text_changed(new_text: String) -> void:
	ProjectSettings.set_setting(DialogicQuestionEvent.CONTINUE_TEXT_SETTING, new_text)
	ProjectSettings.save()


func _on_said_speaker_text_changed(new_text: String) -> void:
	ProjectSettings.set_setting(DialogicChoiceEvent.SAID_SPEAKER_SETTING, new_text.strip_edges())
	ProjectSettings.save()


func _on_said_speed_value_changed(value: float) -> void:
	ProjectSettings.set_setting(DialogicChoiceEvent.SAID_SPEED_SETTING, value)
	ProjectSettings.save()


func _on_said_hold_value_changed(value: float) -> void:
	ProjectSettings.set_setting(DialogicChoiceEvent.SAID_HOLD_SETTING, value)
	ProjectSettings.save()


func _on_warn_on_conditions_toggled(button_pressed: bool) -> void:
	ProjectSettings.set_setting(DialogicChoiceEvent.WARN_ON_CONDITIONS_SETTING, button_pressed)
	ProjectSettings.save()


func _on_HotkeyType_item_selected(index) -> void:
	ProjectSettings.set_setting('dialogic/choices/hotkey_behaviour', index)
	ProjectSettings.save()


func _on_Delay_value_changed(value) -> void:
	ProjectSettings.set_setting('dialogic/choices/delay', value)
	ProjectSettings.save()


func _on_reveal_delay_value_changed(value) -> void:
	ProjectSettings.set_setting('dialogic/choices/reveal_delay', value)
	ProjectSettings.save()


func _on_appear_mode_item_selected(index:int) -> void:
	%AppearMode.selected = index
	match index:
		0:
			ProjectSettings.set_setting('dialogic/choices/reveal_delay', 0)
			ProjectSettings.set_setting('dialogic/choices/reveal_by_input', false)
			%RevealDelay.hide()
		1:
			ProjectSettings.set_setting('dialogic/choices/reveal_delay', %RevealDelay.value)
			ProjectSettings.set_setting('dialogic/choices/reveal_by_input', false)
			%RevealDelay.show()
		2:
			ProjectSettings.set_setting('dialogic/choices/reveal_delay', 0)
			ProjectSettings.set_setting('dialogic/choices/reveal_by_input', true)
			%RevealDelay.hide()
		3:
			ProjectSettings.set_setting('dialogic/choices/reveal_delay', %RevealDelay.value)
			ProjectSettings.set_setting('dialogic/choices/reveal_by_input', true)
			%RevealDelay.show()
	ProjectSettings.save()
