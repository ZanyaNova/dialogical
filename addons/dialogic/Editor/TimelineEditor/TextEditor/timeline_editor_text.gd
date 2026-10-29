@tool
extends CodeEdit

## Sub-Editor that allows editing timelines in a text format.

@onready var timeline_editor := owner
@onready var code_completion_helper: Node = find_parent('EditorsManager').get_node('CodeCompletionHelper')

var label_regex := RegEx.create_from_string('label +(?<name>[^\n]+)')
## A question's name, which jumps can target as they target labels.
var question_name_regex := RegEx.create_from_string(r'(?m)^\s*\?[ \t]+(?<name>[^|\[\n]*[^|\[\s])')
var channel_regex := RegEx.create_from_string(r'audio +(?<channel>[\w-]{2,}|[\w]+)')

## Shows provider-claimed shortcodes as chips; every read of the text goes through it.
var chips: DialogicChipEditing

# The text parsed into events, placing chips for their providers; null until next needed.
var _chip_timeline: DialogicTimeline = null
var _chip_events: Array[DialogicEvent] = []
# The blank line Enter just made, while the caret stays on it; its event, once typed, gets the
# providers' prefill when Enter finishes it. -1 when there is none.
var _fresh_line := -1

func _ready() -> void:
	chips = DialogicChipEditing.new(self)
	chips.context_source = _get_chip_context
	chips.chip_applied.connect(_on_chip_applied)
	caret_changed.connect(_on_caret_line_check)
	if get_parent() is SubViewport or owner.get_parent() is SubViewport:
		return

	await find_parent('EditorView').ready
	syntax_highlighter = code_completion_helper.syntax_highlighter
	timeline_editor.editors_manager.sidebar.content_item_activated.connect(_on_content_item_clicked)

	get_menu().add_icon_item(get_theme_icon("PlayStart", "EditorIcons"), "Play from here", 42)
	get_menu().id_pressed.connect(_on_context_menu_id_pressed)

	add_comment_delimiter("#", "", true)

func _on_text_editor_text_changed() -> void:
	if not chips.consume_text_change():
		return
	timeline_editor.current_resource_state = DialogicEditor.ResourceStates.UNSAVED
	request_code_completion(true)
	$UpdateTimer.start()


func clear_timeline() -> void:
	text = ''
	update_content_list()


func load_timeline(timeline:DialogicTimeline) -> void:
	clear_timeline()

	var raw := timeline.as_text()
	_parse_chip_timeline(raw)
	chips.set_raw_text(raw)

	timeline_editor.current_resource.set_meta("timeline_not_saved", false)
	clear_undo_history()

	await get_tree().process_frame
	update_content_list()


func save_timeline() -> void:
	if !timeline_editor.current_resource:
		return
	if chips.has_unknown_chips():
		push_error("[Dialogic] Timeline '%s' not saved: its text holds chips whose shortcodes were lost. Reopen it." % timeline_editor.current_resource.resource_path)
		return

	var text_array: Array = text_timeline_to_array(chips.get_raw_text())

	timeline_editor.current_resource.events = text_array
	timeline_editor.current_resource.events_processed = false
	ResourceSaver.save(timeline_editor.current_resource, timeline_editor.current_resource.resource_path)

	timeline_editor.current_resource.set_meta("timeline_not_saved", false)
	timeline_editor.current_resource_state = DialogicEditor.ResourceStates.SAVED
	# Only a timeline made outside Dialogic's dialogs is unregistered; the scan walks all of res://.
	if DialogicResourceUtil.get_unique_identifier_by_path(timeline_editor.current_resource.resource_path).is_empty():
		DialogicResourceUtil.update_directory('dtl')


func text_timeline_to_array(orig_text:String) -> Array:
	# Parse the lines down into an array
	var events := []

	var lines := orig_text.split('\n', true)
	var idx := -1

	while idx < len(lines)-1:
		idx += 1
		var line: String = lines[idx]
		#var line_stripped: String = line.strip_edges(true, true)
		events.append(line)

	return events


################################################################################
## 					HELPFUL EDITOR FUNCTIONALITY
################################################################################

func _on_context_menu_id_pressed(id:int) -> void:
	if id == 42:
		play_from_here()


func play_from_here() -> void:
	timeline_editor.play_timeline(timeline_editor.current_resource.get_index_from_text_line(chips.get_raw_text(), get_caret_line()))


