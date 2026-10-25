@tool
class_name DialogicBranchEndBlock
extends DialogicTimelineEntry
## A scene shown at the end of events that contain other events

# References
## The branch this marker closes, through its row.
var parent_node: DialogicEventBlock:
	get:
		return row.opener.entry as DialogicEventBlock if row and row.opener else null
## The event of the branch this marker closes, built or not.
var parent_event: DialogicEvent:
	get:
		return row.opener.event if row and row.opener else null
var visual_editor: DialogicVisualTimelineEditor = null
var end_control: DialogicEndBranchControl = null

# Indent
var indent_size := 22

func _ready() -> void:
	if get_parent() is SubViewport:
		return
	$Icon.icon = get_theme_icon("GuiSpinboxUpdown", "EditorIcons")
	$Spacer.custom_minimum_size.x = 90 * DialogicUtil.get_editor_scale()
	visual_deselect()
	parent_node_changed()


## Called by the visual timeline editor
func visual_select() -> void:
	modulate = get_theme_color("highlighted_font_color", "Editor")
	_own_selected = true


## Called by the visual timeline editor
func visual_deselect() -> void:
	if !parent_event:return
	_own_selected = false
	modulate = parent_event.event_color.lerp(get_theme_color("font_color", "Editor"), 0.3)


## Called by the visual timeline editor
func highlight() -> void:
	if !parent_event:return
	modulate = parent_event.event_color.lerp(get_theme_color("font_color", "Editor"), 0.6)


## Called by the visual timeline editor
func unhighlight() -> void:
	modulate = parent_event.event_color


## Called by the visual timeline editor
func set_indent(indent: int) -> void:
	$Indent.custom_minimum_size = Vector2(indent_size * indent * DialogicUtil.get_editor_scale(), 0)
	$Indent.visible = indent != 0
	current_indent_level = indent
	queue_redraw()


## Global x where the marker's visible controls end; its branch line continues past them.
func get_content_end_x() -> float:
	var end := global_position.x
	for child in get_children():
		if child is Control and child.visible:
			end = maxf(end, child.get_global_rect().end.x)
	return end


## Called by the visual timeline editor if something was edited on the parent event block
func parent_node_changed() -> void:
	if parent_event and end_control:
		# Moving the marker can pair it with another branch.
		end_control.parent_resource = parent_event
		end_control.refresh()


## Called on creation if the parent event provides an end control
func add_end_control(control:Control) -> void:
	if !control:
		return
	if not control is DialogicEndBranchControl:
		push_error("[Dialogic] %s's end branch control must extend DialogicEndBranchControl." % parent_event.event_name)
		control.free()
		return
	end_control = control
	end_control.parent_resource = parent_event
	end_control.visual_editor = visual_editor
	add_child(end_control)
	end_control.size_flags_vertical = SIZE_SHRINK_CENTER
	end_control.refresh()
