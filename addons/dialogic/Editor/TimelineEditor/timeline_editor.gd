@tool
extends DialogicEditor

## Editor that holds both the visual and the text timeline editors.

# references
enum EditorMode {VISUAL, TEXT}

var current_editor_mode := EditorMode.VISUAL
var play_timeline_button: Button = null
## The timeline's identifier, moved into the Dialogic toolbar as its leftmost element.
@onready var timeline_title: Label = %TimelineName
## Settings and shortcuts; _show_editor_mode() moves it into the active mode's slot.
var mode_bar: DialogicTimelineModeBar = null
## Switches between the visual and text editors, in the toolbar right of play_timeline_button.
var mode_switch: DialogicTimelineModeSwitch = null
## One toolbar button per DialogicChipRegistry.get_timeline_actions(), beside play_timeline_button.
var timeline_action_buttons: Array[Button] = []
## Parts the START timeline actions from play_timeline_button; shown while there are any.
var _start_actions_separator: VSeparator = null
## Collapse all, Expand all and the separator after them, right of timeline_title; visual mode only.
var collapse_controls: Array[Control] = []


## Overwrite. Register to the editor manager in here.
func _register() -> void:
	resource_unsaved.connect(_on_resource_unsaved)
	resource_saved.connect(_on_resource_saved)

	# register editor
	editors_manager.register_resource_editor('dtl', self)
	# add timeline button
	var add_timeline_button: Button = editors_manager.add_button(
		load("res://addons/dialogic/Editor/Images/Toolbar/add-timeline.svg"),
		"",
		"New Timeline",
		self, editors_manager.ButtonPlacement.SIDEBAR_LEFT_OF_FILTER)
	add_timeline_button.pressed.connect(_on_create_timeline_button_pressed)
	add_timeline_button.shortcut = Shortcut.new()
	add_timeline_button.shortcut.events.append(InputEventKey.new())
	add_timeline_button.shortcut.events[0].keycode = KEY_1
	add_timeline_button.shortcut.events[0].ctrl_pressed = true
	add_timeline_button.shortcut.events[0].command_or_control_autoremap = true

	# Added first, so the title leads the toolbar.
	editors_manager.toolbar.add_control(timeline_title)
	visibility_changed.connect(_update_title)

	# play timeline button
	# Icon-only like every timeline toolbar button; the name is in the tooltip.
	play_timeline_button = editors_manager.add_button(
		get_theme_icon("PlayScene", "EditorIcons"),
		"",
		"Play Timeline {0}".format(["(Command+B)" if OS.get_name() == "macOS" else "(CTRL+F6)"]),
		self,
		editors_manager.ButtonPlacement.TOOLBAR_MAIN)
	play_timeline_button.pressed.connect(play_timeline)
	editors_manager.toolbar.add_control(mode_switch)
	# Like the title, the switch shows only beside this editor.
	visibility_changed.connect(func() -> void: mode_switch.visible = visible)
	mode_switch.visible = visible
	_add_timeline_action_buttons()
	_add_collapse_buttons()

	#play_timeline_button.tooltip_text = "Play the current timeline (CTRL+F5)"
	#if OS.get_name() == "macOS":
		#play_timeline_button.tooltip_text = "Play the current timeline (Command+B)"

	%VisualEditor.load_event_buttons()

	current_editor_mode = DialogicUtil.get_editor_setting('timeline_editor_mode', 0)

	_show_editor_mode()

	$NoTimelineScreen.show()
	_update_title()


func _get_title() -> String:
	return "Timeline"


func _get_icon() -> Texture:
	return preload("uid://j7ym07anlusi")


## If this editor supports editing resources, load them here (overwrite in subclass)
func _open_resource(resource:Resource) -> void:
	current_resource = resource
	current_resource_state = ResourceStates.SAVED
	match current_editor_mode:
		EditorMode.VISUAL:
			%VisualEditor.load_timeline(current_resource)
		EditorMode.TEXT:
			%TextEditor.load_timeline(current_resource)
	$NoTimelineScreen.hide()
	_update_title()
	_update_action_labels()


## If this editor supports editing resources, save them here (overwrite in subclass)
func _save() -> void:
	match current_editor_mode:
		EditorMode.VISUAL:
			%VisualEditor.save_timeline()
		EditorMode.TEXT:
			%TextEditor.save_timeline()


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var keycode := KEY_F6
		if OS.get_name() == "macOS":
			keycode = KEY_B
		if event.keycode == keycode and event.pressed:
			if Input.is_key_pressed(KEY_CTRL):
				play_timeline()

		if event.keycode == KEY_F and event.pressed:
			if Input.is_key_pressed(KEY_CTRL):
				if is_ancestor_of(get_viewport().gui_get_focus_owner()):
					# The visual editor filters; the text editor keeps find.
					if current_editor_mode == EditorMode.VISUAL:
						%FilterBar.open()
					else:
						search_timeline()

		if event.keycode == KEY_R and event.pressed:
			if Input.is_key_pressed(KEY_CTRL):
				if is_ancestor_of(get_viewport().gui_get_focus_owner()):
					replace_in_timeline(true)

