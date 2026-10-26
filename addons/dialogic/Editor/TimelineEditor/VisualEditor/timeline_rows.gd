@tool
class_name DialogicTimelineRows
extends Container

## Stacks rows as a VBoxContainer does (whole pixels, "separation" between shown rows), but leaves
## their widths out of its own minimum. So %Timeline and the sticky rows stay as wide as the view: a
## row whose minimum passes it runs past the edge alone, clipped there, and every other row keeps
## the view's width.


func _get_minimum_size() -> Vector2:
	var height := 0
	var shown := 0
	for child in _get_stacked():
		height += int(child.get_combined_minimum_size().y)
		shown += 1
	return Vector2(0.0, height + maxi(shown - 1, 0) * get_theme_constant("separation"))


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN:
		return
	var separation := get_theme_constant("separation")
	var y := 0
	for child in _get_stacked():
		var minimum := child.get_combined_minimum_size()
		fit_child_in_rect(child, Rect2(0.0, y, maxf(size.x, minimum.x), int(minimum.y)))
		y += int(minimum.y) + separation


# Internal children included: the visual editor's top and bottom spacers are internal.
func _get_stacked() -> Array[Control]:
	var stacked: Array[Control] = []
	for child in get_children(true):
		var control := child as Control
		if control and control.visible and not control.top_level:
			stacked.append(control)
	return stacked
