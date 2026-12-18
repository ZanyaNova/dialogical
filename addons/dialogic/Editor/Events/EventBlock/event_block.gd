@tool
class_name DialogicEventBlock
extends DialogicTimelineEntry

## Scene that represents an event in the visual timeline editor.

signal content_changed()
## A chip from the popup went into the field of property_name; emitted inside that field's edit,
## while the resource still holds the text before it.
signal chip_applied(shortcode: String, property_name: String)
## A property outside the chip fields changed; chips here and on later rows may describe
## themselves differently now.
signal chip_context_changed()

## REFERENCES
var editor_reference
## The timeline row this block copies as a sticky row, built or not; null for timeline blocks.
var mirror_of: DialogicTimelineRowModel.Row = null
## Injected by whoever creates the block, before it enters the tree; previews keep the defaults.
var settings := DialogicVisualEditorSettings.new()
## Injected by the visual editor and the sticky rows; the view's right edge ends the row's lines
## and header fields. Null in previews.
var timeline_area: DialogicTimelineArea = null
## Injected by the visual editor, which lays out collapses and folds. Null in previews and sticky
## copies, which collapse and fold only themselves.
var visual_editor: DialogicVisualTimelineEditor = null
## On a branch (a choice, a condition): its end marker, through its row. Null without a row.
var end_node: DialogicBranchEndBlock:
	get:
		return row.end.entry as DialogicBranchEndBlock if row and row.end else null


## FLAGS
var body_was_build := false
# Whether the body's content fields are built; body_was_build covers the properties too.
var _content_built := false
## Whether any body field shows, content or property; the hierarchy line runs down a shown body.
var has_any_enabled_body_content := false
# Whether a content body field shows (see DialogicTimelineRowModel.EventFields.shows_content()),
# and whether a property one does (see properties_open).
var _has_enabled_content := false
var _has_enabled_properties := false
## Whether the properties panel is open: the body fields that aren't content (a choice's condition,
## requirement, Else). Closed on every load and never saved, so bubbles stay easy to browse. Held by
## the block's row, like collapsed, so it survives the block being freed out of view.
var properties_open: bool:
	get:
		return row.properties_open if row else _own_properties_open
	set(value):
		if row:
			row.properties_open = value
		else:
			_own_properties_open = value
var _own_properties_open := false
## Whether this block's content is collapsed: its contained events (a choice's or condition's
## branch), or a content body, which a line slims to a one-line preview. The chevron toggles it.
## Held by the block's row; a block without one (a preview, a sticky copy) holds its own.
var collapsed: bool:
	get:
		return row.collapsed if row else _own_collapsed
	set(value):
		if row:
			row.collapsed = value
		else:
			_own_collapsed = value
var _own_collapsed := false
## Whether the body holds content: a line (inline_when_fits) or a field whose display_info has
## "content". The chevron shows and hides it; the other body fields are properties.
var body_is_content: bool:
	get:
		return DialogicTimelineRowModel.get_event_fields(resource).has_content
## Whether the body edit marked inline_when_fits (a text event's line) shows in the header,
## because it fits there. Otherwise it is in the body, previewed in the header while collapsed.
## Held by the block's row, like collapsed.
var text_inline: bool:
	get:
		return row.text_inline if row else _own_text_inline
	set(value):
		if row:
			row.text_inline = value
		else:
			_own_text_inline = value
var _own_text_inline := true

# The header slot for the inline_when_fits edit: a one-line editor, or a preview of the text.
var _inline_slot: Control = null
var _inline_edit: LineEdit = null
var _inline_preview: Label = null
var _inline_property := ""
# Set when the header edit, which can't hold chips, asks for the chip popup; holds the line in
# the body editor until that editor loses focus.
var _inline_needs_chips := false
# The line's last chip scan, so resizes don't rescan: its raw text, whether it holds chips, and
# its one-line preview.
var _chip_scan_raw := ""
var _chip_scan_has_chips := false
var _chip_scan_preview := ""
## Places an event's chips in the timeline: func(event: DialogicEvent) -> DialogicChipContext. Set
## by the visual editor and the sticky rows; this block's fields and its group bar's summaries use it.
var chip_context_source: Callable
# Holds the body editor of that line, so its width follows the row, not the editor.
var _body_text_holder: Control = null
# The header's dialogue field (a choice's text), which right-justifies like a line.
var _header_dialogue_field: Control = null
# Takes the header's free room before the chevron; see add_header_filler().
var _header_filler: Control = null
# Autofocus fields of an event just added by a button, settled by _apply_autofocus(): a group bar
# field wins when this row starts a group, so a new group is named first.
var _autofocus_field: DialogicVisualEditorField = null
var _group_autofocus_field: DialogicVisualEditorField = null
# The property of this event's first autofocus field outside the group bar, which takes focus
# handed down from the branch above (see take_handoff_focus()), and whether it shows inline.
var _handoff_property := ""
var _handoff_inline := false
# Whether the line takes no line breaks (display_info "no_line_breaks", a choice's): Enter moves on.
var _line_no_breaks := false

## GROUPING (events with wants_to_group, e.g. Choices). Read from the block's row, which the
## visual editor lays out; only a block without one (a sticky copy) sets the starter.
## The first event of this event's run, or null if it doesn't group.
var group_starter: DialogicEventBlock:
	get:
		if row:
			return row.group_starter.entry as DialogicEventBlock if row.group_starter else null
		return _own_group_starter
	set(value):
		if row:
			push_error("[Dialogic] group_starter of a laid out block comes from its row.")
			return
		_own_group_starter = value
## On a group starter: every event in its run, in timeline order; null for a member not built.
var group_members: Array[DialogicEventBlock]:
	get:
		var members: Array[DialogicEventBlock] = []
		for member in _get_group_rows():
			members.append(member.entry as DialogicEventBlock)
		return members
## On a group starter: whether the run is folded into its group bar.
var group_folded: bool:
	get:
		return row.group_folded if row else _own_group_folded
	set(value):
		if row:
			row.group_folded = value
		else:
			_own_group_folded = value
var _own_group_starter: DialogicEventBlock = null
var _own_group_folded := false
# Set by show_pill_fields_only().
var _pill_only := false

## CONSTANTS
const icon_size := DialogicUtil.EVENT_ICON_SIZE
const indent_size := 22

## STATE
# List that stores visibility conditions
var field_list := []
## On a branch opener: the events directly inside it, from its row.
var contained_events: Array[DialogicEvent]:
	get:
		return row.contained_events if row else _no_contained_events
var _no_contained_events: Array[DialogicEvent] = []



#region UI AND LOGIC INITIALIZATION
################################################################################

func _ready() -> void:
	# _process() runs only while a flash fades (see _apply_row_background()).
	set_process(false)
	if get_parent() is SubViewport:
		return

	if not resource:
		printerr("[Dialogic] Event block was added without a resource specified.")
		return

	initialize_ui()
	initialize_logic()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready():
		_space_header_fields()


func initialize_ui() -> void:
	var _scale := DialogicUtil.get_editor_scale()

	%PanelContainer.self_modulate = get_theme_color("accent_color", "Editor")
	_row_style = ROW_STYLE.duplicate()
	# The edge is a blended border; pinned content margins keep it from moving the row's content.
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		_row_style.set_content_margin(side, ROW_STYLE.get_margin(side))
	_row_style.border_blend = true
	_row_style.set_border_width_all(roundi(EDGE_WIDTH * _scale))
	%PanelContainer.add_theme_stylebox_override("panel", _row_style)
	_connect_editor_signals()

	# Warning Icon
	%Warning.texture = get_theme_icon("NodeWarning", "EditorIcons")
	%Warning.size = Vector2(16 * _scale, 16 * _scale)
	%Warning.position = Vector2(-5 * _scale, -10 * _scale)

	# Properties Button: not a chevron, so it never reads as the collapse control.
	%PropertiesButton.icon = get_theme_icon("Tools", "EditorIcons")
	%PropertiesButton.toggled.connect(set_properties_open)
	# Both toggles belong to this event, so their hover background takes its color.
	(%PropertiesButton as DialogicFlatButton).tint = resource.event_color
	_style_properties_panel()
	(%CollapseButton as DialogicFlatButton).tint = resource.event_color

	# Icon Panel
	%IconPanel.tooltip_text = resource.event_name

	# Event Icon
	%IconTexture.texture = DialogicUtil.get_event_icon(resource)

	%IconPanel.custom_minimum_size = Vector2(icon_size, icon_size) * _scale
	%IconTexture.custom_minimum_size = %IconPanel.custom_minimum_size

	var custom_style: StyleBoxFlat = %IconPanel.get_theme_stylebox("panel")
	custom_style.set_corner_radius_all(5 * _scale)

	# Focus Mode
	set_focus_mode(1) # Allowing this node to grab focus

	_space_header_fields()
	%Header.sort_children.connect(_fit_header_fields)

	# Collapse Button: a block built for a row collapsed before it had one starts collapsed.
	%CollapseButton.toggled.connect(_on_collapse_toggled)
	_sync_chevron()

	%GroupBar.settings = settings
	%GroupBar.fold_toggled.connect(_on_group_fold_toggled)

	%Body.add_theme_constant_override("margin_left", icon_size * _scale)

	# A laid out block's selection is drawn by the visual editor once it is built.
	if row == null:
		visual_deselect()
	update_contain_ui()



func initialize_logic() -> void:
	resized.connect(_on_resized)

	resource.ui_update_needed.connect(_on_resource_ui_update_needed)
	resource.ui_update_warning.connect(set_warning)

	content_changed.connect(recalculate_field_visibility)

#endregion


# queue_redraw() already draws after this frame's layout, so no await: a block freed while
# waiting would resume with its instance gone.
func _on_resized() -> void:
	if timeline_area:
		timeline_area.queue_redraw()


#region VISUAL METHODS
################################################################################

## Row background, built from this with the alpha of the row's state; see _apply_row_state().
const ROW_STYLE: StyleBoxFlat = preload("res://addons/dialogic/Editor/Events/styles/selected_styleboxflat.tres")

var _row_style: StyleBoxFlat
var _redraw_frames_left := 0
var _hovered := false
## Opacity of a row shown only as context for a filter match, while not hovered or selected.
const FILTER_CONTEXT_OPACITY := 0.4
var _filter_context := false
## Background opacity a flashed row starts at (see flash_rows()), fading to its state's.
const FLASH_ALPHA := 0.7
## Seconds a flash takes to fade to the row's state.
const FLASH_DURATION := 0.6
## Width of the soft edge a hovered or selected row's background gets, in unscaled pixels.
const EDGE_WIDTH := 12.0
## The edge's opacity at the rim, times the background's; it blends into the background inward.
const EDGE_ALPHA_SCALE := 1.6
# The background opacity of the row's state, which a flash fades to.
var _state_highlight := 0.0


## Flashes the rows' backgrounds: rows just added or brought back, or the one a jump landed on. A
## block built for one during the fade continues it; sticky copies, without a row, never flash.
static func flash_rows(rows: Array[DialogicTimelineRowModel.Row]) -> void:
	var flash := DialogicTimelineRowModel.Flash.new()
	for row in rows:
		row.flash = flash
		var block := row.entry as DialogicEventBlock
		if block:
			block._apply_row_background()