## Method to play the current timeline. Connected to the button in the sidebar.
func play_timeline(index := -1) -> void:
	_save()

	# Save the current opened timeline
	DialogicUtil.set_editor_setting('current_timeline_path', current_resource.resource_path)
	DialogicUtil.set_editor_setting('play_from_index', index)
	EditorInterface.play_custom_scene("res://addons/dialogic/Editor/TimelineEditor/test_timeline_scene.tscn")


## Method to switch from visual to text editor (and vice versa). Connected to the button in the sidebar.
func toggle_editor_mode() -> void:
	match current_editor_mode:
		EditorMode.VISUAL:
			current_editor_mode = EditorMode.TEXT
			if %VisualEditor.is_loading_timeline():
				%VisualEditor.cancel_loading()
			else:
				%VisualEditor.save_timeline()
			_show_editor_mode()
			%TextEditor.load_timeline(current_resource)
			_on_search_text_changed(%Search.text)
		EditorMode.TEXT:
			_on_search_text_changed.bind("")
			current_editor_mode = EditorMode.VISUAL
			%TextEditor.save_timeline()
			%VisualEditor.load_timeline(current_resource)
			_show_editor_mode()
			if not %VisualEditor.timeline_loaded.is_connected(_on_search_text_changed):
				%VisualEditor.timeline_loaded.connect(_on_search_text_changed.bind(%Search.text), CONNECT_ONE_SHOT)
	DialogicUtil.set_editor_setting('timeline_editor_mode', current_editor_mode)


## Shows the current mode's editor and moves mode_bar into its slot: the palette's bottom in visual
## mode, a column of the palette's width beside the text editor in text mode.
func _show_editor_mode() -> void:
	var is_visual := current_editor_mode == EditorMode.VISUAL
	if not is_visual and %FilterBar.visible:
		%FilterBar.close()
	if not is_visual and %VisualEditor.visible:
		# Read before hiding: a hidden palette has no width.
		%TextModeBarSlot.custom_minimum_size.x = %VisualEditor.mode_bar_slot.size.x
	%VisualEditor.visible = is_visual
	%TextModeRow.visible = not is_visual
	%TextEditor.visible = not is_visual
	var slot: Control = %VisualEditor.mode_bar_slot if is_visual else %TextModeBarSlot
	if mode_bar.get_parent():
		mode_bar.get_parent().remove_child(mode_bar)
	slot.add_child(mode_bar)
	mode_bar.show_mode(is_visual)
	mode_switch.show_mode(is_visual)
	# The palette lists labels in visual mode.
	editors_manager.sidebar.set_content_list_enabled(not is_visual)
	_update_collapse_controls()


## The title shows only beside this editor, like the toolbar buttons, and marks unsaved changes.
## Play and the timeline actions need an open timeline.
func _update_title() -> void:
	play_timeline_button.disabled = current_resource == null
	for button in timeline_action_buttons:
		button.visible = visible
		button.disabled = current_resource == null
	if _start_actions_separator:
		_start_actions_separator.visible = visible
	timeline_title.visible = visible and current_resource != null
	if current_resource == null:
		return
	var unsaved := current_resource_state == ResourceStates.UNSAVED
	timeline_title.text = current_resource.get_identifier() + ("(*)" if unsaved else "")


## Icon-only: the label leads the tooltip.
func _add_timeline_action_buttons() -> void:
	var start_count := 0
	var after_play_count := 0
	for action in DialogicChipRegistry.get_timeline_actions():
		var tooltip := action.label if action.tooltip.is_empty() else "%s
%s" % [action.label, action.tooltip]
		var button: Button = editors_manager.add_button(action.icon, "" if action.icon else action.label, tooltip, self)
		if action.icon_color != Color.WHITE:
			for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
				button.add_theme_color_override(state, action.icon_color)
		var toolbar_row := button.get_parent()
		if action.placement == DialogicTimelineAction.Placement.START:
			toolbar_row.move_child(button, timeline_title.get_index() + 1 + start_count)
			start_count += 1
		else:
			toolbar_row.move_child(button, play_timeline_button.get_index() + 1 + after_play_count)
			after_play_count += 1
		button.pressed.connect(_run_timeline_action.bind(action))
		if action.status.is_valid():
			button.mouse_entered.connect(_update_action_tooltip.bind(button, action, tooltip))
		timeline_action_buttons.append(button)
	if start_count > 0:
		_start_actions_separator = VSeparator.new()
		editors_manager.toolbar.add_control(_start_actions_separator)
		_start_actions_separator.get_parent().move_child(_start_actions_separator,
				timeline_title.get_index() + 1 + start_count)


