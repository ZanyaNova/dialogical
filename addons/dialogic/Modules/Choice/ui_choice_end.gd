@tool
extends DialogicEndBranchControl

func refresh() -> void:
	if parent_resource is DialogicChoiceEvent:
		DialogicUtil.style_add_event_button($AddChoice, parent_resource)
		show()
		if len(parent_resource.text) > 12:
			$Label.text = "End of choice ("+parent_resource.text.substr(0,12)+"...)"
		else:
			$Label.text = "End of choice ("+parent_resource.text+")"
	else:
		hide()


func _on_add_choice_pressed() -> void:
	var resource := DialogicChoiceEvent.new()
	resource.created_by_button = true
	visual_editor.add_event_undoable(resource, visual_editor.get_entry_index(get_parent()) + 1)
	visual_editor.indent_events()
	visual_editor.something_changed()
	# Prevent focusing on future redos
	resource.created_by_button = false
