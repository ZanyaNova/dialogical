@tool
class_name DialogicChipSearchPopup
extends PopupPanel

## Search popup for chips: rows from every DialogicChipProvider, filtered and grouped in the
## provider's order, with thumbnails, notes, faded planned rows and create rows. A leading word
## naming a command or a group ("em shudder") lists only that group; a lone word ("cam") also lists
## the whole of any group it names. Opened on a chip, it also
## shows that chip's raw shortcode for editing, checked by its provider. A row that continues keeps the
## popup open for its provider's next choice; closing the popup inserts what was picked so far.

## A row or an edited shortcode was confirmed, for the target open() was given.
signal chosen(shortcode: String, target: DialogicChipEditing.PopupTarget)

const SCENE_PATH := "res://addons/dialogic/Editor/TimelineEditor/Chips/chip_search_popup.tscn"
## Popup size, in unscaled pixels.
const POPUP_SIZE := Vector2(420, 360)
## Widest a row's thumbnail draws, in unscaled pixels.
const THUMBNAIL_WIDTH := 48.0


## A listed row and the provider that made it, which creates and thumbnails it.
class Entry:
	extends RefCounted
	var row: DialogicChipSearchRow
	var provider: DialogicChipProvider

	func _init(entry_row: DialogicChipSearchRow, entry_provider: DialogicChipProvider) -> void:
		row = entry_row
		provider = entry_provider


var _context: DialogicChipContext = null
var _target: DialogicChipEditing.PopupTarget = null
var _entries: Array[Entry] = []
## The query's placeholder while nothing is picked yet.
var _first_placeholder := ""

@onready var _query: LineEdit = %Query
@onready var _rows: Tree = %Rows
@onready var _raw_section: Control = %RawSection
@onready var _raw: LineEdit = %Raw
@onready var _problem: Label = %Problem


static func new_from_scene() -> DialogicChipSearchPopup:
	return load(SCENE_PATH).instantiate()


func _ready() -> void:
	# Column 1 holds row notes, as wide as the widest one.
	_rows.columns = 2
	_rows.set_column_expand(1, false)
	_rows.select_mode = Tree.SELECT_ROW
	# The query keeps the keyboard: a clicked row would take it, and typing would stop.
	_rows.focus_mode = Control.FOCUS_NONE
	# Enter confirms a row that continues, and the next choice is typed straight away.
	_query.keep_editing_on_text_submit = true
	_query.text_changed.connect(_refresh.unbind(1))
	_query.text_submitted.connect(confirm_selected.unbind(1))
	_query.gui_input.connect(_on_query_gui_input)
	_rows.item_activated.connect(confirm_selected)
	# One click inserts; arrow keys in the query only move the highlight, and Enter confirms.
	_rows.item_mouse_selected.connect(_on_row_clicked)
	_rows.item_collapsed.connect(_on_item_collapsed)
	_raw.text_changed.connect(_validate_raw.unbind(1))
	_raw.text_submitted.connect(submit_raw.unbind(1))
	_problem.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	_first_placeholder = _query.placeholder_text
	popup_hide.connect(_on_popup_hide)


## Shows the popup below anchor, in screen coordinates, starting from query. context.editing_shortcode,
## when set, shows the raw line. target comes back with chosen.
func open(anchor: Rect2, context: DialogicChipContext, target: DialogicChipEditing.PopupTarget, query := "") -> void:
	_context = context
	_target = target
	_query.placeholder_text = _first_placeholder
	_query.text = query
	_query.caret_column = query.length()
	_raw_section.visible = not context.editing_shortcode.is_empty()
	_raw.text = context.editing_shortcode
	_validate_raw()
	_refresh()
	var popup_size := POPUP_SIZE * DialogicUtil.get_editor_scale()
	popup(Rect2i(Vector2i(anchor.position + Vector2(0, anchor.size.y)), Vector2i(popup_size)))
	_query.grab_focus()
	_query.edit()


## Sets the query and refreshes the rows.
func set_query(query: String) -> void:
	_query.text = query
	_refresh()


