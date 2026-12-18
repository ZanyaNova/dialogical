@tool
class_name DialogicVisualTimelineEditor
extends Container

## Visual mode of the timeline editor.


################## EDITOR NODES ################################################
################################################################################
var TimelineUndoRedo := UndoRedo.new()
@onready var timeline_editor := get_parent().get_parent()
var event_node
var _branch_end_scene: PackedScene
## Whether the event palette shows only icons. Saved per user under PALETTE_COLLAPSED_SETTING.
var palette_collapsed := true
const PALETTE_COLLAPSED_SETTING := "dialogic/editor/event_palette_collapsed"
## Per-user collapsed content and folded groups, by timeline UID. See _save_fold_state().
const FOLD_STATE_SETTING := "dialogic/editor/timeline_collapse_state"
## The setting before FOLD_STATE_SETTING, erased on first use.
const OLD_FOLD_STATE_SETTING := "dialogic/editor/timeline_fold_state"
# The open timeline's state as last saved or restored, so unchanged layouts skip the cfg.
var _fold_state := {}
## The palette's split offset, dragged and saved per user separately for each mode, so icons can
## sit two wide while names keep their own width.
const PALETTE_COLLAPSED_OFFSET_SETTING := "dialogic/editor/event_palette_offset_collapsed"
const PALETTE_EXPANDED_OFFSET_SETTING := "dialogic/editor/event_palette_offset_expanded"
## Split offset of the expanded palette before it was ever dragged, in unscaled pixels.
const PALETTE_EXPANDED_DEFAULT_OFFSET := 150.0
## Space between the palette's edge and its event buttons, in unscaled pixels.
const PALETTE_MARGIN := 8.0
## Gap between palette event buttons, across and down, and between sections, in unscaled pixels.
## Sections sit PALETTE_SECTION_GAP further apart.
const PALETTE_SEPARATION := 6.0
## Extra gap above each palette section after the first, dividing them, in unscaled pixels.
const PALETTE_SECTION_GAP := 18.0
## Share of the palette's height the label section takes at most; past it, its list scrolls.
const PALETTE_LABELS_MAX_SHARE := 0.25
## The content list's first item, which jumps to the timeline's top.
const TOP_ITEM := "~ Top"
## Whether the settings panel is open, per user.
const SETTINGS_PANEL_OPEN_SETTING := "dialogic/editor/visual_settings_panel_open"
## Seconds the settings panel takes to slide in from the left or back out.
const SETTINGS_SLIDE_DURATION := 0.15
## Whether the settings panel is open or opening; it stays visible while it slides closed.
var settings_panel_open := false
var _settings_tween: Tween
## Where the timeline editor puts its mode bar in visual mode: the palette's bottom, outside its
## scroll so the bar stays put while event buttons scroll.
@onready var mode_bar_slot: VBoxContainer = %EventPalette
## The context menu's "Add voicing…" item, shown on text blocks while a provider binds voices.
const ADD_VOICING_ID := 7

## The context menu a block opens on right-click; it acts on its current_event.
@onready var event_popup_menu: PopupMenu = %EventPopupMenu
## The user's look of this editor, injected into the timeline area, sticky rows, blocks, palette
## buttons and settings panel.
var settings := DialogicVisualEditorSettings.load_saved()

################## SIGNALS #####################################################
################################################################################
signal selection_updated
signal timeline_loaded
## The filter's match count changed, after set_filter() or an edit while filtered.
signal filter_matches_changed(count: int)


################## TIMELINE LOADING ############################################
################################################################################
var _building_timeline := false
## Bumped by each load_timeline() and cancel_loading() call; see load_timeline().
var _load_generation := 0

################## TIMELINE EVENT MANAGEMENT ###################################
################################################################################
## The rows' tree state: nesting, groups, collapses, folds and the filter. Its order follows
## The timeline's rows; %Timeline's children follow its order (see _sync_entries()).
var _row_model := DialogicTimelineRowModel.new()
## Predicts the heights and spans of rows without blocks; see _settle_rows().
var row_metrics := DialogicRowMetrics.new()
## Whether built rows teach row_metrics as they settle. A probe turns it off to hold a calibration
## fixed while it compares predictions at other widths, which it asks for through
## predict_row_heights(): settling predicts only rows without a measured height.
var learns_row_metrics := true
## Seconds the rows' width must hold before rows learn and every row is predicted at it: a drawer
## tween or a splitter drag moves it every frame.
const WIDTH_SETTLE_DELAY := 0.15
# Built rows whose block changed since the last _settle_rows().
var _unsettled_rows: Dictionary[DialogicTimelineRowModel.Row, bool] = {}
# Built rows that settled while the width moved, learned from once it holds.
var _unlearned_rows: Dictionary[DialogicTimelineRowModel.Row, bool] = {}
# Rows given a pooled block since the last _settle_rows(), learned from a frame later: what the
# block's fields dropped for the new row (queue_free()) leaves only at the frame's end.
var _rebound_rows: Dictionary[DialogicTimelineRowModel.Row, bool] = {}
# Set when every built row must be learned again (row_metrics was cleared), or every row predicted.
var _relearn_all := false
var _predict_all := false
# The row widths, (width, visible width), the last _settle_rows() saw; negative before the first
# settle after a load, which learns at once.
var _settled_widths := -Vector2.ONE
# Restarted by each width change; see WIDTH_SETTLE_DELAY.
var _width_timer := Timer.new()
# The palette's event buttons, recolored when the user picks an event's color in _color_popup.
var _event_buttons: Array[DialogicAddEventButton] = []
var _color_popup: DialogicEventColorPopup
## Only the rows near the view have blocks: those within OVERSCAN views above and below it are
## built, and a block is freed once its row is more than KEEP_OVERSCAN views away, so a row at
## the edge doesn't churn. See _update_window().
const OVERSCAN := 1.0
const KEEP_OVERSCAN := 1.5
## Time a frame spends building, in microseconds, past which the overscan's rows wait for the next
## frame. The view's rows are built regardless, so none shows blank. A build can't be split, so after
## the frame's first overscan build, one expected to end past the budget waits too.
const BUILD_BUDGET_USEC := 8000
## Whether overscan rows are still waiting for a frame's budget; see _update_window().
var overscan_pending := false
# The frame the build budget was started in, and when it runs out.
var _budget_frame := -1
var _budget_end_usec := 0
## Frames a row stays built after ensure_entry(), wherever the view goes.
const ENSURED_FRAMES := 2
## Builds every row and frees none, for probes that compare every block with the model.
var builds_every_row := false
# Rows ensure_entry() built or kept, with the frame it did.
var _pins: Dictionary[DialogicTimelineRowModel.Row, int] = {}
# Hold the height of the rows without blocks above, below and between the built ones, so each
# block sits at its model offset. The top and bottom ones are internal children of %Timeline.
var _top_spacer: Control = null
var _bottom_spacer: Control = null
var _gap_spacers: Array[Control] = []
var _window_queued := false
# The frame an _update_window() pass is running in, else -1: what its own builds and frees report
# is placed by the same pass. A frame, not a flag, so a pass a script error aborted blocks no later
# frame.
var _window_running_frame := -1
## Blocks the window let go of, kept per kind for rows of the same kind: a rebind costs a fraction
## of a build. At most this many per kind, about the rows a far jump lets go of. They are parked as
## hidden children of %Timeline (row null), as leaving and re-entering the tree costs more than
## the rebind itself; hidden, they take no room, input or drawing.
const POOL_SIZE := 80
# A kind's blocks put aside: an event script's blocks, or the end markers of an opener script.
class _Pool:
	var entries: Array[DialogicTimelineEntry] = []
	# How long the kind's last fresh build and last rebind took, in microseconds.
	var build_usec := 0
	var rebind_usec := 0
var _block_pools: Dictionary[Script, _Pool] = {}
var _end_pools: Dictionary[Script, _Pool] = {}
# The row whose field last had focus, and the frame its focus was found released, or -1; see
# _get_kept_rows().
var _focus_row: DialogicTimelineRowModel.Row = null
var _focus_released_frame := -1
var drag_allowed := false
## Where the left button went down on a block; a drag starts only once the mouse
## moves DialogicTimelineArea.DRAG_THRESHOLD away.
var drag_press_position := Vector2.ZERO


#region CREATE/SAVE/LOAD
################################################################################

func something_changed() -> void:
	_row_model.forget_issues()
	timeline_editor.current_resource_state = DialogicEditor.ResourceStates.UNSAVED

func save_timeline() -> void:
	if !is_inside_tree():
		return
	# A field edit changes its event's fingerprint; resave it even when nothing else is unsaved.
	_save_fold_state()

	# return if resource is unchanged
	if timeline_editor.current_resource_state != DialogicEditor.ResourceStates.UNSAVED:
		return

	# create a list of text versions of all the events with the right indent
	var new_events := []
	for row in _row_model.rows:
		row.event.update_text_version()
		new_events.append(row.event)

	if !timeline_editor.current_resource:
		return

	timeline_editor.current_resource.events = new_events
	timeline_editor.current_resource.events_processed = true
	var error: int = ResourceSaver.save(timeline_editor.current_resource, timeline_editor.current_resource.resource_path)

	if error != OK:
		print('[Dialogic] Saving error: ', error)

	timeline_editor.current_resource.set_meta("unsaved", false)
	timeline_editor.current_resource_state = DialogicEditor.ResourceStates.SAVED
	# Only a timeline made outside Dialogic's dialogs is unregistered; the scan walks all of res://.
	if DialogicResourceUtil.get_unique_identifier_by_path(timeline_editor.current_resource.resource_path).is_empty():
		DialogicResourceUtil.update_directory('dtl')