# How much of the flash is left, from 1 at its start to 0 once over: quadratic ease-out, so it
# drops fast and settles gently.
func _get_flash() -> float:
	if row == null or row.flash == null:
		return 0.0
	var progress := (Time.get_ticks_msec() - row.flash.started_msec) / (FLASH_DURATION * 1000.0)
	return pow(1.0 - progress, 2.0) if progress < 1.0 else 0.0


# Runs only while a flash fades. Its clock restarts through the frame after the request, so the
# work of an add (building blocks, settling rows) doesn't spend the fade before it shows.
func _process(_delta: float) -> void:
	if row.flash and Engine.get_process_frames() - row.flash.frame <= 1:
		row.flash.started_msec = Time.get_ticks_msec()
	_apply_row_background()


func visual_select() -> void:
	_own_selected = true
	_apply_row_state()
	_apply_icon_style()


func visual_deselect() -> void:
	_own_selected = false
	_apply_row_state()
	_apply_icon_style()


## Set by DialogicTimelineArea, which tracks the mouse over every row's whole rect.
func set_hovered(hovered: bool) -> void:
	if hovered == _hovered:
		return
	_hovered = hovered
	_apply_row_state()


## Set by the visual editor's filter: this row is shown only around a match, so it dims.
func set_filter_context(is_context: bool) -> void:
	if is_context == _filter_context:
		return
	_filter_context = is_context
	_apply_row_state()


## Background highlight and content opacity of the row's state: selected, hovered, or resting.
## A filter context row dims as a whole until hovered or selected.
func _apply_row_state() -> void:
	modulate.a = FILTER_CONTEXT_OPACITY if _filter_context and not (selected or _hovered) else 1.0
	var highlight := settings.row_highlight_unfocused
	var content := settings.row_content_unfocused
	if selected:
		highlight = settings.row_highlight_focused
		content = settings.row_content_focused
	elif _hovered:
		highlight = settings.row_highlight_hover
		content = settings.row_content_hover
	_state_highlight = highlight
	_apply_row_background()
	%VBox.modulate.a = content


# Every state is a tint of the event's own color, so a row reads as its event. A hovered or
# selected row's edge is a touch more opaque; a flash fades the whole box from FLASH_ALPHA.
func _apply_row_background() -> void:
	var edge := _state_highlight * EDGE_ALPHA_SCALE if selected or _hovered else _state_highlight
	var flash := _get_flash()
	_row_style.bg_color = Color(resource.event_color, lerpf(_state_highlight, FLASH_ALPHA, flash))
	_row_style.border_color = Color(resource.event_color, lerpf(edge, FLASH_ALPHA, flash))
	set_process(flash > 0.0)


## The icon on a block of the event's color, or, without icon backgrounds, the icon in that color.
## An icon drawn in its own colors keeps them (DialogicUtil.get_event_icon_tint()).
func _apply_icon_style() -> void:
	var color := resource.event_color if selected else resource.event_color.lerp(Color.DARK_SLATE_GRAY, 0.1)
	if not settings.icon_backgrounds:
		%IconPanel.self_modulate = Color.TRANSPARENT
		%IconTexture.modulate = DialogicUtil.get_event_icon_tint(resource, color)
		return
	%IconPanel.self_modulate = color
	var icon_color := get_theme_color("icon_saturation", "Editor") if selected else get_theme_color("font_color", "Label")
	%IconTexture.modulate = DialogicUtil.get_event_icon_tint(resource, icon_color)


# Settings and the window's width, which a block put aside by release() stops following.
func _connect_editor_signals() -> void:
	settings.changed.connect(_on_settings_changed)
	# A row wider than the window keeps its size as the window does, but its lines' room changes.
	if timeline_area:
		timeline_area.resized.connect(_layout_lines)


func _on_settings_changed(_key: StringName) -> void:
	_apply_settings()


func _apply_settings() -> void:
	_apply_row_state()
	_apply_icon_style()
	_apply_field_style()
	_apply_header_justify()
	_layout_lines()
	if is_group_starter():
		update_group_bar()


func _layout_lines() -> void:
	_fit_header_fields()
	if _inline_slot:
		_update_inline_text()
	if _body_text_holder:
		_layout_body_text()


func is_group_starter() -> bool:
	return group_starter == self


## A folded question lists its choices in its bar and hides them.
func is_group_folded() -> bool:
	return is_group_starter() and group_folded


## The last entry of this question: its end marker.
func get_group_end() -> DialogicTimelineEntry:
	return row.get_group_end().entry


## A question's row is its group bar in place of the header, inside the row's panel, so it takes
## the row's state like any other row (see _apply_row_state()).
func update_group_bar() -> void:
	%GroupBar.visible = is_group_starter()
	%Header.visible = not is_group_starter()
	update_contain_ui()
	if not is_group_starter():
		return
	var members := _get_group_rows()
	var summaries := PackedStringArray()
	for member in members:
		summaries.append(get_display_text(member.event._get_group_summary(), member.event))
	# The question's fields (a name) stand where a label would.
	var count_text := "Choices · %d" % members.size()
	if %GroupBar.get_fields().get_child_count() > 0:
		count_text = "· %d" % members.size()
	%GroupBar.refresh(resource.event_color, count_text, group_folded, summaries)


# The rows of this starter's run, built or not; a sticky copy's are those of the row it copies.
func _get_group_rows() -> Array[DialogicTimelineRowModel.Row]:
	if row:
		return row.group_members
	if mirror_of and is_group_starter():
		return mirror_of.group_members
	return []


## Global x where the row's visible content starts (its icon) and ends (its rightmost visible
## field). A question spans its bar; a line hugging the right edge spans only itself, so its
## length shows on the minimap apart from the gap before it. The minimap draws bars from it.
func get_content_span() -> Vector2:
	if is_group_starter():
		var bar_rect: Rect2 = %GroupBar.get_global_rect()
		return Vector2(bar_rect.position.x, bar_rect.end.x)
	var hugging := _get_hugging_field()
	if hugging:
		var line_rect := hugging.get_global_rect()
		return Vector2(line_rect.position.x, line_rect.end.x)
	return Vector2(%IconPanel.get_global_rect().position.x, _get_fields_end())


# The dialogue field a right-hugging row's span is: the first one shown; null when none shows or
# the row doesn't hug.
func _get_hugging_field() -> Control:
	if _hugs_right():
		for node in _dialogue_fields:
			if node.is_visible_in_tree() and node.size.x > 0.0:
				return node
	return null


# Global x where the icon and the shown fields end.
func _get_fields_end() -> float:
	var end: float = %IconPanel.get_global_rect().end.x
	var shown: Array[Control] = [_inline_edit, _inline_preview]
	for info in field_list:
		shown.append(info.node)
	for node in shown:
		if node != null and node.is_visible_in_tree():
			end = maxf(end, node.get_global_rect().end.x)
	return end


# The control showing the line: the header editor, the collapsed preview or the body editor; null
# when none shows.
func _get_shown_line() -> Control:
	if _inline_slot == null:
		return null
	for node: Control in [_inline_edit, _inline_preview, _get_body_text_field()]:
		if node and node.is_visible_in_tree():
			return node
	return null


# The span's shape for DialogicRowMetrics, past left (the row's indent) and short of right (its edge).
func _sample_span(left: float, right: float) -> DialogicRowMetrics.SpanShape:
	var span := DialogicRowMetrics.SpanShape.new()
	var content := get_content_span()
	span.start = content.x - left
	if is_group_starter():
		span.end_inset = right - content.y
		return span
	var hugging := _get_hugging_field()
	span.is_line = hugging != null
	var line := hugging if hugging else _get_shown_line()
	var line_nodes: Array[Control] = [_inline_edit, _inline_preview, _get_body_text_field()]
	span.header_end = %IconPanel.get_global_rect().end.x - left
	for info in field_list:
		var node: Control = info.node
		if node == null or not node.is_visible_in_tree() or node in line_nodes:
			continue
		var end := node.get_global_rect().end.x - left
		if info.location != DialogicEvent.Location.HEADER:
			span.other_end = maxf(span.other_end, end)
			continue
		span.header_end = maxf(span.header_end, end)
		var grown := DialogicRowMetrics.GrownField.of(node, info.get("property", ""))
		if grown and line and line != _get_body_text_field():
			grown.before_line = node.global_position.x < line.global_position.x
		if grown and node == hugging:
			span.line_field = grown
		elif grown:
			span.grown.append(grown)
	if line:
		var line_rect := line.get_global_rect()
		span.line_left = line_rect.position.x - left
		span.line_inset = right - line_rect.end.x
		span.line_width = line_rect.size.x
	return span


func set_warning(text:String= "") -> void:
	if not text.is_empty():
		%Warning.show()
		%Warning.tooltip_text = text
	else:
		%Warning.hide()


func set_indent(indent: int) -> void:
	var _scale := DialogicUtil.get_editor_scale()
	add_theme_constant_override("margin_left", indent_size * indent * _scale)
	var moved := indent != current_indent_level
	current_indent_level = indent
	post_indent_update()
	# The lines' room moves with the indent, and a hugging line's slot can hold the header's size.
	if moved and is_inside_tree():
		_layout_lines()


func post_indent_update() -> void:
	_update_collapse_button()
	update_contain_ui()


## Whether the chevron has anything to collapse. The row answers (see
## DialogicTimelineRowModel.Row.can_collapse()), so rows without a block answer the same.
func can_collapse() -> bool:
	return row.can_collapse() if row else _has_enabled_content


## Whether the chevron collapses contained events rather than a content body.
func collapses_branch() -> bool:
	return row != null and row.collapses_branch()


## With nothing to collapse the chevron keeps its slot, unseen and inert, so right-justified
## bubbles line up across rows.
func _update_collapse_button() -> void:
	# A sticky copy has no row of its own; it shows the button while the row it copies has an end.
	var active := can_collapse() or mirror_of != null and mirror_of.end != null
	%CollapseButton.disabled = not active
	%CollapseButton.mouse_filter = MOUSE_FILTER_STOP if active else MOUSE_FILTER_IGNORE
	%CollapseButton.modulate.a = 1.0 if active else 0.0
	if not active and collapsed and row:
		_expand_with_nothing_to_collapse.call_deferred()


# A collapsed block whose chevron hides (its line now inline or one row) would keep its line as a
# preview with no way to open it, so it expands. Deferred: it lays out, which this update is part of.
func _expand_with_nothing_to_collapse() -> void:
	if collapsed and row and not can_collapse():
		set_collapsed(false)


## Ends the row with the chevron: it takes the free room unless a field already does, since
## expanding beside that field would split the room with it.
func _place_collapse_button() -> void:
	var field_expands := _inline_slot != null or _header_filler != null \
			or _header_dialogue_field != null and _hugs_right()
	%CollapseButton.size_flags_horizontal = SIZE_SHRINK_END if field_expands else SIZE_EXPAND | SIZE_SHRINK_END


# The empty-branch margin follows the row's end, built or not, as DialogicRowMetrics predicts it.
func update_contain_ui():
	var margin := row != null and DialogicRowMetrics.has_end_margin(row)
	add_theme_constant_override("margin_bottom", int(DialogicRowMetrics.END_MARGIN) if margin else 0)


