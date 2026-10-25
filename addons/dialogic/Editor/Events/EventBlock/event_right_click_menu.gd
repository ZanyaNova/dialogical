@tool
extends PopupMenu

var current_event: Node = null

func _ready() -> void:
	if owner.get_parent() is SubViewport:
		return
	clear()
	add_icon_item(get_theme_icon("Duplicate", "EditorIcons"), "Duplicate", 0)
	add_separator()
	add_icon_item(get_theme_icon("PlayStart", "EditorIcons"), "Play from here", 1)
	add_separator()
	add_icon_item(get_theme_icon("Help", "EditorIcons"), "Documentation", 2)
	add_icon_item(get_theme_icon("CodeHighlighter", "EditorIcons"), "Open Code", 3)
	add_separator()
	add_icon_item(get_theme_icon("ArrowUp", "EditorIcons"), "Move up", 4)
	add_icon_item(get_theme_icon("ArrowDown", "EditorIcons"), "Move down", 5)
	add_separator()
	add_icon_item(get_theme_icon("Remove", "EditorIcons"), "Delete", 6)

	var menu_background := StyleBoxFlat.new()
	menu_background.bg_color = get_parent().get_theme_color("base_color", "Editor")
	add_theme_stylebox_override("panel", menu_background)
	add_theme_stylebox_override("hover", get_theme_stylebox("FocusViewport", "EditorStyles"))
	about_to_popup.connect(_update_voicing_item)


# "Add voicing…" ends the menu on text blocks while a provider binds voices. Added per popup,
# after the fixed items, because the event block disables items by index.
func _update_voicing_item() -> void:
	var id := DialogicVisualTimelineEditor.ADD_VOICING_ID
	if get_item_index(id) != -1:
		remove_item(get_item_index(id))
		remove_item(item_count - 1)
	if not current_event or not current_event.resource is DialogicTextEvent:
		return
	if DialogicChipRegistry.get_voice_provider() == null:
		return
	var label := "Add voicing…" if str(current_event.resource.voice).is_empty() else "Change voicing…"
	add_separator()
	add_icon_item(get_theme_icon("AudioStreamPlayer", "EditorIcons"), label, id)
