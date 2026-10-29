@tool
extends DialogicEndBranchControl

## A choice of an exploring question that asks it again reads "↩" and the question's name.
func refresh() -> void:
	if parent_resource is DialogicChoiceEvent:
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


func _on_add_choice_pressed() -> void:
	# The same kind of choice as the one this ends, so a subclass's run stays one kind.
	var resource: DialogicChoiceEvent = parent_resource.get_script().new()
	resource.created_by_button = true
	visual_editor.add_event_undoable(resource, visual_editor.get_entry_index(get_parent()) + 1)
	visual_editor.indent_events()
	visual_editor.something_changed()
	# Prevent focusing on future redos
	resource.created_by_button = false
