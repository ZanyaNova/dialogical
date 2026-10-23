@tool
class_name DialogicVisualEditorSettingRow
extends HBoxContainer

## One setting in the settings panel: its name, then a switch or a slider with a number box.

const SCENE_PATH := "res://addons/dialogic/Editor/TimelineEditor/VisualEditor/visual_editor_setting_row.tscn"

var _settings: DialogicVisualEditorSettings
var _key: StringName


static func new_from_scene() -> DialogicVisualEditorSettingRow:
	return load(SCENE_PATH).instantiate()


func setup(definition: DialogicVisualEditorSettings.Definition, settings: DialogicVisualEditorSettings) -> void:
	_settings = settings
	_key = definition.key
	%Name.text = definition.label
	tooltip_text = definition.tooltip
	%Name.tooltip_text = definition.tooltip
	var is_bool := definition.kind == DialogicVisualEditorSettings.Kind.BOOL
	%Switch.visible = is_bool
	%Slider.visible = not is_bool
	%Number.visible = not is_bool
	if is_bool:
		%Switch.button_pressed = settings.get(_key)
		%Switch.toggled.connect(_on_value_changed)
		return
	for range_control: Range in [%Slider, %Number]:
		range_control.min_value = definition.min_value
		range_control.max_value = definition.max_value
		range_control.step = definition.step
		range_control.value = settings.get(_key)
		range_control.value_changed.connect(_on_value_changed)


func _on_value_changed(value: Variant) -> void:
	if value is float:
		%Slider.set_value_no_signal(value)
		%Number.set_value_no_signal(value)
	_settings.set(_key, value)