## The rows listed for the current query, in display order.
func get_entries() -> Array[Entry]:
	return _entries


## Confirms the selected row: inserts its shortcode, or creates it first for a create row.
func confirm_selected() -> void:
	var item := _rows.get_selected()
	if item == null or item.get_metadata(0) == null:
		return
	var entry := _entries[item.get_metadata(0)]
	if entry.row.continues:
		_continue_from(entry.row.shortcode)
		return
	var picked_so_far := _context.partial_shortcode
	_context.partial_shortcode = ""
	hide()
	if entry.row.is_create_row:
		_create(entry, weakref(self), _target, picked_so_far)
	else:
		chosen.emit(entry.row.shortcode, _target)


# Opens the next choice on top of shortcode; the query's placeholder shows its chip.
func _continue_from(shortcode: String) -> void:
	_context.partial_shortcode = shortcode
	var info := DialogicChipRegistry.describe(shortcode, _context)
	_query.placeholder_text = info.label if info else shortcode
	_raw_section.hide()
	_query.clear()
	_refresh()
	_query.grab_focus()
	_query.edit()


# Closing without another pick, by Escape or a click elsewhere, keeps the picks so far.
func _on_popup_hide() -> void:
	if _context == null or _context.partial_shortcode.is_empty():
		return
	var shortcode := _context.partial_shortcode
	_context.partial_shortcode = ""
	chosen.emit(shortcode, _target)