# Whether this block opens a branch: its row has an end, whether or not the end is built.
func _has_end() -> bool:
	return row != null and row.end != null


func _draw() -> void:
	if is_group_starter():
		return
	if selected and _has_end() and not contained_events and not collapsed:
		draw_string(
			get_theme_default_font(),
			Vector2(
				%HeaderContent.global_position.x-global_position.x,
				%VBox.global_position.y-global_position.y+%VBox.size.y + get_theme_default_font_size()+10),
			"Add Events Here",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			get_theme_default_font_size(), get_theme_color("font_placeholder_color", "Editor"))

	if _has_end() and contained_events and collapsed:
		var start_pos := Vector2(
				%HeaderContent.global_position.x-global_position.x,
				%VBox.global_position.y-global_position.y+%VBox.size.y+10)
		var offset := Vector2()
		var stylebox := StyleBoxFlat.new()
		stylebox.set_corner_radius_all(4)
		stylebox.bg_color = get_theme_color("disabled_bg_color", "Editor")
		for i:DialogicEvent in contained_events:
			if i is DialogicEndBranchEvent: continue
			draw_style_box(stylebox, Rect2(start_pos+offset, Vector2(25,25)))
			draw_texture_rect(DialogicUtil.get_event_icon(i), Rect2(start_pos+offset, Vector2(25,25)), false, get_theme_color("font_placeholder_color", "Editor").lerp(i.event_color, 0.5))
			offset += Vector2(28, 0)

#endregion


#region EVENT FIELDS
################################################################################

const FIELD_SCENES := {
	DialogicEvent.ValueType.MULTILINE_TEXT: 	"res://addons/dialogic/Editor/Events/Fields/field_text_multiline.tscn",
	DialogicEvent.ValueType.SINGLELINE_TEXT: 	"res://addons/dialogic/Editor/Events/Fields/field_text_singleline.tscn",
	DialogicEvent.ValueType.FILE: 				"res://addons/dialogic/Editor/Events/Fields/field_file.tscn",
	DialogicEvent.ValueType.BOOL: 				"res://addons/dialogic/Editor/Events/Fields/field_bool_check.tscn",
	DialogicEvent.ValueType.BOOL_BUTTON: 		"res://addons/dialogic/Editor/Events/Fields/field_bool_button.tscn",
	DialogicEvent.ValueType.CONDITION: 			"res://addons/dialogic/Editor/Events/Fields/field_condition.tscn",
	DialogicEvent.ValueType.ARRAY: 				"res://addons/dialogic/Editor/Events/Fields/field_array.tscn",
	DialogicEvent.ValueType.DICTIONARY: 		"res://addons/dialogic/Editor/Events/Fields/field_dictionary.tscn",
	DialogicEvent.ValueType.DYNAMIC_OPTIONS: 	"res://addons/dialogic/Editor/Events/Fields/field_options_dynamic.tscn",
	DialogicEvent.ValueType.FIXED_OPTIONS	: 	"res://addons/dialogic/Editor/Events/Fields/field_options_fixed.tscn",
	DialogicEvent.ValueType.NUMBER: 			"res://addons/dialogic/Editor/Events/Fields/field_number.tscn",
	DialogicEvent.ValueType.VECTOR2: 			"res://addons/dialogic/Editor/Events/Fields/field_vector2.tscn",
	DialogicEvent.ValueType.VECTOR3: 			"res://addons/dialogic/Editor/Events/Fields/field_vector3.tscn",
	DialogicEvent.ValueType.VECTOR4: 			"res://addons/dialogic/Editor/Events/Fields/field_vector4.tscn",
	DialogicEvent.ValueType.COLOR: 				"res://addons/dialogic/Editor/Events/Fields/field_color.tscn",
	DialogicEvent.ValueType.AUDIO_PREVIEW: 		"res://addons/dialogic/Editor/Events/Fields/field_audio_preview.tscn",
	DialogicEvent.ValueType.IMAGE_PREVIEW:		"res://addons/dialogic/Editor/Events/Fields/field_image_preview.tscn",
	}

# Field scenes by ValueType, held once loaded: nothing else holds them, so load() would parse
# them again for every block. Loaded on first use, not preloaded, so this script's load doesn't
# pull in every field script.
static var _field_scenes: Dictionary[int, PackedScene] = {}


static func _get_field_scene(field_type: int) -> PackedScene:
	if not _field_scenes.has(field_type):
		_field_scenes[field_type] = load(FIELD_SCENES[field_type])
	return _field_scenes[field_type]


func build_editor(build_header:bool = true, build_body:bool = false) ->  void:
	var editor_info: Array = resource.get_event_editor_info()
	if _info_signature.is_empty():
		_info_signature = _get_info_signature(editor_info)
	# Content shows from the start, so a block with content builds it with its header; a restored
	# collapse hides it again. The properties wait for their panel: a choice's cost more to build than
	# the rest of its block, and most are never opened.
	var build_content := build_body or build_header and mirror_of == null and body_is_content
	if build_content and _content_built:
		build_content = false
	if build_content:
		_content_built = true
	if build_body and body_was_build:
		build_body = false
	if build_body:
		body_was_build = true
	# The row each kind of body field goes into next; a line break starts new ones.
	var content_row: HFlowContainer = null
	var properties_row: HFlowContainer = null
	var shortcode_defaults := _get_shortcode_defaults() if build_header and mirror_of == null else {}

	for info_index in editor_info.size():
		var p: Dictionary = editor_info[info_index]
		if p.name == "linebreak":
			content_row = null
			properties_row = null
			continue
		var display_info: Dictionary = p.get('display_info', {})
		var in_body: bool = p.location == DialogicEvent.Location.BODY
		var shows_inline: bool = in_body and display_info.get('inline_when_fits', false)
		var is_content: bool = in_body and (shows_inline or display_info.get('content', false))
		field_list.append({'node':null, 'info_index':info_index, 'location':p.location, 'inline_when_fits':shows_inline, 'content':is_content,
				'read_only':display_info.get('read_only', false), 'in_pill':display_info.get('in_pill', false)})
		if display_info.get('autofocus', false) and p.location != DialogicEvent.Location.GROUP \
				and _handoff_property.is_empty():
			_handoff_property = p.name
			_handoff_inline = shows_inline
		if p.has('condition'):
			field_list[-1]['condition'] = p.condition
		if shows_inline and build_header and mirror_of == null:
			_create_inline_text(p)
		if in_body and not is_content and not shortcode_defaults.is_empty():
			_add_indicator(p, shortcode_defaults)

		if in_body and not (build_content if is_content else build_body):
			continue
		elif !build_header and p.location != DialogicEvent.Location.BODY:
			continue

		### --------------------------------------------------------------------
		### 1. CREATE A NODE OF THE CORRECT TYPE FOR THE PROPERTY
		var editor_node: Control

		if p.field_type in FIELD_SCENES:
			editor_node = _get_field_scene(p.field_type).instantiate()

		elif p.field_type == resource.ValueType.LABEL:
			editor_node = Label.new()
			editor_node.text = p.display_info.text
			editor_node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			editor_node.set('custom_colors/font_color', Color("#7b7b7b"))
			editor_node.add_theme_color_override('font_color', resource.event_color.lerp(get_theme_color("font_color", "Editor"), 0.8))
			if p.display_info.get('issue', false):
				editor_node.add_theme_color_override('font_color', get_theme_color("error_color", "Editor"))

		elif p.field_type == resource.ValueType.BUTTON:
			editor_node = Button.new()
			editor_node.text = p.display_info.text
			editor_node.tooltip_text = p.display_info.get('tooltip', '')
			if typeof(p.display_info.icon) == TYPE_ARRAY:
				editor_node.icon = callv('get_theme_icon', p.display_info.icon)
			else:
				editor_node.icon = p.display_info.icon
			editor_node.flat = true
			editor_node.custom_minimum_size.x = 30 * DialogicUtil.get_editor_scale()
			if p.display_info.get('go_to_jump', false):
				editor_node.pressed.connect(_on_go_to_jump_pressed)
			else:
				editor_node.pressed.connect(p.display_info.callable)
			field_list[-1]['callable'] = p.display_info.callable

		## CUSTOM
		elif p.field_type == resource.ValueType.CUSTOM:
			if p.display_info.has('path'):
				editor_node = load(p.display_info.path).instantiate()

		## ELSE
		else:
			editor_node = Label.new()
			editor_node.text = p.name
			editor_node.add_theme_color_override('font_color', resource.event_color.lerp(get_theme_color("font_color", "Editor"), 0.8))


		field_list[-1]['node'] = editor_node
		### --------------------------------------------------------------------
		# Some things need to be called BEFORE the field is added to the tree
		if editor_node is DialogicVisualEditorField:
			editor_node.event_resource = resource
			if editor_node is DialogicVisualEditorFieldTextMultiline:
				editor_node.chip_context_source = get_chip_context
				editor_node.chip_applied.connect(chip_applied.emit.bind(p.name))

			editor_node.property_name = p.name
			field_list[-1]['property'] = p.name

			editor_node._load_display_info(p.display_info)

		var location: Control = %HeaderContent
		if is_content:
			if content_row == null:
				content_row = _new_body_row(%BodyContent)
			location = content_row
		elif in_body:
			if properties_row == null:
				properties_row = _new_body_row(%PropertiesContent)
			location = properties_row
		elif p.location == DialogicEvent.Location.GROUP:
			location = %GroupBar.get_fields()
			# Plain text in the pill, editable in place.
			if editor_node is LineEdit:
				(editor_node as LineEdit).flat = true
			# Shown only: a body field edits it, and set_property() refreshes this copy.
			if field_list[-1].read_only:
				if editor_node is TextEdit:
					(editor_node as Node as TextEdit).editable = false
					# No editor box: it reads as a tag on the group and fits the bar's height.
					var flat := StyleBoxEmpty.new()
					for style: StringName in [&"normal", &"read_only", &"focus"]:
						editor_node.add_theme_stylebox_override(style, flat)
				elif editor_node is LineEdit:
					(editor_node as LineEdit).editable = false
				editor_node.focus_mode = Control.FOCUS_NONE
				editor_node.mouse_filter = MOUSE_FILTER_IGNORE
		# What sits in location: the field, or the holder of the line's body editor.
		var placed: Control = editor_node
		if field_list[-1].inline_when_fits and editor_node is TextEdit:
			_body_text_holder = Control.new()
			_body_text_holder.mouse_filter = MOUSE_FILTER_IGNORE
			_body_text_holder.size_flags_horizontal = SIZE_EXPAND_FILL
			_body_text_holder.add_child(editor_node)
			placed = _body_text_holder
		location.add_child(placed)
		if p.get('display_info', {}).get('jump_target', false) and mirror_of == null:
			_add_target_button(location, placed.get_index() + 1)
		var is_dialogue: bool = p.get('display_info', {}).get('dialogue', false)
		_style_field(editor_node, is_dialogue, p.get('display_info', {}).get('character', false))
		if is_dialogue and p.location == 0:
			_header_dialogue_field = editor_node
		if placed == _body_text_holder:
			_body_text_holder.resized.connect(_layout_body_text)
			# A hugging body line ends where the header's slot does, which a header sort can move.
			if _inline_slot:
				_inline_slot.item_rect_changed.connect(_layout_body_text)
			editor_node.text_changed.connect(_layout_body_text)
			editor_node.minimum_size_changed.connect(_layout_body_text)
			if _line_no_breaks:
				(editor_node as Node as DialogicVisualEditorFieldTextMultiline).line_submitted.connect(_submit_line)

		# Some things need to be called AFTER the field is added to the tree
		if editor_node is DialogicVisualEditorField:
			# Only set the value if the field is visible
			#
			# This prevents events with varied value types (event_setting, event_variable)
			# from injecting incorrect types into hidden fields, which then throw errors
			# in the console.
			if p.has('condition') and not p.condition.is_empty():
				if _evaluate_visibility_condition(p):
					editor_node._set_value(resource.get(p.name))
			else:
				editor_node._set_value(resource.get(p.name))
			# Showing the value is no edit to undo.
			if editor_node is TextEdit:
				(editor_node as Node as TextEdit).clear_undo_history()

			editor_node.value_changed.connect(set_property)

			editor_node.tooltip_text = p.display_info.get('tooltip', '')

			# Apply autofocus; an inline-when-fits field focuses through _focus_text() instead. A
			# field its condition hides holds no value, and focusing it would clear the property.
			if resource.created_by_button and p.display_info.get('autofocus', false) \
					and not field_list[-1].inline_when_fits \
					and (p.get('condition', '').is_empty() or _evaluate_visibility_condition(p)):
				if p.location == DialogicEvent.Location.GROUP:
					_group_autofocus_field = editor_node
				else:
					_autofocus_field = editor_node
				_apply_autofocus.call_deferred()

			# display_info "jump_target": a field naming a jump target renames it, jumps included,
			# when its edit is committed rather than at every keystroke.
			if p.display_info.get('jump_target', false) and editor_node is LineEdit and mirror_of == null:
				_watch_jump_target_name(editor_node as LineEdit, p.name)

			# display_info "enter_focuses" names a property whose field Enter moves on to while
			# that property is empty, e.g. from a group's name to its first choice's text.
			var enter_focuses: String = p.display_info.get('enter_focuses', '')
			if not enter_focuses.is_empty() and editor_node is LineEdit:
				(editor_node as LineEdit).text_submitted.connect(
						_on_enter_focuses.bind(enter_focuses).unbind(1))

			# Enter in a branch opener's autofocus field hands focus down into its branch;
			# display_info "no_enter_handoff" opts a field out.
			if resource.can_contain_events and p.display_info.get('autofocus', false) \
					and p.location != DialogicEvent.Location.GROUP and editor_node is LineEdit \
					and not p.display_info.get('no_enter_handoff', false):
				(editor_node as LineEdit).text_submitted.connect(_on_enter_hand_off.unbind(1))

		### --------------------------------------------------------------------
		### 4. ADD LEFT AND RIGHT TEXT
		var left_label: Label = null
		var right_label: Label = null
		if !p.get('left_text', '').is_empty():
			left_label = Label.new()
			left_label.text = p.get('left_text')
			left_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			left_label.add_theme_color_override('font_color', resource.event_color.lerp(get_theme_color("font_color", "Editor"), 0.8))
			location.add_child(left_label)
			_style_field(left_label, false)
			location.move_child(left_label, placed.get_index())

		if !p.get('right_text', '').is_empty():
			right_label = Label.new()
			right_label.text = p.get('right_text')
			right_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			right_label.add_theme_color_override('font_color', resource.event_color.lerp(get_theme_color("font_color", "Editor"), 0.8))
			location.add_child(right_label)
			_style_field(right_label, false)
			location.move_child(right_label, placed.get_index()+1)

		### --------------------------------------------------------------------
		### 5. REGISTER CONDITION
		var field: Dictionary = field_list[-1]
		if p.has('condition'):
			field['condition'] = p.condition
			if left_label:
				field_list.append({'node': left_label, 'condition':p.condition, 'location':p.location})
			if right_label:
				field_list.append({'node': right_label, 'condition':p.condition, 'location':p.location})


	update_contain_ui()
	_apply_header_justify()
	_place_collapse_button()
	_place_properties_controls()

	recalculate_field_visibility()


