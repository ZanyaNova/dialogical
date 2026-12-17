@tool
class_name DialogicVisualEditorSettings
extends RefCounted

## Per-user look of the visual timeline editor, saved as one Dictionary under SETTING.
## Every assignment emits changed, so consumers re-apply live while a slider drags.

## key is the setting assigned, so a consumer can skip what it doesn't depend on.
signal changed(key: StringName)

const SETTING := "dialogic/editor/visual_settings"

## FILE is a path anywhere on disk, picked with file_filter: these settings are per-user and never
## ship, so they needn't live in the project.
enum Kind {BOOL, FLOAT, FILE}

## One row of the settings panel. section names the panel container the row goes in.
class Definition:
	var key: StringName
	var label: String
	var tooltip: String
	var section: StringName
	var kind: Kind
	var min_value: float
	var max_value: float
	var step: float
	var file_filter := ""

	func _init(setting_key: StringName, setting_label: String, setting_section: StringName, setting_tooltip: String,
			setting_kind := Kind.BOOL, setting_min := 0.0, setting_max := 1.0, setting_step := 0.01,
			setting_file_filter := "") -> void:
		key = setting_key
		label = setting_label
		section = setting_section
		tooltip = setting_tooltip
		kind = setting_kind
		min_value = setting_min
		max_value = setting_max
		step = setting_step
		file_filter = setting_file_filter


## Panel sections; DialogicVisualEditorSettingsPanel has a container for each.
const LAYOUT := &"Layout"
const THEME := &"Theme"
const FONT := &"Font"

## The panel's rows, in order. Adding a setting is a var below plus one entry here.
static var DEFINITIONS: Array[Definition] = [
	Definition.new(&"minimap", "Minimap", LAYOUT,
			"Overview of the timeline beside it. Off brings back the scroll bar."),
	Definition.new(&"minimap_min_compression", "Minimap min compression", LAYOUT,
			"How far the minimap shrinks a long timeline to fit it whole, as a fraction of its full scale. Lower fits more before the map scrolls and the scroll bar returns; higher keeps short rows apart.",
			Kind.FLOAT, 0.1, 1.0, 0.05),
	Definition.new(&"minimap_labels_pinned", "Pin minimap labels", LAYOUT,
			"Label icons and names stay beside the minimap, which narrows the rows; off, they show over the rows while the mouse is on the map. Click an icon or name to jump to its label."),
	Definition.new(&"dialogue_right_justified", "Dialogue right-justified", LAYOUT,
			"Spoken lines hug the right edge of their row; off, they follow the speaker."),
	Definition.new(&"choices_right_justified", "Choices right-justified", LAYOUT,
			"Choice text hugs the right edge of its row; off, it follows the icon."),
	Definition.new(&"group_lines", "Choice group lines", LAYOUT,
			"A line from each choice group's pill down past its last choice; off, the pill alone marks the group."),
	Definition.new(&"branch_lines", "Branch lines on every event", LAYOUT,
			"A line down the left of every event's body, as on choices and conditions; off, only events that contain events or show a list get one."),
	Definition.new(&"dialogue_max_width", "Dialogue max width", LAYOUT,
			"Widest a spoken line or choice text grows before it wraps, in pixels, so lines read like chat bubbles.",
			Kind.FLOAT, 200.0, 1600.0, 10.0),
	Definition.new(&"row_spacing", "Row spacing", LAYOUT,
			"Vertical gap between timeline rows, in pixels.", Kind.FLOAT, 0.0, 24.0, 1.0),
	Definition.new(&"line_opacity", "Line opacity", THEME,
			"Opacity of hierarchy lines whose event isn't selected. Group lines stay fainter.", Kind.FLOAT),
	Definition.new(&"line_width", "Line width", THEME,
			"Thickness of the hierarchy lines down from branch, group and list icons, in pixels. Thinner reads quieter beside the rows; thicker finds a branch's end at a glance.",
			Kind.FLOAT, 1.0, 6.0, 0.5),
	Definition.new(&"icon_backgrounds", "Use icon backgrounds", THEME,
			"Event icons sit on a block of the event's color; off, the icon itself takes the color."),
	Definition.new(&"row_highlight_unfocused", "Row highlight, unfocused", THEME,
			"Background opacity of a row that isn't selected or hovered.", Kind.FLOAT),
	Definition.new(&"row_highlight_hover", "Row highlight, hover", THEME,
			"Background opacity of the row under the mouse.", Kind.FLOAT),
	Definition.new(&"row_highlight_focused", "Row highlight, focused", THEME,
			"Background opacity of a selected row.", Kind.FLOAT),
	Definition.new(&"row_content_unfocused", "Row content, unfocused", THEME,
			"Opacity of the fields of a row that isn't selected or hovered.", Kind.FLOAT),
	Definition.new(&"row_content_hover", "Row content, hover", THEME,
			"Opacity of the fields of the row under the mouse.", Kind.FLOAT),
	Definition.new(&"row_content_focused", "Row content, focused", THEME,
			"Opacity of the fields of a selected row.", Kind.FLOAT),
	Definition.new(&"background_image", "Background image", THEME,
			"Image behind the timeline, covering it. Clear it for none.", Kind.FILE, 0.0, 1.0, 0.01,
			"*.jpg, *.jpeg, *.png, *.webp, *.svg; Image Files"),
	Definition.new(&"background_center_opacity", "Background center opacity", THEME,
			"Opacity of the background image at the middle of the timeline, where rows are read.", Kind.FLOAT),
	Definition.new(&"background_edge_opacity", "Background edge opacity", THEME,
			"Opacity of the background image at the corners of the timeline.", Kind.FLOAT),
	Definition.new(&"background_falloff", "Background falloff", THEME,
			"How the opacity moves from center to edge. Higher keeps the center opacity further out and gathers the edge opacity into the corners; lower spreads it inward.",
			Kind.FLOAT, 0.25, 8.0, 0.05),
	Definition.new(&"background_blur", "Background blur", THEME,
			"Blurs the background image, so it reads as colour and shape behind the rows. Roughly the blur's reach in image pixels; 0 is sharp.",
			Kind.FLOAT, 0.0, 64.0, 1.0),
	Definition.new(&"bold_dialogue", "Bold dialogue", FONT,
			"Spoken lines and choice text use the editor's bold font."),
	Definition.new(&"dialogue_opacity", "Dialogue opacity", FONT,
			"Opacity of spoken lines and choice text.", Kind.FLOAT),
	Definition.new(&"character_opacity", "Character name opacity", FONT,
			"Opacity of character names: the speaker of a line, the character joining or leaving.", Kind.FLOAT),
	Definition.new(&"other_text_opacity", "Other text opacity", FONT,
			"Opacity of every other field and label, so spoken lines stand out.", Kind.FLOAT),
]

