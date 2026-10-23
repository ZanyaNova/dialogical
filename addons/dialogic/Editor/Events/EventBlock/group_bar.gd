@tool
class_name DialogicGroupBar
extends HBoxContainer

## Header above a run of grouped events (Choices): their count and a fold toggle in a pill.
## Folded, it stands in for the whole run and lists each member's summary beside the pill.

signal fold_toggled(folded: bool)

const SUMMARY_SEPARATOR := " / "
## Injected by the owning event block; the pill's opacity follows the line opacity setting.
var settings := DialogicVisualEditorSettings.new()

var _color := Color.WHITE
var _selected := false
# Duplicated in _ready() so each pill can take its own group's color.
var _style: StyleBoxFlat


func _ready() -> void:
	if get_parent() is SubViewport:
		return
	_style = %Pill.get_theme_stylebox("panel").duplicate()
	%Pill.add_theme_stylebox_override("panel", _style)
	%SummaryLabel.add_theme_color_override("font_color", get_theme_color("font_placeholder_color", "Editor"))
	%FoldButton.toggled.connect(_on_fold_button_toggled)


func refresh(color: Color, count_text: String, folded: bool, summaries: PackedStringArray) -> void:
	_color = color
	_update_pill_color()
	%CountLabel.text = count_text
	%FoldButton.set_pressed_no_signal(folded)
	%FoldButton.icon = get_theme_icon("CodeFoldedRightArrow" if folded else "CodeFoldDownArrow", "EditorIcons")
	%SummaryLabel.visible = folded
	%SummaryLabel.text = SUMMARY_SEPARATOR.join(summaries)
	# Folded, the row fills the width so the summary has room before it truncates.
	size_flags_horizontal = SIZE_FILL if folded else SIZE_SHRINK_BEGIN


## The pill brightens while its whole group is selected, as the hierarchy lines do.
func set_selected(is_selected: bool) -> void:
	_selected = is_selected
	_update_pill_color()


## Where the group's hierarchy line leaves the pill: under the fold arrow, at the pill's bottom.
func get_line_origin() -> Vector2:
	var pill_rect: Rect2 = %Pill.get_global_rect()
	return Vector2(%FoldButton.get_global_rect().get_center().x, pill_rect.end.y)


func _update_pill_color() -> void:
	# Never more opaque than its line, so a run of choices doesn't shout.
	_style.bg_color = Color(_color, _color.a * DialogicTimelineArea.get_group_line_alpha(settings, _selected))
	# The count and summary are neither dialogue nor a name, so they dim like other text.
	%CountLabel.modulate.a = settings.other_text_opacity
	%SummaryLabel.modulate.a = settings.other_text_opacity


func _on_fold_button_toggled(folded: bool) -> void:
	fold_toggled.emit(folded)
