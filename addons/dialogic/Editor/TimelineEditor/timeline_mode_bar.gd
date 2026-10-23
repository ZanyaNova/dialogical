@tool
class_name DialogicTimelineModeBar
extends HFlowContainer

## The timeline editor's settings and shortcuts buttons. The timeline editor owns one and moves it
## into the active mode's slot, so it stays in the same place across modes.

signal settings_requested
signal shortcuts_requested

const SCENE_PATH := "res://addons/dialogic/Editor/TimelineEditor/timeline_mode_bar.tscn"


static func new_from_scene() -> DialogicTimelineModeBar:
	return load(SCENE_PATH).instantiate()


func _ready() -> void:
	%Settings.icon = load("res://addons/dialogic/Editor/Images/Toolbar/visual-settings.svg")
	%Shortcuts.icon = get_theme_icon("InputEventShortcut", "EditorIcons")
	%Settings.pressed.connect(settings_requested.emit)
	%Shortcuts.pressed.connect(shortcuts_requested.emit)


## Settings shape only the visual editor.
func show_mode(is_visual: bool) -> void:
	%Settings.visible = is_visual
