@tool
class_name DialogicTimelineArea
extends ScrollContainer

# Script of the TimelineArea (that contains the event blocks).
# Manages the drawing of the event lines and event dragging.


enum DragTypes {NOTHING, NEW_EVENT, EXISTING_EVENTS, GENERATED_EVENT}

## Distance from the top or bottom edge where a drag starts scrolling, in unscaled pixels.
const AUTO_SCROLL_MARGIN := 48.0
## Scroll speed with the mouse at or past the edge, in unscaled pixels per second.
const AUTO_SCROLL_MAX_SPEED := 1200.0


## The entry a drop point is over, and which half of it.
class DropHit:
	var entry: DialogicTimelineEntry
	var lower_half: bool

	func _init(hit_entry: DialogicTimelineEntry, is_lower_half: bool) -> void:
		entry = hit_entry
		lower_half = is_lower_half

var drag_type: DragTypes = DragTypes.NOTHING
var drag_data: Variant
var drag_to_position := 0:
	set(value):
		drag_to_position = value
		drag_to_position_updated = true
var dragging := false
var drag_to_position_updated := false
# scroll_vertical is an int; slow speeds would truncate to zero without carrying the fraction.
var _auto_scroll_remainder := 0.0


signal drag_completed(type, index, data)
signal drag_canceled()


func _ready() -> void:
	if owner.get_parent() is SubViewport:
		return

	resized.connect(add_extra_scroll_area_to_timeline)
	%Timeline.child_entered_tree.connect(add_extra_scroll_area_to_timeline)

	# This prevents the view to turn black if you are editing this scene in Godot
	if find_parent("EditorView"):
		%TimelineArea.get_theme_color("background_color", "CodeEdit")


#region EVENT DRAGGING
################################################################################

func start_dragging(type:DragTypes, data:Variant) -> void:
	dragging = true
	drag_type = type
	drag_data = data
	drag_to_position_updated = false


func _input(event:InputEvent) -> void:
	if !dragging:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if !event.is_pressed():
			finish_dragging()


func _process(delta:float) -> void:
	if !dragging:
		return

	var mouse := get_global_mouse_position()
	_auto_scroll(delta, mouse)

	var hit := get_drop_hit(mouse)
	if hit:
		drag_to_position = get_drop_index(hit.entry, hit.lower_half)
		queue_redraw()
		return

	if get_global_rect().has_point(mouse):
		if %Timeline.get_child_count():
			var last_child := %Timeline.get_child(-1)
			if get_global_mouse_position().y > last_child.global_position.y + last_child.size.y:
				drag_to_position = %Timeline.get_child_count()
				queue_redraw()
				return
		else:
			drag_to_position = 0
			queue_redraw()
			return



func finish_dragging() -> void:
	dragging = false
	if drag_to_position_updated and get_global_rect().has_point(get_global_mouse_position()):
		drag_completed.emit(drag_type, drag_to_position, drag_data)
	else:
		drag_canceled.emit()
	queue_redraw()


## The visible entry under global_pos, or null over empty space or outside the scroll area.
func get_drop_hit(global_pos: Vector2) -> DropHit:
	if not get_global_rect().has_point(global_pos):
		return null
	for child in %Timeline.get_children():
		# Collapsed contents keep stale rects that overlap the visible blocks below.
		if not child is DialogicTimelineEntry or not child.visible:
			continue
		var rect: Rect2 = child.get_global_rect()
		if global_pos.y > rect.position.y and global_pos.y < rect.end.y:
			return DropHit.new(child, global_pos.y > rect.get_center().y)
	return null


## The %Timeline index a drop on entry inserts at: above it for the upper half, below it for
## the lower. A collapsed branch hides what is below its header, so the whole header drops above.
## A folded group stands in for its run, so its lower half drops after the run.
static func get_drop_index(entry: DialogicTimelineEntry, lower_half: bool) -> int:
	var block := entry as DialogicEventBlock
	if block != null and block.is_group_folded():
		return block.get_group_end().get_index() + 1 if lower_half else block.get_index()
	var is_collapsed_branch := block != null and block.end_node != null and block.collapsed
	if lower_half and not is_collapsed_branch:
		return entry.get_index() + 1
	return entry.get_index()


## Scrolls while the mouse is near or past the top or bottom edge, faster the deeper it is.
func _auto_scroll(delta: float, mouse: Vector2) -> void:
	var rect := get_global_rect()
	if mouse.x < rect.position.x or mouse.x > rect.end.x:
		return
	var margin := AUTO_SCROLL_MARGIN * DialogicUtil.get_editor_scale()
	var depth := 0.0
	if mouse.y < rect.position.y + margin:
		depth = -minf((rect.position.y + margin - mouse.y) / margin, 1.0)
	elif mouse.y > rect.end.y - margin:
		depth = minf((mouse.y - (rect.end.y - margin)) / margin, 1.0)
	if depth == 0.0:
		_auto_scroll_remainder = 0.0
		return
	_auto_scroll_remainder += depth * AUTO_SCROLL_MAX_SPEED * DialogicUtil.get_editor_scale() * delta
	var step := int(_auto_scroll_remainder)
	scroll_vertical += step
	_auto_scroll_remainder -= step

#endregion


#region LINE DRAWING
################################################################################

