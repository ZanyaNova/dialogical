@tool
class_name DialogicChipEditing
extends RefCounted

## Shows the shortcodes a DialogicChipProvider claims as atomic chips inside a CodeEdit.
## The buffer holds one placeholder run per chip: an id character (U+E000 + n, naming the raw
## shortcode in an append-only intern table, so undo/redo stays valid) and pad characters as wide
## as the chip's label. Private Use Area characters never break a line inside a run. Hosts read
## raw text through get_raw_text(), write it through set_raw_text(), and route _copy(), _cut(),
## _paste() and _get_tooltip() here; an overlay draws the chips over their runs.

## Opens the chip search popup at the caret.
const INSERT_SHORTCUT := "Ctrl+Shift+Space"
## Chip background when its provider sets no colour.
const DEFAULT_COLOR := Color("3d4f66")
## Chip background when it can't resolve.
const PROBLEM_COLOR := Color("7a1f1f")
## Opacity of a chip naming planned content.
const PLANNED_ALPHA := 0.55
## Room between a chip's edge and its label, in unscaled pixels.
const CHIP_PADDING := 4.0

const _ID_FIRST := 0xE000
const _ID_LAST := 0xF8FE
const _PAD := 0xF8FF

static var _raw_by_id: PackedStringArray = []
static var _id_by_raw: Dictionary[String, int] = {}
## A chip's run, or pads left over after its id character was deleted.
static var _run_regex := RegEx.create_from_string("[\\x{E000}-\\x{F8FE}]\\x{F8FF}*|\\x{F8FF}+")

var edit: CodeEdit
## Enter adds no line break and pasted line breaks become spaces.
var single_line := false
## Timeline for providers' context; null when the host doesn't know it.
var timeline: DialogicTimeline = null
## Event every chip belongs to, for a field of one event. Null parses each chip's line instead.
var event: DialogicEvent = null

var _active := false
var _overlay: Control = null
var _style := StyleBoxFlat.new()
var _info_by_id: Dictionary[int, DialogicChipInfo] = {}
var _last_carets: Array[Vector2i] = []
var _snapping := false
# Whole lines copied without a selection; pasting exactly them inserts above the caret's line.
var _line_copy := ""
var _popup: DialogicChipSearchPopup = null
# Line, start and end column of the chip the popup edits; x is -1 when inserting.
var _editing_run := Vector3i(-1, -1, -1)
var _editing_text := ""


func _init(code_edit: CodeEdit) -> void:
	edit = code_edit
	_active = DialogicChipRegistry.has_providers()
	edit.gui_input.connect(_on_gui_input)
	if not _active:
		return
	# A dragged selection would carry placeholder runs to places that can't expand them.
	edit.drag_and_drop_selection_enabled = false
	edit.caret_changed.connect(_on_caret_changed)
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	edit.add_child(_overlay, false, Node.INTERNAL_MODE_BACK)
	_overlay.draw.connect(_draw_chips)
	edit.draw.connect(_overlay.queue_redraw)


#region RAW TEXT
################################################################################

## The buffer as raw text, every chip back to its shortcode. Every reader of the text uses this.
func get_raw_text() -> String:
	return expand(edit.text)


## Replaces the buffer with raw, its claimed shortcodes as chips.
func set_raw_text(raw: String) -> void:
	if _active and _run_regex.search(raw) != null:
		push_warning("[Dialogic] Text holds Private Use Area characters, which chips use as placeholders; chips are off for this editor.")
		_active = false
		_overlay.queue_redraw()
	edit.text = collapse(raw)


## raw with each claimed shortcode replaced by its placeholder run. context describes new chips;
## null derives it from each chip's line.
func collapse(raw: String, context: DialogicChipContext = null) -> String:
	if not _active:
		return raw
	var collapsed := ""
	var from := 0
	for found in DialogicChipRegistry.shortcode_regex.search_all(raw):
		if DialogicChipRegistry.get_provider(found.get_string("command")) == null:
			continue
		var id := _intern(found.get_string())
		if id < 0:
			continue
		if not _info_by_id.has(id):
			_info_by_id[id] = _describe(id, context if context else _get_context_in(raw, found.get_start()))
		collapsed += raw.substr(from, found.get_start() - from) + _make_run(id)
		from = found.get_end()
	return collapsed + raw.substr(from)


## buffer with every placeholder run back to its raw shortcode.
func expand(buffer: String) -> String:
	if not _active:
		return buffer
	var raw := ""
	var from := 0
	for found in _run_regex.search_all(buffer):
		raw += buffer.substr(from, found.get_start() - from)
		var id := buffer.unicode_at(found.get_start()) - _ID_FIRST
		if id >= 0 and id < _raw_by_id.size():
			raw += _raw_by_id[id]
		from = found.get_end()
	return raw + buffer.substr(from)


