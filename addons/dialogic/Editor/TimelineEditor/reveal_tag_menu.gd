@tool
class_name DialogicRevealTagMenu
extends RefCounted

## Wraps the selection in a timeline text field in a reveal tag ([shout]...[/shout]) picked
## from a menu at the caret. The tags are the DialogicRevealEffects listed in the
## dialogic/text/custom_bbcode_effects setting. Opened by SHORTCUT or the context menu.

## Opens the menu at the caret.
const SHORTCUT := "Ctrl+Slash"
## Context menu entry that opens the menu.
const MENU_LABEL := "Wrap in reveal tag…"
## Id of that entry in a text field's context menu, past the built-in and chip ones.
const MENU_ID := TextEdit.MENU_MAX + 2

var _edit: CodeEdit
var _popup: PopupMenu
## The tags the open menu lists, by item index.
var _tags := PackedStringArray()


func _init(code_edit: CodeEdit) -> void:
	_edit = code_edit
	_edit.gui_input.connect(_on_gui_input)
	var menu := _edit.get_menu()
	menu.add_item(MENU_LABEL, MENU_ID)
	menu.id_pressed.connect(_on_menu_id_pressed)


## The tags of the DialogicRevealEffects listed in the custom bbcode effects setting.
static func get_reveal_tags() -> PackedStringArray:
	var tags := PackedStringArray()
	var paths: PackedStringArray = ProjectSettings.get_setting("dialogic/text/custom_bbcode_effects", "").split(",", false)
	for path in paths:
		var effect := load(path.strip_edges()) as DialogicRevealEffect
		if effect:
			tags.append(effect.bbcode)
	return tags


## Shows the menu at the caret.
func open() -> void:
	if not _popup:
		_popup = PopupMenu.new()
		_popup.index_pressed.connect(_on_tag_chosen)
		_edit.add_child(_popup, false, Node.INTERNAL_MODE_BACK)
	_popup.clear()
	_tags = get_reveal_tags()
	for tag in _tags:
		_popup.add_item(tag)
	if _tags.is_empty():
		_popup.add_item("No reveal tags: list DialogicRevealEffects in Settings > Text")
		_popup.set_item_disabled(0, true)
	_popup.reset_size()
	_popup.position = Vector2i(_edit.get_screen_position() + _edit.get_caret_draw_pos())
	_popup.popup()


## Wraps every caret's selection in tag; an empty selection gets the tag pair with the caret
## between, ready to type into.
func wrap_selection(tag: String) -> void:
	var closing := "[/%s]" % tag
	_edit.begin_complex_operation()
	for caret in range(_edit.get_caret_count() - 1, -1, -1):
		var selected := _edit.get_selected_text(caret)
		if _edit.has_selection(caret):
			_edit.delete_selection(caret)
		_edit.insert_text_at_caret("[%s]%s%s" % [tag, selected, closing], caret)
		if selected.is_empty():
			_edit.set_caret_column(_edit.get_caret_column(caret) - closing.length(), false, caret)
	_edit.end_complex_operation()
	_edit.grab_focus()


func _on_gui_input(input: InputEvent) -> void:
	var key := input as InputEventKey
	if key and key.pressed and not key.echo and _edit.editable and key.as_text() == SHORTCUT:
		_edit.accept_event()
		open()


func _on_menu_id_pressed(id: int) -> void:
	if id == MENU_ID:
		open()


func _on_tag_chosen(index: int) -> void:
	if index < _tags.size():
		wrap_selection(_tags[index])