func _notification(what:int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_timeline()
	elif what == NOTIFICATION_PREDELETE:
		_row_model.clear()
		_drop_pools()
	elif what == NOTIFICATION_THEME_CHANGED:
		_forget_row_metrics()
		_drop_pools()


func load_timeline(resource:DialogicTimeline) -> void:
	# A newer load_timeline() or cancel_loading() call during an await below takes over; this one stops.
	_load_generation += 1
	var generation := _load_generation
	_building_timeline = false
	timeline_editor.set_progress(1)
	_fold_state = {}
	_indented_events.clear()
	DialogicTimelineRowModel.forget_event_fields()

	clear_timeline_nodes()
	# Undo steps name rows by index, which only hold for the timeline they were made in.
	TimelineUndoRedo.clear_history()
	%TimelineArea.scroll_vertical = 0

	if resource.events.size() == 0:
		return
	_building_timeline = true
	await resource.process()
	if generation != _load_generation:
		return
	if resource.events.size() == 0:
		_building_timeline = false
		return

	var events: Array[DialogicEvent] = []
	events.assign(resource.events)
	_row_model.load_events(events)
	# Folds and predictions run over the model, so only the rows in view get blocks.
	_restore_fold_state()
	predict_row_heights()
	indent_events()
	# indent_events() queues every unbuilt row for prediction, which predict_row_heights() just did.
	_row_model.take_rows_to_predict()
	_update_window()
	%TimelineArea.anchor_row(null)
	update_content_list()
	jump_links.index_other_timelines()
	_update_jump_target_buttons()
	_building_timeline = false
	_queue_settle()
	# A frame for the first blocks to lay out; a caller awaits timeline_loaded after this returns.
	await get_tree().process_frame
	if generation != _load_generation:
		return
	timeline_loaded.emit()
	# Drops saved entries that no longer matched; the save in indent_events() skipped while loading.
	_save_fold_state()


func is_loading_timeline() -> bool:
	return _building_timeline


## Stops a load_timeline() still waiting on its timeline's processing.
func cancel_loading() -> void:
	timeline_editor.set_progress(1)
	if _building_timeline:
		_load_generation += 1
		_building_timeline = false


func clear_timeline_nodes() -> void:
	deselect_all_items()
	%StickyHeaders.clear_rows()
	_row_model.clear()
	_unsettled_rows.clear()
	_unlearned_rows.clear()
	_rebound_rows.clear()
	_settled_widths = -Vector2.ONE
	_pins.clear()
	_focus_row = null
	# Rows held past this frame leave with the model: deferred calls would read their old offsets.
	_list_palette_labels([], [])
	_holds_label = false
	_held_label = null
	_filter_matches.clear()
	_search_matches.clear()
	_search_index = -1
	# First, so the loop below doesn't free the parked blocks a second time.
	_drop_pools()
	for child in %Timeline.get_children():
		# A reload reuses its events, most of which never get a block again.
		var entry := child as DialogicTimelineEntry
		if entry and entry.resource and entry.resource.editor_node == entry:
			entry.resource.editor_node = null
		child.free()
	_gap_spacers.clear()
	if _top_spacer:
		_top_spacer.hide()
		_bottom_spacer.hide()


# Frees the blocks put aside. Blocks color and theme themselves as they are built, so the
# palette, which takes effect through a reload, and the theme mustn't reach reused ones.
func _drop_pools() -> void:
	for pool: _Pool in _block_pools.values() + _end_pools.values():
		for entry in pool.entries:
			entry.free()
	_block_pools.clear()
	_end_pools.clear()
#endregion


#region SETUP
################################################################################

func _ready() -> void:
	# _settle_rows() runs only when queued.
	set_process(false)
	add_child(_jump_sources_popup)
	if get_parent() is SubViewport or owner.get_parent() is SubViewport:
		return

	event_node = load("res://addons/dialogic/Editor/Events/EventBlock/event_block.tscn")
	_branch_end_scene = load("res://addons/dialogic/Editor/Events/BranchEnd.tscn")
	%StickyHeaders.setup(self, %TimelineArea, event_node, settings)
	var palette_margin := int(PALETTE_MARGIN * DialogicUtil.get_editor_scale())
	for side: String in ["top", "bottom"]:
		%PaletteMargin.add_theme_constant_override("margin_" + side, palette_margin)
	# The strip %PaletteScroll reserves for its bar is split across both sides, so buttons center
	# on the palette's width. The label section sits outside that scroll, so it takes the buttons'
	# whole inset on both sides, and section titles align.
	var half_bar := int(%PaletteScroll.get_v_scroll_bar().get_combined_minimum_size().x / 2.0)
	%PaletteMargin.add_theme_constant_override("margin_left", palette_margin + half_bar)
	%PaletteMargin.add_theme_constant_override("margin_right", maxi(palette_margin - half_bar, 0))
	for side: String in ["left", "right"]:
		%LabelMargin.add_theme_constant_override("margin_" + side, palette_margin + half_bar)
	%EventContainer.add_theme_constant_override("separation",
			int((PALETTE_SEPARATION + PALETTE_SECTION_GAP) * DialogicUtil.get_editor_scale()))
	%LabelMargin.add_theme_constant_override("margin_top", int(PALETTE_SECTION_GAP * DialogicUtil.get_editor_scale()))
	%LabelSection.add_theme_constant_override("separation", int(PALETTE_SEPARATION * DialogicUtil.get_editor_scale()))
	%LabelList.item_clicked.connect(_on_label_list_item_clicked)
	_label_popout = DialogicLabelListPopout.new()
	_label_popout.setup(%LabelList, %LabelScroll)
	# Last, so it draws over the timeline beside the palette.
	add_child(_label_popout)
	_color_popup = DialogicEventColorPopup.new_from_scene()
	_color_popup.color_changed.connect(_on_event_color_changed.unbind(1))
	_color_popup.color_settled.connect(_on_event_color_settled.unbind(1))
	add_child(_color_popup)
	%LabelList.minimum_size_changed.connect(_fit_label_section)
	%EventPalette.resized.connect(_fit_label_section)
	%EventPalette.draw.connect(_draw_palette_background)
	%TimelineArea.sticky_headers = %StickyHeaders
	%TimelineArea.set_settings(settings)
	%TimelineBackground.set_settings(settings)
	%TimelineArea.setup(self, _row_model)
	settings.changed.connect(_on_settings_changed)
	# A width change re-wraps every row; _settle_rows() predicts again at the new width.
	%Timeline.resized.connect(_queue_settle)
	_width_timer.one_shot = true
	_width_timer.wait_time = WIDTH_SETTLE_DELAY
	_width_timer.timeout.connect(_on_width_held)
	add_child(_width_timer, false, INTERNAL_MODE_BACK)
	%SettingsPanel.setup(settings)
	_set_settings_panel_open(DialogicUtil.get_editor_setting(SETTINGS_PANEL_OPEN_SETTING, false), false)
	get_viewport().gui_focus_changed.connect(_on_gui_focus_changed)
	_top_spacer = _new_spacer()
	%Timeline.add_child(_top_spacer, false, INTERNAL_MODE_FRONT)
	_bottom_spacer = _new_spacer()
	%Timeline.add_child(_bottom_spacer, false, INTERNAL_MODE_BACK)
	_row_model.layout_changed.connect(_queue_window)
	%TimelineArea.get_v_scroll_bar().value_changed.connect(_queue_window.unbind(1))
	%TimelineArea.resized.connect(_queue_window)
	%TimelineArea.get_v_scroll_bar().value_changed.connect(_queue_current_label.unbind(1))
	%TimelineArea.resized.connect(_queue_current_label)
	_row_model.layout_changed.connect(_queue_current_label)
	%StickyHeaders.stack_changed.connect(_queue_current_label)

	await find_parent('EditorView').ready
	timeline_editor.editors_manager.sidebar.content_item_activated.connect(_on_content_item_clicked)

	load_event_buttons()

	TimelineUndoRedo.version_changed.connect(_on_undoredo_changed)


func _on_undoredo_changed() -> void:
	update_content_list()


func load_event_buttons() -> void:
	palette_collapsed = DialogicUtil.get_editor_setting(PALETTE_COLLAPSED_SETTING, true)

	# Clear previous event buttons
	for child in %EventContainer.get_children():
		if child is FlowContainer:
			for button in child.get_children():
				button.queue_free()

	for child in %EventContainer.get_children():
		child.get_parent().remove_child(child)
		child.queue_free()
	_event_buttons.clear()

	# Event buttons
	var button_scene := load("uid://depcrpeh3f4rv")

	var scripts := DialogicResourceUtil.get_event_cache()
	var hidden_buttons: Array = DialogicUtil.get_editor_setting("hidden_event_buttons", DialogicUtil.SETTING_HIDDEN_BUTTONS_DEFAULT)
	var sections := {}

	for event_script in scripts:
		var event_resource: DialogicEvent

		if typeof(event_script) == TYPE_STRING:
			event_resource = load(event_script).new()
		else:
			event_resource = event_script

		if event_resource.disable_editor_button == true:
			continue

		if event_resource.event_name in hidden_buttons:
			continue

		var button := _make_event_button(button_scene, event_resource, event_resource.event_name, event_resource.event_description)
		button.button_up.connect(_add_event_button_pressed.bind(event_resource))

		if not event_resource.event_category in sections:
			var section := VBoxContainer.new()
			section.name = event_resource.event_category

			var section_header := HBoxContainer.new()
			section_header.add_child(Label.new())
			section_header.get_child(0).text = event_resource.event_category
			section_header.get_child(0).size_flags_horizontal = SIZE_SHRINK_BEGIN
			section_header.get_child(0).theme_type_variation = "DialogicSection"
			section_header.add_child(HSeparator.new())
			section_header.get_child(1).size_flags_horizontal = SIZE_EXPAND_FILL
			section.add_child(section_header)

			var button_container := FlowContainer.new()
			button_container.alignment = FlowContainer.ALIGNMENT_CENTER
			var separation := int(PALETTE_SEPARATION * DialogicUtil.get_editor_scale())
			button_container.add_theme_constant_override("h_separation", separation)
			button_container.add_theme_constant_override("v_separation", separation)
			section.add_child(button_container)
			section.add_theme_constant_override("separation", separation)

			sections[event_resource.event_category] = button_container
			%EventContainer.add_child(section, true)

		sections[event_resource.event_category].add_child(button)

		# Sort event button
		while event_resource.event_sorting_index < sections[event_resource.event_category].get_child(max(0, button.get_index()-1)).resource.event_sorting_index:
			sections[event_resource.event_category].move_child(button, button.get_index()-1)

	# Sort event sections
	var sections_order: Array = DialogicUtil.get_editor_setting("event_section_order",
			DialogicUtil.SETTING_BUTTON_SECTION_ORDER)

	var i := 0
	for section_name in sections_order:
		if %EventContainer.has_node(section_name):
			%EventContainer.move_child(%EventContainer.get_node(section_name), i)
			i += 1

	_apply_palette_collapsed()
#endregion


func _make_event_button(button_scene: PackedScene, event_resource: DialogicEvent, visible_name: String, description: String) -> DialogicAddEventButton:
	var button: DialogicAddEventButton = button_scene.instantiate()
	button.resource = event_resource
	button.settings = settings
	button.visible_name = visible_name
	button.tooltip_text = visible_name + "\n" + description
	button.event_icon = DialogicUtil.get_event_icon(event_resource)
	button.set_color(event_resource.event_color)
	button.dialogic_color_name = event_resource.dialogic_color_name
	button.event_sorting_index = event_resource.event_sorting_index
	button.color_menu_requested.connect(_open_event_color_popup.bind(button))
	_event_buttons.append(button)
	return button


func _open_event_color_popup(button: DialogicAddEventButton) -> void:
	_color_popup.open(button.resource, Rect2(button.get_screen_position(), button.size))


# What reads the color as it draws follows each pick: the palette, the branch lines, the minimap.
func _on_event_color_changed() -> void:
	for button in _event_buttons:
		button.refresh_color()
	%TimelineArea.update_selection()


# Blocks and sticky rows color themselves as they build, so the built ones are rebuilt once the
# pick is done.
func _on_event_color_settled() -> void:
	%StickyHeaders.clear_rows()
	for row in _row_model.rows:
		if row.entry:
			_free_entry(row)
	_drop_pools()
	_update_window()
	%StickyHeaders.refresh()


#region CONTENT LIST
################################################################################

## Which jumps reach which targets; see DialogicJumpLinks.
var jump_links := DialogicJumpLinks.new()
var _jump_sources_popup := DialogicJumpSourcesPopup.new()


## The rows' events in order, end branches included, as a timeline's events list them.
func _get_row_events() -> Array:
	var events: Array = []
	for row in _row_model.rows:
		events.append(row.event)
	return events


## Called by a block when the jump target name in property (display_info "jump_target") is committed:
## a name another target uses takes a number, and the rename, jumps included, becomes one undoable
## step whose undo renames everything back.
func commit_jump_target_name(row: DialogicTimelineRowModel.Row, property: String, old_name: String) -> void:
	var new_name: String = str(row.event.get(property))
	var events := _get_row_events()
	var taken := {}
	for other in _row_model.rows:
		if other != row:
			taken[other.event._get_jump_target_name(events, other.index)] = true
	var unique := DialogicJumpTargetRename.get_unique_name(new_name, taken)
	if unique == old_name:
		if unique != new_name:
			_set_row_property(row.index, property, unique)
		return
	TimelineUndoRedo.create_action("[D] Rename jump target")
	TimelineUndoRedo.add_do_method(_rename_jump_target.bind(row.index, property, old_name, unique))
	TimelineUndoRedo.add_undo_method(_rename_jump_target.bind(row.index, property, unique, old_name))
	TimelineUndoRedo.commit_action()


# Names the row's target to_name and points the jumps at from_name there: this timeline's through
# their rows, other timelines' on disk. A name cleared or newly given moves no jumps.
func _rename_jump_target(index: int, property: String, from_name: String, to_name: String) -> void:
	var row := _row_model.rows[index]
	if str(row.event.get(property)) != to_name:
		_set_row_property(index, property, to_name)
	if not from_name.is_empty() and not to_name.is_empty():
		var identifier := _get_timeline_identifier()
		for jump_row in _row_model.rows:
			var jump := jump_row.event as DialogicJumpEvent
			if jump and jump.label_name == from_name and jump.timeline_identifier in ["", identifier]:
				_set_row_property(jump_row.index, "label_name", to_name)
		var changed := DialogicJumpTargetRename.rewrite_other_timelines(identifier, from_name, to_name,
				timeline_editor.current_resource.resource_path)
		if changed > 0:
			print("[Dialogic] '%s' -> '%s': updated the jumps in %d other timeline(s)." % [from_name, to_name, changed])
	row.event._on_jump_target_renamed(from_name, to_name)
	update_content_list()


# The open timeline's identifier, as other timelines' jumps name it.
func _get_timeline_identifier() -> String:
	var resource: DialogicTimeline = timeline_editor.current_resource
	return resource.get_identifier() if resource else ""


# The sidebar's content list names its jump target; the first target of that name is jumped to.
func _on_content_item_clicked(label:String) -> void:
	if label == TOP_ITEM:
		_jump_to_top()
		return
	var row := jump_links.get_target_row(label)
	if row:
		jump_to_label_row(row)


## Selects the label row and jumps to it (see DialogicTimelineArea.JUMP_FRACTION), out of any
## collapsed branch or folded group around it. The palette highlights it until the view moves.
func jump_to_label_row(row: DialogicTimelineRowModel.Row) -> void:
	# A caller's row may have left the model since it was handed out.
	if _row_model.get_row(row.event) != row:
		return
	_reveal_row(row)
	_row_model.deselect_all()
	select_row(row)
	%TimelineArea.jump_to_row(row)
	_hold_current_label(row)


func _jump_to_top() -> void:
	_row_model.deselect_all()
	if _row_model.rows:
		select_row(_row_model.rows[0])
	%TimelineArea.scroll_vertical = 0
	_hold_current_label(null)


# The jump target rows %LabelList lists, in order: item i + 1 is _palette_label_rows[i], after TOP_ITEM.
var _palette_label_rows: Array[DialogicTimelineRowModel.Row] = []
var _label_popout: DialogicLabelListPopout
# The %LabelList item _update_current_label() last highlighted, or -1.
var _current_label_item := -1
var _current_label_queued := false
# The label a jump landed on (null for TOP_ITEM), highlighted while it sits where the jump left it
# in the view, _held_label_view_y below the view's top; see _hold_current_label().
var _holds_label := false
var _held_label: DialogicTimelineRowModel.Row
var _held_label_view_y := 0.0


func update_content_list() -> void:
	if not is_inside_tree():
		return

	var channels: PackedStringArray = []
	var labels: PackedStringArray = []
	var label_rows: Array[DialogicTimelineRowModel.Row] = []

	var events := _get_row_events()
	for row in _row_model.rows:
		# Jumps pick from the cache: every target, a label or a named choice group.
		var target := row.event._get_jump_target_name(events, row.index)
		if not target.is_empty():
			labels.append(target)
			label_rows.append(row)
		if row.event is DialogicAudioEvent and not row.event.channel_name in channels:
			channels.append(row.event.channel_name)

	timeline_editor.update_label_cache(labels)
	timeline_editor.update_audio_channel_cache(channels)
	_list_palette_labels(label_rows, labels)
	_index_jumps(events)
	# A jump's issue hangs on the targets just listed.
	_row_model.forget_issues()
	%TimelineArea.minimap.set_label_rows(label_rows)


# Indexes the jumps among the rows and shows the built blocks' target buttons to match.
func _index_jumps(events: Array) -> void:
	jump_links.identifier = _get_timeline_identifier()
	jump_links.path = timeline_editor.current_resource.resource_path if timeline_editor.current_resource else ""
	jump_links.index_rows(_row_model.rows, events)
	_update_jump_target_buttons()
	_update_minimap_highlight()


# The minimap shows the selected row's jump links (a jump to its target, a target to the jumps aiming
# at it) and the span of what a selected branch or group contains.
func _update_minimap_highlight() -> void:
	var minimap: DialogicTimelineMinimap = %TimelineArea.minimap
	if minimap == null:
		return
	var selected := _row_model.get_selected()
	var target: DialogicTimelineRowModel.Row = null
	var sources: Array[DialogicTimelineRowModel.Row] = []
	var span_top: DialogicTimelineRowModel.Row = null
	var span_bottom: DialogicTimelineRowModel.Row = null
	if selected.size() == 1:
		var row := selected[0]
		var jump := row.event as DialogicJumpEvent
		if jump and jump_links.aims_here(jump):
			target = jump_links.get_target_row(jump.label_name)
			if target:
				sources.append(row)
		elif jump_links.has_sources(jump_links.get_target_name(row)):
			target = row
			sources.assign(jump_links.get_local_jumps(jump_links.get_target_name(row)))
		if row.end:
			span_top = row
			span_bottom = row.end
	minimap.set_highlight(target, sources, span_top, span_bottom)


func _update_jump_target_buttons() -> void:
	for row in _row_model.rows:
		var block := row.entry as DialogicEventBlock
		if block:
			block.update_jump_target_button()


## Goes to the target the jump in row aims at, opening its timeline if it is another, and remembers
## the jump so the target's button returns to it.
func go_to_jump_target(row: DialogicTimelineRowModel.Row) -> void:
	var jump := row.event as DialogicJumpEvent
	if jump == null:
		return
	if jump.label_name.begins_with("{"):
		push_warning("[Dialogic] This jump's target is a variable, which the editor can't follow.")
		return
	var target_identifier := jump_links.resolve_identifier(jump)
	var target_path: String = jump_links.path
	if target_identifier != jump_links.identifier:
		target_path = DialogicResourceUtil.get_timeline_directory().get(target_identifier, "")
		if target_path.is_empty():
			push_warning("[Dialogic] This jump's timeline '%s' doesn't exist." % target_identifier)
			return
	if not jump.label_name.is_empty():
		var source := jump_links.make_local_source(jump.label_name,
				jump_links.get_ordinal(row, _row_model.rows, target_identifier), describe_jump_row(row))
		source.target_identifier = target_identifier
		jump_links.remember_arrival(target_path, jump.label_name, source)
	if target_path != jump_links.path and not await _open_timeline(target_path):
		return
	var target: DialogicTimelineRowModel.Row = null
	if jump.label_name.is_empty():
		target = _row_model.rows[0] if not _row_model.rows.is_empty() else null
	else:
		target = jump_links.get_target_row(jump.label_name)
	if target == null:
		push_warning("[Dialogic] No label or choice group named '%s' to jump to." % jump.label_name)
		return
	_go_to_row(target)


## Goes back to the jump the writer last arrived at row's target from, else the first aiming there.
func return_to_jump_source(row: DialogicTimelineRowModel.Row) -> void:
	var name := jump_links.get_target_name(row)
	var source := jump_links.get_arrival(name)
	if source == null:
		var sources := jump_links.get_sources(name, describe_jump_row)
		if sources.is_empty():
			return
		source = sources[0]
	go_to_jump_source(source)


## Lists the jumps aiming at row's target under anchor.
func show_jump_sources(row: DialogicTimelineRowModel.Row, anchor: Control) -> void:
	var name := jump_links.get_target_name(row)
	var sources := jump_links.get_sources(name, describe_jump_row)
	if sources.is_empty():
		return
	_jump_sources_popup.show_sources(anchor, sources, jump_links.get_arrival(name), go_to_jump_source)


## Goes to the jump source names, opening its timeline if it is another.
func go_to_jump_source(source: DialogicJumpLinks.Source) -> void:
	if source.path != jump_links.path and not await _open_timeline(source.path):
		return
	var jump_row := jump_links.find_source_row(_row_model.rows, source)
	if jump_row == null:
		push_warning("[Dialogic] That jump to '%s' is no longer there." % source.target_name)
		return
	_go_to_row(jump_row)


## How the list of jumps names a jump row: its row number and the choice or target it sits under.
func describe_jump_row(row: DialogicTimelineRowModel.Row) -> String:
	var opener := row.parent
	while opener and not opener.event is DialogicChoiceEvent:
		opener = opener.parent
	if opener:
		return "Row %d · in “%s”" % [row.index + 1, (opener.event as DialogicChoiceEvent).text]
	for index in range(row.index - 1, -1, -1):
		var name := jump_links.get_target_name(_row_model.rows[index])
		if not name.is_empty():
			return "Row %d · after %s" % [row.index + 1, name]
	return "Row %d" % (row.index + 1)


# Opens the timeline at path and waits for its rows. False when it didn't open.
func _open_timeline(path: String) -> bool:
	var resource := load(path) as DialogicTimeline
	if resource == null:
		push_error("[Dialogic] Can't open timeline '%s'." % path)
		return false
	timeline_editor.editors_manager.edit_resource(resource)
	if jump_links.path != path:
		await timeline_loaded
	return jump_links.path == path


# Selects row and shows it, out of any collapsed branch or folded group around it.
func _go_to_row(row: DialogicTimelineRowModel.Row) -> void:
	_reveal_row(row)
	_row_model.deselect_all()
	select_row(row)
	%TimelineArea.jump_to_row(row)


## Lists the named jump target rows (labels and named choice groups) in the palette's label section,
## after TOP_ITEM, as the sidebar's content list does; names[i] is label_rows[i]'s. The section
## hides while there are none.
func _list_palette_labels(label_rows: Array[DialogicTimelineRowModel.Row], names: PackedStringArray) -> void:
	%LabelList.clear()
	# No tooltips: _label_popout shows the names the collapsed palette elides.
	%LabelList.set_item_tooltip_enabled(%LabelList.add_item(TOP_ITEM), false)
	_palette_label_rows.assign(label_rows)
	for label in names:
		%LabelList.set_item_tooltip_enabled(%LabelList.add_item(label), false)
	%LabelMargin.visible = %LabelList.item_count > 1
	%LabelList.force_update_list_size()
	_current_label_item = -1
	_queue_current_label()


func _on_label_list_item_clicked(index: int, _at_position: Vector2, mouse_button_index: int) -> void:
	if mouse_button_index == MOUSE_BUTTON_LEFT:
		if index == 0:
			_jump_to_top()
		else:
			jump_to_label_row(_palette_label_rows[index - 1])
		# The click selected its item; the highlight goes back to the label landed in.
		_current_label_item = -1
		_update_current_label()


# A jump clamped at either end of the scroll leaves its label off the line _update_current_label()
# measures at, where the label before it, or the first label, would read as current. The jump's
# label stays current instead until the view moves off it; null holds TOP_ITEM.
func _hold_current_label(row: DialogicTimelineRowModel.Row) -> void:
	_holds_label = true
	_held_label = row
	_held_label_view_y = _get_view_y(row)
	_queue_current_label()


# row's top below the view's top, or the content's top for null.
func _get_view_y(row: DialogicTimelineRowModel.Row) -> float:
	return (_row_model.get_offset(row) if row else 0.0) - %TimelineArea.scroll_vertical


# Deferred: an edit moves rows before update_content_list() lists them again, and the list's
# scroll takes its new height on the next sort.
func _queue_current_label() -> void:
	if not _current_label_queued:
		_current_label_queued = true
		_update_current_label.call_deferred()


## Highlights the label of the section being read and centers it in %LabelScroll: the last label
## row at or above the line a jump puts its row on (see DialogicTimelineArea.JUMP_FRACTION), so a
## jump lands in the label it names, or TOP_ITEM above the first; a jump's label while it holds
## (see _hold_current_label()). Bisects the rows' offsets, so a scroll frame stays cheap, and
## touches the list only when the label changes.
func _update_current_label() -> void:
	_current_label_queued = false
	if not %LabelMargin.visible:
		return
	var low := _get_held_label_item()
	if low < 0:
		low = _get_label_item_at_line()
	if low == _current_label_item:
		return
	_current_label_item = low
	%LabelList.select(low)
	var item_center: float = %LabelList.get_item_rect(low).get_center().y
	%LabelScroll.scroll_vertical = roundi(item_center - %LabelScroll.size.y / 2.0)


# The held label's item, or -1 once the view moved off it (rows kept in place by
# DialogicTimelineArea.anchor_row() stay within a pixel) or its row is no longer listed.
func _get_held_label_item() -> int:
	if not _holds_label:
		return -1
	var item := _palette_label_rows.find(_held_label) + 1 if _held_label else 0
	# An unlisted row finds item 0, which only TOP_ITEM's null holds.
	if (item > 0 or _held_label == null) and absf(_get_view_y(_held_label) - _held_label_view_y) < 1.0:
		return item
	_holds_label = false
	return -1


# The item of the last label row at or above the line a jump puts its row on; TOP_ITEM is item 0.
func _get_label_item_at_line() -> int:
	var area: DialogicTimelineArea = %TimelineArea
	var stack: float = %StickyHeaders.get_stack_height()
	# In row offsets; a jump rounds its row's top to the pixel.
	var line := area.scroll_vertical - area.get_content_top() + stack \
			+ DialogicTimelineArea.JUMP_FRACTION * (area.size.y - stack) + 1.0
	var low := 0
	var high := _palette_label_rows.size()
	while low < high:
		@warning_ignore("integer_division")
		var middle := (low + high) / 2
		if _row_model.get_offset(_palette_label_rows[middle]) <= line:
			low = middle + 1
		else:
			high = middle
	return low


## Sizes the label list to its items, keeping the whole section within PALETTE_LABELS_MAX_SHARE of
## the palette's height but at least one item tall; %PaletteScroll takes the rest.
func _fit_label_section() -> void:
	var list_height: float = %LabelList.get_combined_minimum_size().y
	var chrome: float = %LabelMargin.get_theme_constant("margin_top")
	if %LabelHeader.visible:
		chrome += %LabelHeader.get_combined_minimum_size().y + %LabelSection.get_theme_constant("separation")
	var one_item := list_height / maxi(%LabelList.item_count, 1)
	var cap := maxf(%EventPalette.size.y * PALETTE_LABELS_MAX_SHARE - chrome, one_item)
	%LabelScroll.custom_minimum_size.y = minf(list_height, cap)


#endregion


#region DRAG & DROP + DRAGGING EVENTS
#################################################################################

# SIGNAL handles input on the events mainly for selection and moving events
func _on_event_block_gui_input(event: InputEvent, item: Node) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.is_pressed():
			var selected_count := _row_model.get_selected().size()
			if selected_count > 1 and _is_item_selected(item) and !Input.is_key_pressed(KEY_CTRL):
				pass
			elif not _is_item_selected(item) and not selected_count > 1:
				select_item(item)
			elif selected_count > 1 or Input.is_key_pressed(KEY_CTRL):
				select_item(item)

		if event.is_pressed():
			drag_allowed = true
			drag_press_position = get_global_mouse_position()

		if event.is_released() and not %TimelineArea.dragging and not Input.is_key_pressed(KEY_SHIFT):
			if _is_item_selected(item) and _row_model.get_selected().size() > 1 and not Input.is_key_pressed(KEY_CTRL):
				deselect_all_items()
				select_item(item)

	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if _row_model.get_selected():
			var past_threshold := DialogicTimelineArea.is_past_drag_threshold(drag_press_position, get_global_mouse_position())
			if not %TimelineArea.dragging and not get_viewport().gui_is_dragging() and drag_allowed and past_threshold:
				%TimelineArea.start_dragging(%TimelineArea.DragTypes.EXISTING_EVENTS, _row_model.get_selected())


## A drag from a sticky row moves its timeline row, as a drag from its block would: a header or a
## question's bar carries its branch.
func drag_row(row: DialogicTimelineRowModel.Row) -> void:
	_row_model.select([row])
	visual_update_selection()
	%TimelineArea.start_dragging(%TimelineArea.DragTypes.EXISTING_EVENTS, _row_model.get_selected())


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if %TimelineArea.dragging:
		return %TimelineArea.drag_type == %TimelineArea.DragTypes.GENERATED_EVENT
	if typeof(data) == TYPE_DICTIONARY and 'files' in data.keys() and len(data.files) == 1:
		match data.files[0].get_extension().to_lower():
			"dch":
				var chr := load(data.files[0])
				var resource : DialogicEvent
				if (chr as DialogicCharacter).portraits.is_empty() or not _is_character_event_cached():
					resource = DialogicTextEvent.new()
				else:
					resource = DialogicCharacterEvent.new()
				resource._load_custom_defaults()
				resource.character = chr
				%TimelineArea.start_dragging(%TimelineArea.DragTypes.GENERATED_EVENT, resource)
				return true
			"dtl":
				var resource := DialogicJumpEvent.new()
				resource._load_custom_defaults()
				resource.timeline = load(data.files[0])
				%TimelineArea.start_dragging(%TimelineArea.DragTypes.GENERATED_EVENT, resource)
				return true
			"mp3", "wav", "ogg":
				var resource := DialogicAudioEvent.new()
				resource._load_custom_defaults()
				resource.file_path = data.files[0]
				%TimelineArea.start_dragging(%TimelineArea.DragTypes.GENERATED_EVENT, resource)
				return true
			"png", "jpg", "jpeg":
				var resource := DialogicBackgroundEvent.new()
				resource._load_custom_defaults()
				resource.argument = data.files[0]
				%TimelineArea.start_dragging(%TimelineArea.DragTypes.GENERATED_EVENT, resource)
				return true
			"tscn":
				var resource := DialogicBackgroundEvent.new()
				resource._load_custom_defaults()
				resource.scene = data.files[0]
				%TimelineArea.start_dragging(%TimelineArea.DragTypes.GENERATED_EVENT, resource)
				return true
	return false


## Activated by TimelineArea drag_completed
func _on_timeline_area_drag_completed(type:int, index:int, data:Variant, hit: DialogicTimelineArea.DropHit) -> void:
	if type == %TimelineArea.DragTypes.NEW_EVENT:
		var resource: DialogicEvent = data.duplicate()
		resource._load_custom_defaults()
		add_event_undoable(resource, index)

	elif type == %TimelineArea.DragTypes.GENERATED_EVENT:
		if not _bind_dropped_voice(data, ensure_entry(hit.row) as DialogicEventBlock if hit else null):
			add_event_undoable(data, index)
		get_viewport().gui_cancel_drag()

	elif type == %TimelineArea.DragTypes.EXISTING_EVENTS:
		var moved: Array[DialogicTimelineRowModel.Row] = []
		moved.assign(data)
		if not (moved.size() == 1 and moved[0].index + 1 == index):
			move_rows_to_index(moved, index)

	await get_tree().process_frame
	something_changed()
	scroll_to_piece(index)
	indent_events()
# An audio file dropped on a text block becomes its voice, when a provider binds voices; true
# when the drop was taken that way, even if binding failed (the provider says why).
func _bind_dropped_voice(event: DialogicEvent, target: DialogicEventBlock) -> bool:
	if not event is DialogicAudioEvent or not target or not target.resource is DialogicTextEvent:
		return false
	if DialogicChipRegistry.get_voice_provider() == null:
		return false
	bind_voice(target, (event as DialogicAudioEvent).file_path)
	return true

#endregion


#region CREATING THE TIMELINE
################################################################################
# Adding an event to the timeline
func add_event_node(event_resource:DialogicEvent, at_index:int = -1, auto_select: bool = false, indent: bool = false) -> Control:
	return _insert_event(event_resource, false, at_index, auto_select, indent)


# combination of the above that establishes the correct connection between the event and it's end branch
func add_event_with_end_branch(resource, at_index:int=-1, auto_select:bool = false, indent:bool = false) -> void:
	_insert_event(resource, true, at_index, auto_select, indent)


# Inserts a row for event_resource (and with_end, a new end row after it) at at_index, or after the
# first selected entry for -1, then builds its entries. Returns the event's entry.
func _insert_event(event_resource: DialogicEvent, with_end: bool, at_index: int, auto_select: bool, indent: bool) -> DialogicTimelineEntry:
	if at_index == -1:
		var selection := _row_model.get_selected()
		at_index = selection[0].index + 1 if selection else _row_model.rows.size()
	var added := _row_model.insert_events(at_index, [event_resource], with_end)
	DialogicEventBlock.flash_rows(added)
	var row := added[0]
	_sync_entries()
	if auto_select:
		# The writer sees and edits it next, wherever it went.
		ensure_entry(row)
		select_row(row, false)
	if indent:
		indent_events()
	return row.entry


# Frees the entries whose rows left the model, then builds and places the rows around the view
# (see _update_window()). Entries detached by a move (see move_events_by_indexes()) go back in.
func _sync_entries() -> void:
	for child in %Timeline.get_children():
		var entry := child as DialogicTimelineEntry
		# Without a row it is a parked pool block (see POOL_SIZE).
		if entry and entry.row and _row_model.get_row(entry.resource) != entry.row:
			if entry.row.entry == entry:
				_row_model.set_entry(entry.row, null)
			_free_entry_node(entry)
	_update_window()


# Builds row's entry, an event block or an end marker bound to the row, laid out as its row is,
# or gives it one of its kind put aside by _free_entry(). _place_entries() moves it to its place
# among the built rows.
func _build_entry(row: DialogicTimelineRowModel.Row) -> DialogicTimelineEntry:
	var started := Time.get_ticks_usec()
	var event_resource := row.event
	if not row.is_end() and event_resource['event_node_ready'] == false:
		if event_resource['event_node_as_text'] != "":
			event_resource._load_from_string(event_resource['event_node_as_text'])
	var info: Array = []
	var entry := _take_pooled(row, info)
	var reused := entry != null
	if not reused:
		entry = _new_entry(row)
	if entry is DialogicEventBlock:
		event_resource.editor_node = entry
		event_resource._enter_visual_editor(timeline_editor)
	entry.resource = event_resource
	entry.row = row
	_row_model.set_entry(row, entry)
	if entry.get_parent() == null:
		%Timeline.add_child(entry)
	else:
		entry.show()
	var block := entry as DialogicEventBlock
	if block:
		if reused:
			block.rebind(info)
			_rebound_rows[row] = true
		else:
			block.build_editor()
		if block.properties_open:
			block.set_properties_open(true)
		block.update_jump_target_button()
		_highlight_search(block)
	elif reused:
		(entry as DialogicBranchEndBlock).parent_node_changed()
	elif row.opener:
		# Added once the marker is in the tree, so the control's first refresh() sees its neighbours.
		(entry as DialogicBranchEndBlock).add_end_control(row.opener.event._get_end_branch_control())
	_row_model.mark_applied(row)
	_apply_row_layout(row)
	# rebind() drew the row's selection already.
	if not (block and reused):
		_draw_selection(row)
	# A reused block may keep its size, so no resize reports it; its row is measured anyway.
	_queue_settle(entry)
	var pool := _get_pool(row)
	if pool and reused:
		pool.rebind_usec = Time.get_ticks_usec() - started
	elif pool:
		pool.build_usec = Time.get_ticks_usec() - started
	return entry


# What building row's block is expected to cost, in microseconds: its kind's last rebind if one is
# parked, else its last fresh build; 0 for a kind not built yet.
func _get_build_cost(row: DialogicTimelineRowModel.Row) -> int:
	var pool := _get_pool(row)
	if pool == null:
		return 0
	return pool.rebind_usec if pool.entries and not row.event.created_by_button else pool.build_usec


# A new entry for row's kind, wired to this editor for as long as it lives, whichever row it shows.
func _new_entry(row: DialogicTimelineRowModel.Row) -> DialogicTimelineEntry:
	var entry: DialogicTimelineEntry
	if row.is_end():
		var end: DialogicBranchEndBlock = _branch_end_scene.instantiate()
		end.visual_editor = self
		entry = end
	else:
		var block: DialogicEventBlock = event_node.instantiate()
		block.settings = settings
		block.timeline_area = %TimelineArea
		block.visual_editor = self
		block.chip_context_source = get_chip_context
		block.chip_applied.connect(_on_chip_applied.bind(block))
		block.content_changed.connect(_refresh_fresh_prefill.bind(block))
		block.chip_context_changed.connect(_queue_chip_refit.bind(block))
		block.content_changed.connect(something_changed)
		block.content_changed.connect(func() -> void:
			if block.row:
				_refresh_search_row(block.row))
		if row.event.event_name == "Label" or row.event.event_name == "Audio":
			block.content_changed.connect(update_content_list)
		block.content_changed.connect(_queue_settle.bind(block))
		entry = block
	entry.resized.connect(_on_entry_resized.bind(entry))
	# Content edits, re-layouts and reveals change the span or what the row teaches.
	entry.sort_children.connect(_queue_settle.bind(entry))
	entry.visibility_changed.connect(_queue_settle.bind(entry))
	entry.gui_input.connect(_on_event_block_gui_input.bind(entry))
	return entry


# The pool of row's kind (see _Pool); null for an end marker without an opener.
func _get_pool(row: DialogicTimelineRowModel.Row) -> _Pool:
	var pools := _end_pools if row.is_end() else _block_pools
	var event := row.event
	if row.is_end():
		event = row.opener.event if row.opener else null
	if event == null:
		return null
	var script: Script = event.get_script()
	if not pools.has(script):
		pools[script] = _Pool.new()
	return pools[script]


# An entry put aside for row's kind, or null. For an event block, info receives the event's
# editor info for DialogicEventBlock.rebind(). A new event's block is built fresh, for autofocus.
func _take_pooled(row: DialogicTimelineRowModel.Row, info: Array) -> DialogicTimelineEntry:
	var pool := _get_pool(row)
	if pool == null or pool.entries.is_empty() or row.event.created_by_button:
		return null
	if row.is_end():
		return pool.entries.pop_back()
	info.assign(row.event.get_event_editor_info())
	if (pool.entries.back() as DialogicEventBlock).matches_editor_info(info):
		return pool.entries.pop_back()
	# The info changed shape (a setting did); none of these blocks fit any more.
	for entry in pool.entries:
		entry.free()
	pool.entries.clear()
	return null


# Drops row's entry: its row keeps everything the block showed (see DialogicTimelineRowModel.Row).
# The entry is put aside for another row of its kind while its pool has room.
func _free_entry(row: DialogicTimelineRowModel.Row) -> void:
	var entry := row.entry
	_row_model.set_entry(row, null)
	var pool := _get_pool(row)
	if pool and pool.entries.size() < POOL_SIZE:
		_release_entry(entry, true)
		entry.row = null
		pool.entries.append(entry)
	else:
		_free_entry_node(entry)
	# Built, the row was measured, not predicted; its prediction may predate edits in the block.
	_queue_settle()


func _free_entry_node(entry: DialogicTimelineEntry) -> void:
	_release_entry(entry)
	entry.queue_free()


# Takes entry off its event, and out of the tree, or with park hidden in %Timeline (see POOL_SIZE).
# An edit to its event before it is freed or reused mustn't reach it.
func _release_entry(entry: DialogicTimelineEntry, park := false) -> void:
	if entry.resource and entry.resource.editor_node == entry:
		entry.resource.editor_node = null
	%TimelineArea.forget_hovered(entry)
	if entry is DialogicEventBlock:
		(entry as DialogicEventBlock).release()
	if park:
		entry.hide()
		# Last, so _place_entries() doesn't shift every built entry past it.
		if entry.get_parent() == null:
			%Timeline.add_child(entry)
		else:
			%Timeline.move_child(entry, -1)
	elif entry.get_parent():
		entry.get_parent().remove_child(entry)


## row's block, built now if it isn't, for code that needs a node for any row: to focus a field,
## open chips, select text. It is kept for ENSURED_FRAMES frames even out of view; a focused field
## keeps it longer (see _get_kept_rows()). Everything that only draws or hit-tests reads the row
## model and skips rows without one.
func ensure_entry(row: DialogicTimelineRowModel.Row) -> DialogicTimelineEntry:
	_pins[row] = Engine.get_process_frames()
	if row.entry == null:
		_update_window()
	return row.entry


func _queue_window() -> void:
	if not _window_queued and _window_running_frame != Engine.get_process_frames():
		_window_queued = true
		_update_window.call_deferred(true)


# Builds the shown rows in the view and the rows ensure_entry() holds, then those within OVERSCAN
# views of it, nearest first, while the frame's BUILD_BUDGET_USEC lasts, the rest in later frames;
# frees the blocks of rows past KEEP_OVERSCAN views unless _get_kept_rows() keeps them, and places
# what is built. Runs after every scroll, resize and layout change, once the scroll anchor has
# followed what the change moved. Called directly (a load, an insert, ensure_entry()), without
# with_overscan, it builds only the view's and held rows and leaves the overscan to a queued pass.
func _update_window(with_overscan := false) -> void:
	_window_queued = false
	if not is_inside_tree() or _top_spacer == null:
		overscan_pending = false
		return
	_window_running_frame = Engine.get_process_frames()
	var area: DialogicTimelineArea = %TimelineArea
	_row_model.separation = %Timeline.get_theme_constant("separation")
	area.update_extent()
	var rows := _row_model.rows
	var frame := Engine.get_process_frames()
	if frame != _budget_frame:
		_budget_frame = frame
		_budget_end_usec = Time.get_ticks_usec() + BUILD_BUDGET_USEC
	# Each wanted row, true for one built now, false for an overscan row built within the budget.
	var wanted: Dictionary[DialogicTimelineRowModel.Row, bool] = {}
	for row: DialogicTimelineRowModel.Row in _pins.keys():
		if frame - _pins[row] > ENSURED_FRAMES or _row_model.get_row(row.event) != row:
			_pins.erase(row)
		else:
			wanted[row] = true
	var view := area.size.y
	var top := float(area.scroll_vertical)
	if builds_every_row:
		for row in rows:
			wanted[row] = true
	elif rows:
		var in_view := Vector2i(_row_model.get_row_at_y(top).index, _row_model.get_row_at_y(top + view).index)
		for index in range(_row_model.get_row_at_y(top - view * OVERSCAN).index,
				_row_model.get_row_at_y(top + view * (1.0 + OVERSCAN)).index + 1):
			if rows[index].is_shown():
				wanted[rows[index]] = wanted.get(rows[index], false) or (index >= in_view.x and index <= in_view.y)
	var kept := _get_kept_rows()
	# Frees first, so the rows built next can take the blocks it puts aside. Picked before any is
	# freed: a free changes the offsets, and reading them again would re-sum them per free.
	var leaving: Array[DialogicTimelineRowModel.Row] = []
	for row in rows:
		if row.entry and not (wanted.has(row) or kept.has(row) or builds_every_row):
			var y := _row_model.get_offset(row)
			if y > top + view * (1.0 + KEEP_OVERSCAN) or y + row.get_height() < top - view * KEEP_OVERSCAN:
				leaving.append(row)
	for row in leaving:
		_free_entry(row)
	# Predicted now, not at the settle: a row built before its type was learned still holds that
	# old guess, and the minimap would draw it for a frame.
	if leaving:
		predict_row_heights(leaving)
	var overscan: Array[DialogicTimelineRowModel.Row] = []
	for row in wanted:
		if row.entry != null:
			continue
		if wanted[row]:
			_build_entry(row)
		else:
			overscan.append(row)
	overscan.sort_custom(func(a: DialogicTimelineRowModel.Row, b: DialogicTimelineRowModel.Row) -> bool:
		return _get_view_distance(a, top, view) < _get_view_distance(b, top, view))
	var waiting := overscan.size()
	for row in overscan:
		var cost := _get_build_cost(row) if waiting < overscan.size() else 0
		if not with_overscan or Time.get_ticks_usec() + cost >= _budget_end_usec:
			break
		_build_entry(row)
		waiting -= 1
	overscan_pending = waiting > 0
	if overscan_pending and not get_tree().process_frame.is_connected(_queue_window):
		get_tree().process_frame.connect(_queue_window, CONNECT_ONE_SHOT)
	var built: Array[DialogicTimelineRowModel.Row] = []
	for row in rows:
		if row.entry != null:
			built.append(row)
	_place_entries(built)
	_window_running_frame = -1


# How far row lies outside the view from top, view tall; 0 for a row in it.
func _get_view_distance(row: DialogicTimelineRowModel.Row, top: float, view: float) -> float:
	var y := _row_model.get_offset(row)
	return maxf(maxf(top - (y + row.get_height()), y - (top + view)), 0.0)


# Rows whose blocks hold what a free would lose: the focused field's (its caret and undo history),
# the context menu's, and those being dragged. Focus moving between a row's own fields (the header
# line to the body) passes through nothing for a frame, so the row stays kept for ENSURED_FRAMES
# frames after its focus is released; focus taken elsewhere lets it go at once.
func _get_kept_rows() -> Dictionary[DialogicTimelineRowModel.Row, bool]:
	var kept: Dictionary[DialogicTimelineRowModel.Row, bool] = {}
	var focus := get_viewport().gui_get_focus_owner()
	var frame := Engine.get_process_frames()
	if focus and %Timeline.is_ancestor_of(focus):
		var node: Node = focus
		while node.get_parent() != %Timeline:
			node = node.get_parent()
		_focus_row = (node as DialogicTimelineEntry).row if node is DialogicTimelineEntry else null
		_focus_released_frame = -1
	elif focus:
		_focus_row = null
	elif _focus_row:
		if _focus_released_frame < 0:
			_focus_released_frame = frame
		elif frame - _focus_released_frame > ENSURED_FRAMES:
			_focus_row = null
	if _focus_row:
		kept[_focus_row] = true
	if event_popup_menu.visible and is_instance_valid(event_popup_menu.current_event):
		var menu_entry := event_popup_menu.current_event as DialogicTimelineEntry
		if menu_entry and menu_entry.row:
			kept[menu_entry.row] = true
	if %TimelineArea.dragging and %TimelineArea.drag_type == DialogicTimelineArea.DragTypes.EXISTING_EVENTS:
		for row: DialogicTimelineRowModel.Row in %TimelineArea.drag_data:
			kept[row] = true
	return kept


# Orders built's entries (in timeline order) as %Timeline's children, with spacers for the shown
# rows without blocks between them: each spacer is one more child with separation on both sides,
# so it is two separations shorter than the gap from the row above's bottom to the row below's top.
func _place_entries(built: Array[DialogicTimelineRowModel.Row]) -> void:
	var separation := _row_model.separation
	var child := 0
	var gaps := 0
	var bottom := NAN
	_top_spacer.hide()
	for row in built:
		var entry := row.entry
		if entry.get_parent() == null:
			%Timeline.add_child(entry)
		if row.is_shown():
			var top := _row_model.get_offset(row)
			var gap_top := 0.0 if is_nan(bottom) else bottom + separation
			if top - gap_top > 0.25:
				var spacer := _top_spacer
				if not is_nan(bottom):
					if gaps == _gap_spacers.size():
						_gap_spacers.append(_new_spacer())
						%Timeline.add_child(_gap_spacers[-1])
					spacer = _gap_spacers[gaps]
					gaps += 1
					if spacer.get_index() != child:
						%Timeline.move_child(spacer, child)
					child += 1
				spacer.custom_minimum_size.y = roundf(maxf(top - gap_top - separation, 0.0))
				spacer.show()
			bottom = top + row.get_height()
		if entry.get_index() != child:
			%Timeline.move_child(entry, child)
		child += 1
	while _gap_spacers.size() > gaps:
		_gap_spacers.pop_back().free()
	var content := _row_model.get_content_height()
	var rest := content - bottom if not is_nan(bottom) else content
	_bottom_spacer.visible = rest > 0.25
	if _bottom_spacer.visible:
		_bottom_spacer.custom_minimum_size.y = roundf(maxf(rest - (0.0 if is_nan(bottom) else separation), 0.0))


func _new_spacer() -> Control:
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


## A sticky copy edited row's event. Its block, when built, re-reads it and reports the change as
## its own edits do; otherwise the edit reaches what those reports would.
func on_row_edited_elsewhere(row: DialogicTimelineRowModel.Row) -> void:
	# A copy of a removed row lingers while one of its fields has focus.
	if _row_model.get_row(row.event) != row:
		return
	if row.entry is DialogicEventBlock:
		(row.entry as DialogicEventBlock).refresh_from_resource()
		return
	something_changed()
	_refresh_search_row(row)
	if row.event is DialogicLabelEvent or row.event is DialogicAudioEvent:
		update_content_list()
	if row.end and row.end.entry:
		(row.end.entry as DialogicBranchEndBlock).parent_node_changed()
	row_metrics.forget_row_span(row)
	_row_model.mark_for_prediction(row)
	_queue_settle()


## A sticky copy's edit changed what row's chips tell later rows; as a block's own edit does, it
## refits them and refreshes the end marker above, which shows row too.
func on_row_chip_context_edited_elsewhere(row: DialogicTimelineRowModel.Row) -> void:
	if _row_model.get_row(row.event) != row:
		return
	_queue_chip_refit_rows(row.index, _REFIT_TO_END)
	if row.index > 0 and _row_model.rows[row.index - 1].entry is DialogicBranchEndBlock:
		(_row_model.rows[row.index - 1].entry as DialogicBranchEndBlock).parent_node_changed()


## Adds an event (either single nodes or with end branches) to the timeline with UndoRedo support
func add_event_undoable(event_resource: DialogicEvent, at_index: int = -1) -> void:
		_prefill_new_event(event_resource, at_index)
		TimelineUndoRedo.create_action("[D] Add "+event_resource.event_name+" event.")
		if event_resource.can_contain_events:
			TimelineUndoRedo.add_do_method(add_event_with_end_branch.bind(event_resource, at_index, true, true))
			TimelineUndoRedo.add_undo_method(delete_events_at_index.bind(at_index, 2))
		else:
			TimelineUndoRedo.add_do_method(add_event_node.bind(event_resource, at_index, true, true))
			TimelineUndoRedo.add_undo_method(delete_events_at_index.bind(at_index, 1))
		TimelineUndoRedo.commit_action()
		if not _fresh_property.is_empty():
			_fresh_row = _row_model.get_row(event_resource)
#endregion


#region DELETING, COPY, PASTE
################################################################################

## The rows' events as text by row index, for undo and redo. Selected end rows are skipped; a
## branch brings its own end row.
func get_events_indexed(rows: Array[DialogicTimelineRowModel.Row]) -> Dictionary:
	var indexed_dict := {}
	for row in rows:
		if row.is_end():
			continue
		indexed_dict[row.index] = row.event._store_as_string()
		if row.end:
			indexed_dict[row.end.index] = row.end.event._store_as_string()
	return indexed_dict


## Returns an indexed dictionary of [amount] events at [index]
func get_events_at_index_indexed(index:int, amount:int) -> Dictionary:
	return get_events_indexed(_row_model.rows.slice(index, index + amount))


## Selects events based on an indexed dictionary
func select_events_indexed(indexed_events:Dictionary) -> void:
	_row_model.deselect_all()
	for event_index: int in indexed_events.keys():
		_row_model.rows[event_index].selected = true
	visual_update_selection()


## Adds events based on an indexed dictionary
func add_events_indexed(indexed_events:Dictionary) -> void:
	# sort the dictionaries indexes just in case
	var indexes := indexed_events.keys()
	indexes.sort()

	deselect_all_items()
	var events_by_index: Dictionary[int, DialogicEvent] = {}
	for event_idx in indexes:
		# first get a new resource from the text version
		var event_resource: DialogicEvent
		for i in DialogicResourceUtil.get_event_cache():
			if i._test_event_string(indexed_events[event_idx]):
				event_resource = i.duplicate()
				break

		event_resource._load_from_string(indexed_events[event_idx])
		# An end marker's suffix names its branch; the model pairs by position, which matches it.
		events_by_index[event_idx] = event_resource
	var rows := _row_model.insert_events_at(events_by_index)
	# A paste, a duplicate, or rows an undo or redo brings back.
	DialogicEventBlock.flash_rows(rows)

	_sync_entries()
	_row_model.select(rows)
	visual_update_selection()
	indent_events()
	something_changed()


## Deletes events based on an indexed dictionary
func delete_events_indexed(indexed_events:Dictionary) -> void:
	if indexed_events.is_empty():
		return

	var rows: Array[DialogicTimelineRowModel.Row] = []
	for idx: int in indexed_events:
		rows.append(_row_model.rows[idx])
	_row_model.remove_rows(rows)
	_sync_entries()

	indent_events()
	something_changed()


func delete_selected_events() -> void:
	# try to find which item to select afterwards
	var indexed := get_events_indexed(_row_model.get_selected())
	if indexed.is_empty():
		return
	# The row after the last deleted one, else the last row.
	var next_index: int = indexed.keys().max() + 1 - indexed.size()
	delete_events_indexed(indexed)

	if _row_model.rows.is_empty():
		deselect_all_items()
	else:
		select_row(_row_model.rows[mini(next_index, _row_model.rows.size() - 1)], false)


func cut_events_indexed(indexed_events:Dictionary) -> void:
	select_events_indexed(indexed_events)
	copy_selected_events()
	delete_events_indexed(indexed_events)


func copy_selected_events() -> void:
	var selection := _row_model.get_selected()
	if selection.is_empty():
		return

	var event_copy_array := []
	for row in selection:
		event_copy_array.append(row.event._store_as_string())
		if row.is_end() and row.opener:
			if row.opener in selection: # add local index
				event_copy_array[-1] += str(selection.find(row.opener))
			else: # add global index
				event_copy_array[-1] += '#'+str(row.opener.index)

	DisplayServer.clipboard_set(var_to_str({
			"events":event_copy_array,
			"project_name": ProjectSettings.get_setting("application/config/name")
		}))


func get_clipboard_data() -> Array:
	var clipboard_parse: Variant = str_to_var(DisplayServer.clipboard_get())

	if clipboard_parse is Dictionary:
		if clipboard_parse.has("project_name"):
			if clipboard_parse.project_name != ProjectSettings.get_setting("application/config/name"):
				print("[Dialogic] Be careful when copying from another project!")
		if clipboard_parse.has('events'):
			return clipboard_parse.events
	return []


func add_events_at_index(event_list:Array, at_index:int) -> void:
	var new_indexed_events := {}

	for i in range(len(event_list)):
		new_indexed_events[at_index+i] = event_list[i]

	add_events_indexed(new_indexed_events)


func delete_events_at_index(at_index:int, amount:int = 1)-> void:
	var new_indexed_events := {}
	# delete_events_indexed actually only needs the keys, so we give trash as values
	for i in range(amount):
		new_indexed_events[at_index+i] = ""
	delete_events_indexed(new_indexed_events)
	indent_events()

#endregion


#region BLOCK SELECTION
################################################################################

func _is_item_selected(item: Node) -> bool:
	return (item as DialogicTimelineEntry).is_selected()



## The index of the topmost selected event, -1 when nothing is selected.
func get_first_selected_index() -> int:
	var selection := _row_model.get_selected()
	return selection[0].index if selection else -1


## Selects item's row; see select_row().
func select_item(item: Node, multi_possible:bool = true) -> void:
	if item != null:
		select_row((item as DialogicTimelineEntry).row, multi_possible)


## Shift extends the selection from its last row in timeline order to row; Ctrl toggles row.
## A plain click selects row alone, or deselects it when it is the only selected row.
func select_row(row: DialogicTimelineRowModel.Row, multi_possible := true) -> void:
	var selection := _row_model.get_selected()
	if Input.is_key_pressed(KEY_SHIFT) and multi_possible and selection:
		var anchor := selection[-1].index
		for index in range(mini(anchor, row.index), maxi(anchor, row.index) + 1):
			_row_model.rows[index].selected = true
	elif Input.is_key_pressed(KEY_CTRL) and multi_possible:
		row.selected = not row.selected
	elif selection.size() == 1 and row.selected:
		row.selected = false
	else:
		_row_model.select([row])

	visual_update_selection()


# checks all the events and sets their styles (selected/deselected)
func visual_update_selection() -> void:
	for row in _row_model.rows:
		if row.entry:
			_draw_selection(row)
	_update_minimap_highlight()
	%TimelineArea.update_selection()
	%StickyHeaders.sync_selection()


# An end marker of a selected branch is highlighted rather than selected.
func _draw_selection(row: DialogicTimelineRowModel.Row) -> void:
	if row.selected:
		row.entry.visual_select()
	elif row.opener and row.opener.selected:
		(row.entry as DialogicBranchEndBlock).highlight()
	else:
		row.entry.visual_deselect()


## A field gaining focus selects its row alone, so the caret is never in an unselected row.
## The row itself takes focus on click; that click already went through select_item().
func _on_gui_focus_changed(control: Control) -> void:
	# A row that lost focus out of view can be freed now.
	_queue_window()
	var block: DialogicEventBlock = null
	var node: Node = control.get_parent()
	while node != null and node != self and block == null:
		block = node as DialogicEventBlock
		node = node.get_parent()
	if block == null:
		return
	var row := block.mirror_of if block.mirror_of else block.row
	if row == null or _row_model.get_row(row.event) != row or (row.selected and _row_model.get_selected().size() == 1):
		return
	_row_model.select([row])
	visual_update_selection()


func select_all_items() -> void:
	_row_model.select(_row_model.rows)
	visual_update_selection()


func deselect_all_items() -> void:
	_row_model.deselect_all()
	visual_update_selection()


#endregion


#region CREATING NEW EVENTS USING THE BUTTONS
################################################################################

# Event Creation signal for buttons
# If force_resource is true, the event will be added with the actual resource.
# A choice joins the selected question, after the selected choice or last; with none selected it
# comes in a question of its own. A question comes with a first choice, nested inside a selected
# choice's branch. Anything else never lands directly inside a question.
func _add_event_button_pressed(event_resource:DialogicEvent, force_resource := false):
	if %TimelineArea.get_global_rect().has_point(get_global_mouse_position()) and !force_resource:
		return

	var selection := _row_model.get_selected()
	var last: DialogicTimelineRowModel.Row = selection[-1] if selection else null
	var at_index := last.index + 1 if last else _row_model.rows.size()

	var resource: DialogicEvent = null
	if force_resource:
		resource = event_resource
	else:
		resource = event_resource.duplicate()
		resource._load_custom_defaults()

	if resource is DialogicChoiceEvent:
		var question := _get_question_of(last)
		if question:
			# The question's own kind of choice, so a question's choices stay one kind.
			resource = (question.event as DialogicQuestionEvent)._create_choice()
			resource._load_custom_defaults()
			var choice := last.opener if last.is_end() else last
			at_index = choice.end.index + 1 if choice != question and choice.end else question.end.index
			_add_with_button(resource, at_index)
		else:
			_add_question_with_choice((resource as DialogicChoiceEvent)._create_question(),
					resource as DialogicChoiceEvent, _get_outside_question_index(at_index))
	elif resource is DialogicQuestionEvent:
		# Inside a selected choice's branch, as its first row; never directly inside a question.
		if last and last.event is DialogicChoiceEvent and last.end:
			at_index = last.index + 1
		else:
			at_index = _get_outside_question_index(at_index)
		var choice := (resource as DialogicQuestionEvent)._create_choice()
		choice._load_custom_defaults()
		_add_question_with_choice(resource as DialogicQuestionEvent, choice, at_index)
	else:
		_add_with_button(resource, _get_outside_question_index(at_index))



# Adds resource at at_index as a button does: autofocused, revealed and scrolled to.
func _add_with_button(resource: DialogicEvent, at_index: int) -> void:
	resource.created_by_button = true
	add_event_undoable(resource, at_index)
	resource.created_by_button = false
	_after_button_add(at_index)


# Adds question at at_index with choice inside it, as one undo step; the question's name takes focus.
# It starts in the project's new question mode (DialogicQuestionEvent.NEW_QUESTION_MODE_SETTING)
# when its kind has that mode.
func _add_question_with_choice(question: DialogicQuestionEvent, choice: DialogicChoiceEvent, at_index: int) -> void:
	var mode := str(ProjectSettings.get_setting(DialogicQuestionEvent.NEW_QUESTION_MODE_SETTING, ""))
	if mode in question._get_mode_words():
		question._set_mode_word(mode)
	_prefill_new_event(choice, at_index + 1)
	question.created_by_button = true
	TimelineUndoRedo.create_action("[D] Add " + question.event_name + " event.")
	TimelineUndoRedo.add_do_method(add_event_with_end_branch.bind(question, at_index, true, false))
	TimelineUndoRedo.add_do_method(add_event_with_end_branch.bind(choice, at_index + 1, false, true))
	TimelineUndoRedo.add_undo_method(delete_events_at_index.bind(at_index, 4))
	TimelineUndoRedo.commit_action()
	question.created_by_button = false
	_after_button_add(at_index)


func _after_button_add(at_index: int) -> void:
	something_changed()
	indent_events()
	_reveal_row(_row_model.rows[at_index])
	scroll_to_piece(at_index)


# The question a new choice joins: the selected question, or the question of the selected choice
# or of its end row. Null for anything else.
func _get_question_of(row: DialogicTimelineRowModel.Row) -> DialogicTimelineRowModel.Row:
	if row == null:
		return null
	if row.is_end():
		row = row.opener
	return row.group_starter if row else null


# index, moved past the end of a question it would land directly inside, so only choices are a
# question's children.
func _get_outside_question_index(index: int) -> int:
	var parent := _get_insert_parent(index)
	while parent and parent.event is DialogicQuestionEvent:
		index = parent.end.index + 1
		parent = parent.parent
	return index


# The branch a row inserted at index lands directly inside, or null at the top level.
func _get_insert_parent(index: int) -> DialogicTimelineRowModel.Row:
	if index <= 0:
		return null
	var before := _row_model.rows[index - 1]
	if before.is_end():
		return before.opener.parent if before.opener else null
	if before.end:
		return before
	return before.parent


## Puts question in the mode word names, as one undo step. A mode of the question's own kind is set
## on it; another kind's swaps question and its choices for that kind, keeping what the kinds share
## (DialogicQuestionEvent.copy_question_from(), DialogicChoiceEvent.copy_choice_from()). The
## choices' branches stay as they are.
func set_question_kind(question: DialogicTimelineRowModel.Row, word: String) -> void:
	if _row_model.get_row(question.event) != question:
		return
	var event := question.event as DialogicQuestionEvent
	if word == event._get_mode_word():
		return
	var kind: DialogicQuestionEvent = null
	for candidate in DialogicQuestionEvent.get_kinds():
		if word in candidate._get_mode_words():
			kind = candidate
	if kind == null:
		return
	if kind.get_script() == event.get_script():
		var probe: DialogicQuestionEvent = kind.get_script().new()
		probe._set_mode_word(word)
		TimelineUndoRedo.create_action("[D] Make question " + DialogicQuestionEvent.get_mode_label(word))
		TimelineUndoRedo.add_do_method(_set_question_explores.bind(question.index, probe.explores))
		TimelineUndoRedo.add_undo_method(_set_question_explores.bind(question.index, event.explores))
		TimelineUndoRedo.commit_action()
		return
	var new_question: DialogicQuestionEvent = kind.get_script().new()
	new_question.copy_question_from(event)
	new_question._set_mode_word(word)
	var old_texts := {question.index: question.event._store_as_string()}
	var new_texts := {question.index: new_question._store_as_string()}
	for member in question.group_members:
		var choice := new_question._create_choice()
		choice.copy_choice_from(member.event as DialogicChoiceEvent)
		old_texts[member.index] = member.event._store_as_string()
		new_texts[member.index] = choice._store_as_string()
	TimelineUndoRedo.create_action("[D] Make question " + DialogicQuestionEvent.get_mode_label(word))
	TimelineUndoRedo.add_do_method(_replace_events_indexed.bind(new_texts))
	TimelineUndoRedo.add_undo_method(_replace_events_indexed.bind(old_texts))
	TimelineUndoRedo.commit_action()


# Sets whether the question at index explores; its choices' end markers show where they return.
func _set_question_explores(index: int, explores: bool) -> void:
	_set_row_property(index, "explores", explores)
	var question := _row_model.rows[index]
	for member in question.group_members:
		if member.end and member.end.entry is DialogicBranchEndBlock:
			(member.end.entry as DialogicBranchEndBlock).parent_node_changed()
	# Blocks color themselves as they build, so the group's are rebuilt in the mode's color.
	for row: DialogicTimelineRowModel.Row in [question] + question.group_members:
		if row.entry:
			_free_entry(row)
	_drop_pools()
	%StickyHeaders.refresh()
	_update_window()
	_row_model.mark_layout_changed()


## The question holding choice, or null for an event that isn't a choice in one.
func get_question_of(choice: DialogicEvent) -> DialogicQuestionEvent:
	var row := _row_model.get_row(choice)
	if row == null or row.group_starter == null or row.group_starter == row:
		return null
	return row.group_starter.event as DialogicQuestionEvent


# Replaces the events at texts' indexes with the events their texts parse to.
func _replace_events_indexed(texts: Dictionary) -> void:
	delete_events_indexed(texts)
	add_events_indexed(texts)


## Enter in a branch opener's autofocus field: the first event in its branch takes focus through
## DialogicEventBlock.take_handoff_focus(). An empty branch gets a new text line, focused.
func hand_off_focus(opener: DialogicTimelineRowModel.Row) -> void:
	if not opener.end:
		return
	var first_index := opener.index + 1
	var first := _row_model.rows[first_index]
	if first != opener.end:
		_reveal_row(first)
		scroll_to_piece(first_index)
		var block := ensure_entry(first) as DialogicEventBlock
		if block:
			block.take_handoff_focus.call_deferred()
		return

	var line := DialogicTextEvent.new()
	line._load_custom_defaults()
	line.created_by_button = true
	add_event_undoable(line, first_index)
	line.created_by_button = false
	something_changed()
	indent_events()
	_reveal_row(_row_model.rows[first_index])
	scroll_to_piece(first_index)


# A row added by a button lands where the writer can see it: every collapsed branch around it
# expands and every folded group holding it or its branches unfolds.
func _reveal_row(row: DialogicTimelineRowModel.Row) -> void:
	var revealed := false
	var current := row
	while current:
		if current.group_starter and current.group_starter.group_folded:
			current.group_starter.group_folded = false
			revealed = true
		current = current.parent
		if current and current.collapsed:
			_set_collapsed(current, false)
			revealed = true
	if revealed:
		indent_events()
#endregion


#region BLOCK GETTERS
################################################################################

## The entry's position in the timeline: its row's index.
func get_entry_index(entry: DialogicTimelineEntry) -> int:
	return entry.row.index


func get_block_above(block: DialogicTimelineEntry) -> DialogicTimelineEntry:
	var index := get_entry_index(block)
	return _row_model.rows[index - 1].entry if index > 0 else null


## The event of the row after entry's, or null after the last row.
func get_event_below(entry: DialogicTimelineEntry) -> DialogicEvent:
	var index := get_entry_index(entry)
	return _row_model.rows[index + 1].event if index + 1 < _row_model.rows.size() else null
#endregion


#region BLOCK MOVEMENT
################################################################################


## Moves moved, with everything each one stands for, to index in one undo step, unless that would
## tangle branches.
func move_rows_to_index(moved: Array[DialogicTimelineRowModel.Row], index: int) -> void:
	var rows := _with_branch_contents(moved)
	# A contiguous run dropped inside itself would tear it apart.
	var first_index := rows[0].index
	var last_index := rows[-1].index
	if last_index - first_index + 1 == rows.size() and index > first_index and index <= last_index:
		return
	# A question's children are its choices, and a choice has a question.
	var into := _get_insert_parent(index)
	var into_question := into != null and into.event is DialogicQuestionEvent
	for row in rows:
		if row.is_end() or row.parent in rows:
			continue
		if (row.event is DialogicChoiceEvent) != into_question:
			return
	# the amount of events that were BEFORE the new index (thus shifting the index)
	var index_shift := 0
	for row in rows:
		if row.is_end():
			if row.opener and not row.opener in rows and index <= row.opener.index:
				return
		elif row.end:
			# A branch can't be dropped inside its own contents.
			if index > row.index and index <= row.end.index:
				return
		index_shift += int(row.index < index)

	var do_indexes := {}
	var undo_indexes := {}

	var event_count := 0
	for row in rows:
		do_indexes[row.index] = index + event_count
		undo_indexes[index - index_shift + event_count] = row.index + index_shift * int(index < row.index)
		event_count += 1

	# complex check to avoid tangling conditions & choices
	for idx: int in do_indexes:
		var row := _row_model.rows[idx]
		var check_from := 0
		var check_to := 0
		if row.is_end():
			if not row.opener or row.opener.index in do_indexes:
				continue
			check_from = row.opener.index + 1
			check_to = index
		elif row.event.can_contain_events:
			if not row.end or row.end.index in do_indexes:
				continue
			check_from = index
			check_to = row.end.index
		else:
			continue

		for c_idx in range(check_from, check_to):
			if c_idx in do_indexes:
				continue
			var c_row := _row_model.rows[c_idx]
			if c_row.is_end() and c_row.opener and c_row.opener.index < check_from:
				return
			if c_row.event.can_contain_events and c_row.end and c_row.end.index > check_to:
				return

	TimelineUndoRedo.create_action('[D] Move events.')
	TimelineUndoRedo.add_do_method(move_events_by_indexes.bind(do_indexes))
	TimelineUndoRedo.add_undo_method(move_events_by_indexes.bind(undo_indexes))
	TimelineUndoRedo.commit_action()


## rows plus everything each one stands for, in timeline order: a branch header, a question's bar
## included, carries its section through its end row.
func _with_branch_contents(rows: Array[DialogicTimelineRowModel.Row]) -> Array[DialogicTimelineRowModel.Row]:
	var result := rows.duplicate()
	for row in rows:
		var last: DialogicTimelineRowModel.Row = null
		if row.is_group_folded():
			last = row.get_group_end()
		elif row.end:
			last = row.end
		if last:
			for contained in _row_model.rows.slice(row.index + 1, last.index + 1):
				if not contained in result:
					result.append(contained)
	result.sort_custom(func(a: DialogicTimelineRowModel.Row, b: DialogicTimelineRowModel.Row) -> bool: return a.index < b.index)
	return result


func move_events_by_indexes(index_dict:Dictionary) -> void:
	# Detached and re-added in index order, the rest never shift one by one.
	for row in _row_model.move_rows(index_dict):
		if row.entry:
			%Timeline.remove_child(row.entry)
	_sync_entries()
	indent_events()
	visual_update_selection()
	something_changed()


## Moves rows up (offset -1) or down (+1) one row in one undo step; a branch moved past its own
## end row takes it along when it is right below.
func offset_rows_by_index(rows: Array[DialogicTimelineRowModel.Row], offset: int) -> void:
	if is_filtering():
		push_warning("Dialogic: events can't be moved while the timeline is filtered. Close the filter bar first.")
		return
	var do_indexes := {}
	var undo_indexes := {}

	for row in rows:
		if row.is_end() and row.opener:
			if not row.opener in rows:
				if row.index + offset + int(offset > 0) <= row.opener.index:
					continue
		if row.end:
			if not row.end in rows:
				if row.index + offset + int(offset > 0) > row.end.index:
					if row.end.index == row.index + 1:
						rows.append(row.end)
					else:
						return
		do_indexes[row.index] = row.index + offset + int(offset > 0)
		undo_indexes[row.index + offset] = row.index + int(offset < 0)


	TimelineUndoRedo.create_action("[D] Move events.")
	TimelineUndoRedo.add_do_method(move_events_by_indexes.bind(do_indexes))
	TimelineUndoRedo.add_undo_method(move_events_by_indexes.bind(undo_indexes))

	TimelineUndoRedo.commit_action()
#endregion


#region VISIBILITY/VISUALS
################################################################################

## Jumps to the row at piece_index (or the last row past the end), unless it already shows (see
## DialogicTimelineArea.shows_row()).
## Waits a frame, for the layout of an edit made just before.
func scroll_to_piece(piece_index:int) -> void:
	await get_tree().process_frame
	if _row_model.rows.is_empty():
		return
	var row := _row_model.rows[mini(piece_index, _row_model.rows.size() - 1)]
	if not %TimelineArea.shows_row(row):
		%TimelineArea.jump_to_row(row)


func _on_entry_resized(entry: DialogicTimelineEntry) -> void:
	# A new block's first height is _settle_rows()'s, read once its sorts are done: building and
	# sorting, it passes through part-built and last-row layouts that the minimap would draw.
	# A width change alone moves no row.
	if entry.row and entry.row.measured_height >= 0.0 and entry.row.measured_height != entry.size.y:
		_row_model.set_measured_height(entry.row, entry.size.y)
	_queue_settle(entry)


## Teaches row_metrics every shown built row's layout. Call once the blocks are laid out.
func learn_row_metrics() -> void:
	for row in _row_model.rows:
		if row.entry and row.is_shown():
			_learn_row(row)


func _learn_row(row: DialogicTimelineRowModel.Row) -> void:
	var block := row.entry as DialogicEventBlock
	var sample := block.sample_metrics() if block else DialogicRowMetrics.Sample.new()
	if block == null:
		sample.height = row.entry.size.y
	row_metrics.learn(row, sample)


## Predicts the height and span of every row, built ones included, or of only those given, at the
## timeline's current width into each row's predicted_height and predicted_span.
func predict_row_heights(only: Array[DialogicTimelineRowModel.Row] = []) -> void:
	var widths := get_row_widths()
	_row_model.predict_heights(row_metrics, widths.x, widths.y, settings, timeline_editor.current_resource, only)


## The width rows lay out in, and how much of it shows: cut at the view's right edge (see
## DialogicTimelineArea.get_room_to_edge()).
func get_row_widths() -> Vector2:
	var width: float = %Timeline.size.x
	return Vector2(width, minf(width, %TimelineArea.get_room_to_edge(%Timeline.global_position.x)))


# A layout setting changing outdates what was learned; any other only redraws, the row spacing's
# separation picked up by the settle.
func _on_settings_changed(key: StringName) -> void:
	if key in DialogicRowMetrics.LAYOUT_SETTINGS:
		_forget_row_metrics()
	else:
		_queue_settle()


# Settings, the theme or the editor scale changed: what was learned no longer holds.
func _forget_row_metrics() -> void:
	row_metrics.clear()
	_row_model.forget_kept_heights()
	_relearn_all = true
	_predict_all = true
	_queue_settle()


func _on_width_held() -> void:
	_unsettled_rows.merge(_unlearned_rows)
	_unlearned_rows.clear()
	_predict_all = true
	_queue_settle()


# Whether rows laid out at widths a lay out differently at b. The timeline is as wide as the view
# and a row whose minimum passes it is wider alone, but every part's room is cut at the visible
# edge, so past it the width reaches none (see DialogicRowMetrics.predict()). Wrapping non-line
# fields (a Choice's multiline cues) wrap at the full row width and are measured, not predicted per
# width.
func _moves_layout(a: Vector2, b: Vector2) -> bool:
	return a.y != b.y or a.x != b.x and minf(a.x, b.x) < b.y


# Settles entry's row, if any, on the next _process(): after the deferred sorts that follow a
# change, so its block is read laid out.
func _queue_settle(entry: DialogicTimelineEntry = null) -> void:
	if entry and entry.row:
		_unsettled_rows[entry.row] = true
	set_process(true)


func _process(_delta: float) -> void:
	set_process(false)
	_settle_rows()


# Brings the row model up to date with the built blocks: re-measures changed rows' spans and
# teaches row_metrics from them, then predicts the rows without a measured height that need it:
# all of them after a settings or theme change or once a new width holds, else those never
# predicted, those whose state changed, and those reading what the learning just changed. While
# the width moves it only measures. At most once per frame.
func _settle_rows() -> void:
	if _row_model.rows.is_empty():
		_unsettled_rows.clear()
		return
	_row_model.separation = %Timeline.get_theme_constant("separation")
	if _relearn_all:
		_relearn_all = false
		for row in _row_model.rows:
			if row.entry:
				_unsettled_rows[row] = true
	var widths := get_row_widths()
	var width_moved := _settled_widths.x >= 0.0 and _moves_layout(_settled_widths, widths)
	if width_moved:
		_width_timer.start()
		_row_model.forget_kept_heights()
	elif widths.x != _settled_widths.x and _settled_widths.x >= 0.0:
		_row_model.respan(row_metrics, widths.x)
	_settled_widths = widths
	var version := row_metrics.get_version()
	var timeline_x: float = %Timeline.global_position.x
	var spans_changed := false
	var relearn: Array[DialogicTimelineRowModel.Row] = []
	for row: DialogicTimelineRowModel.Row in _unsettled_rows:
		if row.entry == null or not row.entry.visible or _row_model.get_row(row.event) != row:
			continue
		if row.measured_height != row.entry.size.y:
			_row_model.set_measured_height(row, row.entry.size.y)
		var block := row.entry as DialogicEventBlock
		if block:
			var span := block.get_content_span() - Vector2.ONE * timeline_x
			spans_changed = spans_changed or span != row.measured_span
			row.measured_span = span
		if not learns_row_metrics:
			continue
		if width_moved:
			_unlearned_rows[row] = true
		elif _rebound_rows.has(row):
			relearn.append(row)
		else:
			_learn_row(row)
	_unsettled_rows.clear()
	_rebound_rows.clear()
	for row in relearn:
		_unsettled_rows[row] = true
	if relearn:
		set_process(true)
	var learned := row_metrics.get_version() != version
	var due: Dictionary[DialogicTimelineRowModel.Row, bool] = {}
	for row in _row_model.take_rows_to_predict():
		due[row] = true
	var targets: Array[DialogicTimelineRowModel.Row] = []
	for row in _row_model.rows:
		if row.entry and row.measured_height >= 0.0:
			continue
		if _predict_all or row.predicted_height < 0.0 or due.has(row) or learned and row_metrics.is_outdated(row):
			targets.append(row)
	_predict_all = false
	if targets:
		predict_row_heights(targets)
	if spans_changed:
		_row_model.mark_spans_changed()


## Lays out every entry from the row model: indent, visibility, groups and the filter. Only
## entries whose row changed are touched.
func indent_events() -> void:
	_row_model.rebuild()
	%StickyHeaders.forget_preview_lines()
	_save_fold_state()
	_refit_after_structural_change()
	_apply_filter()
	_refresh_search()

	for row in _row_model.take_changed_rows():
		_apply_row_layout(row, false)
	# A starter's bar summarizes its members from their rows, whose text may have changed without
	# their layout changing.
	for row in _row_model.rows:
		if row.is_group_starter() and row.entry:
			(row.entry as DialogicEventBlock).update_group_bar()
	# Loading lists them once, when it ends.
	if not _building_timeline:
		update_content_list()

	await get_tree().process_frame
	await get_tree().process_frame
	%TimelineArea.queue_redraw()
	%StickyHeaders.refresh()


# Applies row's layout to its entry: visibility, indent, the filter and the group bar, which
# with_starter_bar skips on a group starter (indent_events() updates every starter's bar).
func _apply_row_layout(row: DialogicTimelineRowModel.Row, with_starter_bar := true) -> void:
	var entry := row.entry
	var shown := row.is_shown()
	if entry.visible != shown:
		entry.visible = shown
	var block := entry as DialogicEventBlock
	if block:
		block.set_filter_context(row.filter == DialogicTimelineRowModel.Filter.CONTEXT)
		if with_starter_bar or not row.is_group_starter():
			block.update_group_bar()
	else:
		(entry as DialogicBranchEndBlock).parent_node_changed()
	entry.set_indent.call_deferred(row.depth)


## Remembers collapsed content (branches, slim lines) and folded groups, per user and per
## timeline, never in the timeline itself: each entry is an event index with a fingerprint of the
## event's text. Restoring takes the matching event nearest that index, so an outside edit that
## shifts events still finds them; an edited event loses its entry. Skipped while loading, when
## the timeline is still partial.
func _save_fold_state() -> void:
	if _building_timeline or not timeline_editor.current_resource:
		return
	var collapsed := {}
	var folded := {}
	for row in _row_model.rows:
		if row.collapsed and (row.end or row.has_content_body()):
			collapsed[row.index] = _fingerprint(row.event)
		if row.is_group_folded():
			folded[row.index] = _fingerprint(row.event)
	var state := {"collapsed": collapsed, "folded": folded}
	if collapsed.is_empty() and folded.is_empty():
		state = {}
	if state == _fold_state:
		return
	_fold_state = state
	var states: Dictionary = DialogicUtil.get_editor_setting(FOLD_STATE_SETTING, {})
	if state.is_empty():
		states.erase(get_fold_state_key())
	else:
		states[get_fold_state_key()] = state
	DialogicUtil.set_editor_setting(FOLD_STATE_SETTING, states)


## Re-applies the saved state once the whole timeline is built; indent_events() lays it out.
func _restore_fold_state() -> void:
	if DialogicUtil.get_editor_setting(OLD_FOLD_STATE_SETTING, false) is Dictionary:
		DialogicUtil.set_editor_setting(OLD_FOLD_STATE_SETTING, null)
	var states: Dictionary = DialogicUtil.get_editor_setting(FOLD_STATE_SETTING, {})
	var saved: Variant = states.get(get_fold_state_key(), {})
	_fold_state = saved if saved is Dictionary else {}
	if _fold_state.is_empty():
		return
	var indexes_by_fingerprint := {}
	for row in _row_model.rows:
		if not row.is_end():
			indexes_by_fingerprint.get_or_add(_fingerprint(row.event), []).append(row.index)
	# Each pass takes its own copy: _get_saved_rows() uses up the candidates it picks.
	for row in _get_saved_rows(_fold_state.get("collapsed", {}), indexes_by_fingerprint.duplicate(true)):
		if row.end or row.has_content_body():
			_set_collapsed(row, true)
	for row in _get_saved_rows(_fold_state.get("folded", {}), indexes_by_fingerprint.duplicate(true)):
		if row.is_group_starter():
			row.group_folded = true


## The timeline's key in FOLD_STATE_SETTING: its UID, or its path if it has none.
func get_fold_state_key() -> String:
	var path: String = timeline_editor.current_resource.resource_path
	var id := ResourceLoader.get_resource_uid(path)
	return ResourceUID.id_to_text(id) if id != ResourceUID.INVALID_ID else path


func _fingerprint(event: DialogicEvent) -> int:
	return hash(event.to_text())


## Each saved entry's row: the one with its fingerprint nearest its index, each used once.
func _get_saved_rows(entries: Variant, indexes_by_fingerprint: Dictionary) -> Array[DialogicTimelineRowModel.Row]:
	var rows: Array[DialogicTimelineRowModel.Row] = []
	if not entries is Dictionary:
		return rows
	for index: int in entries:
		var candidates: Array = indexes_by_fingerprint.get(entries[index], [])
		if candidates.is_empty():
			continue
		var nearest: int = candidates[0]
		for candidate: int in candidates:
			if absi(candidate - index) < absi(nearest - index):
				nearest = candidate
		candidates.erase(nearest)
		rows.append(_row_model.rows[nearest])
	return rows


## Collapses or expands row's content (the chevron); with_siblings, also every row sharing its
## parent that collapses the same kind of content: branches with branches, lines with lines.
func collapse_content(row: DialogicTimelineRowModel.Row, value: bool, with_siblings := false) -> void:
	_set_collapsed(row, value)
	if with_siblings:
		# Siblings without blocks answer can_collapse() from text_inline, which prediction settles.
		_settle_rows()
		for other in _row_model.rows:
			if other.parent == row.parent and not other.is_end() and other.can_collapse() \
					and other.collapses_branch() == row.collapses_branch():
				_set_collapsed(other, value)
	indent_events()


## Folds or unfolds starter's group (the pill's chevron); with_siblings, also every group whose
## starter shares its parent.
func fold_group(starter: DialogicTimelineRowModel.Row, folded: bool, with_siblings := false) -> void:
	starter.group_folded = folded
	if starter.entry:
		starter.entry.queue_redraw()
	if with_siblings:
		for row in _row_model.rows:
			if row.is_group_starter() and row.parent == starter.parent:
				row.group_folded = folded
	indent_events()


## Collapse all and Expand all in the toolbar: every row's content and every group.
func collapse_all(value: bool) -> void:
	# Rows without blocks answer can_collapse() from text_inline, which prediction settles.
	_settle_rows()
	for row in _row_model.rows:
		if row.is_end():
			continue
		# Expanding skips can_collapse(): it reads text_inline, measured by layout, so a row
		# measured mid-change would otherwise stay collapsed.
		if row.collapsed != value and (row.can_collapse() or not value):
			_set_collapsed(row, value)
		if row.is_group_starter() and row.group_folded != value:
			row.group_folded = value
	indent_events()


# Sets row's collapsed without laying out: through its block when built, which opens or closes its
# body and chevron to match; a block built later reads it from the row.
func _set_collapsed(row: DialogicTimelineRowModel.Row, value: bool) -> void:
	if row.entry is DialogicEventBlock:
		(row.entry as DialogicEventBlock).restore_collapsed(value)
	else:
		row.collapsed = value


#region SPECIAL BLOCK OPERATIONS
################################################################################

func _on_event_popup_menu_id_pressed(id:int) -> void:
	var item: Control = %EventPopupMenu.current_event
	if id == 0:
		if not _is_item_selected(item):
			_row_model.select([(item as DialogicTimelineEntry).row])
			visual_update_selection()
		duplicate_selected()

	elif id == 1:
		play_from_here(get_entry_index(%EventPopupMenu.current_event))

	elif id == 2:
		if not item.resource.help_page_path.is_empty():
			OS.shell_open(item.resource.help_page_path)

	elif id == 3:
		EditorInterface.set_main_screen_editor('Script')
		EditorInterface.edit_script(item.resource.get_script(), 1, 1)

	elif id == 4 or id == 5:
		offset_rows_by_index(_row_model.get_selected(), -1 if id == 4 else +1)

	elif id == ADD_VOICING_ID:
		_pick_voice(item)

	elif id == 6:
		var events_indexed : Dictionary
		if _is_item_selected(item):
			events_indexed = get_events_indexed(_row_model.get_selected())
		else:
			events_indexed = get_events_indexed([(item as DialogicTimelineEntry).row])
		TimelineUndoRedo.create_action("[D] Deleting 1 event.")
		TimelineUndoRedo.add_do_method(delete_events_indexed.bind(events_indexed))
		TimelineUndoRedo.add_undo_method(add_events_indexed.bind(events_indexed))
		TimelineUndoRedo.commit_action()
		indent_events()


# Godot's quick open, filtered to audio; the pick becomes the voice of block's row, whose block may
# have been freed and built again meanwhile.
func _pick_voice(block: DialogicEventBlock) -> void:
	var row := block.row
	EditorInterface.popup_quick_open(func(path: String) -> void:
		if not path.is_empty() and _row_model.get_row(row.event) == row:
			bind_voice(ensure_entry(row) as DialogicEventBlock, path)
	, [&"AudioStream"])


## Binds the recording at audio_path to block's text line through the voice provider, then sets
## its voice field in one undo step, replacing any earlier voice.
func bind_voice(block: DialogicEventBlock, audio_path: String) -> void:
	var provider := DialogicChipRegistry.get_voice_provider()
	if provider == null:
		push_error("[Dialogic] No chip provider binds voices; '%s' was not bound." % audio_path)
		return
	var reference := provider.bind_voice(block.resource, audio_path)
	if reference.is_empty():
		return
	var index := get_entry_index(block)
	TimelineUndoRedo.create_action("[D] Bind a voice.")
	TimelineUndoRedo.add_do_method(_set_row_property.bind(index, "voice", reference))
	TimelineUndoRedo.add_undo_method(_set_row_property.bind(index, "voice", block.resource.get("voice")))
	TimelineUndoRedo.commit_action()


# Sets a property of the event at row index, for undo steps: through its block when built, which
# refreshes what shows it, else on the event alone.
func _set_row_property(index: int, property_name: String, value: Variant) -> void:
	var row := _row_model.rows[index]
	var block := row.entry as DialogicEventBlock
	if block:
		block.set_property(property_name, value)
	else:
		row.event.set(property_name, value)
		row_metrics.forget_row_span(row)
		_row_model.mark_for_prediction(row)
		_queue_settle()
		something_changed()
		_refresh_search_row(row)
	row.event.update_text_version()
	row.event.ui_update_needed.emit()


func play_from_here(index:=-1) -> void:
	if index == -1:
		index = get_first_selected_index()
	timeline_editor.play_timeline(index)


func _on_palette_dragged(offset: int) -> void:
	DialogicUtil.set_editor_setting(_get_palette_offset_setting(), offset)


func _get_palette_offset_setting() -> String:
	return PALETTE_COLLAPSED_OFFSET_SETTING if palette_collapsed else PALETTE_EXPANDED_OFFSET_SETTING


func _on_palette_toggle_pressed() -> void:
	palette_collapsed = not palette_collapsed
	DialogicUtil.set_editor_setting(PALETTE_COLLAPSED_SETTING, palette_collapsed)
	_apply_palette_collapsed()


func toggle_settings_panel() -> void:
	_set_settings_panel_open(not settings_panel_open, true)
	DialogicUtil.set_editor_setting(SETTINGS_PANEL_OPEN_SETTING, settings_panel_open)


## Slides %SettingsPanel in from the left by growing the clipping %SettingsDrawer, which pushes the
## palette and timeline right. The panel keeps its full width, pinned to the drawer's right edge.
func _set_settings_panel_open(open: bool, animate: bool) -> void:
	settings_panel_open = open
	var panel_width: float = %SettingsPanel.get_combined_minimum_size().x
	%SettingsPanel.offset_left = -panel_width
	var target_width := panel_width if open else 0.0
	if _settings_tween:
		_settings_tween.kill()
	if open:
		%SettingsDrawer.show()
	if not animate:
		%SettingsDrawer.custom_minimum_size.x = target_width
		%SettingsDrawer.visible = open
		return
	_settings_tween = create_tween()
	_settings_tween.tween_property(%SettingsDrawer, "custom_minimum_size:x", target_width, SETTINGS_SLIDE_DURATION)
	if not open:
		# Hidden at zero width, so the row's separation doesn't leave a gap.
		_settings_tween.tween_callback(%SettingsDrawer.hide)


## Gives the palette the editor base color the sticky rows sit on, with rounded corners.
func _draw_palette_background() -> void:
	var background := StyleBoxFlat.new()
	background.bg_color = %EventPalette.get_theme_color("base_color", "Editor")
	background.set_corner_radius_all(int(DialogicUtil.FIELD_CORNER_RADIUS * DialogicUtil.get_editor_scale()))
	%EventPalette.draw_style_box(background, Rect2(Vector2.ZERO, %EventPalette.size))


## Collapsed, each event is its icon on a block of its color, named by its tooltip, with sections
## parted by PALETTE_SECTION_GAP. Expanded adds names and section titles.
func _apply_palette_collapsed() -> void:
	%PaletteToggle.icon = get_theme_icon("Forward" if palette_collapsed else "Back", "EditorIcons")
	%PaletteToggle.tooltip_text = "Show event names" if palette_collapsed else "Hide event names"
	%View.split_offset = DialogicUtil.get_editor_setting(_get_palette_offset_setting(),
			0.0 if palette_collapsed else PALETTE_EXPANDED_DEFAULT_OFFSET * DialogicUtil.get_editor_scale())
	%LabelHeader.visible = not palette_collapsed
	for section in %EventContainer.get_children():
		for con in section.get_children():
			if con.get_child_count() == 0:
				continue
			if con.get_child(0) is Label:
				con.visible = not palette_collapsed
			elif con.get_child(0) is Button:
				for button in con.get_children():
					button.toggle_name(not palette_collapsed)
	_fit_label_section()

#endregion


#region SHORTCUTS
################################################################################

func duplicate_selected() -> void:
	var selection := _row_model.get_selected()
	if selection:
		var events := get_events_indexed(selection).values()
		var at_index: int = selection[-1].index + 1
		TimelineUndoRedo.create_action("[D] Duplicate "+str(len(events))+" event(s).")
		TimelineUndoRedo.add_do_method(add_events_at_index.bind(events, at_index))
		TimelineUndoRedo.add_undo_method(delete_events_at_index.bind(at_index, len(events)))
		TimelineUndoRedo.commit_action()


func _input(event:InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed == false:
		drag_allowed = false

	# we protect this with is_visible_in_tree to not
	# invoke a shortcut by accident
	if !((event is InputEventKey or !event is InputEventWithModifiers) and is_visible_in_tree()):
		return


	if "pressed" in event:
		if !event.pressed:
			return


	## Some shortcuts should always work
	match event.as_text():
		"Ctrl+T", "Command+T":  # Add text event
			_add_event_button_pressed(DialogicTextEvent.new(), true)
			get_viewport().set_input_as_handled()

		"Ctrl+Shift+T", "Ctrl+Alt+T", "Shift+Command+T", "Option+Command+T":  # Add text event with current or previous character
			get_viewport().set_input_as_handled()
			var ev := DialogicTextEvent.new()
			ev.character = get_previous_character(event.as_text() == "Ctrl+Alt+T" or event.as_text() == "Option+Command+T")
			_add_event_button_pressed(ev, true)

		"Ctrl+E", "Command+E" when _is_character_event_cached():  # Add character join event
			_add_event_button_pressed(DialogicCharacterEvent.new(), true)
			get_viewport().set_input_as_handled()

		"Ctrl+Shift+E", "Shift+Command+E" when _is_character_event_cached():  # Add character update event
			var ev := DialogicCharacterEvent.new()
			ev.action = DialogicCharacterEvent.Actions.UPDATE
			ev.character = get_previous_character()
			_add_event_button_pressed(ev, true)
			get_viewport().set_input_as_handled()

		"Ctrl+Alt+E", "Ctrl+Option+E", "Option+Command+E" when _is_character_event_cached():  # Add character leave event
			var ev := DialogicCharacterEvent.new()
			ev.action = DialogicCharacterEvent.Actions.LEAVE
			_add_event_button_pressed(ev, true)
			get_viewport().set_input_as_handled()

		"Ctrl+J", "Command+J":  # Add jump event
			_add_event_button_pressed(DialogicJumpEvent.new(), true)
			get_viewport().set_input_as_handled()
		"Ctrl+L", "Command+L":  # Add label event
			_add_event_button_pressed(DialogicLabelEvent.new(), true)
			get_viewport().set_input_as_handled()

		"Ctrl+Shift+F6" when OS.get_name() != "macOS":  # Play from here
			play_from_here()
			get_viewport().set_input_as_handled()

		"Ctrl+Shift+B" when OS.get_name() == "macOS":  # Play from here
			play_from_here()
			get_viewport().set_input_as_handled()

	# A held key repeats; one press adds one event.
	if event is InputEventKey and not event.echo and not get_viewport().is_input_handled():
		_add_event_by_shortcut(event)

	## Some shortcuts should be disabled when writing text.
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner is TextEdit or focus_owner is LineEdit or (focus_owner is Button and focus_owner.get_parent_control().name == "Spin"):
		return
	if focus_owner != null and not is_ancestor_of(focus_owner):
		return

	match event.as_text():
		"Ctrl+Z", "Command+Z":  # UNDO
			TimelineUndoRedo.undo()
			indent_events()
			get_viewport().set_input_as_handled()

		"Ctrl+Shift+Z", "Ctrl+Y", "Shift+Command+Z", "Command+Y":  # REDO
			TimelineUndoRedo.redo()
			indent_events()
			get_viewport().set_input_as_handled()

		"Up": #select previous
			var selection := _row_model.get_selected()
			if selection.size() == 1:
				var prev := _row_model.rows[maxi(0, selection[0].index - 1)]
				if prev != selection[0]:
					_row_model.deselect_all()
					select_row(prev)
					%TimelineArea.scroll_to_row(prev)
				get_viewport().set_input_as_handled()

		"Down": #select next
			var selection := _row_model.get_selected()
			if selection.size() == 1:
				var next := _row_model.rows[mini(_row_model.rows.size() - 1, selection[0].index + 1)]
				if next != selection[0]:
					_row_model.deselect_all()
					select_row(next)
					%TimelineArea.scroll_to_row(next)
				get_viewport().set_input_as_handled()

		"Delete":
			var selection := _row_model.get_selected()
			if selection:
				var events_indexed := get_events_indexed(selection)
				TimelineUndoRedo.create_action("[D] Deleting "+str(len(selection))+" event(s).")
				TimelineUndoRedo.add_do_method(delete_events_indexed.bind(events_indexed))
				TimelineUndoRedo.add_undo_method(add_events_indexed.bind(events_indexed))
				TimelineUndoRedo.commit_action()
				get_viewport().set_input_as_handled()

		"Ctrl+A", "Command+A":  # select all
			if _row_model.get_selected():
				select_all_items()
			get_viewport().set_input_as_handled()

		"Ctrl+Shift+A", "Shift+Command+A":  # deselect all
			if _row_model.get_selected():
				deselect_all_items()
			get_viewport().set_input_as_handled()

		"Ctrl+C", "Command+C":
			select_events_indexed(get_events_indexed(_row_model.get_selected()))
			copy_selected_events()
			get_viewport().set_input_as_handled()

		"Ctrl+V", "Command+V":
			var events_list := get_clipboard_data()
			var paste_position := 0
			var selection := _row_model.get_selected()
			if selection:
				paste_position = selection[-1].index + 1
			else:
				paste_position = _row_model.rows.size()
			if events_list:
				TimelineUndoRedo.create_action("[D] Pasting "+str(len(events_list))+" event(s).")
				TimelineUndoRedo.add_do_method(add_events_at_index.bind(events_list, paste_position))
				TimelineUndoRedo.add_undo_method(delete_events_at_index.bind(paste_position, len(events_list)))
				TimelineUndoRedo.commit_action()
				get_viewport().set_input_as_handled()


		"Ctrl+X", "Command+X":
			var selection := _row_model.get_selected()
			var events_indexed := get_events_indexed(selection)
			TimelineUndoRedo.create_action("[D] Cut "+str(len(selection))+" event(s).")
			TimelineUndoRedo.add_do_method(cut_events_indexed.bind(events_indexed))
			TimelineUndoRedo.add_undo_method(add_events_indexed.bind(events_indexed))
			TimelineUndoRedo.commit_action()
			get_viewport().set_input_as_handled()

		"Ctrl+D", "Command+D":
			duplicate_selected()
			get_viewport().set_input_as_handled()

		"Alt+Up", "Option+Up":
			var selection := _row_model.get_selected()
			if selection:
				offset_rows_by_index(selection, -1)

				get_viewport().set_input_as_handled()

		"Alt+Down", "Option+Down":
			var selection := _row_model.get_selected()
			if selection:
				offset_rows_by_index(selection, +1)

				get_viewport().set_input_as_handled()


# Adds a fresh event of the type whose DialogicEvent._get_editor_shortcut() key is pressed, as the
# Add Event buttons do, unless the one selected event is of that type and takes the key itself
# (DialogicEvent._take_editor_shortcut()), as a relationship event adds a change row.
func _add_event_by_shortcut(key: InputEventKey) -> void:
	var found: DialogicEvent = null
	for cached: DialogicEvent in DialogicResourceUtil.get_event_cache():
		var shortcut := cached._get_editor_shortcut()
		if shortcut == null or not shortcut.is_match(key):
			continue
		# Event shortcuts run before the editing shortcuts below, so one taking their key would
		# silently replace them; two events on one key would leave the second unreachable.
		if shortcut.as_text() in RESERVED_SHORTCUTS:
			push_error("[Dialogic] %s's editor shortcut %s is one of the timeline's own; it is ignored." \
					% [cached.event_name, shortcut.as_text()])
			return
		if found:
			push_error("[Dialogic] %s and %s both declare the editor shortcut %s; %s gets it." \
					% [found.event_name, cached.event_name, shortcut.as_text(), found.event_name])
			break
		found = cached
	if found == null:
		return
	get_viewport().set_input_as_handled()
	var selection := _row_model.get_selected()
	if selection.size() == 1 and selection[0].event.get_script() == found.get_script() 			and selection[0].event._take_editor_shortcut():
		return
	var resource: DialogicEvent = found.duplicate()
	resource._load_custom_defaults()
	_add_event_button_pressed(resource, true)


## Keys _input() uses for its own edits, which an event's _get_editor_shortcut() may not take.
const RESERVED_SHORTCUTS: Array[String] = [
	"Ctrl+T", "Ctrl+Shift+T", "Ctrl+Alt+T", "Ctrl+E", "Ctrl+Shift+E", "Ctrl+Alt+E", "Ctrl+J",
	"Ctrl+L", "Ctrl+Shift+F6", "Ctrl+Shift+B", "Ctrl+Z", "Ctrl+Shift+Z", "Ctrl+Y", "Up", "Down",
	"Delete", "Ctrl+A", "Ctrl+Shift+A", "Ctrl+C", "Ctrl+V", "Ctrl+X", "Ctrl+D", "Alt+Up", "Alt+Down",
]


func get_previous_character(double_previous := false) -> DialogicCharacter:
	var character: DialogicCharacter = null
	if _row_model.rows.is_empty():
		return null
	var idx := get_first_selected_index()
	if idx == -1:
		idx = _row_model.rows.size() - 1
	var one_skipped := false
	idx += 1
	for i in range(idx):
		idx -= 1
		var event := _row_model.rows[idx].event
		if not 'character' in event or event.character == null:
			continue
		if double_previous:
			if event.character == character:
				continue
			if character != null:
				if one_skipped:
					one_skipped = false
				else:
					character = event.character
					break
			character = event.character
		else:
			character = event.character
			break
	return character

#endregion

#region FILTER
################################################################################

# Lowercased; empty shows the whole timeline.
var _filter_query := ""
var _filter_matches: Array[DialogicTimelineRowModel.Row] = []
var _filter_match_index := -1


func is_filtering() -> bool:
	return not _filter_query.is_empty()


## Shows only events whose name or text form contains query, case-insensitive, plus the branches
## and group starters around them as dimmed context. Folds are left alone, so clearing restores
## them. Reordering is locked while filtered: a drop between hidden rows has no clear meaning.
func set_filter(query: String) -> void:
	_filter_query = query.strip_edges().to_lower()
	_filter_match_index = -1
	%TimelineArea.reorder_locked = is_filtering()
	indent_events()


## Selects and scrolls to the next filter match, wrapping around; backwards for the previous.
func select_next_filter_match(backwards: bool) -> void:
	if _filter_matches.is_empty():
		return
	if _filter_match_index < 0:
		_filter_match_index = _filter_matches.size() - 1 if backwards else 0
	else:
		_filter_match_index = wrapi(_filter_match_index + (-1 if backwards else 1), 0, _filter_matches.size())
	var row := _filter_matches[_filter_match_index]
	select_row(row, false)
	%TimelineArea.scroll_to_row(row)


## Called by indent_events() before it applies the rows: sets each row's filter state and
## collects the matches.
func _apply_filter() -> void:
	_filter_matches.clear()
	_row_model.apply_filter(_matches_filter if is_filtering() else Callable())
	if not is_filtering():
		return
	for row in _row_model.rows:
		if row.filter == DialogicTimelineRowModel.Filter.MATCH:
			_filter_matches.append(row)
	filter_matches_changed.emit(_filter_matches.size())


func _matches_filter(event: DialogicEvent) -> bool:
	return _filter_query in event.event_name.to_lower() or _filter_query in event.to_text().to_lower()

#endregion


#region CHIP HOOKS
################################################################################

# The newest row while its chip field holds only what providers prefilled it with; see
# _refresh_fresh_prefill(). Null once the writer edits that field or adds another event this way.
var _fresh_row: DialogicTimelineRowModel.Row = null
var _fresh_property := ""
var _fresh_prefill := ""
# Rows _refit_chips() refits, from _chip_refit_from (-1 when none is queued) up to but excluding
# _chip_refit_to (_REFIT_TO_END runs to the last row).
var _chip_refit_from := -1
var _chip_refit_to := 0
const _REFIT_TO_END := 1 << 62
# The events indent_events() last laid out, in row order; see _refit_after_structural_change().
var _indented_events: Array[DialogicEvent] = []


## Places a chip in block's fields: the timeline's events as edited, and block's index among them.
## Places event's chips in the timeline; the source every block and sticky copy reads chips from.
func get_chip_context(event: DialogicEvent) -> DialogicChipContext:
	var events := _get_timeline_events()
	return DialogicChipContext.new(timeline_editor.current_resource, events, events.find(event))


func _get_timeline_events() -> Array[DialogicEvent]:
	var events: Array[DialogicEvent] = []
	for row in _row_model.rows:
		events.append(row.event)
	return events


# Starts event's chip field, empty or not, with the providers' prefill for it at at_index, before
# it is added, so the add's undo step carries it.
func _prefill_new_event(event: DialogicEvent, at_index: int) -> void:
	_fresh_row = null
	_fresh_property = ""
	if not DialogicChipRegistry.has_providers():
		return
	var property := DialogicChipRegistry.get_chip_property(event)
	if property.is_empty():
		return
	var events := _get_timeline_events()
	var index := at_index if at_index >= 0 and at_index <= events.size() else events.size()
	events.insert(index, event)
	var prefill := DialogicChipRegistry.get_new_event_prefill(event, DialogicChipContext.new(timeline_editor.current_resource, events, index))
	var value := str(event.get(property))
	event.set(property, prefill + value)
	if value.is_empty():
		_fresh_property = property
		_fresh_prefill = prefill


# A change to the fresh block's other fields (e.g. the speaker picked after Ctrl+T) asks the
# providers again, replacing their prefill. Editing the chip field itself ends freshness.
# Providers are asked with the field empty, as for a new event: asked with their own prefill in
# it, one that declines a field already holding a cue would take the prefill back, and this
# handler's own set_property() would put it back, recursing without end.
func _refresh_fresh_prefill(block: DialogicEventBlock) -> void:
	if _fresh_row == null or block.row != _fresh_row:
		return
	if str(block.resource.get(_fresh_property)) != _fresh_prefill:
		_fresh_row = null
		return
	block.resource.set(_fresh_property, "")
	var prefill := DialogicChipRegistry.get_new_event_prefill(block.resource, get_chip_context(block.resource))
	block.resource.set(_fresh_property, _fresh_prefill)
	if prefill == _fresh_prefill:
		return
	_fresh_prefill = prefill
	block.set_property(_fresh_property, prefill)
	var field := block.get_field_node(_fresh_property) as DialogicVisualEditorField
	if field:
		field.set_value(prefill)
	# The writer types next: after the speaker pick, the line's text, after the inserted chip.
	# Deferred, so the closing speaker picker can't take focus back.
	if field is DialogicVisualEditorFieldTextMultiline and not prefill.is_empty():
		_focus_text_end.call_deferred(field)


func _focus_text_end(field: DialogicVisualEditorFieldTextMultiline) -> void:
	if not is_instance_valid(field):
		return
	var edit := field as Node as TextEdit
	edit.grab_focus()
	var last_line := edit.get_line_count() - 1
	edit.set_caret_line(last_line)
	edit.set_caret_column(edit.get_line(last_line).length())


# Refits the chips of block and every later row once this frame's edits are done: providers
# describe a chip from its row and the rows before it (e.g. a beat names the last speaker).
func _queue_chip_refit(block: DialogicEventBlock) -> void:
	_queue_chip_refit_rows(get_entry_index(block), _REFIT_TO_END)


func _queue_chip_refit_rows(from: int, to: int) -> void:
	if _chip_refit_from < 0:
		_refit_chips.call_deferred()
		_chip_refit_from = from
		_chip_refit_to = to
	else:
		_chip_refit_from = mini(_chip_refit_from, from)
		_chip_refit_to = maxi(_chip_refit_to, to)


# An add, move, delete, paste or undo changes the span between the rows shared with the last
# layout (common prefix and suffix). That span is always refit. Later rows are refit too only when
# an event entering or leaving the span affects chip context (e.g. a Join that casts who a camera
# frames), so a plain line costs its own rows. Folds and filters keep the rows and refit nothing;
# loading builds chips fresh.
func _refit_after_structural_change() -> void:
	var events: Array[DialogicEvent] = []
	for row in _row_model.rows:
		events.append(row.event)
	if not _building_timeline:
		var shared := mini(events.size(), _indented_events.size())
		var first := 0
		while first < shared and events[first] == _indented_events[first]:
			first += 1
		var suffix := 0
		while suffix < shared - first \
				and events[-1 - suffix] == _indented_events[-1 - suffix]:
			suffix += 1
		var new_end := events.size() - suffix
		var old_end := _indented_events.size() - suffix
		var downstream := false
		for index in range(first, new_end):
			downstream = downstream or DialogicChipRegistry.affects_chip_context(events[index])
		for index in range(first, old_end):
			downstream = downstream or DialogicChipRegistry.affects_chip_context(_indented_events[index])
		if downstream:
			_queue_chip_refit_rows(first, _REFIT_TO_END)
		elif first < new_end:
			_queue_chip_refit_rows(first, new_end)
	_indented_events = events


func _refit_chips() -> void:
	if _chip_refit_from < 0:
		return
	# Rows never built predict from their own chip layout, which the same context change outdates.
	for index in range(_chip_refit_from, mini(_chip_refit_to, _row_model.rows.size())):
		row_metrics.forget_chip_layout(_row_model.rows[index])
		row_metrics.forget_row_span(_row_model.rows[index])
		_row_model.mark_for_prediction(_row_model.rows[index])
	_queue_settle()
	for index in range(_chip_refit_from, mini(_chip_refit_to, _row_model.rows.size())):
		var block := _row_model.rows[index].entry as DialogicEventBlock
		if block:
			block.refit_chips()
	%StickyHeaders.forget_preview_lines()
	_chip_refit_from = -1


# Adds the events the chip's provider wants before block, in one undo step that also restores
# the field's text. Runs inside the field's edit, while the resource still holds the old text.
func _on_chip_applied(shortcode: String, property_name: String, block: DialogicEventBlock) -> void:
	var texts: Array = []
	for event in DialogicChipRegistry.get_events_before(shortcode, get_chip_context(block.resource)):
		if event.can_contain_events:
			push_error("[Dialogic] A chip provider returned a '%s' event to add before a cue; only single-row events can be." % event.event_name)
			continue
		texts.append(event._store_as_string())
	if texts.is_empty():
		return
	var field := block.get_field_node(property_name) as DialogicVisualEditorFieldTextMultiline
	var at_index := get_entry_index(block)
	TimelineUndoRedo.create_action("[D] Add events before a cue.")
	TimelineUndoRedo.add_do_method(add_events_at_index.bind(texts, at_index))
	TimelineUndoRedo.add_do_method(_set_chip_text.bind(at_index + texts.size(), property_name, field.chips.get_raw_text()))
	TimelineUndoRedo.add_undo_method(delete_events_at_index.bind(at_index, texts.size()))
	TimelineUndoRedo.add_undo_method(_set_chip_text.bind(at_index, property_name, block.resource.get(property_name)))
	TimelineUndoRedo.commit_action()
	field.chips.tie_applied_chip(_undo_events_before_chip.bind(TimelineUndoRedo.get_version()))


# Ctrl+Z in the chip's field undoes the events added before it too, while that is still the
# timeline's latest step.
func _undo_events_before_chip(version: int) -> void:
	if TimelineUndoRedo.get_version() != version:
		return
	TimelineUndoRedo.undo()
	indent_events()


# Sets the chip field of the event at row index, leaving a built field that already shows raw
# untouched so its caret stays.
func _set_chip_text(index: int, property_name: String, raw: String) -> void:
	var block := _row_model.rows[index].entry as DialogicEventBlock
	if block == null:
		_set_row_property(index, property_name, raw)
		return
	block.set_property(property_name, raw)
	var field := block.get_field_node(property_name) as DialogicVisualEditorFieldTextMultiline
	if field and field.chips.get_raw_text() != raw:
		field.set_value(raw)

#endregion


#region SEARCH
################################################################################

## One match of the search in a Text event's text, in the raw text the resource holds.
class SearchMatch:
	extends RefCounted
	var row: DialogicTimelineRowModel.Row
	var line: int
	var column: int
	## Position in the whole text, for replacing.
	var offset: int

	func _init(match_row: DialogicTimelineRowModel.Row, match_line: int, match_column: int, match_offset: int) -> void:
		row = match_row
		line = match_line
		column = match_column
		offset = match_offset


## A claimed chip stands in the searched text as one placeholder, as it shows in its field.
const _SEARCH_CHIP_PLACEHOLDER := ""

# The search's matches in timeline order; see _search_timeline().
var _search_matches: Array[SearchMatch] = []
# The match navigation last selected, or -1.
var _search_index := -1
var _search_text := ""
var _search_flags := 0


## Finds search_text in every Text event's text, read from the events, so rows never built are
## searched too. Returns whether anything matched. Selects the first match from the focused field
## or the selection; the same search run again (after a replace) keeps a current match whose row
## still has focus or selection.
func _search_timeline(search_text:String, match_case := false, whole_words := false) -> bool:
	var flags := (TextEdit.SEARCH_MATCH_CASE if match_case else 0) | (TextEdit.SEARCH_WHOLE_WORDS if whole_words else 0)
	var rerun := search_text == _search_text and flags == _search_flags
	_search_text = search_text
	_search_flags = flags
	if rerun:
		_refresh_search()
	else:
		_search_index = -1
		_collect_search_matches()
	for row in _row_model.rows:
		if row.entry and row.event is DialogicTextEvent:
			_highlight_search(row.entry as DialogicEventBlock)

	var current := _get_current_match()
	if current == null or not _is_search_anchor(current.row):
		_search_index = -1
		search_navigate(false)
	return not _search_matches.is_empty()


func _collect_search_matches() -> void:
	_search_matches.clear()
	for row in _row_model.rows:
		_search_matches.append_array(_find_row_matches(row))


func _find_row_matches(row: DialogicTimelineRowModel.Row) -> Array[SearchMatch]:
	var found_matches: Array[SearchMatch] = []
	if _search_text.is_empty() or not row.event is DialogicTextEvent:
		return found_matches
	for found in find_search_matches(row.event.text, _search_text, _search_flags):
		found_matches.append(SearchMatch.new(row, found.y, found.x, found.z))
	return found_matches


# Re-finds the search after rows were added, removed or moved, so no match holds a row that left
# the model or a stale index. The current match stays current while its row and offset still match.
func _refresh_search() -> void:
	if _search_text.is_empty():
		return
	var current := _get_current_match()
	_collect_search_matches()
	_restore_current_match(current)


# Re-finds row's matches in place among the others, after its text changed.
func _refresh_search_row(row: DialogicTimelineRowModel.Row) -> void:
	if _search_text.is_empty() or _row_model.get_row(row.event) != row:
		return
	var current := _get_current_match()
	var others: Array[SearchMatch] = []
	var at := 0
	for found in _search_matches:
		if found.row == row:
			continue
		if found.row.index < row.index:
			at += 1
		others.append(found)
	var fresh := _find_row_matches(row)
	for index in fresh.size():
		others.insert(at + index, fresh[index])
	_search_matches = others
	_restore_current_match(current)


func _get_current_match() -> SearchMatch:
	return _search_matches[_search_index] if _search_index >= 0 and _search_index < _search_matches.size() else null


func _restore_current_match(current: SearchMatch) -> void:
	_search_index = -1
	if current == null:
		return
	for index in _search_matches.size():
		var found := _search_matches[index]
		if found.row == current.row and found.offset == current.offset:
			_search_index = index
			return


# Whether found's row left the model after the search ran.
func _is_stale_match(found: SearchMatch) -> bool:
	return _row_model.get_row(found.row.event) != found.row


# Whether row is where the user is: the focused field's row, else a selected row.
func _is_search_anchor(row: DialogicTimelineRowModel.Row) -> bool:
	var focus_row := _get_focused_field_row()
	return focus_row == row if focus_row else row.selected


func _get_focused_field_row() -> DialogicTimelineRowModel.Row:
	var focus := get_viewport().gui_get_focus_owner() as DialogicVisualEditorField
	if focus and focus.event_resource:
		return _row_model.get_row(focus.event_resource)
	return null


## Each match of search_text in raw as Vector3i(column, line, offset in raw), in order, with
## TextEdit.search()'s flags and semantics, as raw's field shows it: a chip a provider claims is a
## placeholder there, so no match spans one and a chip never borders a whole word.
static func find_search_matches(raw: String, search_text: String, flags: int) -> Array[Vector3i]:
	var found: Array[Vector3i] = []
	if search_text.is_empty():
		return found
	# Text already holding placeholder characters shows without chips; see DialogicChipEditing.
	var has_chips := DialogicChipEditing.strip_placeholders(raw) == raw
	var line_start := 0
	var lines := raw.split("\n")
	for line_index in lines.size():
		var line := lines[line_index]
		var shown := line
		# Where each chip's placeholder sits in shown, and how much longer its shortcode is.
		var chips: Array[Vector2i] = []
		if has_chips:
			shown = ""
			var from := 0
			for shortcode in DialogicChipRegistry.shortcode_regex.search_all(line):
				if DialogicChipRegistry.get_provider(shortcode.get_string("command")) == null:
					continue
				shown += line.substr(from, shortcode.get_start() - from)
				chips.append(Vector2i(shown.length(), shortcode.get_end() - shortcode.get_start() - 1))
				shown += _SEARCH_CHIP_PLACEHOLDER
				from = shortcode.get_end()
			shown += line.substr(from)
		var column := 0
		while true:
			var at := shown.find(search_text, column) if flags & TextEdit.SEARCH_MATCH_CASE else shown.findn(search_text, column)
			if at == -1:
				break
			if flags & TextEdit.SEARCH_WHOLE_WORDS and not _is_whole_word(shown, at, search_text.length()):
				column = at + 1
				continue
			var raw_column := at
			for chip in chips:
				if chip.x < at:
					raw_column += chip.y
			found.append(Vector3i(raw_column, line_index, line_start + raw_column))
			column = at + search_text.length()
		line_start += line.length() + 1
	return found


# TextEdit's whole-word test: the characters around the match are symbols or the line's ends.
static func _is_whole_word(text: String, at: int, length: int) -> bool:
	if at > 0 and not _is_symbol(text.unicode_at(at - 1)):
		return false
	return at + length >= text.length() or _is_symbol(text.unicode_at(at + length))


# Godot's is_symbol(), which TextEdit's whole-word search uses.
static func _is_symbol(c: int) -> bool:
	return c != 0x5F and (c >= 0x21 and c <= 0x2F or c >= 0x3A and c <= 0x40 or c >= 0x5B and c <= 0x60 \
			or c >= 0x7B and c <= 0x7E or c == 0x09 or c == 0x20)


# Highlights the search in block's text field, as a Text block is built or searched.
func _highlight_search(block: DialogicEventBlock) -> void:
	if not block.resource is DialogicTextEvent:
		return
	var field := block.get_field_node("text") as TextEdit
	if field == null:
		return
	field.deselect()
	field.set_search_text(_search_text)
	field.set_search_flags(_search_flags)
	field.queue_redraw()


func _search_navigate_down() -> void:
	search_navigate(false)


func _search_navigate_up() -> void:
	search_navigate(true)


## Selects the next match, or with navigate_up the previous, wrapping around, and shows it (see
## _select_search_match()). Matches the filter hides are skipped while it runs.
func search_navigate(navigate_up := false) -> void:
	if _search_matches.any(_is_stale_match):
		_refresh_search()
	if _search_matches.is_empty():
		return
	var count := _search_matches.size()
	var index := _get_next_search_index(navigate_up)
	for attempt in count:
		if _search_matches[index].row.filter != DialogicTimelineRowModel.Filter.OUT:
			_search_index = index
			_select_search_match(_search_matches[index])
			return
		index = wrapi(index + (-1 if navigate_up else 1), 0, count)


# Reveals found's row out of collapsed branches and folded groups, selects it and jumps to it unless
# it shows (see DialogicTimelineArea.shows_row()), then opens its text field and selects the match.
func _select_search_match(found: SearchMatch) -> void:
	_reveal_row(found.row)
	if not found.row.selected:
		select_row(found.row, false)
	if not %TimelineArea.shows_row(found.row):
		%TimelineArea.jump_to_row(found.row)
	var block := ensure_entry(found.row) as DialogicEventBlock
	# A block built collapsed may not have built its body yet.
	if block.get_field_node("text") == null:
		block.build_editor(false, true)
	var field := block.get_field_node("text") as DialogicVisualEditorFieldTextMultiline
	block.reveal_field(field)
	var from := field.chips.get_buffer_column(found.line, found.column)
	var to := field.chips.get_buffer_column(found.line, found.column + _search_text.length())
	field.select.call_deferred(found.line, from, found.line, to)


# Steps on from the current match while its row has focus or selection (_is_search_anchor()).
# Otherwise starts at the focused field's row, or the selected row: its first match going down,
# its last going up, else the next one around in that direction.
func _get_next_search_index(navigate_up: bool) -> int:
	var count := _search_matches.size()
	var current := _get_current_match()
	if current and _is_search_anchor(current.row):
		return wrapi(_search_index + (-1 if navigate_up else 1), 0, count)
	var anchor := 0
	var focus_row := _get_focused_field_row()
	if focus_row:
		anchor = focus_row.index
	elif _row_model.get_selected():
		anchor = _row_model.get_selected()[0].index
	if navigate_up:
		for index in range(count - 1, -1, -1):
			if _search_matches[index].row.index <= anchor:
				return index
		return count - 1
	for index in count:
		if _search_matches[index].row.index >= anchor:
			return index
	return 0


## Replaces the current match, in one undo step, then selects the next match past the replacement,
## so a replacement holding the search text isn't matched again. Without a current match where the
## user is (_is_search_anchor()), replaces the next one from there.
func replace(replace_text:String) -> void:
	var current := _get_current_match()
	if current == null or _is_stale_match(current) or not _is_search_anchor(current.row):
		_search_index = -1
		search_navigate(false)
		current = _get_current_match()
	if current == null:
		return
	var row := current.row
	var resume := current.offset + replace_text.length()
	_replace_matches([current], replace_text, "[D] Replace text.")
	# _replace_matches() refreshed row's matches; the next is later in row, else in a later row.
	_search_index = -1
	for index in _search_matches.size():
		var found := _search_matches[index]
		if found.row.index > row.index or found.row == row and found.offset >= resume:
			_search_index = index
			break
	if _search_index < 0 and not _search_matches.is_empty():
		_search_index = 0
	var next := _get_current_match()
	if next:
		_select_search_match(next)
	timeline_editor.replace_in_timeline()


## Replaces every match, in one undo step.
func replace_all(replace_text:String) -> void:
	if _search_matches.is_empty():
		return
	_replace_matches(_search_matches.duplicate(), replace_text, "[D] Replace all.")
	timeline_editor.replace_in_timeline()


# Writes the replacements into the Text events' text through _set_row_property(), which refreshes
# built blocks; matches are in timeline order. Text edited since the search, and rows that left the
# timeline since, are left alone.
func _replace_matches(matches: Array[SearchMatch], replace_text: String, action_name: String) -> void:
	var old_texts: Dictionary[int, String] = {}
	var new_texts: Dictionary[int, String] = {}
	# Last first, so each replacement leaves the offsets before it valid.
	for index in range(matches.size() - 1, -1, -1):
		var found := matches[index]
		if _is_stale_match(found):
			continue
		var row_index := found.row.index
		if not old_texts.has(row_index):
			old_texts[row_index] = found.row.event.text
			new_texts[row_index] = old_texts[row_index]
		var text := new_texts[row_index]
		var matched := text.substr(found.offset, _search_text.length())
		var same := matched == _search_text if _search_flags & TextEdit.SEARCH_MATCH_CASE else matched.nocasecmp_to(_search_text) == 0
		if not same:
			push_warning("[Dialogic] Text changed since the search; search again to replace it.")
			continue
		new_texts[row_index] = text.left(found.offset) + replace_text + text.substr(found.offset + _search_text.length())
	TimelineUndoRedo.create_action(action_name)
	for row_index in new_texts:
		TimelineUndoRedo.add_do_method(_set_row_property.bind(row_index, "text", new_texts[row_index]))
		TimelineUndoRedo.add_undo_method(_set_row_property.bind(row_index, "text", old_texts[row_index]))
	TimelineUndoRedo.commit_action()

#endregion


## False when an indexer removed the Character event (DialogicIndexer._get_removed_events()),
## so the shortcuts and a character drop don't add an event the project doesn't parse.
func _is_character_event_cached() -> bool:
	return DialogicResourceUtil.get_event_cache().any(
		func(event: DialogicEvent) -> bool: return event is DialogicCharacterEvent
	)
