@tool
extends DialogicEndBranchControl


func _ready() -> void:
	$AddElif.icon = get_theme_icon("Add", "EditorIcons")
	$AddElse.icon = get_theme_icon("Add", "EditorIcons")
	$AddElif.button_up.connect(add_elif)
	$AddElse.button_up.connect(add_else)


func refresh() -> void:
	if parent_resource is DialogicConditionEvent:
		# hide add elif and add else button on ELSE event
		$AddElif.visible = parent_resource.condition_type != DialogicConditionEvent.ConditionTypes.ELSE
		$AddElse.visible = parent_resource.condition_type != DialogicConditionEvent.ConditionTypes.ELSE
		$Label.text = "End of "+["IF", "ELIF", "ELSE"][parent_resource.condition_type]+" ("+parent_resource.condition+")"

		# hide add add else button if followed by ELIF or ELSE event
		var block_below := visual_editor.get_block_below(get_parent()) as DialogicTimelineEntry
		if block_below and block_below.resource is DialogicConditionEvent:
			if block_below.resource.condition_type != DialogicConditionEvent.ConditionTypes.IF:
				$AddElse.hide()
		if parent_resource.condition_type == DialogicConditionEvent.ConditionTypes.ELSE:
			$Label.text = "End of ELSE"
	else:
		hide()


func add_elif() -> void:
	_insert_below(DialogicConditionEvent.ConditionTypes.ELIF)


func add_else() -> void:
	_insert_below(DialogicConditionEvent.ConditionTypes.ELSE)


func _insert_below(condition_type: DialogicConditionEvent.ConditionTypes) -> void:
	var resource := DialogicConditionEvent.new()
	resource.condition_type = condition_type
	visual_editor.add_event_undoable(resource, visual_editor.get_entry_index(get_parent()) + 1)
	visual_editor.indent_events()
	visual_editor.something_changed()
