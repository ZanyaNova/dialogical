@tool
class_name DialogicVisualEditorFieldTextMultiline
extends DialogicVisualEditorField

## Event block field that allows entering multiline text (mainly text event).
## display_info {'single_line': true} keeps it to one line, for fields that host chips.

## A chip from the popup went into this field; emitted inside its edit, before value_changed.
signal chip_applied(shortcode: String)
## Enter was pressed in a field whose display_info has "no_line_breaks"; it inserts nothing.
signal line_submitted

@onready var code_completion_helper: Node = find_parent('EditorsManager').get_node('CodeCompletionHelper')

## Shows provider-claimed shortcodes as chips; every read of the text goes through it.
var chips: DialogicChipEditing

## Places this field's chips in the timeline: func() -> DialogicChipContext. Set by the event
## block before the field enters the tree; unset places them in a timeline of just this event.
var chip_context_source: Callable

var _single_line := false
## From display_info "no_line_breaks": the text wraps but holds no line breaks, as a choice's,
## which its timeline line can't store.
var _no_line_breaks := false


#region MAIN METHODS
################################################################################

func _ready() -> void:
	chips = DialogicChipEditing.new(self as Node as CodeEdit)
	chips.context_source = _get_chip_context
	chips.single_line = _single_line
	chips.chip_applied.connect(chip_applied.emit.unbind(1))
	self.text_changed.connect(_on_text_changed)
	self.syntax_highlighter = code_completion_helper.text_syntax_highlighter
	if _no_line_breaks:
		self.gui_input.connect(_on_no_line_breaks_gui_input)


func _load_display_info(info:Dictionary) -> void:
	_single_line = info.get('single_line', false)
	_no_line_breaks = info.get('no_line_breaks', false)
	self.placeholder_text = info.get('placeholder', '')
	if _single_line:
		self.wrap_mode = TextEdit.LINE_WRAPPING_NONE
		self.scroll_fit_content_width = true


func _set_value(value:Variant) -> void:
	chips.set_raw_text(str(value))


func _autofocus() -> void:
	grab_focus()

#endregion


#region SIGNAL METHODS
################################################################################

func _on_no_line_breaks_gui_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and key.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		(self as Node as Control).accept_event()
		line_submitted.emit()


func _on_text_changed(_value := "") -> void:
	if not chips.consume_text_change():
		return
	if chips.has_unknown_chips():
		push_error("[Dialogic] '%s' not updated: its text holds chips whose shortcodes were lost. Reopen the timeline." % property_name)
		return
	value_changed.emit(property_name, chips.get_raw_text())


func _get_chip_context(_line: int) -> DialogicChipContext:
	var context: DialogicChipContext
	if chip_context_source.is_valid():
		context = chip_context_source.call()
	else:
		var events: Array[DialogicEvent] = [event_resource]
		context = DialogicChipContext.new(null, events, 0)
	context.property = property_name
	return context

#endregion


#region CHIPS
################################################################################

func _copy(caret_index: int) -> void:
	chips.copy(caret_index)


func _cut(caret_index: int) -> void:
	chips.cut(caret_index)


func _paste(caret_index: int) -> void:
	chips.paste(caret_index)


func _get_tooltip(at_position: Vector2) -> String:
	var chip_tooltip := chips.get_tooltip(at_position)
	return chip_tooltip if not chip_tooltip.is_empty() else tooltip_text

#endregion


#region AUTO COMPLETION
################################################################################

## Called if something was typed
func _request_code_completion(force:bool):
	code_completion_helper.request_code_completion(force, self, 0)


## Filters the list of all possible options, depending on what was typed
## Purpose of the different Kinds is explained in [_request_code_completion]
func _filter_code_completion_candidates(candidates:Array) -> Array:
	return code_completion_helper.filter_code_completion_candidates(candidates, self)


## Called when code completion was activated
## Inserts the selected item
func _confirm_code_completion(replace:bool) -> void:
	code_completion_helper.confirm_code_completion(replace, self)

#endregion


#region SYMBOL CLICKING
################################################################################

## Performs an action (like opening a link) when a valid symbol was clicked
func _on_symbol_lookup(symbol, line, column):
	code_completion_helper.symbol_lookup(symbol, line, column)


## Called to test if a symbol can be clicked
func _on_symbol_validate(symbol:String) -> void:
	code_completion_helper.symbol_validate(symbol, self)

#endregion