func _draw() -> void:
	var line_width := 5 * DialogicUtil.get_editor_scale()
	var horizontal_line_length := 100 * DialogicUtil.get_editor_scale()
	var color_multiplier := Color(1,1,1,0.25)
	var selected_color_multiplier := Color(1,1,1,1)

	## Draw Event Lines
	for idx in range($Timeline.get_child_count()):
		var block: Control = $Timeline.get_child(idx)

		if not "resource" in block:
			continue

		if not block.visible:
			continue

		# A folded group shows only its bar; its lines would hang off a hidden icon.
		if block is DialogicEventBlock and block.is_group_folded():
			continue

		if block.resource is DialogicEndBranchEvent:
			continue

		if not (block.has_any_enabled_body_content or block.resource.can_contain_events):
			continue

		var icon_panel_height: int = block.get_node("%IconPanel").size.y
		var rect_position: Vector2 = block.get_node("%IconPanel").global_position+Vector2(0,1)*block.get_node("%IconPanel").size+Vector2(0,-4)
		var color: Color = block.resource.event_color

		if block.is_selected() or block.end_node and block.end_node.is_selected():
			color *= selected_color_multiplier
		else:
			color *= color_multiplier

		if block.expanded and not block.resource.can_contain_events:
			draw_rect(Rect2(rect_position-global_position+Vector2(line_width, 0), Vector2(line_width, block.size.y-block.get_node('%IconPanel').size.y)), color)

		## If the indentation has not changed, nothing else happens
		if idx >= $Timeline.get_child_count()-1 or block.current_indent_level >= $Timeline.get_child(idx+1).current_indent_level:
			continue

		## Draw connection between opening and end branch events
		if block.resource.can_contain_events:
			var end_node: Node = block.end_node

			if end_node != null:
				var v_length: float = end_node.global_position.y+end_node.size.y/2-rect_position.y
				#var rect_size := Vector2(line_width, )
				var offset := Vector2(line_width, 0)

				# Draw vertical line
				draw_rect(Rect2(rect_position-global_position+offset, Vector2(line_width, v_length)), color)
				# Draw horizonal line (on END BRANCH event)
				draw_rect(Rect2(
							rect_position.x+line_width-global_position.x+offset.x,
							rect_position.y+v_length-line_width-global_position.y,
							horizontal_line_length-offset.x,
							line_width),
							color)

		if block.resource.wants_to_group:
			var group_color: Color = block.resource.event_color*color_multiplier*0.7
			var group_starter := true
			if idx != 0:
				var block_above := $Timeline.get_child(idx-1)
				if block_above.resource.event_name == block.resource.event_name and block_above.current_indent_level == block.current_indent_level:
					group_starter = false
				if block_above.resource is DialogicEndBranchEvent and block_above.parent_node.resource.event_name == block.resource.event_name:
					group_starter = false

			## Draw small horizontal line on any event in group
			draw_rect(Rect2(
					rect_position.x-global_position.x-line_width,
					rect_position.y-global_position.y-icon_panel_height/2.0,
					line_width,
					line_width),
					group_color)

			if group_starter:
				## Find the last event in the group (or that events END BRANCH)
				var target_indent: int = block.current_indent_level-1
				var sub_idx := idx
				var group_end_idx := idx
				while sub_idx < $Timeline.get_child_count()-1:
					sub_idx += 1
					if $Timeline.get_child(sub_idx).current_indent_level == target_indent:
						group_end_idx = sub_idx-1
						break
					if sub_idx + 1 == $Timeline.get_child_count():
						group_end_idx = sub_idx
						break

				var end_node := $Timeline.get_child(group_end_idx)

				var offset := Vector2(-2*line_width, -icon_panel_height/2.0)
				var v_length: float = end_node.global_position.y - rect_position.y + icon_panel_height

				## Draw vertical line
				draw_rect(Rect2(
							rect_position.x - global_position.x + offset.x,
							rect_position.y - global_position.y + offset.y,
							line_width,
							v_length),
							group_color)


	## Draw line that indicates the dragging position
	if dragging and get_global_rect().has_point(get_global_mouse_position()):
		var height: int = 0
		if drag_to_position == %Timeline.get_child_count():
			if drag_to_position == 0:
				height = 0
			else:
				height = %Timeline.get_child(-1).global_position.y+%Timeline.get_child(-1).size.y-global_position.y-(line_width/2.0)
		else:
			height = %Timeline.get_child(drag_to_position).global_position.y-global_position.y-(line_width/2.0)

		# Start the line at the depth the event lands at: the indent of the entry it will precede.
		var indent_level := 0
		if drag_to_position < %Timeline.get_child_count():
			indent_level = (%Timeline.get_child(drag_to_position) as DialogicTimelineEntry).current_indent_level
		var line_start: float = %Timeline.global_position.x - global_position.x \
				+ indent_level * DialogicEventBlock.indent_size * DialogicUtil.get_editor_scale()

		var line_end: float = %Timeline.global_position.x + %Timeline.size.x - global_position.x
		draw_line(Vector2(line_start, height), Vector2(line_end, height), get_theme_color("accent_color", "Editor"), line_width*.3)

#endregion


#region SPACE BELOW
################################################################################

func add_extra_scroll_area_to_timeline(_fake_arg:Variant=null) -> void:
	if %Timeline.get_children().size() > 4:
		%Timeline.custom_minimum_size.y = 0
		%Timeline.size.y = 0
		if %Timeline.size.y + 200 > %TimelineArea.size.y:
			%Timeline.custom_minimum_size = Vector2(0, %Timeline.size.y + 200)

#endregion
