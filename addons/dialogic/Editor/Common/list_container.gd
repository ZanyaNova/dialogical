@tool
class_name DialogicListContainer
extends MarginContainer

## Holds a list of like things one indent level in, under a faint line that drops from the list's
## top and ends in a short stroke past its last item, the way the timeline draws a group.

## Thickness of the line, in unscaled pixels: the default of DialogicVisualEditorSettings.line_width.
## Fields get no visual settings, so it stays at the default when the setting changes.
const LINE_WIDTH := 2.0
## Opacity of the line in line_color; matches an unselected timeline group line.
const LINE_ALPHA := 0.25
## Length of the stroke the line ends with, from the line, in unscaled pixels.
const END_STROKE_LENGTH := 16.0
## Space below the last item that the end stroke runs through, in unscaled pixels.
const END_GAP := 6.0

## Color the line is drawn in at LINE_ALPHA, usually the owning event's color. Transparent uses
## the editor font color.
@export var line_color := Color.TRANSPARENT:
	set(value):
		line_color = value
		queue_redraw()

## Off keeps the indent and end gap but draws no line, for a list whose event block already draws
## one down its body (DialogicEvent.body_shows_list).
@export var line_visible := true:
	set(value):
		line_visible = value
		queue_redraw()


func _ready() -> void:
	var editor_scale := DialogicUtil.get_editor_scale()
	add_theme_constant_override("margin_left", int(DialogicEventBlock.indent_size * editor_scale))
	add_theme_constant_override("margin_bottom", int(END_GAP * editor_scale))


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		queue_redraw()


func _draw() -> void:
	if not line_visible:
		return
	var editor_scale := DialogicUtil.get_editor_scale()
	var width := LINE_WIDTH * editor_scale
	var base := line_color if line_color.a > 0.0 else get_theme_color("font_color", "Editor")
	var origin := Vector2(DialogicEventBlock.indent_size * editor_scale / 2.0, 0.0)
	DialogicHierarchyLine.draw(
		self, origin, size.y - width / 2.0, END_STROKE_LENGTH * editor_scale, width,
		Color(base, base.a * LINE_ALPHA)
	)
