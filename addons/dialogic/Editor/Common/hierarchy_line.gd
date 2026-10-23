@tool
class_name DialogicHierarchyLine
extends RefCounted

## Draws the lines linking a header to what it contains: down from the header, then rounding into
## a horizontal end stroke. The timeline's group lines and DialogicListContainer share it.

## Radius of the bend where the line turns into its end stroke, in unscaled pixels.
const CORNER_RADIUS := 6.0
## Segments per bend and per end cap; more is smoother.
const CORNER_SEGMENTS := 6


## Draws on canvas straight down from origin, its square end hidden under the header it leaves,
## rounding into a horizontal stroke of h_length at bottom_y. With h_length 0 it just ends.
## One polyline, so translucent lines don't darken where pieces would overlap.
static func draw(canvas: CanvasItem, origin: Vector2, bottom_y: float, h_length: float, width: float, color: Color) -> void:
	if bottom_y <= origin.y:
		return
	var points := PackedVector2Array([origin])
	var radius := minf(CORNER_RADIUS * DialogicUtil.get_editor_scale(), minf(bottom_y - origin.y, h_length))
	if radius <= 0.0:
		points.append(Vector2(origin.x, bottom_y))
		canvas.draw_polyline(points, color, width, true)
		_draw_round_cap(canvas, points[-1], Vector2.DOWN, width, color)
		return
	# Quarter circle from heading down (angle PI, left of center) to heading right (PI/2, below it).
	var center := Vector2(origin.x + radius, bottom_y - radius)
	for i in range(CORNER_SEGMENTS + 1):
		var angle := PI - (PI / 2.0) * i / CORNER_SEGMENTS
		points.append(center + Vector2.from_angle(angle) * radius)
	points.append(Vector2(origin.x + h_length, bottom_y))
	canvas.draw_polyline(points, color, width, true)
	_draw_round_cap(canvas, points[-1], Vector2.RIGHT, width, color)


## A half disc past a line's end, so it covers no part of the line itself.
static func _draw_round_cap(canvas: CanvasItem, end: Vector2, direction: Vector2, width: float, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(CORNER_SEGMENTS + 1):
		var angle := direction.angle() - PI / 2.0 + PI * i / CORNER_SEGMENTS
		points.append(end + Vector2.from_angle(angle) * width / 2.0)
	canvas.draw_colored_polygon(points, color)