static func _intern(shortcode: String) -> int:
	if _id_by_raw.has(shortcode):
		return _id_by_raw[shortcode]
	if _raw_by_id.size() > _ID_LAST - _ID_FIRST:
		push_error("[Dialogic] Over %d distinct chip shortcodes this session; later ones stay plain text." % _raw_by_id.size())
		return -1
	_raw_by_id.append(shortcode)
	_id_by_raw[shortcode] = _raw_by_id.size() - 1
	return _raw_by_id.size() - 1


func _make_run(id: int) -> String:
	var font := edit.get_theme_font("font")
	var font_size := edit.get_theme_font_size("font_size")
	var id_char := String.chr(_ID_FIRST + id)
	var needed := _get_chip_width(_info_by_id[id]) - font.get_string_size(id_char, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pad_width := maxf(font.get_string_size(String.chr(_PAD), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x, 1.0)
	return id_char + String.chr(_PAD).repeat(maxi(ceili(needed / pad_width), 0))


func _get_chip_width(info: DialogicChipInfo) -> float:
	var font := edit.get_theme_font("font")
	var font_size := edit.get_theme_font_size("font_size")
	var width := font.get_string_size(info.label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	if info.icon:
		width += font.get_height(font_size) + CHIP_PADDING * DialogicUtil.get_editor_scale()
	return width + 2.0 * CHIP_PADDING * DialogicUtil.get_editor_scale()

#endregion


#region CONTEXT & INFO
################################################################################

func _describe(id: int, context: DialogicChipContext) -> DialogicChipInfo:
	var info := DialogicChipRegistry.describe(_raw_by_id[id], context)
	if info == null:
		info = DialogicChipInfo.new()
	if info.label.is_empty():
		info.label = _raw_by_id[id]
	return info


func _get_info(id: int, line: int) -> DialogicChipInfo:
	if not _info_by_id.has(id):
		_info_by_id[id] = _describe(id, _get_line_context(line))
	return _info_by_id[id]


func _get_line_context(line: int, editing := "") -> DialogicChipContext:
	return _make_context(expand(edit.get_line(line)), editing)


# Context for the chip at position in raw, from the line holding it.
func _get_context_in(raw: String, position: int) -> DialogicChipContext:
	if event:
		return DialogicChipContext.new(timeline, event)
	var start := raw.rfind("\n", position) + 1
	var end := raw.find("\n", position)
	return _make_context(raw.substr(start, (raw.length() if end == -1 else end) - start))


func _make_context(raw_line: String, editing := "") -> DialogicChipContext:
	var line_event := event
	if line_event == null and not raw_line.strip_edges().is_empty():
		line_event = DialogicTimeline.event_from_string(raw_line.strip_edges(), DialogicResourceUtil.get_event_cache())
	return DialogicChipContext.new(timeline, line_event, editing)

#endregion


#region RUNS
################################################################################

func _get_runs(line: int) -> Array[Vector2i]:
	var runs: Array[Vector2i] = []
	for found in _run_regex.search_all(edit.get_line(line)):
		runs.append(Vector2i(found.get_start(), found.get_end()))
	return runs


# The run column falls strictly inside; x is -1 when it falls inside none.
func _get_run_around(line: int, column: int) -> Vector2i:
	for run in _get_runs(line):
		if run.x < column and column < run.y:
			return run
	return Vector2i(-1, -1)


# The chip's rect in edit's coordinates; empty when it isn't fully on screen on one row.
func _get_run_rect(line: int, run: Vector2i) -> Rect2:
	var first := edit.get_rect_at_line_column(line, run.x)
	var last := edit.get_rect_at_line_column(line, run.y - 1)
	if first.position.x < 0 or last.position.x < 0 or first.position.y != last.position.y:
		return Rect2()
	return Rect2(first.position, Vector2(last.end.x - first.position.x, first.size.y))


# Line, start and end column of the chip at position; x is -1 when there is none.
func _get_chip_at(position: Vector2) -> Vector3i:
	var cell := edit.get_line_column_at_pos(Vector2i(position))
	if cell.y < 0:
		return Vector3i(-1, -1, -1)
	for run in _get_runs(cell.y):
		if _get_run_rect(cell.y, run).has_point(position):
			return Vector3i(cell.y, run.x, run.y)
	return Vector3i(-1, -1, -1)


func _get_run_id(line: int, start: int) -> int:
	var id := edit.get_line(line).unicode_at(start) - _ID_FIRST
	return id if id >= 0 and id < _raw_by_id.size() else -1

#endregion


#region ATOMIC EDITING
################################################################################

# Keeps carets out of chips: a moving caret jumps over one, a selection grows to whole chips.
func _on_caret_changed() -> void:
	if _snapping or not _active:
		return
	_snapping = true
	for caret in edit.get_caret_count():
		var line := edit.get_caret_line(caret)
		var column := edit.get_caret_column(caret)
		if edit.has_selection(caret):
			var origin_line := edit.get_selection_origin_line(caret)
			var origin_column := edit.get_selection_origin_column(caret)
			var forward := origin_line < line or (origin_line == line and origin_column <= column)
			var origin_run := _get_run_around(origin_line, origin_column)
			if origin_run.x >= 0:
				edit.set_selection_origin_column(origin_run.x if forward else origin_run.y, caret)
			var caret_run := _get_run_around(line, column)
			if caret_run.x >= 0:
				edit.set_caret_column(caret_run.y if forward else caret_run.x, false, caret)
			continue
		var run := _get_run_around(line, column)
		if run.x < 0:
			continue
		var previous := _last_carets[caret] if caret < _last_carets.size() else Vector2i(-1, -1)
		var to_end := column - run.x > run.y - column
		if previous.y == line and previous.x <= run.x:
			to_end = true
		elif previous.y == line and previous.x >= run.y:
			to_end = false
		edit.set_caret_column(run.y if to_end else run.x, false, caret)
	_last_carets.clear()
	for caret in edit.get_caret_count():
		_last_carets.append(Vector2i(edit.get_caret_column(caret), edit.get_caret_line(caret)))
	_snapping = false
	_overlay.queue_redraw()


func _on_gui_input(input: InputEvent) -> void:
	var key := input as InputEventKey
	if key and key.pressed:
		if _active and key.as_text() == INSERT_SHORTCUT:
			edit.accept_event()
			open_insert_popup()
		elif single_line and edit.get_code_completion_options().is_empty() and (key.is_action("ui_text_newline", true) \
				or key.is_action("ui_text_newline_blank", true) or key.is_action("ui_text_newline_above", true)):
			edit.accept_event()
		elif _active and (key.is_action("ui_text_backspace", true) or key.is_action("ui_text_backspace_word", true) \
				or key.is_action("ui_text_backspace_all_to_left", true)):
			select_adjacent_chips(false)
		elif _active and (key.is_action("ui_text_delete", true) or key.is_action("ui_text_delete_word", true) \
				or key.is_action("ui_text_delete_all_to_right", true)):
			select_adjacent_chips(true)
		return

	var click := input as InputEventMouseButton
	if _active and click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT \
			and not click.double_click and not click.shift_pressed:
		var hit := _get_chip_at(click.position)
		if hit.x < 0:
			return
		edit.accept_event()
		edit.grab_focus()
		edit.remove_secondary_carets()
		edit.deselect()
		edit.set_caret_line(hit.x, false)
		edit.set_caret_column(hit.z, false)
		open_edit_popup(hit)


## Selects the chip each selection-less caret is about to delete, so the native Backspace
## (forward false) or Delete (forward true) removes it whole.
func select_adjacent_chips(forward: bool) -> void:
	for caret in edit.get_caret_count():
		if edit.has_selection(caret):
			continue
		var line := edit.get_caret_line(caret)
		var column := edit.get_caret_column(caret)
		for run in _get_runs(line):
			if (run.x if forward else run.y) == column:
				edit.select(line, run.x, line, run.y, caret)
				break

#endregion


#region CLIPBOARD
################################################################################

## The host's _copy(). Copies raw shortcodes, never placeholder runs.
func copy(caret: int) -> void:
	DisplayServer.clipboard_set(get_copy_text(caret))


## The host's _cut().
func cut(caret: int) -> void:
	if not edit.editable:
		return
	var carets := _get_carets(caret)
	var had_selection := _has_any_selection(carets)
	DisplayServer.clipboard_set(get_copy_text(caret))
	edit.begin_complex_operation()
	if had_selection:
		for index in range(carets.size() - 1, -1, -1):
			if edit.has_selection(carets[index]):
				edit.delete_selection(carets[index])
	else:
		var lines: Array[int] = []
		for index in carets:
			if not edit.get_caret_line(index) in lines:
				lines.append(edit.get_caret_line(index))
		lines.sort()
		for index in range(lines.size() - 1, -1, -1):
			var line := lines[index]
			if line < edit.get_line_count() - 1:
				edit.remove_text(line, 0, line + 1, 0)
			elif line > 0:
				edit.remove_text(line - 1, edit.get_line(line - 1).length(), line, edit.get_line(line).length())
			else:
				edit.remove_text(0, 0, 0, edit.get_line(0).length())
	edit.end_complex_operation()


## The host's _paste(). Pasted shortcodes a provider claims become chips.
func paste(caret: int) -> void:
	paste_text(DisplayServer.clipboard_get(), caret)


## Pastes pasted at caret (-1: every caret, one line each when the counts match), as _paste() does.
func paste_text(pasted: String, caret: int) -> void:
	if not edit.editable:
		return
	var clipboard := pasted.replace("\r", "")
	if single_line:
		clipboard = clipboard.replace("\n", " ")
	var context := _get_line_context(edit.get_caret_line(maxi(caret, 0)))
	if edit.get_caret_count() == 1 and not edit.has_selection(0) and not _line_copy.is_empty() and _line_copy == clipboard:
		edit.insert_text(collapse(clipboard, context), edit.get_caret_line(), 0)
		return
	var lines := clipboard.split("\n")
	var line_per_caret := caret == -1 and edit.get_caret_count() > 1 and lines.size() == edit.get_caret_count()
	var carets := edit.get_sorted_carets()
	edit.begin_complex_operation()
	for index in range(carets.size() - 1, -1, -1):
		if caret != -1 and caret != carets[index]:
			continue
		if edit.has_selection(carets[index]):
			edit.delete_selection(carets[index])
		edit.insert_text_at_caret(collapse(lines[index] if line_per_caret else clipboard, context), carets[index])
	edit.end_complex_operation()


## What copying at caret (-1: every caret) puts on the clipboard: the raw selections, else the
## carets' whole lines.
func get_copy_text(caret: int) -> String:
	_line_copy = ""
	var carets := _get_carets(caret)
	var parts := PackedStringArray()
	if _has_any_selection(carets):
		for index in carets:
			if edit.has_selection(index):
				parts.append(edit.get_selected_text(index))
		return expand("\n".join(parts))
	var lines: Array[int] = []
	for index in carets:
		if not edit.get_caret_line(index) in lines:
			lines.append(edit.get_caret_line(index))
			parts.append(edit.get_line(edit.get_caret_line(index)) + "\n")
	_line_copy = expand("".join(parts))
	return _line_copy


func _get_carets(caret: int) -> PackedInt32Array:
	return edit.get_sorted_carets() if caret == -1 else PackedInt32Array([caret])


func _has_any_selection(carets: PackedInt32Array) -> bool:
	for index in carets:
		if edit.has_selection(index):
			return true
	return false

#endregion


#region POPUP
################################################################################

## Opens the search popup to insert a chip at the caret.
func open_insert_popup() -> void:
	_editing_run = Vector3i(-1, -1, -1)
	var height := edit.get_line_height()
	var anchor := Rect2(edit.get_caret_draw_pos() - Vector2(0, height), Vector2(1, height))
	_show_popup(anchor, _get_line_context(edit.get_caret_line()))


## Opens the search popup on the chip at hit (line, start, end), to replace or edit it.
func open_edit_popup(hit: Vector3i) -> void:
	var id := _get_run_id(hit.x, hit.y)
	if id < 0:
		return
	_editing_run = hit
	_editing_text = edit.get_line(hit.x).substr(hit.y, hit.z - hit.y)
	_show_popup(_get_run_rect(hit.x, Vector2i(hit.y, hit.z)), _get_line_context(hit.x, _raw_by_id[id]))


## The popup, once opened; null before.
func get_popup() -> DialogicChipSearchPopup:
	return _popup


func _show_popup(anchor: Rect2, context: DialogicChipContext) -> void:
	if _popup == null:
		_popup = DialogicChipSearchPopup.new_from_scene()
		edit.add_child(_popup, false, Node.INTERNAL_MODE_BACK)
		_popup.chosen.connect(apply_chosen)
	_popup.open(Rect2(edit.get_screen_position() + anchor.position, anchor.size), context)


## Puts shortcode where the popup was opened: over the chip it edits, else at the caret.
func apply_chosen(shortcode: String) -> void:
	if DialogicChipRegistry.describe(shortcode, null) == null:
		push_error("[Dialogic] The chip popup returned '%s', which no chip provider claims." % shortcode)
		return
	var run := _editing_run
	# The chip may have moved while a create dialog was open; then it inserts at the caret.
	if run.x >= 0 and (run.x >= edit.get_line_count() or edit.get_line(run.x).substr(run.y, run.z - run.y) != _editing_text):
		run = Vector3i(-1, -1, -1)
	edit.begin_complex_operation()
	if run.x >= 0:
		var chip := collapse(shortcode, _get_line_context(run.x, shortcode))
		edit.remove_text(run.x, run.y, run.x, run.z)
		edit.insert_text(chip, run.x, run.y)
		edit.set_caret_line(run.x, false)
		edit.set_caret_column(run.y + chip.length(), false)
	else:
		if edit.has_selection():
			edit.delete_selection()
		edit.insert_text_at_caret(collapse(shortcode, _get_line_context(edit.get_caret_line(), shortcode)))
	edit.end_complex_operation()
	_editing_run = Vector3i(-1, -1, -1)
	edit.grab_focus()

#endregion


#region DRAWING
################################################################################

## The host's _get_tooltip(): a chip's problem, else its raw shortcode; empty off chips.
func get_tooltip(at: Vector2) -> String:
	if not _active:
		return ""
	var hit := _get_chip_at(at)
	var id := _get_run_id(hit.x, hit.y) if hit.x >= 0 else -1
	if id < 0:
		return ""
	var info := _get_info(id, hit.x)
	return info.problem if not info.problem.is_empty() else _raw_by_id[id]


func _draw_chips() -> void:
	if not _active or edit.get_line_count() == 0:
		return
	var last := mini(edit.get_last_full_visible_line() + 1, edit.get_line_count() - 1)
	for line in range(edit.get_first_visible_line(), last + 1):
		for run in _get_runs(line):
			var id := _get_run_id(line, run.x)
			var rect := _get_run_rect(line, run)
			if id >= 0 and rect.has_area():
				_draw_chip(rect, _get_info(id, line), _is_selected(line, run))


func _draw_chip(rect: Rect2, info: DialogicChipInfo, selected: bool) -> void:
	var scale := DialogicUtil.get_editor_scale()
	var color := DEFAULT_COLOR if info.color.a == 0.0 else info.color
	if not info.problem.is_empty():
		color = PROBLEM_COLOR
	if info.is_planned:
		color.a *= PLANNED_ALPHA
	_style.bg_color = color
	_style.set_corner_radius_all(int(rect.size.y * 0.35))
	_style.set_border_width_all(int(maxf(scale, 1.0)) if selected else 0)
	_style.border_color = edit.get_theme_color("caret_color")
	_overlay.draw_style_box(_style, rect.grow_individual(-1, 0, -1, 0))

	var font := edit.get_theme_font("font")
	var font_size := edit.get_theme_font_size("font_size")
	var height := font.get_height(font_size)
	var top := rect.position.y + (rect.size.y - height) / 2.0
	var x := rect.position.x + CHIP_PADDING * scale
	var text_color := Color(1, 1, 1, PLANNED_ALPHA if info.is_planned else 0.95)
	if info.icon:
		_overlay.draw_texture_rect(info.icon, Rect2(x, top, height, height), false, text_color)
		x += height + CHIP_PADDING * scale
	_overlay.draw_string(font, Vector2(x, top + font.get_ascent(font_size)), info.label,
			HORIZONTAL_ALIGNMENT_LEFT, maxf(rect.end.x - x, 1.0), font_size, text_color)


func _is_selected(line: int, run: Vector2i) -> bool:
	for caret in edit.get_caret_count():
		if not edit.has_selection(caret):
			continue
		var from := Vector2i(edit.get_selection_from_line(caret), edit.get_selection_from_column(caret))
		var to := Vector2i(edit.get_selection_to_line(caret), edit.get_selection_to_column(caret))
		if (from.x < line or from.x == line and from.y <= run.x) and (to.x > line or to.x == line and to.y >= run.y):
			return true
	return false


## Makes placeholder runs in a highlighter's colour dictionary transparent, so only the overlay's
## chips show. line is the text the dictionary colours.
static func hide_runs(colors: Dictionary, line: String) -> Dictionary:
	for found in _run_regex.search_all(line):
		var previous: Color = colors.get(0, {}).get("color", Color.WHITE)
		for column in colors:
			if column <= found.get_start():
				previous = colors[column].color
		var after := previous
		for column in colors.keys():
			if column > found.get_start() and column <= found.get_end():
				after = colors[column].color
				colors.erase(column)
		colors[found.get_start()] = {"color": Color(previous, 0.0)}
		colors[found.get_end()] = {"color": after}
	return colors

#endregion
