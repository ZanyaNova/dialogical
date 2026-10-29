@tool
extends DialogicEndBranchControl

## A choice of an exploring question that asks it again reads "↩" and the question's name; a
## question's own end names it.
func refresh() -> void:
	if parent_resource is DialogicQuestionEvent:
		DialogicUtil.style_add_event_button($AddChoice, parent_resource)
		show()
		var question_name := (parent_resource as DialogicQuestionEvent).name
		$Label.text = "End of question" + (" (" + question_name + ")" if not question_name.is_empty() else "")
	elif parent_resource is DialogicChoiceEvent:
		DialogicUtil.style_add_event_button($AddChoice, parent_resource)
		show()
		var question: DialogicQuestionEvent = visual_editor.get_question_of(parent_resource) if visual_editor else null
		if question and question.explores and not (parent_resource as DialogicChoiceEvent).exits:
			$Label.text = "↩ " + (question.name if not question.name.is_empty() else "question")
		elif len(parent_resource.text) > 12:
			$Label.text = "End of choice ("+parent_resource.text.substr(0,12)+"...)"
		else:
			$Label.text = "End of choice ("+parent_resource.text+")"
	else:
		hide()


## A choice after the one this ends, or a question's last choice: its question's kind of choice.
func _on_add_choice_pressed() -> void:
	var end_index := visual_editor.get_entry_index(get_parent())
	var resource: DialogicChoiceEvent
	if parent_resource is DialogicQuestionEvent:
		resource = (parent_resource as DialogicQuestionEvent)._create_choice()
	else:
		resource = parent_resource.get_script().new()
	resource.created_by_button = true
	visual_editor.add_event_undoable(resource, end_index if parent_resource is DialogicQuestionEvent else end_index + 1)
	visual_editor.indent_events()
	visual_editor.something_changed()
	# Prevent focusing on future redos
	resource.created_by_button = false