func _gui_input(event):
	if not event is InputEventKey: return
	if not event.is_pressed(): return
	match event.as_text():
		# Ctrl+Slash wraps the selection in a reveal tag (DialogicRevealTagMenu).
		"Ctrl+K", "Ctrl+NumberSign":
			toggle_comment()
		"Alt+Up":
			move_lines_up()
		"Alt+Down":
			move_lines_down()

		"Ctrl+Shift+D", "Ctrl+D":
			duplicate_lines()

		"Ctrl+Shift+F6" when OS.get_name() != "macOS": # Play from here
			play_from_here()
			get_viewport().set_input_as_handled()
		"Ctrl+Shift+B" when OS.get_name() == "macOS": # Play from here
			play_from_here()
			get_viewport().set_input_as_handled()
		"Enter":
			if get_code_completion_options():
				return
			begin_complex_operation()
			_prefill_finished_line()
			for caret in range(get_caret_count()):
				var line := get_line(get_caret_line(caret)).strip_edges()
				var event_res := DialogicTimeline.event_from_string(line, DialogicResourceUtil.get_event_cache())
				var indent_format: String = timeline_editor.current_resource.indent_format
				if event_res.can_contain_events:
					insert_text_at_caret("\n"+indent_format.repeat(get_indent_level(get_caret_line(caret))/4+1), caret)
				else:
					insert_text_at_caret("\n"+indent_format.repeat(get_indent_level(get_caret_line(caret))/4), caret)
			end_complex_operation()
			var made := get_caret_line()
			_fresh_line = made if get_caret_count() == 1 and get_line(made).strip_edges().is_empty() else -1
		_:
			return
	get_viewport().set_input_as_handled()


# Toggle the selected lines as comments
func toggle_comment() -> void:
	begin_complex_operation()

	var comment_delimiter: String = delimiter_comments[0]
	var is_first_line: bool = true
	var will_comment: bool = true
	var selections: Array = []
	var line_offsets: Dictionary = {}

	for caret_index: int in range(0, get_caret_count()):
		var from_line: int = get_caret_line(caret_index)
		var from_column: int = get_caret_column(caret_index)
		var to_line: int = get_caret_line(caret_index)
		var to_column: int = get_caret_column(caret_index)

		if has_selection(caret_index):
			#from_line = get_selection_from_line(caret_index)
			to_line = get_selection_to_line(caret_index)
			from_column = get_selection_from_column(caret_index)
			to_column = get_selection_to_column(caret_index)

		selections.append({
			from_line = from_line,
			from_column = from_column,
			to_line = to_line,
			to_column = to_column
		})

		for line_number: int in range(from_line, to_line + 1):
			if line_offsets.has(line_number): continue

			var line_text: String = get_line(line_number)

			# The first line determines if we are commenting or uncommentingg
			if is_first_line:
				is_first_line = false
				will_comment = not line_text.strip_edges().begins_with(comment_delimiter)

			# Only comment/uncomment if the current line needs to
			if will_comment:
				set_line(line_number, comment_delimiter + line_text)
				line_offsets[line_number] = 1
			elif line_text.begins_with(comment_delimiter):
				set_line(line_number, line_text.substr(comment_delimiter.length()))
				line_offsets[line_number] = -1
			else:
				line_offsets[line_number] = 0

	for caret_index: int in range(0, get_caret_count()):
		var selection: Dictionary = selections[caret_index]
		select(
			selection.from_line,
			selection.from_column + line_offsets[selection.from_line],
			selection.to_line,
			selection.to_column + line_offsets[selection.to_line],
			caret_index
		)
		set_caret_column(selection.from_column + line_offsets[selection.from_line], false, caret_index)

	end_complex_operation()

	text_set.emit()
	text_changed.emit()


func _copy(caret_index: int) -> void:
	chips.copy(caret_index)


func _cut(caret_index: int) -> void:
	chips.cut(caret_index)


func _paste(caret_index: int) -> void:
	chips.paste(caret_index)


func _get_tooltip(at_position: Vector2) -> String:
	var chip_tooltip := chips.get_tooltip(at_position)
	return chip_tooltip if not chip_tooltip.is_empty() else tooltip_text


## Allows dragging files into the editor
func _can_drop_data(_at_position:Vector2, data:Variant) -> bool:
	if typeof(data) == TYPE_DICTIONARY and 'files' in data.keys() and len(data.files) == 1:
		return true
	return false


## Allows dragging files into the editor
func _drop_data(at_position:Vector2, data:Variant) -> void:
	if typeof(data) == TYPE_DICTIONARY and 'files' in data.keys() and len(data.files) == 1:
		set_caret_column(get_line_column_at_pos(at_position).x)
		set_caret_line(get_line_column_at_pos(at_position).y)
		var result: String = data.files[0]
		var line := get_line(get_caret_line())
		if line[get_caret_column()-1] != '"':
			result = '"'+result
		if line.length() == get_caret_column() or line[get_caret_column()] != '"':
			result = result+'"'

		insert_text_at_caret(result)
		grab_focus()