## Fork-owned, so they follow the title ahead of every timeline action, START ones included.
func _add_collapse_buttons() -> void:
	var collapse: Button = editors_manager.add_button(get_theme_icon("CollapseTree", "EditorIcons"), "", "Collapse all", self)
	collapse.pressed.connect(func() -> void: %VisualEditor.collapse_all(true))
	var expand: Button = editors_manager.add_button(get_theme_icon("ExpandTree", "EditorIcons"), "", "Expand all", self)
	expand.pressed.connect(func() -> void: %VisualEditor.collapse_all(false))
	var separator := VSeparator.new()
	editors_manager.toolbar.add_control(separator)
	collapse_controls.assign([collapse, expand, separator])
	for i in collapse_controls.size():
		collapse_controls[i].get_parent().move_child(collapse_controls[i], timeline_title.get_index() + 1 + i)
	visibility_changed.connect(_update_collapse_controls)


func _update_collapse_controls() -> void:
	for control in collapse_controls:
		control.visible = visible and current_editor_mode == EditorMode.VISUAL


## Saves first, so the action reads what the writer sees.
func _run_timeline_action(action: DialogicTimelineAction) -> void:
	if current_resource == null:
		return
	var selected_event_index := get_selected_event_index()
	_save()
	var timeline := current_resource
	await action.run.call(timeline, selected_event_index)
	if action.changes_timeline and current_resource == timeline:
		_open_resource(timeline)
	_update_action_labels()


# Buttons follow DialogicChipRegistry.get_timeline_actions() in order.
func _update_action_labels() -> void:
	if current_resource == null:
		return
	var actions := DialogicChipRegistry.get_timeline_actions()
	for index in mini(actions.size(), timeline_action_buttons.size()):
		var action := actions[index]
		if action.icon or not action.label_source.is_valid():
			continue
		var text: String = action.label_source.call(current_resource)
		timeline_action_buttons[index].text = action.label if text.is_empty() else text


func _update_action_tooltip(button: Button, action: DialogicTimelineAction, tooltip: String) -> void:
	var status: String = action.status.call(current_resource) if current_resource else ""
	button.tooltip_text = tooltip if status.is_empty() else "%s
%s" % [tooltip, status]


## The event "play from here" starts at in the active editor: the topmost selected event in
## the visual editor, the caret's line in the text editor; -1 when nothing is selected.
func get_selected_event_index() -> int:
	if current_editor_mode == EditorMode.VISUAL:
		return %VisualEditor.get_first_selected_index()
	return current_resource.get_index_from_text_line(
			%TextEditor.chips.get_raw_text(), %TextEditor.get_caret_line())


func _on_resource_unsaved() -> void:
	if current_resource:
		current_resource.set_meta("timeline_not_saved", true)
	_update_title()


func _on_resource_saved() -> void:
	if current_resource:
		current_resource.set_meta("timeline_not_saved", false)
	_update_title()
	_update_action_labels()


func new_timeline(path:String) -> void:
	_save()
	var new_timeline := DialogicTimeline.new()
	if not path.ends_with(".dtl"):
		path = path.trim_suffix(".")
		path += ".dtl"
	new_timeline.resource_path = path
	new_timeline.set_meta('timeline_not_saved', true)
	var err := ResourceSaver.save(new_timeline)
	EditorInterface.get_resource_filesystem().update_file(new_timeline.resource_path)
	DialogicResourceUtil.update_directory('dtl')
	editors_manager.edit_resource(new_timeline)


func update_label_cache(list:PackedStringArray) -> void:
	var timeline_directory := DialogicResourceUtil.get_timeline_directory()
	var label_directory := DialogicResourceUtil.get_label_cache()
	if current_resource != null:
		for i in timeline_directory:
			if timeline_directory[i] == current_resource.resource_path:
				label_directory[i] = list

	# also always store the current timelines labels for easy access
	label_directory[""] = list

	DialogicResourceUtil.set_label_cache(label_directory)
	editors_manager.sidebar.update_content_list()



func update_audio_channel_cache(list:PackedStringArray) -> void:
	var timeline_directory := DialogicResourceUtil.get_timeline_directory()
	var channel_directory := DialogicResourceUtil.get_audio_channel_cache()
	if current_resource != null:
		for i in timeline_directory:
			if timeline_directory[i] == current_resource.resource_path:
				channel_directory[i] = list

	# also always store the current timelines channels for easy access
	channel_directory[""] = list

	DialogicResourceUtil.set_audio_channel_cache(channel_directory)


