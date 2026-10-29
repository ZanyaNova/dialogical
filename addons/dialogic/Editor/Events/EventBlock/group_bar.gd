@tool
class_name DialogicGroupBar
extends MarginContainer

## A question's whole row (DialogicQuestionEvent): its fields and its choices' count in a pill,
## and the fold chevron at the row's right end. Folded, it lists each choice's summary beside the
## pill.

signal fold_toggled(folded: bool)

const SUMMARY_SEPARATOR := " / "
## Injected by the owning event block; the pill's opacity is the line opacity setting.
var settings := DialogicVisualEditorSettings.new()

var _color := Color.WHITE
# Duplicated in _ready() so each pill can take its own group's color.
var _style: StyleBoxFlat
# Duplicated in _ready(): after the group's fields the count drops its left margin, so the gap
# before it matches the label's right margin and the pill's padding after it.
var _count_style: StyleBox
var _count_margin_left := 0.0


func _ready() -> void:
	if get_parent() is SubViewport:
		return
	_style = %Pill.get_theme_stylebox("panel").duplicate()
	%Pill.add_theme_stylebox_override("panel", _style)
	_count_style = %CountLabel.get_theme_stylebox("normal").duplicate()
	_count_margin_left = _count_style.get_margin(SIDE_LEFT)
	%CountLabel.add_theme_stylebox_override("normal", _count_style)
	%SummaryLabel.add_theme_color_override("font_color", get_theme_color("font_placeholder_color", "Editor"))
	%FoldButton.toggled.connect(_on_fold_button_toggled)


func refresh(color: Color, count_text: String, folded: bool, summaries: PackedStringArray) -> void:
	_color = color
	_update_pill_color()
	# As the row chevron's, its hover background takes the event's color.
	(%FoldButton as DialogicFlatButton).tint = color
	%CountLabel.text = count_text
	_count_style.content_margin_left = 0.0 if %GroupFields.get_child_count() > 0 else _count_margin_left
	%FoldButton.set_pressed_no_signal(folded)
	%FoldButton.icon = DialogicUtil.get_chevron_icon(self, folded)
	# Empty while open, the summary still takes the free room, so the chevron ends the row.
	%SummaryLabel.text = SUMMARY_SEPARATOR.join(summaries) if folded else ""


## The pill's holder for the question's fields (DialogicEvent.Location.GROUP), before the count.
func get_fields() -> HBoxContainer:
	return %GroupFields


## Where the group's hierarchy line leaves the pill: half a pill height in, at its bottom.
func get_line_origin() -> Vector2:
	var pill_rect: Rect2 = %Pill.get_global_rect()
	return Vector2(pill_rect.position.x + pill_rect.size.y / 2.0, pill_rect.end.y)


func get_pill() -> Control:
	return %Pill


func get_fold_button() -> Button:
	return %FoldButton


## Just the pill, as beside a sticky row's header: no summary room and no chevron, so the header
## follows the pill as closely as a row's own fields follow each other.
func show_pill_only() -> void:
	%SummaryLabel.hide()
	%FoldButton.hide()
	add_theme_constant_override("margin_right", 0)


func _update_pill_color() -> void:
	# Fixed at the line opacity setting, selected or not: a block reads far brighter than a line of
	# the same alpha, so a run of choices stays quiet.
	_style.bg_color = Color(_color, _color.a * settings.line_opacity)
	# The count and summary are neither dialogue nor a name, so they dim like other text.
	%CountLabel.modulate.a = settings.other_text_opacity
	%SummaryLabel.modulate.a = settings.other_text_opacity


func _on_fold_button_toggled(folded: bool) -> void:
	fold_toggled.emit(folded)
