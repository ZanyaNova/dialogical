@tool
extends DialogicVisualEditorField

## Event block field for a single line of text.

## Widest the field grows with its text, in unscaled pixels; longer text scrolls inside it. One
## long note would otherwise widen its row past the window and with it the whole timeline.
const MAX_GROWN_WIDTH := 320.0

var placeholder := "":
	set(value):
		placeholder = value
		self.placeholder_text = placeholder

# Whether the field grows with its text up to MAX_GROWN_WIDTH; see _ready().
var _grows := false


#region MAIN METHODS
################################################################################

func _ready() -> void:
	self.text_changed.connect(_on_text_changed)
	# The scene grows the field with its text; the growth is capped here instead. A field whose
	# owner turned growth off (the inline dialogue line) is sized by that owner.
	_grows = self.expand_to_text_length
	self.expand_to_text_length = false
	_fit_width()


func _load_display_info(info:Dictionary) -> void:
	self.placeholder = info.get('placeholder', '')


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


func _fit_width() -> void:
	if not _grows or not is_inside_tree():
		return
	var shown: String = self.text if not self.text.is_empty() else self.placeholder_text
	var font := get_theme_font("font")
	var width := font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x 			+ get_theme_stylebox("normal").get_minimum_size().x + get_theme_constant("caret_width") + 2.0
	custom_minimum_size.x = minf(width, MAX_GROWN_WIDTH * DialogicUtil.get_editor_scale())

#endregion
