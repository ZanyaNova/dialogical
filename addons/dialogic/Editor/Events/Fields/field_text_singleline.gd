@tool
class_name DialogicVisualEditorFieldSinglelineText
extends DialogicVisualEditorField

## Event block field for a single line of text.

var placeholder := "":
	set(value):
		placeholder = value
		self.placeholder_text = placeholder

# Whether the field grows with its text; see _ready().
var _grows := false
# Its font size over the theme's, from display_info "font_scale" (a Label's name reads as a heading).
var _font_scale := 1.0


#region MAIN METHODS
################################################################################

func _ready() -> void:
	self.text_changed.connect(_on_text_changed)
	# The scene grows the field with its text; the growth is capped here instead. A field whose
	# owner turned growth off (the inline dialogue line) is sized by that owner.
	_grows = self.expand_to_text_length
	self.expand_to_text_length = false
	# The theme is read in the tree. Row metrics learn the size from the built field.
	if _font_scale != 1.0:
		add_theme_font_size_override("font_size", roundi(get_theme_font_size("font_size") * _font_scale))
	_fit_width()


func _load_display_info(info:Dictionary) -> void:
	self.placeholder = info.get('placeholder', '')
	_font_scale = info.get('font_scale', 1.0)


func _set_value(value:Variant) -> void:
	self.text = str(value)
	_fit_width()


func _autofocus() -> void:
	grab_focus()

#endregion


#region SIGNAL METHODS
################################################################################

func _on_text_changed(value := "") -> void:
	value_changed.emit(property_name, self.text)
	_fit_width()


## Whether the field grows with its text; see DialogicRowMetrics.get_grown_field_width().
func grows_with_text() -> bool:
	return _grows


func _fit_width() -> void:
	if not _grows or not is_inside_tree():
		return
	# The script extends Control; its node is a LineEdit.
	var edit := (self as Control) as LineEdit
	custom_minimum_size.x = DialogicRowMetrics.get_grown_field_width(DialogicRowMetrics.TextStyle.of_grown_field(edit),
			edit.text, edit.placeholder_text)

#endregion