func _on_update_timer_timeout() -> void:
	update_content_list()
	# Typing settled: chips are placed, described and sized against the current text again.
	_chip_timeline = null
	chips.refit()


func _get_chip_context(line: int) -> DialogicChipContext:
	if _chip_timeline == null:
		_parse_chip_timeline(chips.get_raw_text())
	return DialogicChipContext.new(timeline_editor.current_resource, _chip_events, _chip_timeline.text_lines_indexed.get(line, -1))


func _parse_chip_timeline(raw: String) -> void:
	_chip_timeline = DialogicTimeline.new()
	_chip_timeline.from_text(raw)
	_chip_timeline.process()
	_chip_events.assign(_chip_timeline.events)


#region CHIP HOOKS
################################################################################

func _on_caret_line_check() -> void:
	if get_caret_line() != _fresh_line:
		_fresh_line = -1


# Enter at the end of the fresh line: starts its event's chip field with the providers' prefill
# (see DialogicChipProvider.get_new_event_prefill()), rewriting the line from its event. Runs in
# Enter's undo step. Lines continued with "\" are left alone.
func _prefill_finished_line() -> void:
	var line := _fresh_line
	_fresh_line = -1
	if line < 0 or not DialogicChipRegistry.has_providers() or get_caret_count() != 1 or get_caret_line() != line \
			or get_caret_column() != get_line(line).length():
		return
	var raw := chips.expand(get_line(line))
	if raw.strip_edges().is_empty() or raw.ends_with("\\") or (line > 0 and get_line(line - 1).ends_with("\\")):
		return
	_chip_timeline = null
	var context := _get_chip_context(line)
	var event := context.get_event()
	if event == null:
		return
	var prefill := DialogicChipRegistry.get_new_event_prefill(event, context)
	if prefill.is_empty():
		return
	var property := DialogicChipRegistry.get_chip_property(event)
	event.set(property, prefill + str(event.get(property)))
	var indent := raw.substr(0, raw.length() - raw.strip_edges(true, false).length())
	set_line(line, indent + chips.collapse(event._store_as_string(), line))
	set_caret_column(get_line(line).length())
	_chip_timeline = null


# Adds the events the chip's provider wants as lines above the chip's event, at its indent. Runs
# inside the chip's edit, so both are one undo step.
func _on_chip_applied(shortcode: String, line: int) -> void:
	_chip_timeline = null
	var context := _get_chip_context(line)
	var events := DialogicChipRegistry.get_events_before(shortcode, context)
	if events.is_empty():
		return
	var first := line
	while first > 0 and _chip_timeline.text_lines_indexed.get(first - 1, -1) == context.event_index:
		first -= 1
	var text := get_line(first)
	var indent := text.substr(0, text.length() - text.strip_edges(true, false).length())
	var inserted := ""
	for event in events:
		inserted += indent + event._store_as_string() + "\n"
	insert_text(chips.collapse(inserted, first), first, 0)
	_chip_timeline = null

#endregion


func update_content_list() -> void:
	var raw := chips.get_raw_text()
	var labels: PackedStringArray = []
	for i in label_regex.search_all(raw):
		labels.append(i.get_string('name'))
	for i in question_name_regex.search_all(raw):
		labels.append(i.get_string('name'))
	timeline_editor.update_label_cache(labels)

	var channels: PackedStringArray = []
	for i in channel_regex.search_all(raw):
		channels.append(i.get_string('channel'))
	timeline_editor.update_audio_channel_cache(channels)


func _on_content_item_clicked(label:String) -> void:
	if label == "~ Top":
		set_caret_line(0)
		set_caret_column(0)
		adjust_viewport_to_caret()
		return

	var raw := chips.get_raw_text()
	for i in label_regex.search_all(raw) + question_name_regex.search_all(raw):
		if i.get_string('name') == label:
			set_caret_column(0)
			set_caret_line(raw.count('\n', 0, i.get_start()+1))
			center_viewport_to_caret()
			return


func _search_timeline(search_text:String, match_case := false, whole_words := false) -> bool:
	var flags := 0
	if match_case:
		flags = flags | SEARCH_MATCH_CASE
	if whole_words:
		flags = flags | SEARCH_WHOLE_WORDS
	set_meta("current_search", search_text)
	set_meta("current_search_flags", flags)

	set_search_text(search_text)
	set_search_flags(flags)
	queue_redraw()

	var result := search(search_text, flags, get_selection_from_line(), get_selection_from_column())
	if result.y != -1:
		select.call_deferred(result.y, result.x, result.y, result.x + search_text.length())
	return result.y != -1


