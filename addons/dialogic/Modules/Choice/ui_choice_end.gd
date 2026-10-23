@tool
extends HBoxContainer

var parent_resource: DialogicChoiceEvent = null

func refresh() -> void:
	if parent_resource is DialogicChoiceEvent:
		_style_add_button(parent_resource)
		show()
		if len(parent_resource.text) > 12:
			$Label.text = "End of choice ("+parent_resource.text.substr(0,12)+"...)"
		else:
			$Label.text = "End of choice ("+parent_resource.text+")"
	else:
		hide()


## "+" plus the choice icon, tinted with the event colour: dimmed until hovered.
func _style_add_button(choice: DialogicChoiceEvent) -> void:
	var button: Button = $AddChoice
	button.icon = choice._get_icon()
	var dim := Color(choice.event_color, 0.5)
	for state: String in ["normal", "pressed", "focus"]:
		button.add_theme_color_override("font_%s_color" % state, dim)
		button.add_theme_color_override("icon_%s_color" % state, dim)
	button.add_theme_color_override("font_hover_color", choice.event_color)
	button.add_theme_color_override("icon_hover_color", choice.event_color)


func _on_add_choice_pressed() -> void:
	var timeline := find_parent('VisualEditor')
	if timeline:
		var resource := DialogicChoiceEvent.new()
		resource.created_by_button = true
		timeline.add_event_undoable(resource, get_parent().get_index()+1)
		timeline.indent_events()
		timeline.something_changed()
		# Prevent focusing on future redos
		resource.created_by_button = false
