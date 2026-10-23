@tool
class_name DialogicTimelineModeSwitch
extends Button

## The toolbar button that switches the timeline editor between its visual and text modes. Its
## glyphs show the mode it leads to.

const SCENE_PATH := "res://addons/dialogic/Editor/TimelineEditor/timeline_mode_switch.tscn"
## Side of the button's icons, in unscaled pixels.
const ICON_SIZE := 16.0


static func new_from_scene() -> DialogicTimelineModeSwitch:
	return load(SCENE_PATH).instantiate()


func _ready() -> void:
	var icon_size := Vector2.ONE * ICON_SIZE * DialogicUtil.get_editor_scale()
	%DialogueIcon.texture = DialogicUtil.get_event_icon(DialogicTextEvent.new())
	%PenIcon.texture = get_theme_icon("Edit", "EditorIcons")
	%DialogueIcon.custom_minimum_size = icon_size
	%PenIcon.custom_minimum_size = icon_size
	%Content.minimum_size_changed.connect(_fit_to_content)
	_fit_to_content()


## Shows what the button leads to: the text editor ("Aa") from visual mode, the visual editor
## (dialogue icon) from text mode.
func show_mode(is_visual: bool) -> void:
	%TextGlyph.visible = is_visual
	%DialogueIcon.visible = not is_visual
	tooltip_text = "Switch to the text editor" if is_visual else "Switch to the visual editor"


## A Button doesn't size to its children, so it takes the glyphs' size plus its stylebox margins.
func _fit_to_content() -> void:
	custom_minimum_size = %Content.get_combined_minimum_size() + get_theme_stylebox("normal").get_minimum_size()
