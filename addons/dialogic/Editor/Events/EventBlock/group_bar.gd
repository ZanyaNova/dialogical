@tool
class_name DialogicGroupBar
extends PanelContainer

## Header above a run of grouped events (Choices): their count and a fold toggle.
## Folded, it stands in for the whole run and lists each member's summary.

signal fold_toggled(folded: bool)

const SUMMARY_SEPARATOR := " / "

# Duplicated in _ready() so each bar can take its own group's color.
var _style: StyleBoxFlat


func _ready() -> void:
	if get_parent() is SubViewport:
		return
	_style = get_theme_stylebox("panel").duplicate()
	add_theme_stylebox_override("panel", _style)
	%FoldButton.toggled.connect(_on_fold_button_toggled)


func refresh(color: Color, count_text: String, folded: bool, summaries: PackedStringArray) -> void:
	_style.bg_color = color
	%CountLabel.text = count_text
	%FoldButton.set_pressed_no_signal(folded)
	%FoldButton.icon = get_theme_icon("CodeFoldedRightArrow" if folded else "CodeFoldDownArrow", "EditorIcons")
	%SummaryLabel.visible = folded
	%SummaryLabel.text = SUMMARY_SEPARATOR.join(summaries)
	# Folded, the bar fills the row so the summary has room before it truncates.
	size_flags_horizontal = SIZE_FILL if folded else SIZE_SHRINK_BEGIN


## Outlines the bar while it is the only visible part of a selected group.
func set_selected(is_selected: bool) -> void:
	_style.border_color = get_theme_color("accent_color", "Editor")
	_style.set_border_width_all(2 if is_selected else 0)


func _on_fold_button_toggled(folded: bool) -> void:
	fold_toggled.emit(folded)