var minimap := true:
	set(value): minimap = value; _changed(&"minimap")
## Fraction of DialogicTimelineMinimap.MAP_SCALE the map may shrink to; 1 never shrinks it.
var minimap_min_compression := 0.35:
	set(value): minimap_min_compression = value; _changed(&"minimap_min_compression")
var minimap_labels_pinned := false:
	set(value): minimap_labels_pinned = value; _changed(&"minimap_labels_pinned")
var dialogue_right_justified := true:
	set(value): dialogue_right_justified = value; _changed(&"dialogue_right_justified")
var choices_right_justified := true:
	set(value): choices_right_justified = value; _changed(&"choices_right_justified")
var group_lines := false:
	set(value): group_lines = value; _changed(&"group_lines")
var branch_lines := false:
	set(value): branch_lines = value; _changed(&"branch_lines")
## In unscaled pixels.
var dialogue_max_width := 700.0:
	set(value): dialogue_max_width = value; _changed(&"dialogue_max_width")
## In unscaled pixels.
var row_spacing := 7.0:
	set(value): row_spacing = value; _changed(&"row_spacing")
var line_opacity := 0.14:
	set(value): line_opacity = value; _changed(&"line_opacity")
## In unscaled pixels.
var line_width := 2.0:
	set(value): line_width = value; _changed(&"line_width")
var icon_backgrounds := false:
	set(value): icon_backgrounds = value; _changed(&"icon_backgrounds")
var row_highlight_unfocused := 0.05:
	set(value): row_highlight_unfocused = value; _changed(&"row_highlight_unfocused")
var row_highlight_hover := 0.105:
	set(value): row_highlight_hover = value; _changed(&"row_highlight_hover")
var row_highlight_focused := 0.21:
	set(value): row_highlight_focused = value; _changed(&"row_highlight_focused")
var row_content_unfocused := 0.8:
	set(value): row_content_unfocused = value; _changed(&"row_content_unfocused")
var row_content_hover := 1.0:
	set(value): row_content_hover = value; _changed(&"row_content_hover")
var row_content_focused := 1.0:
	set(value): row_content_focused = value; _changed(&"row_content_focused")
## A path anywhere on disk; empty shows no background.
var background_image := "":
	set(value): background_image = value; _changed(&"background_image")
var background_center_opacity := 0.0:
	set(value): background_center_opacity = value; _changed(&"background_center_opacity")
var background_edge_opacity := 0.3:
	set(value): background_edge_opacity = value; _changed(&"background_edge_opacity")
## Exponent on the distance from center, 0 there and 1 at the corners.
var background_falloff := 2.0:
	set(value): background_falloff = value; _changed(&"background_falloff")
## Image pixels the blur reaches; 0 shows the image sharp.
var background_blur := 0.0:
	set(value): background_blur = value; _changed(&"background_blur")
var bold_dialogue := true:
	set(value): bold_dialogue = value; _changed(&"bold_dialogue")
var dialogue_opacity := 1.0:
	set(value): dialogue_opacity = value; _changed(&"dialogue_opacity")
## Opacity of character names: the speaker of a line, the character joining or leaving.
var character_opacity := 1.0:
	set(value): character_opacity = value; _changed(&"character_opacity")
## Opacity of every text that is neither dialogue nor a character name.
var other_text_opacity := 0.73:
	set(value): other_text_opacity = value; _changed(&"other_text_opacity")

var _save_queued := false
var _loading := false


## The user's saved settings; anything never saved keeps its default.
static func load_saved() -> DialogicVisualEditorSettings:
	var settings := DialogicVisualEditorSettings.new()
	var saved: Dictionary = DialogicUtil.get_editor_setting(SETTING, {})
	settings._loading = true
	for definition in DEFINITIONS:
		if saved.has(definition.key):
			settings.set(definition.key, saved[definition.key])
	settings._loading = false
	return settings


func save() -> void:
	_save_queued = false
	var values := {}
	for definition in DEFINITIONS:
		values[definition.key] = get(definition.key)
	DialogicUtil.set_editor_setting(SETTING, values)


func _changed(key: StringName) -> void:
	if _loading:
		return
	changed.emit(key)
	# One write per frame while a slider drags.
	if not _save_queued:
		_save_queued = true
		save.call_deferred()
