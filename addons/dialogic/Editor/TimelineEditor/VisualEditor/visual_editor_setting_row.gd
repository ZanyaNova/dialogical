@tool
class_name DialogicVisualEditorSettingRow
extends HBoxContainer

## One setting in the settings panel: its name, then a switch, a slider with a number box, or a file
## picker.

const SCENE_PATH := "res://addons/dialogic/Editor/TimelineEditor/VisualEditor/visual_editor_setting_row.tscn"
const FILE_FIELD_PATH := "res://addons/dialogic/Editor/Events/Fields/field_file.tscn"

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
	var is_range := definition.kind == DialogicVisualEditorSettings.Kind.FLOAT
	%Switch.visible = is_bool
	%Slider.visible = is_range
	%Number.visible = is_range
	if definition.kind == DialogicVisualEditorSettings.Kind.FILE:
		var field: DialogicVisualEditorField = load(FILE_FIELD_PATH).instantiate()
		field.property_name = definition.label
		$Controls.add_child(field)
		field._load_display_info({"file_filter": definition.file_filter, "access": EditorFileDialog.ACCESS_FILESYSTEM})
		field.set_value(settings.get(_key))
		field.value_changed.connect(func(_property: String, value: Variant) -> void: _on_value_changed(value))
		return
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
