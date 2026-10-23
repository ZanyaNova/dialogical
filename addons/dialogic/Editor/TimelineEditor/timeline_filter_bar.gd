@tool
class_name DialogicTimelineFilterBar
extends PanelContainer

## The bright bar across the top of the visual timeline editor while it is filtered, so a filtered
## view can't be mistaken for the whole timeline. Holds the query, the match count and a close X.

signal query_changed(query: String)
## Enter in the query: jump to the next match; Shift+Enter, the previous.
signal next_requested(backwards: bool)
signal closed

## Bar color: loud on purpose.
const BAR_COLOR := Color(0.98, 0.82, 0.15)
## Query field and label color on the bar, dark enough to read on BAR_COLOR.
const TEXT_COLOR := Color(0.08, 0.08, 0.08)
## Query field background on the bar.
const FIELD_COLOR := Color(1.0, 0.95, 0.7)


func _ready() -> void:
	var editor_scale := DialogicUtil.get_editor_scale()
	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = BAR_COLOR
	bar_style.set_content_margin_all(4.0 * editor_scale)
	add_theme_stylebox_override("panel", bar_style)

	var field_style := StyleBoxFlat.new()
	field_style.bg_color = FIELD_COLOR
	field_style.set_corner_radius_all(int(DialogicUtil.FIELD_CORNER_RADIUS * editor_scale))
	field_style.content_margin_left = DialogicUtil.FIELD_PADDING_X * editor_scale
	field_style.content_margin_right = DialogicUtil.FIELD_PADDING_X * editor_scale
	for state: String in ["normal", "focus"]:
		%Query.add_theme_stylebox_override(state, field_style)
	%Query.add_theme_color_override("font_color", TEXT_COLOR)
	%Query.add_theme_color_override("caret_color", TEXT_COLOR)
	%Query.add_theme_color_override("font_placeholder_color", Color(TEXT_COLOR, 0.5))
	%MatchCount.add_theme_color_override("font_color", TEXT_COLOR)
	%Close.icon = get_theme_icon("Close", "EditorIcons")
	%Close.add_theme_color_override("icon_normal_color", TEXT_COLOR)
	%Close.add_theme_color_override("icon_hover_color", TEXT_COLOR)

	%Query.text_changed.connect(query_changed.emit)
	%Query.gui_input.connect(_on_query_gui_input)
	%Close.pressed.connect(close)


## Shows the bar with the query field focused and its text selected for typing over.
func open() -> void:
	show()
	%Query.grab_focus()
	%Query.select_all()


func close() -> void:
	hide()
	%Query.text = ""
	closed.emit()


func get_query() -> String:
	return %Query.text


func set_match_count(count: int) -> void:
	%MatchCount.text = "%d match%s" % [count, "" if count == 1 else "es"]


func _on_query_gui_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode == KEY_ESCAPE:
		close()
		accept_event()
	elif key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		next_requested.emit(key.shift_pressed)
		accept_event()