## A row of body fields, added to parent. It and the layout around it ignore the mouse: a line's
## box rises into the header row (_layout_body_text()), so anything there that took clicks would
## cover the header fields and the row itself; empty space falls through to the block.
func _new_body_row(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(row)
	return row


func recalculate_field_visibility() -> void:
	# The row's rule, so this block agrees with rows that have none.
	_has_enabled_content = DialogicTimelineRowModel.get_event_fields(resource).shows_content(
			resource, text_inline)
	_has_enabled_properties = false
	for p in field_list:
		var enabled := true
		# Shown in the header instead, so it neither shows here nor counts as body content.
		if p.get("inline_when_fits", false) and text_inline:
			enabled = false
		# Beside a sticky row's header a question's pill keeps only its in_pill fields (the name).
		elif _pill_only and p.location == DialogicEvent.Location.GROUP and not p.get("in_pill", false):
			enabled = false
		elif p.has("condition") and not p.condition.is_empty():
			enabled = _evaluate_visibility_condition(p)
			if enabled and p.node != null and p.node.visible == false and p.has("property"):
				p.node._set_value(resource.get(p.property))
		if p.node != null:
			p.node.visible = enabled
		if enabled and p.location == DialogicEvent.Location.BODY and not p.get("content", false):
			_has_enabled_properties = true
	has_any_enabled_body_content = _has_enabled_content or _has_enabled_properties
	%PropertiesControls.visible = _has_enabled_properties and mirror_of == null
	_update_indicators()
	_update_body_visibility()
	_update_collapse_button()
	if _body_text_holder:
		_body_text_holder.visible = _get_body_text_field().visible


func set_property(property_name:String, value:Variant) -> void:
	# A field echoing the value rebind() gives it is no edit.
	if _rebinding:
		return
	# A question's Mode swaps it for another kind rather than setting a property.
	if resource is DialogicQuestionEvent and property_name == DialogicQuestionEvent.KIND_PROPERTY:
		visual_editor.set_question_kind.call_deferred(row if row else mirror_of, str(value))
		return
	resource.set(property_name, value)
	for field in field_list:
		if field.get("read_only", false) and field.get("property", "") == property_name and field.node:
			field.node._set_value(value)
	# The speaker may have changed, and with them the tint.
	_apply_field_style()
	content_changed.emit()
	if not get_field_node(property_name) is DialogicVisualEditorFieldTextMultiline:
		chip_context_changed.emit()
	if end_node:
		end_node.parent_node_changed()
	# The end marker above shows this event too (a condition's end offers Else unless an Elif or
	# Else follows it).
	var above: DialogicBranchEndBlock = visual_editor.get_block_above(self) as DialogicBranchEndBlock if visual_editor else null
	if above:
		above.parent_node_changed()


func _evaluate_visibility_condition(p: Dictionary) -> bool:
	var expr := Expression.new()
	expr.parse(p.condition)
	var result: bool
	if expr.execute([], resource):
		result = true
	else:
		result = false
	if expr.has_execute_failed():
		printerr("[Dialogic] Failed executing visibility condition for '",p.get("property", "unnamed"),"': " + expr.get_error_text())
	return result


func get_field_node(property_name:String) -> Node:
	for i in field_list:
		if i.get("property", "") == property_name and not i.get("read_only", false):
			return i.node
	return null


# Deferred, because group_starter is set by indent_events() after the block is built. Clears the
# fields, so the second deferred call of a block with both does nothing.
func _apply_autofocus() -> void:
	var field := _autofocus_field
	if _group_autofocus_field and _group_autofocus_field.is_visible_in_tree():
		field = _group_autofocus_field
	_autofocus_field = null
	_group_autofocus_field = null
	if field:
		field.take_autofocus()


## Focus handed down from the branch this event sits first in: takes the event's autofocus field
## while its property is empty, and otherwise leaves focus where it is.
func take_handoff_focus() -> void:
	if _handoff_property.is_empty() or not str(resource.get(_handoff_property)).is_empty():
		return
	if _handoff_inline:
		_focus_text(0)
		return
	var field := get_field_node(_handoff_property) as DialogicVisualEditorField
	if field:
		field.take_autofocus()


# The name a jump target field held when it took focus, by property.
var _jump_names_before := {}
# Beside a jump target's name: returns to the jump last arrived from, and lists them all on hover.
var _target_button: Button = null

const TARGET_ICON_PATH := "res://addons/dialogic/Editor/Images/Pieces/jump_target.svg"


func _on_go_to_jump_pressed() -> void:
	if row and visual_editor:
		visual_editor.go_to_jump_target(row)


# Its slot stays while no jump aims here, unseen and inert, so the row's layout doesn't change with it.
func _add_target_button(location: Control, at: int) -> void:
	_target_button = Button.new()
	_target_button.flat = true
	_target_button.icon = load(TARGET_ICON_PATH)
	_target_button.tooltip_text = "Back to the jump you came from. Hover to list every jump aiming here."
	_target_button.pressed.connect(_on_target_button_pressed)
	_target_button.mouse_entered.connect(_on_target_button_hovered)
	location.add_child(_target_button)
	location.move_child(_target_button, at)
	update_jump_target_button()


## Shows the target button while a jump aims at this block's target.
func update_jump_target_button() -> void:
	if _target_button == null:
		return
	var targeted: bool = row != null and visual_editor != null \
			and visual_editor.jump_links.has_sources(visual_editor.jump_links.get_target_name(row))
	_target_button.modulate.a = 1.0 if targeted else 0.0
	_target_button.mouse_filter = MOUSE_FILTER_STOP if targeted else MOUSE_FILTER_IGNORE
	_target_button.focus_mode = FOCUS_NONE


func _on_target_button_pressed() -> void:
	if row and visual_editor:
		visual_editor.return_to_jump_source(row)


func _on_target_button_hovered() -> void:
	if row and visual_editor:
		visual_editor.show_jump_sources(row, _target_button)


func _watch_jump_target_name(edit: LineEdit, property: String) -> void:
	edit.focus_entered.connect(func() -> void: _jump_names_before[property] = str(resource.get(property)))
	edit.text_submitted.connect(_commit_jump_target_name.bind(property).unbind(1))
	edit.focus_exited.connect(_commit_jump_target_name.bind(property))


func _commit_jump_target_name(property: String) -> void:
	if not _jump_names_before.has(property):
		return
	var old_name: String = _jump_names_before[property]
	# Enter keeps focus, so the field is watched from here as if focus had just come in.
	_jump_names_before[property] = str(resource.get(property))
	if row and visual_editor and str(resource.get(property)) != old_name:
		visual_editor.commit_jump_target_name(row, property, old_name)
		_jump_names_before[property] = str(resource.get(property))


func _on_enter_hand_off() -> void:
	if row and visual_editor:
		visual_editor.hand_off_focus(row)


func _on_enter_focuses(property_name: String) -> void:
	if not str(resource.get(property_name)).is_empty():
		return
	# The line shows in whichever editor fits it; the body one may be hidden.
	if property_name == _inline_property:
		_focus_text(0)
		return
	var field := get_field_node(property_name) as DialogicVisualEditorField
	if field and field.is_visible_in_tree():
		field.take_autofocus()


func _on_resource_ui_update_needed() -> void:
	for node_info in field_list:
		if node_info.node and node_info.node.has_method("set_value"):
			# Only set the value if the field is visible
			#
			# This prevents events with varied value types (event_setting, event_variable)
			# from injecting incorrect types into hidden fields, which then throw errors
			# in the console.
			if node_info.has("condition") and not node_info.condition.is_empty():
				if _evaluate_visibility_condition(node_info):
					node_info.node.set_value(resource.get(node_info.property))
			else:
				node_info.node.set_value(resource.get(node_info.property))
	recalculate_field_visibility()
	_apply_field_style()


#region FIELD STYLE
################################################################################

## Opacity of the event-colored tint behind dialogue fields.
const DIALOGUE_TINT_OPACITY := 0.12

var _dialogue_fields: Array[Control] = []
var _character_fields: Array[Control] = []
var _dimmed_fields: Array[Control] = []


## Dialogue fields (display_info "dialogue") get a tint of the event's color behind them; character
## fields ("character") keep their own opacity; everything else is dimmed; see _apply_field_style().
## node must be in the tree to read its theme.
func _style_field(node: Control, is_dialogue: bool, is_character := false) -> void:
	if node == null:
		return
	if is_character:
		_character_fields.append(node)
		_apply_field_style()
		return
	if not is_dialogue:
		_dimmed_fields.append(node)
		_apply_field_style()
		return
	_dialogue_fields.append(node)
	var base := node.get_theme_stylebox("normal")
	var tint: StyleBoxFlat
	if base is StyleBoxFlat:
		tint = base.duplicate()
	else:
		tint = StyleBoxFlat.new()
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			tint.set_content_margin(side, base.get_content_margin(side))
		tint.set_corner_radius_all(int(DialogicUtil.FIELD_CORNER_RADIUS * DialogicUtil.get_editor_scale()))
	tint.bg_color = Color(resource.event_color, DIALOGUE_TINT_OPACITY)
	node.add_theme_stylebox_override("normal", tint)
	# The theme's hover box has no tint, so hovering would drop it.
	var hover_tint: StyleBoxFlat = tint.duplicate()
	hover_tint.bg_color.a = DIALOGUE_TINT_OPACITY * 1.5
	node.add_theme_stylebox_override("hover", hover_tint)
	_apply_field_style()


## The font settings: dialogue, character and other text opacity, and bold dialogue. Character
## and dialogue fields also take the speaker's colour; see _get_speaker_tint(). A dialogue field's
## chips cancel it, so they keep their own colours.
func _apply_field_style() -> void:
	var tint := _get_speaker_tint()
	for node in _dimmed_fields:
		node.modulate.a = settings.other_text_opacity
	for node in _character_fields:
		node.modulate = Color(tint, settings.character_opacity)
	for node in _dialogue_fields:
		node.modulate = Color(tint, settings.dialogue_opacity)
		var text_field := node as DialogicVisualEditorFieldTextMultiline
		if text_field:
			text_field.chips.cancel_host_tint(tint)
		if settings.bold_dialogue:
			node.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
		else:
			node.remove_theme_font_override("font")


## The colour of the event's character, for its name and text. White, which tints nothing,
## for an event without one or a character whose colour was never set (DialogicCharacter's
## default, black).
func _get_speaker_tint() -> Color:
	var character := resource.get("character") as DialogicCharacter if resource else null
	if character == null or character.color == Color():
		return Color.WHITE
	return Color(character.color, 1.0)


## Whether this block's dialogue hugs the right edge of its row, per the setting for its kind. A
## sticky copy's never does: its text follows the pill or indent, and its line preview takes the room.
func _hugs_right() -> bool:
	return mirror_of == null and DialogicRowMetrics.hugs_right(resource, settings)


## A header dialogue field (a choice's text) takes the header's free room and sits at its right
## end, or follows the fields before it.
func _apply_header_justify() -> void:
	if _header_dialogue_field == null:
		return
	var hug := _hugs_right()
	%HeaderContent.size_flags_horizontal = SIZE_EXPAND_FILL if hug else SIZE_FILL
	_header_dialogue_field.size_flags_horizontal = SIZE_EXPAND | SIZE_SHRINK_END if hug else SIZE_FILL
	_place_collapse_button()
	_place_properties_controls()

#endregion


#region PROPERTIES
################################################################################
# The properties button shows the body fields that aren't content. Faint glyphs beside it mark
# each of those fields whose value isn't its default, so set properties show while it is closed.
# Defaults come from get_shortcode_parameters(); a field outside them opts in with display_info
# "indicator" or "indicator_icon", taking its script default. display_info "indicator" picks the
# glyph, "indicator_icon" an editor icon in its place, and "indicator_label" its hover label
# (else left_text, else the property name).

## Glyph of a field whose display_info names none.
const DEFAULT_INDICATOR := "•"
## Opacity of the glyphs, so they never compete with the bubble.
const INDICATOR_OPACITY := 0.45
## A glyph whose field has a problem: the chips' maroon, lightened, since it multiplies the glyph.
const PROBLEM_GLYPH_COLOR := Color(0.67, 0.3, 0.3)
## An icon indicator's size, in unscaled pixels: the row icon's, about twice a text glyph. It draws
## in the event's color at full opacity, as a mark of the event rather than a dimmed setting.
const INDICATOR_ICON_SIZE := DialogicUtil.EVENT_ICON_SIZE
## Longest value a glyph's tooltip shows before it truncates.
const INDICATOR_VALUE_MAX_LENGTH := 60
## Opacity of the event-colored tint behind the open panel, and of its edge.
const PROPERTIES_TINT_OPACITY := 0.07
const PROPERTIES_EDGE_OPACITY := 0.5


class _Indicator:
	var property: String
	var label_text: String
	var default_value: Variant
	var condition: String
	var options: Array
	## A Label holding the glyph, or a TextureRect for an "indicator_icon".
	var glyph: Control


var _indicators: Array[_Indicator] = []


## Opens or closes the properties panel, as the properties button does.
func set_properties_open(value: bool) -> void:
	if value and not body_was_build:
		build_editor(false, true)
	properties_open = value
	%PropertiesButton.set_pressed_no_signal(value)
	_update_body_visibility()
	_redraw_lines()


## The glyphs of the fields whose values aren't their defaults, for checks.
func get_shown_indicators() -> Array[Control]:
	var shown: Array[Control] = []
	for indicator in _indicators:
		if indicator.glyph.visible:
			shown.append(indicator.glyph)
	return shown


## Shows the part of the body holding field: the properties panel, or the content.
func reveal_field(field: Control) -> void:
	if %PropertiesPanel.is_ancestor_of(field):
		set_properties_open(true)
	elif body_is_content:
		set_collapsed(false)


## Content shows while not collapsed, the properties panel while open.
func _update_body_visibility() -> void:
	var real := mirror_of == null
	%Body.visible = real and _has_enabled_content and not collapsed
	%PropertiesPanel.visible = real and _has_enabled_properties and properties_open


## Whether a body part shows, which the hierarchy line runs down.
func is_body_shown() -> bool:
	return %Body.visible or %PropertiesPanel.visible


## The button ends the row's left-justified header fields, before a header bubble that hugs the
## right (a choice's text) and before a line's text, so it stays clear of the bubble on every
## event. The glyphs follow it.
func _place_properties_controls() -> void:
	var controls: Control = %PropertiesControls
	if controls.get_parent() != %HeaderContent:
		controls.reparent(%HeaderContent, false)
	%HeaderContent.move_child(controls, -1)
	if _header_dialogue_field != null and _hugs_right():
		%HeaderContent.move_child(controls, _header_dialogue_field.get_index())
	controls.move_child(%PropertiesButton, 0)


## Attached to the row: tinted in the event's color with an edge down its left, under the icon.
func _style_properties_panel() -> void:
	var color := resource.event_color
	if not _properties_styles.has(color):
		var _scale := DialogicUtil.get_editor_scale()
		var style := StyleBoxFlat.new()
		style.bg_color = Color(color, PROPERTIES_TINT_OPACITY)
		style.border_color = Color(color, PROPERTIES_EDGE_OPACITY)
		style.border_width_left = int(2 * _scale)
		style.corner_radius_bottom_right = int(DialogicUtil.FIELD_CORNER_RADIUS * _scale)
		style.content_margin_left = icon_size * _scale
		style.content_margin_top = 2 * _scale
		style.content_margin_bottom = 2 * _scale
		_properties_styles[color] = style
	%PropertiesPanel.add_theme_stylebox_override("panel", _properties_styles[color])


# The properties panel's style per event color, shared by every block of that color.
static var _properties_styles: Dictionary[Color, StyleBoxFlat] = {}


## Redraws two frames on, once layout has settled. Counted on process_frame rather than
## awaited, so a block freed meanwhile just drops the connection.
func _redraw_lines() -> void:
	_redraw_frames_left = 2
	if not get_tree().process_frame.is_connected(_on_redraw_frame):
		get_tree().process_frame.connect(_on_redraw_frame)


func _on_redraw_frame() -> void:
	_redraw_frames_left -= 1
	if _redraw_frames_left > 0:
		return
	get_tree().process_frame.disconnect(_on_redraw_frame)
	queue_redraw()
	if timeline_area:
		timeline_area.queue_redraw()


func _get_shortcode_defaults() -> Dictionary:
	var defaults := {}
	for info: Dictionary in resource.get_shortcode_parameters().values():
		defaults[info.property] = info.get("default")
	return defaults


func _add_indicator(p: Dictionary, shortcode_defaults: Dictionary) -> void:
	var display_info: Dictionary = p.get("display_info", {})
	if not (shortcode_defaults.has(p.name) or display_info.has("indicator") or display_info.has("indicator_icon")):
		return
	for existing in _indicators:
		if existing.property == p.name:
			return
	var indicator := _Indicator.new()
	indicator.property = p.name
	indicator.default_value = shortcode_defaults[p.name] if shortcode_defaults.has(p.name) \
			else resource.get_script().get_property_default_value(p.name)
	indicator.label_text = display_info.get("indicator_label", str(p.get("left_text", "")).trim_suffix(":").strip_edges())
	if indicator.label_text.is_empty():
		indicator.label_text = p.name.capitalize()
	indicator.condition = p.get("condition", "")
	indicator.options = display_info.get("options", [])
	var icon_name: String = display_info.get("indicator_icon", "")
	if icon_name.is_empty():
		var label := Label.new()
		label.text = display_info.get("indicator", DEFAULT_INDICATOR)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		indicator.glyph = label
	else:
		var icon := TextureRect.new()
		icon.texture = get_theme_icon(icon_name, "EditorIcons")
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2.ONE * INDICATOR_ICON_SIZE * DialogicUtil.get_editor_scale()
		indicator.glyph = icon
	# Labels and TextureRects ignore the mouse by default, which would drop their tooltips.
	indicator.glyph.mouse_filter = MOUSE_FILTER_PASS
	# A leading marker (display_info "indicator_leads", a line's voice) starts the header instead.
	if display_info.get("indicator_leads", false):
		%HeaderContent.add_child(indicator.glyph)
		%HeaderContent.move_child(indicator.glyph, 0)
	else:
		%Indicators.add_child(indicator.glyph)
	_indicators.append(indicator)


func _update_indicators() -> void:
	for indicator in _indicators:
		var value: Variant = resource.get(indicator.property)
		# A default the script can't report counts as an empty value ("", 0, false, {}).
		var differs: bool = (true if value else false) if indicator.default_value == null 				else not _same_value(value, indicator.default_value)
		var shown := differs and (indicator.condition.is_empty()
				or _evaluate_visibility_condition({"condition": indicator.condition, "property": indicator.property}))
		indicator.glyph.visible = shown
		if not shown:
			continue
		indicator.glyph.tooltip_text = "%s: %s" % [indicator.label_text, _describe_value(indicator, value)]
		# A provider's problem with the field (a stale voice) tints its glyph, in full, and explains.
		var problem := DialogicChipRegistry.get_field_problem(resource, indicator.property)
		# modulate, not font_color: an emoji glyph ignores its font color.
		indicator.glyph.modulate = Color(resource.event_color, 1.0) if indicator.glyph is TextureRect \
				else Color(1, 1, 1, INDICATOR_OPACITY)
		if problem and not problem.problem.is_empty():
			indicator.glyph.modulate = PROBLEM_GLYPH_COLOR
			indicator.glyph.tooltip_text += "\n" + problem.problem


## Numbers compare by value, so a shortcode default of 0 matches a float 0.0; anything else must
## also match in type.
func _same_value(a: Variant, b: Variant) -> bool:
	var numbers: Array[int] = [TYPE_INT, TYPE_FLOAT]
	if typeof(a) in numbers and typeof(b) in numbers:
		return is_equal_approx(float(a), float(b))
	return typeof(a) == typeof(b) and a == b


## value as a reader knows it: an option's label, a uid's file name, chips as their labels.
func _describe_value(indicator: _Indicator, value: Variant) -> String:
	var text := str(value)
	for option: Dictionary in indicator.options:
		if _same_value(option.get("value"), value):
			text = str(option.get("label", text))
	if value is String:
		text = get_display_text(_readable_uid(value))
	if text.length() > INDICATOR_VALUE_MAX_LENGTH:
		text = text.left(INDICATOR_VALUE_MAX_LENGTH - 1) + "…"
	return text


func _readable_uid(text: String) -> String:
	if not text.begins_with("uid://"):
		return text
	var id := ResourceUID.text_to_id(text)
	return ResourceUID.get_id_path(id).get_file() if ResourceUID.has_id(id) else text

#endregion


#region INLINE TEXT
################################################################################
# A body edit with inline_when_fits (the line of a text event) moves into the header while it
# fits on one line beside the other header fields, so short lines take one row. It moves back
# as the block narrows or the line grows, live while typing, carrying focus and caret.

## Opacity of the header preview of a collapsed line.
const INLINE_PREVIEW_OPACITY := 0.5


func _create_inline_text(p: Dictionary) -> void:
	_inline_property = p.name
	_line_no_breaks = p.display_info.get('no_line_breaks', false)
	# A plain Control, laid out by _layout_inline(), so the edit's width never sets the slot's.
	_inline_slot = Control.new()
	_inline_slot.mouse_filter = MOUSE_FILTER_IGNORE
	_inline_slot.size_flags_horizontal = SIZE_EXPAND_FILL
	_inline_slot.clip_contents = true
	# After the header fields, taking the rest of the header.
	%Header.add_child(_inline_slot)
	%Header.move_child(_inline_slot, %HeaderContent.get_index() + 1)

	# The field scene's root is a LineEdit carrying the DialogicVisualEditorField script.
	var field: DialogicVisualEditorField = _get_field_scene(DialogicEvent.ValueType.SINGLELINE_TEXT).instantiate()
	field.event_resource = resource
	field.property_name = _inline_property
	field._load_display_info({'placeholder': p.display_info.get('placeholder', '')})
	field.value_changed.connect(set_property)
	_inline_edit = field as Node as LineEdit
	# _layout_inline() sizes it to its text within the slot, whose width is the room left.
	_inline_edit.expand_to_text_length = false
	_inline_edit.text_submitted.connect(_on_inline_text_submitted.unbind(1))
	_inline_edit.gui_input.connect(_on_inline_gui_input)
	if DialogicChipRegistry.has_providers():
		var menu := _inline_edit.get_menu()
		menu.add_separator()
		menu.add_item(DialogicChipEditing.INSERT_MENU_LABEL, DialogicChipEditing.INSERT_MENU_ID)
		menu.id_pressed.connect(_on_inline_menu_id_pressed)
	_inline_slot.add_child(_inline_edit)
	_style_field(_inline_edit, p.display_info.get('dialogue', false))

	_inline_preview = Label.new()
	_inline_preview.clip_text = true
	_inline_preview.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_inline_preview.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_inline_preview.modulate.a = INLINE_PREVIEW_OPACITY
	_inline_slot.add_child(_inline_preview)
	_inline_slot.custom_minimum_size.y = _inline_edit.get_combined_minimum_size().y

	# A row keeps its line in the body if it was there: the hysteresis needs the last decision.
	text_inline = text_inline and _may_inline(_get_inline_value())
	# The header, not the slot: the slot follows the line, so only the header sees the row change.
	%Header.resized.connect(_update_inline_text)
	%Header.sort_children.connect(_layout_inline)
	content_changed.connect(_update_inline_text)
	resource.ui_update_needed.connect(_update_inline_text)
	if resource.created_by_button and p.display_info.get('autofocus', false):
		_focus_text.call_deferred(_get_inline_value().length())
	_update_inline_text()


## Moves the line between header and body to match the room it has, then syncs both views.
func _update_inline_text() -> void:
	# Not sorted yet: a header with no width has no room to decide by.
	if not _inline_slot.is_inside_tree() or %Header.size.x <= 0.0:
		return
	var text := _get_inline_value()
	var fits := DialogicRowMetrics.decide_inline(_may_inline(text), text_inline, _get_inline_width(text),
			_get_header_room(), _get_line_max_width())
	if fits != text_inline:
		var caret := _get_text_caret()
		text_inline = fits
		recalculate_field_visibility()
		# Hidden while inline, the body editor missed the edits made in the header.
		var body_field := _get_body_text_field()
		if not text_inline and body_field:
			(body_field as Node as DialogicVisualEditorField).set_value(text)
		if caret >= 0:
			_focus_text.call_deferred(caret)

	if not _inline_edit.has_focus() and _inline_edit.text != text:
		_inline_edit.text = text
	_inline_edit.visible = text_inline
	_inline_preview.visible = not text_inline and collapsed
	_scan_chips(text)
	_inline_preview.text = _chip_scan_preview
	_update_body_visibility()
	if _body_text_holder and not text_inline:
		_layout_body_text()
	_layout_inline()


## Room the line has in the header: the header's visible width less what its other fields need.
## Not the slot's own size: hugging, that follows the line, so it would keep a wide line's width
## after the window narrows; filling, it is stale when %Header.resized fires, so a line moved to
## the body would never return.
func _get_header_room() -> float:
	return maxf(_get_line_room(%Header) - _get_header_others(), 0.0)


# Width the header's parts other than the slot need, separations included, with the fields on one
# line: from their own widths, not their capped minimum, so fields that wrap leave the line no room.
func _get_header_others() -> float:
	return _get_header_fields_others() + _get_header_fields_width()


## Sizes what the slot shows to its text, at most the room and the max width. Hugging the right,
## the slot itself takes that width, so the speaker sits right before the line; a line in the body
## keeps its box's width here too, so the name ends where the box, raised into this row, begins.
func _layout_inline() -> void:
	var hug := _hugs_right()
	var room := minf(_get_header_room(), _get_line_max_width())
	%HeaderContent.alignment = FlowContainer.ALIGNMENT_END if hug else FlowContainer.ALIGNMENT_BEGIN
	%HeaderContent.size_flags_horizontal = SIZE_EXPAND_FILL if hug else SIZE_FILL
	_inline_slot.size_flags_horizontal = SIZE_SHRINK_END if hug else SIZE_EXPAND_FILL
	_inline_slot.custom_minimum_size.y = _inline_edit.get_combined_minimum_size().y

	var shown := _inline_edit.text if not _inline_edit.text.is_empty() else _inline_edit.placeholder_text
	# The edit can't be narrower than its minimum, which can pass a very short line.
	var width := minf(maxf(_get_inline_width(shown), _inline_edit.get_combined_minimum_size().x), room)
	if not text_inline:
		var body_field := _get_body_text_field()
		if not collapsed and body_field:
			width = minf(body_field.size.x, room)
		else:
			width = minf(_get_inline_width(_inline_preview.text), room)
	var slot_width := width if hug else 0.0
	if not is_equal_approx(_inline_slot.custom_minimum_size.x, slot_width):
		_inline_slot.custom_minimum_size.x = slot_width

	var height := _inline_slot.size.y
	# A hugging slot is sized to its width once sorted, so the line starts at its left edge.
	var start := 0.0
	_inline_edit.size = Vector2(width, height)
	_inline_edit.position = Vector2(start, 0.0)
	_inline_preview.size = Vector2(width if hug else _get_line_room(_inline_slot), height)
	_inline_preview.position = Vector2(start, 0.0)
	_inline_preview.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if hug else HORIZONTAL_ALIGNMENT_LEFT


## Sizes the line's body editor to its longest line, at most its room and the max width, and wraps
## beyond that. Hugging the right it sits at the right edge, no wider than the header's free room,
## and rises into the header row beside the speaker instead of starting below it.
func _layout_body_text() -> void:
	var field := _get_body_text_field()
	var hug := _hugs_right()
	var style := DialogicRowMetrics.TextStyle.of_text_edit(field)
	var room := _get_line_room(_body_text_holder)
	if hug and _inline_slot:
		room = DialogicRowMetrics.get_hug_room(room, _get_header_room(), style.get_min_rise_room())
	# Empty, it shows its placeholder whole.
	var shown := field.text if not field.text.is_empty() else field.placeholder_text
	var width := style.get_body_width(shown, minf(room, _get_line_max_width()))
	field.size.x = width
	if row:
		var one_row := style.get_body_rows(shown, width) <= 1
		if row.line_one_row != one_row:
			row.line_one_row = one_row
			_update_collapse_button()
	# Hugging, it ends where the header slot does, before the chevron, as a line in the header
	# does; so it meets the speaker with no gap and never covers the chevron.
	var right := _body_text_holder.size.x
	if hug and _inline_slot:
		right = clampf(_inline_slot.get_global_rect().end.x - _body_text_holder.global_position.x, width, right)
	field.position = Vector2(right - field.size.x if hug else 0.0, 0.0)
	# Its height fits the wrapped text only once its width is set. Counted from the wraps, as TextEdit
	# sizes its content: its fitted minimum can still hold the previous width's wraps here. Its line
	# count leaves out a wrapped placeholder.
	if field.text.is_empty():
		field.size.y = style.get_body_height(field.placeholder_text, width)
	else:
		field.size.y = field.get_total_visible_line_count() * field.get_line_height() \
				+ field.get_theme_stylebox("normal").get_minimum_size().y
	_body_text_holder.custom_minimum_size.y = field.size.y

	# The header's minimum, not its size: rising shrinks the body's minimum, and the VBox stretches
	# the header into the freed height until its next sort, so its size would flip the decision
	# back and forth inside one message queue flush.
	var header_min: float = %Header.get_combined_minimum_size().y
	var header_height: float = header_min + %VBox.get_theme_constant("separation")
	var rises: bool = _inline_slot != null and not text_inline and field.is_visible_in_tree() \
			and DialogicRowMetrics.decide_rise(hug, minf(room, _get_header_room()), style.get_min_rise_room(),
					field.size.y, header_min)
	%Body.add_theme_constant_override("margin_top", -int(header_height) if rises else 0)
	if _inline_slot:
		_layout_inline()


## Width a part starting at holder's left may take: the holder's, cut where it would end in a row
## as wide as the view, so no part sized from it widens its row past the view. The cut also
## bounds a row its own content widened, so holder's place comes from the row's depth, not the
## last sort, which a new block, a new indent or a block given to another row hasn't had yet.
func _get_line_room(holder: Control) -> float:
	var room := holder.size.x
	if timeline_area:
		var depth: int = row.depth if row else current_indent_level
		var indent := DialogicRowMetrics.get_indent_width(depth)
		var x: float = global_position.x + indent + holder.global_position.x - %PanelContainer.global_position.x
		# Whole pixels, as containers place them: a fraction past the edge would widen the row a pixel.
		room = minf(room, floorf(timeline_area.get_room_to_edge(x) - _get_right_margin()))
	return maxf(room, 0.0)


# Width between the row's right edge and its panel's content, which every part ends before. From
# the margins, not the last sort: a sort can leave the block narrower than the part it holds.
func _get_right_margin() -> float:
	return get_theme_constant("margin_right") + %PanelIndent.get_theme_constant("margin_right") \
			+ _row_style.get_margin(SIDE_RIGHT)


## Caps the header fields' width at their room, so fields too wide for the row wrap onto further
## lines rather than widening it. Their room leaves the line's slot out: a line that doesn't fit
## beside them moves to the body (see _update_inline_text()) before they wrap. Without a timeline
## area (a preview) there is no view to fit, and they keep one line.
func _fit_header_fields() -> void:
	var width := _get_header_fields_width()
	if timeline_area:
		# Before the first sort the room is 0, which leaves the fields at their widest one's width.
		width = maxf(minf(width, floorf(_get_line_room(%Header) - _get_header_fields_others())), 0.0)
	if %HeaderContent.custom_minimum_size.x != width:
		%HeaderContent.custom_minimum_size.x = width


# Width the header's parts beside its fields need, the line's slot left out, separations included:
# the slot always shows, so the header keeps its separation even while the slot is 0 wide.
func _get_header_fields_others() -> float:
	var others: float = %Header.get_combined_minimum_size().x - %HeaderContent.get_combined_minimum_size().x
	if _inline_slot:
		others -= _inline_slot.get_combined_minimum_size().x
	return others


# Spaces the header fields as a box row, so fields on one line sit where a box would put them.
func _space_header_fields() -> void:
	%HeaderContent.add_theme_constant_override("h_separation", get_theme_constant("separation", "HBoxContainer"))


# The header's fields for DialogicRowMetrics: each shown one's size, in order, the offset of their
# room from the row's width, and what else sets the header's height. Not while the header hides.
func _sample_header_fields(sample: DialogicRowMetrics.Sample, indent: float) -> void:
	if not %Header.is_visible_in_tree():
		return
	var fields: HFlowContainer = %HeaderContent
	var shape := DialogicRowMetrics.HeaderFields.new()
	var properties := {}
	for info in field_list:
		if info.node:
			properties[info.node] = info.get("property", "")
	var one_line := 0
	for child in fields.get_children():
		var control := child as Control
		if control == null or not control.visible or control.top_level:
			continue
		var grown := DialogicRowMetrics.GrownField.of(control, properties.get(control, ""))
		if grown:
			shape.grown[shape.sizes.size()] = grown
		shape.sizes.append(Vector2i(control.get_combined_minimum_size()))
		shape.spanned.append(properties.has(control))
		one_line = maxi(one_line, shape.sizes[-1].y)
	shape.h_separation = fields.get_theme_constant("h_separation")
	shape.v_separation = fields.get_theme_constant("v_separation")
	shape.offset = size.x - indent - (%Header.size.x - _get_header_fields_others())
	shape.left = fields.global_position.x - global_position.x - indent
	for child in %Header.get_children():
		var control := child as Control
		if control and control != fields and control.visible:
			shape.others_height = maxf(shape.others_height, control.get_combined_minimum_size().y)
	sample.header_fields = shape
	sample.header_extra = maxf(shape.others_height, fields.get_combined_minimum_size().y) \
			- maxf(shape.others_height, one_line)


## Width the header fields take on one line, as their HFlowContainer adds them: whole pixels each.
func _get_header_fields_width() -> float:
	var fields: HFlowContainer = %HeaderContent
	var width := 0
	var count := 0
	for child in fields.get_children():
		var control := child as Control
		if control and control.visible and not control.top_level:
			width += int(control.get_combined_minimum_size().x)
			count += 1
	return width + maxi(count - 1, 0) * fields.get_theme_constant("h_separation")


## Widest a line grows before it wraps, from DialogicVisualEditorSettings.dialogue_max_width.
func _get_line_max_width() -> float:
	return DialogicRowMetrics.get_line_max_width(settings)


## What this block shows of its row's layout, for DialogicRowMetrics.learn(). Read once laid out.
func sample_metrics() -> DialogicRowMetrics.Sample:
	var sample := DialogicRowMetrics.Sample.new()
	sample.height = size.y
	sample.properties_open = %PropertiesPanel.visible
	var indent := DialogicRowMetrics.get_indent_width(current_indent_level)
	sample.span = _sample_span(global_position.x + indent, global_position.x + size.x)
	_sample_header_fields(sample, indent)
	if _inline_slot == null:
		return sample
	var header_min: float = %Header.get_combined_minimum_size().y
	# Offsets from the unclipped rooms: the visible edge clips them only in a row wider than the view.
	sample.header_offset = size.x - indent - (%Header.size.x - _get_header_others())
	sample.header_height = header_min
	sample.rise = int(header_min + %VBox.get_theme_constant("separation"))
	sample.inline_style = DialogicRowMetrics.TextStyle.of_line_edit(_inline_edit)
	sample.property = _inline_property
	var field := _get_body_text_field()
	if field == null or _body_text_holder == null:
		return sample
	sample.body_style = DialogicRowMetrics.TextStyle.of_text_edit(field)
	sample.placeholder = field.placeholder_text
	# A hidden body keeps its last size and text, which no longer fit the row.
	if not text_inline and field.is_visible_in_tree():
		sample.layout_text = field.text
		sample.body_offset = size.x - indent - _body_text_holder.size.x
		sample.text_height = DialogicRowMetrics.get_body_extent(field.size.y, -%Body.get_theme_constant("margin_top"))
	return sample


func _get_inline_value() -> String:
	return str(resource.get(_inline_property))


## Width the one-line editor needs to show text whole, its caret included.
func _get_inline_width(text: String) -> float:
	return DialogicRowMetrics.TextStyle.of_line_edit(_inline_edit).get_inline_width(text)


## The body's editor for the line; null until the body is built.
func _get_body_text_field() -> TextEdit:
	for p in field_list:
		if p.get("inline_when_fits", false):
			return p.node as TextEdit
	return null


## The caret as an index into the line, in whichever editor has focus; -1 when neither does.
func _get_text_caret() -> int:
	if _inline_edit.has_focus():
		return _inline_edit.caret_column
	var body_field := _get_body_text_field()
	if body_field == null or not body_field.has_focus():
		return -1
	var caret := body_field.get_caret_column()
	for line in body_field.get_caret_line():
		caret += body_field.get_line(line).length() + 1
	return caret


## Focuses whichever editor shows the line, at caret. The body opens if it is closed.
func _focus_text(caret: int) -> void:
	if text_inline:
		_inline_edit.grab_focus()
		_inline_edit.caret_column = caret
		return
	if collapsed:
		set_collapsed(false)
	var body_field := _get_body_text_field()
	if body_field == null:
		return
	body_field.grab_focus()
	var before := _get_inline_value().left(caret)
	body_field.set_caret_line(before.count("\n"))
	body_field.set_caret_column(before.length() - before.rfind("\n") - 1)


## Whether the line may show in the header edit, a LineEdit: it holds neither line breaks nor chips.
func _may_inline(text: String) -> bool:
	_scan_chips(text)
	return not "\n" in text and not _inline_needs_chips and not _chip_scan_has_chips


func _scan_chips(text: String) -> void:
	if text == _chip_scan_raw and not _chip_scan_preview.is_empty():
		return
	_chip_scan_raw = text
	_chip_scan_has_chips = DialogicChipRegistry.has_chips(text)
	_chip_scan_preview = get_display_text(text.replace("\n", " "))


## Describes and sizes this block's chips again, and rebuilds its collapsed preview; see
## chip_context_changed.
func refit_chips() -> void:
	_chip_scan_preview = ""
	for p in field_list:
		var field := p.node as DialogicVisualEditorFieldTextMultiline
		if field and field.chips:
			field.chips.refit()
	if _inline_slot:
		_update_inline_text()


## raw with its chips shown as their labels, for previews of event's text: this block's, or a
## group member's in its bar.
func get_display_text(raw: String, event: DialogicEvent = null) -> String:
	return DialogicChipRegistry.to_display_text(raw, get_chip_context(event)) if DialogicChipRegistry.has_chips(raw) else raw


## Places event's chips in the timeline, this block's when null.
func get_chip_context(event: DialogicEvent = null) -> DialogicChipContext:
	if event == null:
		event = resource
	if chip_context_source.is_valid():
		return chip_context_source.call(event)
	var events: Array[DialogicEvent] = [event]
	return DialogicChipContext.new(null, events, 0)


## The chip hotkey, or a typed claimed command ("[em"), in the header moves the line to the body
## editor, which opens the chip popup.
func _on_inline_gui_input(input: InputEvent) -> void:
	var key := input as InputEventKey
	if key == null or not key.pressed or not DialogicChipRegistry.has_providers():
		return
	if not key.echo and key.as_text() == DialogicChipEditing.INSERT_SHORTCUT:
		_inline_edit.accept_event()
		_open_chips_in_body()
	elif key.unicode > 0:
		# The LineEdit inserts the character after this handler.
		_open_chips_on_typed_command.call_deferred()


func _on_inline_menu_id_pressed(id: int) -> void:
	if id == DialogicChipEditing.INSERT_MENU_ID:
		_open_chips_in_body()


func _open_chips_on_typed_command() -> void:
	if _inline_edit.has_focus() and not _inline_edit.has_selection() \
			and not DialogicChipRegistry.get_typed_command(_inline_edit.text.left(_inline_edit.caret_column)).is_empty():
		_open_chips_in_body()


## Moves the line to the body editor and opens the chip popup at its caret.
func _open_chips_in_body() -> void:
	_inline_needs_chips = true
	# Moves the line to the body editor, which takes focus at the caret.
	_update_inline_text()
	var body_field := _get_body_text_field()
	if body_field == null:
		return
	if not body_field.focus_exited.is_connected(_on_chip_body_focus_exited):
		body_field.focus_exited.connect(_on_chip_body_focus_exited)
	# Focus lands next frame and layout the one after; the popup anchors at the laid-out caret.
	await get_tree().process_frame
	await get_tree().process_frame
	(body_field as Node as DialogicVisualEditorFieldTextMultiline).chips.open_insert_popup()


## Leaving the body ends the hold _open_chips_in_body() put on the line; it returns to the header
## if it still has room and no chip.
func _on_chip_body_focus_exited() -> void:
	_inline_needs_chips = false
	_update_inline_text()


## Enter in the header starts a new line, which only the body editor holds; on a line that takes no
## line breaks it moves on instead.
func _on_inline_text_submitted() -> void:
	if _line_no_breaks:
		_submit_line()
		return
	var caret := _inline_edit.caret_column
	set_property(_inline_property, _get_inline_value().insert(caret, "\n"))
	_focus_text.call_deferred(caret + 1)

## Enter on a line that takes no line breaks: a branch opener hands focus into its branch, as Enter
## in its one-line field does.
func _submit_line() -> void:
	if resource.can_contain_events and _handoff_property == _inline_property:
		_on_enter_hand_off()

#endregion


#region REUSE
################################################################################
# The visual editor puts the blocks of rows scrolled away aside and gives them to rows of the
# same event script, which costs a fraction of a build. The fields the event's editor info lists
# stay; their values, the row state and the event's connections are given again.

# Each editor info entry's shape, from the first build: a block shows another event in place only
# if its info has the same shape (a setting such as show_event_names can change it).
var _info_signature := PackedStringArray()
# Set while rebind() gives the fields their values.
var _rebinding := false


static func _get_info_signature(info: Array) -> PackedStringArray:
	var signature := PackedStringArray()
	for p: Dictionary in info:
		signature.append("%s|%s|%s|%s|%s|%s|%s" % [p.get("name"), p.get("field_type"), p.get("location"),
				p.get("left_text", ""), p.get("right_text", ""), p.get("condition", ""), p.get("display_info", {}).keys()])
	return signature


## Whether this block can show the event info is the editor info of; see rebind().
func matches_editor_info(info: Array) -> bool:
	return _get_info_signature(info) == _info_signature


## Drops what ties this block to its event, as the visual editor frees it or puts it aside.
func release() -> void:
	if resource:
		for connection: Array in [[resource.ui_update_needed, _on_resource_ui_update_needed],
				[resource.ui_update_warning, set_warning], [resource.ui_update_needed, _update_inline_text]]:
			if (connection[0] as Signal).is_connected(connection[1]):
				(connection[0] as Signal).disconnect(connection[1])
	if is_inside_tree() and get_tree().process_frame.is_connected(_on_redraw_frame):
		get_tree().process_frame.disconnect(_on_redraw_frame)
	# Out of the tree it can't lay out, and it catches up in rebind().
	if settings.changed.is_connected(_on_settings_changed):
		settings.changed.disconnect(_on_settings_changed)
	if timeline_area and timeline_area.resized.is_connected(_layout_lines):
		timeline_area.resized.disconnect(_layout_lines)
	_hovered = false
	_filter_context = false
	set_process(false)


## Shows resource and row, given to a block put aside by release(), as a fresh build of them
## would; the visual editor then lays out and selects its row as for a built one. info is
## resource.get_event_editor_info(), which matches_editor_info() accepted. Call in the tree.
func rebind(info: Array) -> void:
	(%PropertiesButton as DialogicFlatButton).tint = resource.event_color
	(%CollapseButton as DialogicFlatButton).tint = resource.event_color
	_style_properties_panel()
	%IconPanel.tooltip_text = resource.event_name
	%IconTexture.texture = DialogicUtil.get_event_icon(resource)
	_sync_chevron()
	resource.ui_update_needed.connect(_on_resource_ui_update_needed)
	resource.ui_update_warning.connect(set_warning)
	set_warning()
	_inline_needs_chips = false
	_chip_scan_raw = ""
	_chip_scan_has_chips = false
	_chip_scan_preview = ""
	%PropertiesButton.set_pressed_no_signal(false)
	%Body.remove_theme_constant_override("margin_top")
	_rebinding = true
	for field: Dictionary in field_list:
		if field.node != null and field.has("info_index"):
			_rebind_field(field, info[field.info_index])
	_rebinding = false
	_connect_editor_signals()
	# Laid out for the last row: start from nothing, as a fresh block does. A header at its old width
	# would decide inline-or-body against the last row's room before the first sort.
	%Header.size = Vector2.ZERO
	%HeaderContent.custom_minimum_size.x = 0.0
	if _body_text_holder:
		_body_text_holder.custom_minimum_size.y = 0.0
		_body_text_holder.size = Vector2.ZERO
		_get_body_text_field().size = Vector2.ZERO
	if _inline_slot:
		_inline_slot.custom_minimum_size.x = 0.0
		resource.ui_update_needed.connect(_update_inline_text)
		(_inline_edit as Node as DialogicVisualEditorField).event_resource = resource
		# Setting the text drops the last event's undo history.
		_inline_edit.text = ""
		text_inline = text_inline and _may_inline(_get_inline_value())
		_update_inline_text()
	update_contain_ui()
	recalculate_field_visibility()
	# Put aside, it missed setting changes; this also lays out its lines.
	_apply_settings()
	queue_redraw()


# build_editor()'s steps for p that depend on the event, again on field's node.
func _rebind_field(field: Dictionary, p: Dictionary) -> void:
	var node: Control = field.node
	if p.field_type == DialogicEvent.ValueType.LABEL:
		(node as Label).text = p.display_info.text
	elif p.field_type == DialogicEvent.ValueType.BUTTON:
		var button := node as Button
		# A go-to-jump button calls this block, whichever event it shows.
		if not p.display_info.get('go_to_jump', false):
			button.pressed.disconnect(field.callable)
			field.callable = p.display_info.callable
			button.pressed.connect(field.callable)
		button.text = p.display_info.text
		button.tooltip_text = p.display_info.get('tooltip', '')
	if not node is DialogicVisualEditorField:
		return
	var editor_field := node as DialogicVisualEditorField
	editor_field.event_resource = resource
	editor_field._load_display_info(p.display_info)
	editor_field.tooltip_text = p.display_info.get('tooltip', '')
	if p.get('condition', '').is_empty() or _evaluate_visibility_condition(p):
		editor_field._set_value(resource.get(p.name))
	# Showing the value is no edit to undo, and the last event's edits aren't this one's.
	if node is TextEdit:
		(node as TextEdit).clear_undo_history()

#endregion


#region SIGNALS
################################################################################

## Ctrl-click applies to the clicked block and its siblings.
func _on_collapse_toggled(toggled:bool) -> void:
	# A sticky copy's button is handled by DialogicStickyHeaders, which collapses the real branch.
	if mirror_of:
		return
	_collapse_in_editor(toggled, Input.is_key_pressed(KEY_CTRL))


## Sets collapsed and the chevron to match without laying out; the caller runs indent_events().
## A content body opens or closes with it.
func restore_collapsed(value: bool) -> void:
	collapsed = value
	if body_is_content and not value and not _content_built:
		build_editor(false, true)
	_sync_chevron()
	_update_body_visibility()
	if _inline_slot:
		_update_inline_text()


func _sync_chevron() -> void:
	%CollapseButton.set_pressed_no_signal(collapsed)
	%CollapseButton.icon = DialogicUtil.get_chevron_icon(self, collapsed)


func _on_group_fold_toggled(folded: bool) -> void:
	# A sticky copy's bar is handled by DialogicStickyHeaders, which folds the real group.
	if mirror_of:
		return
	_fold_in_editor(folded, Input.is_key_pressed(KEY_CTRL))


## Folds or unfolds this block's group, as the pill's chevron does; with_siblings as Ctrl-click.
func set_group_folded(folded: bool, with_siblings := false) -> void:
	_fold_in_editor(folded, with_siblings)


## Collapses or expands this block's content, as the chevron does; with_siblings as Ctrl-click.
func set_collapsed(value: bool, with_siblings := false) -> void:
	_collapse_in_editor(value, with_siblings)


func _collapse_in_editor(value: bool, with_siblings: bool) -> void:
	if not visual_editor:
		push_error("[Dialogic] %s block has no visual_editor to collapse through." % resource.event_name)
		return
	visual_editor.collapse_content(row, value, with_siblings)


func _fold_in_editor(folded: bool, with_siblings: bool) -> void:
	if not visual_editor:
		push_error("[Dialogic] %s block has no visual_editor to fold through." % resource.event_name)
		return
	visual_editor.fold_group(row, folded, with_siblings)


func get_group_bar() -> DialogicGroupBar:
	return %GroupBar


func get_collapse_button() -> Button:
	return %CollapseButton


## Turns this block into a sticky-row copy of mirror_of: its header, or only its group bar. Reads
## only the row and its event, so the row needs no block.
## A sticky copy of a question's bar keeps only its in_pill fields (its name): a pinned row gives
## context, and every pinned bar is one height whether or not a choice's header sits beside it.
func show_pill_fields_only() -> void:
	_pill_only = true
	recalculate_field_visibility()


func show_as_mirror(group_bar_only: bool) -> void:
	if group_bar_only:
		group_starter = self
		update_group_bar()
	# Rows only show open branches, so the button offers collapsing.
	%CollapseButton.icon = DialogicUtil.get_chevron_icon(self, false)
	set_indent(mirror_of.depth)


## Re-reads every field from resource into a sticky copy coming back from its cache: the event
## may have been edited while the copy was hidden.
func sync_mirror() -> void:
	_on_resource_ui_update_needed()


## Puts control in the header just before the chevron, taking the free room, so the chevron still
## ends the row. A sticky copy's line preview goes here.
func add_header_filler(control: Control) -> void:
	_header_filler = control
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	%Header.add_child(control)
	%Header.move_child(control, %CollapseButton.get_index())
	_place_collapse_button()


## Re-reads every field from resource after a sticky copy edited it, and reports the change.
func refresh_from_resource() -> void:
	_on_resource_ui_update_needed()
	content_changed.emit()
	if end_node:
		end_node.parent_node_changed()




func _on_EventNode_gui_input(event:InputEvent) -> void:
	# A sticky copy's clicks and context menu belong to DialogicStickyHeaders.
	if mirror_of:
		return
	if event is InputEventMouseButton and event.is_pressed() and event.button_index == 1:
		grab_focus() # Grab focus to avoid copy pasting text or events
		if event.double_click:
			if is_group_starter():
				set_group_folded(not group_folded)
			elif body_is_content and can_collapse():
				set_collapsed(not collapsed)
			elif _has_enabled_properties:
				set_properties_open(not properties_open)
	# For opening the context menu
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			open_context_menu()


## Opens the event context menu for this block at the mouse, as a right-click on it or its sticky
## copy does.
func open_context_menu() -> void:
	var popup: PopupMenu = visual_editor.event_popup_menu
	popup.current_event = self
	popup.popup_on_parent(Rect2(get_global_mouse_position(), Vector2()))
	popup.set_item_disabled(4, resource.help_page_path == "")
