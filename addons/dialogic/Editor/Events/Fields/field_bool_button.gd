@tool
extends DialogicVisualEditorField

## Event block field for boolean values.

#region MAIN METHODS
################################################################################

func _ready() -> void:
	# The root must stay a DialogicVisualEditorField, so it takes the flat look rather than the class.
	DialogicFlatButton.apply_style((self as Control) as Button)
	self.toggled.connect(_on_value_changed)


func _load_display_info(info:Dictionary) -> void:
	if info.has('editor_icon'):
		if not is_inside_tree():
			await ready
		self.icon = callv('get_theme_icon', info.editor_icon)
	else:
		self.icon = info.get('icon', null)


func _set_value(value:Variant) -> void:
	self.button_pressed = true if value else false

#endregion


#region SIGNAL METHODS
################################################################################

func _on_value_changed(value:bool) -> void:
	value_changed.emit(property_name, value)
#endregion
