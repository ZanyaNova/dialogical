@tool
class_name DialogicVisualEditorSettingsPanel
extends PanelContainer

## Side panel of the visual editor's settings, one row per DialogicVisualEditorSettings.DEFINITIONS
## entry, in the container named by its section.


func setup(settings: DialogicVisualEditorSettings) -> void:
	var sections: Dictionary[StringName, VBoxContainer] = {
		DialogicVisualEditorSettings.LAYOUT: %LayoutSection,
		DialogicVisualEditorSettings.THEME: %ThemeSection,
		DialogicVisualEditorSettings.FONT: %FontSection,
	}
	for definition in DialogicVisualEditorSettings.DEFINITIONS:
		if not sections.has(definition.section):
			push_error("[Dialogic] Visual editor setting '%s' names unknown section '%s'." % [definition.key, definition.section])
			continue
		var row := DialogicVisualEditorSettingRow.new_from_scene()
		sections[definition.section].add_child(row)
		row.setup(definition, settings)