func _ready() -> void:
	if get_parent() is SubViewport:
		return

	$NoTimelineScreen.add_theme_stylebox_override("panel", get_theme_stylebox("Background", "EditorStyles"))

	mode_switch = DialogicTimelineModeSwitch.new_from_scene()
	mode_switch.pressed.connect(toggle_editor_mode)
	%FilterBar.query_changed.connect(%VisualEditor.set_filter)
	%FilterBar.next_requested.connect(%VisualEditor.select_next_filter_match)
	%FilterBar.closed.connect(%VisualEditor.set_filter.bind(""))
	%VisualEditor.filter_matches_changed.connect(%FilterBar.set_match_count)
	mode_bar = DialogicTimelineModeBar.new_from_scene()
	mode_bar.settings_requested.connect(%VisualEditor.toggle_settings_panel)
	mode_bar.shortcuts_requested.connect(%ShortcutsPanel.open)

	%SearchClose.icon = get_theme_icon("Close", "EditorIcons")
	%SearchUp.icon = get_theme_icon("MoveUp", "EditorIcons")
	%SearchDown.icon = get_theme_icon("MoveDown", "EditorIcons")

	%ReplaceGlobal.icon = get_theme_icon("ExternalLink", "EditorIcons")

	%ProgressSection.hide()

	%SearchReplaceSection.hide()
	%SearchReplaceSection.add_theme_stylebox_override("panel", get_theme_stylebox("PanelForeground", "EditorStyles"))


func _on_create_timeline_button_pressed() -> void:
	editors_manager.show_add_resource_dialog(
			new_timeline,
			'*.dtl; DialogicTimeline',
			'Create new timeline',
			'timeline',
			)


func _clear() -> void:
	current_resource = null
	current_resource_state = ResourceStates.SAVED
	match current_editor_mode:
		EditorMode.VISUAL:
			%VisualEditor.clear_timeline_nodes()
		EditorMode.TEXT:
			%TextEditor.clear_timeline()
	$NoTimelineScreen.show()
	_update_title()


func get_current_editor() -> Node:
	if current_editor_mode == 1:
		return %TextEditor
	return %VisualEditor

#region SEARCH

func search_timeline() -> void:
	%SearchReplaceSection.show()
	%SearchSection.show()
	%ReplaceSection.hide()
	if get_viewport().gui_get_focus_owner() is TextEdit:
		if get_viewport().gui_get_focus_owner().get_selected_text():
			# Search matches the visible text, so selected chips' placeholders are left out.
			%Search.text = DialogicChipEditing.strip_placeholders(get_viewport().gui_get_focus_owner().get_selected_text())
	_on_search_text_changed(%Search.text)
	%Search.grab_focus()


func _on_close_search_pressed() -> void:
	%SearchReplaceSection.hide()
	%Search.text = ""
	_on_search_text_changed('')


func _on_search_text_changed(new_text: String) -> void:
	var editor: Node = null
	var anything_found: bool = get_current_editor()._search_timeline(new_text, %MatchCase.button_pressed, %WholeWords.button_pressed)
	if anything_found or new_text.is_empty():
		%SearchLabel.hide()
		%Search.add_theme_color_override("font_color", get_theme_color("font_color", "Editor"))
	else:
		%SearchLabel.show()
		%SearchLabel.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
		%Search.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
		%SearchLabel.text = "No Match"


func _on_search_down_pressed() -> void:
	get_current_editor()._search_navigate_down()


func _on_search_up_pressed() -> void:
	get_current_editor()._search_navigate_up()


func _on_match_case_toggled(toggled_on: bool) -> void:
	_on_search_text_changed(%Search.text)


func _on_whole_words_toggled(toggled_on: bool) -> void:
	_on_search_text_changed(%Search.text)


#endregion


#region REPLACE

func replace_in_timeline(focus_grab:=false) -> void:
	search_timeline()
	%ReplaceSection.show()
	if focus_grab:
		%ReplaceText.grab_focus()
		%ReplaceText.select_all()


func _on_replace_button_pressed() -> void:
	get_current_editor().replace(%ReplaceText.text)


func _on_replace_all_button_pressed() -> void:
	get_current_editor().replace_all(%ReplaceText.text)


func _on_replace_global_pressed() -> void:
	editors_manager.reference_manager.add_ref_change(%Search.text, %ReplaceText.text, 0, 0, [],
			%WholeWords.button_pressed, %MatchCase.button_pressed)
	editors_manager.reference_manager.open()

#endregion


#region PROGRESS

func set_progress(percentage:float, text := "") -> void:
	%ProgressSection.visible = percentage != 1

	%ProgressBar.value = percentage
	%ProgressLabel.text = text
	%ProgressLabel.visible = not text.is_empty()

#endregion
