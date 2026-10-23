@tool
class_name DialogicTimelineModeBar
extends VBoxContainer

## The timeline editor's mode switch, settings and shortcuts buttons. The timeline editor owns one
## and moves it into the active mode's slot, so it stays in the same place across modes.

signal mode_switch_requested
signal settings_requested
signal shortcuts_requested

const SCENE_PATH := "res://addons/dialogic/Editor/TimelineEditor/timeline_mode_bar.tscn"
## Side of the switch button's icons, in unscaled pixels.
const ICON_SIZE := 16.0


static func new_from_scene() -> DialogicTimelineModeBar:
	return load(SCENE_PATH).instantiate()


func _ready() -> void:
	var icon_size := Vector2.ONE * ICON_SIZE * DialogicUtil.get_editor_scale()
	%DialogueIcon.texture = DialogicUtil.get_event_icon(DialogicTextEvent.new())
	%PenIcon.texture = get_theme_icon("Edit", "EditorIcons")
	%DialogueIcon.custom_minimum_size = icon_size
	%PenIcon.custom_minimum_size = icon_size
	%Settings.icon = load("res://addons/dialogic/Editor/Images/Toolbar/visual-settings.svg")
	%Shortcuts.icon = get_theme_icon("InputEventShortcut", "EditorIcons")

	# The switch button draws its glyphs as children, so they mirror its hover opacity by hand.
	%SwitchContent.modulate.a = DialogicFlatButton.IDLE_OPACITY
	%SwitchMode.mouse_entered.connect(func() -> void: %SwitchContent.modulate.a = 1.0)
	%SwitchMode.mouse_exited.connect(func() -> void: %SwitchContent.modulate.a = DialogicFlatButton.IDLE_OPACITY)
	%SwitchContent.minimum_size_changed.connect(_fit_switch_button)
	_fit_switch_button()

	%SwitchMode.pressed.connect(mode_switch_requested.emit)
	%Settings.pressed.connect(settings_requested.emit)
	%Shortcuts.pressed.connect(shortcuts_requested.emit)


## Shows what the switch button leads to: the text editor ("Aa") from visual mode, the visual
## editor (dialogue icon) from text mode. Settings shape only the visual editor.
func show_mode(is_visual: bool) -> void:
	%TextGlyph.visible = is_visual
	%DialogueIcon.visible = not is_visual
	%SwitchMode.tooltip_text = "Switch to the text editor" if is_visual else "Switch to the visual editor"
	%Settings.visible = is_visual


## A Button doesn't size to its children, so it takes the glyphs' size plus the flat margin.
func _fit_switch_button() -> void:
	var margin := DialogicFlatButton.CONTENT_MARGIN * DialogicUtil.get_editor_scale() * 2.0
	%SwitchMode.custom_minimum_size = %SwitchContent.get_combined_minimum_size() + Vector2(margin, margin)