func _on_row_clicked(_position: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		confirm_selected()


## Confirms the edited raw line, unless no provider claims it.
func submit_raw() -> void:
	var raw := _raw.text.strip_edges()
	if not DialogicChipRegistry.claims(raw):
		return
	_context.partial_shortcode = ""
	hide()
	chosen.emit(raw, _target)


# Static, so the await survives the popup being freed with its field while a create dialog is open.
# Cancelling it inserts picked_so_far, if anything was.
static func _create(entry: Entry, popup_ref: WeakRef, target: DialogicChipEditing.PopupTarget, picked_so_far: String) -> void:
	var shortcode: String = await entry.provider.create(entry.row)
	if shortcode.is_empty():
		shortcode = picked_so_far
	if shortcode.is_empty():
		return
	var popup := popup_ref.get_ref() as DialogicChipSearchPopup
	if popup == null:
		push_warning("[Dialogic] Created '%s', but its text field closed meanwhile; insert it by hand." % shortcode)
		return
	popup.chosen.emit(shortcode, target)


func _refresh() -> void:
	_rows.clear()
	_entries.clear()
	var root := _rows.create_item()
	var groups: Dictionary[String, TreeItem] = {}
	# A trailing space counts: "em " is the em group, unfiltered.
	var typed := _query.text.strip_edges(true, false)
	var scope := typed.get_slice(" ", 0)
	var listed: Array[Entry] = []
	if typed.contains(" "):
		listed = _list(typed.substr(scope.length()).strip_edges(), scope.to_lower())
	if listed.is_empty():
		listed = _list(typed.strip_edges())
	var dimmed := get_theme_color("font_placeholder_color", "Editor")
	var thumbnail_width := int(THUMBNAIL_WIDTH * DialogicUtil.get_editor_scale())
	var first: TreeItem = null
	for entry in listed:
		var row := entry.row
		if not groups.has(row.group):
			groups[row.group] = _rows.create_item(root)
			groups[row.group].set_text(0, row.group)
			groups[row.group].set_selectable(0, false)
			groups[row.group].set_selectable(1, false)
			groups[row.group].set_custom_color(0, dimmed)
		var item := _rows.create_item(groups[row.group])
		item.set_text(0, row.label)
		item.set_text(1, row.note)
		item.set_custom_color(1, dimmed)
		var thumbnail := row.thumbnail if row.thumbnail else entry.provider.get_row_thumbnail(row)
		if thumbnail == null and row.is_create_row:
			thumbnail = get_theme_icon("Add", "EditorIcons")
		item.set_icon(0, thumbnail)
		item.set_icon_max_width(0, thumbnail_width)
		if row.is_planned:
			item.set_custom_color(0, dimmed)
		item.set_metadata(0, _entries.size())
		_entries.append(entry)
		if first == null:
			first = item
	if first:
		first.select(0)


# Every provider's rows for query, filtered, never reordered: the provider's order is deliberate
# (e.g. the line's speaker first). A scope keeps only the groups it names; unscoped, a one-word
# query also keeps the whole of the groups it names, so "cam" lists the cameras.
func _list(query: String, scope := "") -> Array[Entry]:
	var listed: Array[Entry] = []
	var lowered := query.to_lower()
	var naming := scope if not scope.is_empty() or " " in lowered else lowered
	_context.scope = scope
	for provider in _get_listed_providers():
		var rows := provider.search(query, _context)
		var named := _get_named_groups(rows, naming)
		for row in rows:
			var matches := row.is_create_row or lowered.is_empty() or lowered.is_subsequence_ofn(row.label)
			if matches and (scope.is_empty() or row.group in named) or scope.is_empty() and row.group in named:
				listed.append(Entry.new(row, provider))
	return listed


# Every provider, or while a pick continues only the one it belongs to.
func _get_listed_providers() -> Array[DialogicChipProvider]:
	if _context.partial_shortcode.is_empty():
		return DialogicChipRegistry.get_providers()
	var found := DialogicChipRegistry.shortcode_regex.search(_context.partial_shortcode)
	return [DialogicChipRegistry.get_provider(found.get_string("command"))]


# The groups of rows that word names: a group whose name starts with it, or one holding a row of
# the command word. None for an empty word.
static func _get_named_groups(rows: Array[DialogicChipSearchRow], word: String) -> Array[String]:
	var named: Array[String] = []
	if word.is_empty():
		return named
	for row in rows:
		var found := DialogicChipRegistry.shortcode_regex.search(row.shortcode)
		if row.group.to_lower().begins_with(word) or found and found.get_string("command").to_lower() == word:
			named.append(row.group)
	return named


func _validate_raw() -> void:
	var raw := _raw.text.strip_edges()
	var info := DialogicChipRegistry.describe(raw, _context)
	_problem.text = "No chip provider claims this shortcode." if info == null else info.problem
	_problem.visible = not _problem.text.is_empty()


func _on_query_gui_input(input: InputEvent) -> void:
	var key := input as InputEventKey
	if key == null or not key.pressed or not (key.keycode == KEY_UP or key.keycode == KEY_DOWN):
		return
	_query.accept_event()
	var item := _rows.get_selected()
	if item == null:
		return
	var next := _step_to_row(_get_shown_ancestor(item), key.keycode == KEY_DOWN)
	if next:
		next.select(0)
		_rows.scroll_to_item(next)


# The next row from start, wrapping; null when no other row shows. start must show: the walk ends
# on returning to it, which a row inside a collapsed group never does.
func _step_to_row(start: TreeItem, forward: bool) -> TreeItem:
	var next := start
	while true:
		next = next.get_next_visible(true) if forward else next.get_prev_visible(true)
		if next == null or next == start:
			return null
		if next.get_metadata(0) != null:
			return next
	return null


# item, or its outermost collapsed ancestor when a collapsed group hides it.
func _get_shown_ancestor(item: TreeItem) -> TreeItem:
	var shown := item
	var parent := item.get_parent()
	while parent:
		if parent.collapsed:
			shown = parent
		parent = parent.get_parent()
	return shown


# A collapsed group hiding the selected row moves the selection to the next row that shows, so
# Enter never confirms a hidden row.
func _on_item_collapsed(item: TreeItem) -> void:
	var selected := _rows.get_selected()
	if not item.collapsed or selected == null or _get_shown_ancestor(selected) == selected:
		return
	var next := _step_to_row(_get_shown_ancestor(selected), true)
	if next:
		next.select(0)
	else:
		selected.deselect(0)