func _search_navigate_down() -> void:
	search_navigate(false)


func _search_navigate_up() -> void:
	search_navigate(true)


func search_navigate(navigate_up := false) -> void:
	var pos := get_next_search_position(navigate_up)
	if pos.x == -1:
		return
	select(pos.y, pos.x, pos.y, pos.x+len(get_meta("current_search")))
	set_caret_line(pos.y)
	center_viewport_to_caret()
	queue_redraw()


func get_next_search_position(navigate_up := false) -> Vector2i:
	if not has_meta("current_search"):
		return Vector2i(-1, -1)
	var pos: Vector2i
	var search_from_line := 0
	var search_from_column := 0
	if has_selection():
		if navigate_up:
			search_from_line = get_selection_from_line()
			search_from_column = get_selection_from_column()-1
			if search_from_column == -1:
				if search_from_line == 0:
					search_from_line = get_line_count()
				else:
					search_from_line -= 1
				search_from_column = max(get_line(search_from_line).length()-1,0)
		else:
			search_from_line = get_selection_to_line()
			search_from_column = get_selection_to_column()
	else:
		search_from_line = get_caret_line()
		search_from_column = get_caret_column()

	var flags: int = get_meta("current_search_flags", 0)
	if navigate_up:
		flags = flags | SEARCH_BACKWARDS

	pos = search(get_meta("current_search"), flags, search_from_line, search_from_column)
	return pos


func replace(replace_text:String) -> void:
	if not has_meta("current_search"):
		return
	var raw := chips.get_raw_text()
	var line := get_selection_from_line() if has_selection() else get_caret_line()
	var column := get_selection_from_column() if has_selection() else get_caret_column()
	var lines := text.split("\n")
	var buffer_offset := column
	for index in line:
		buffer_offset += lines[index].length() + 1
	var regex := _get_search_regex()
	var found := regex.search(raw, chips.expand(text.left(buffer_offset)).length())
	if found == null:
		found = regex.search(raw)
	if found == null:
		return

	begin_complex_operation()
	chips.set_raw_text(raw.left(found.get_start()) + replace_text + raw.substr(found.get_end()))
	end_complex_operation()

	var end := found.get_start() + replace_text.length()
	var end_line := 0
	var line_start := 0
	if found.get_start() > 0:
		end_line = raw.count("\n", 0, found.get_start())
		line_start = raw.rfind("\n", found.get_start() - 1) + 1
	set_caret_line(end_line)
	set_caret_column(chips.get_buffer_column(end_line, end - line_start))

	timeline_editor.replace_in_timeline()


func replace_all(replace_text:String) -> void:
	if not has_meta("current_search"):
		return
	var raw := chips.get_raw_text()
	var replaced := ""
	var from := 0
	for found in _get_search_regex().search_all(raw):
		replaced += raw.substr(from, found.get_start() - from) + replace_text
		from = found.get_end()
	if from == 0:
		return
	begin_complex_operation()
	chips.set_raw_text(replaced + raw.substr(from))
	end_complex_operation()

	timeline_editor.replace_in_timeline()


# The current search as a RegEx over the raw text, honouring its match-case and whole-word flags.
func _get_search_regex() -> RegEx:
	var pattern := ""
	for character in str(get_meta("current_search")):
		pattern += ("\\" + character) if character in "\\.^$|?*+()[]{}" else character
	var flags: int = get_meta("current_search_flags", 0)
	if flags & SEARCH_WHOLE_WORDS:
		pattern = "\\b" + pattern + "\\b"
	if not flags & SEARCH_MATCH_CASE:
		pattern = "(?i)" + pattern
	return RegEx.create_from_string(pattern)


################################################################################
## 					AUTO COMPLETION
################################################################################

## Called if something was typed
func _request_code_completion(force:bool):
	code_completion_helper.request_code_completion(force, self)


## Filters the list of all possible options, depending on what was typed
## Purpose of the different Kinds is explained in [_request_code_completion]
func _filter_code_completion_candidates(candidates:Array) -> Array:
	return code_completion_helper.filter_code_completion_candidates(candidates, self)


## Called when code completion was activated
## Inserts the selected item
func _confirm_code_completion(should_replace:bool) -> void:
	code_completion_helper.confirm_code_completion(should_replace, self)


################################################################################
##					SYMBOL CLICKING
################################################################################

## Performs an action (like opening a link) when a valid symbol was clicked
func _on_symbol_lookup(symbol, line, column):
	code_completion_helper.symbol_lookup(symbol, line, column)


## Called to test if a symbol can be clicked
func _on_symbol_validate(symbol:String) -> void:
	code_completion_helper.symbol_validate(symbol, self)
