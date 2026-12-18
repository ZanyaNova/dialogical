@tool
class_name DialogicChipEditing
extends RefCounted

## Shows the shortcodes a DialogicChipProvider claims as atomic chips inside a CodeEdit.
## The buffer holds one placeholder run per chip: an id character (U+E000 + n, naming the raw
## shortcode in this helper's append-only table, so undo/redo stays valid) and pad characters as
## wide as the chip's label. Private Use Area characters never break a line inside a run. Hosts
## read raw text through get_raw_text(), write it through set_raw_text(), and route _copy(),
## _cut(), _paste() and _get_tooltip() here; an overlay draws the chips over their runs.

## A chip from the popup was put on line, inside the edit's undo step, so a handler's own edits
## join it.
signal chip_applied(shortcode: String, line: int)

## Opens the chip search popup at the caret.
const INSERT_SHORTCUT := "Ctrl+Shift+Space"
## Context menu entry that opens the chip search popup at the caret.
const INSERT_MENU_LABEL := "Insert cue…"
## Id of that entry in a text field's context menu, past the built-in ones.
const INSERT_MENU_ID := TextEdit.MENU_MAX + 1
## Chip background when its provider sets no colour.
const DEFAULT_COLOR := Color("3d4f66")
## Chip background when it can't resolve.
const PROBLEM_COLOR := Color("7a1f1f")
## Opacity of a chip naming planned content.
const PLANNED_ALPHA := 0.55
## Opacity of the dashed outline around a chip naming planned content.
const PLANNED_OUTLINE_ALPHA := 0.45
## Length of that outline's dashes, in unscaled pixels.
const PLANNED_DASH := 4.0
## Room between a chip's edge and its content, and between its icon and label, in unscaled pixels.
const CHIP_PADDING := 6.0
## Floor for a tint channel in cancel_host_tint(), which divides by it.
const MIN_TINT_CHANNEL := 0.05

const _ID_FIRST := 0xE000
const _ID_LAST := 0xF8FE
const _PAD := 0xF8FF


## Where the popup was opened: the chip or typed command it replaces (run x is -1 when inserting
## at the caret), that run's buffer text, and the buffer generation, so a reloaded buffer drops
## the result.
class PopupTarget:
	extends RefCounted
	var run: Vector3i
	var text: String
	var generation: int

	func _init(target_run: Vector3i, target_text: String, target_generation: int) -> void:
		run = target_run
		text = target_text
		generation = target_generation


## A chip's run, or pads left over after its id character was deleted.
static var _run_regex := RegEx.create_from_string("[\\x{E000}-\\x{F8FE}]\\x{F8FF}*|\\x{F8FF}+")
static var _placeholder_regex := RegEx.create_from_string("[\\x{E000}-\\x{F8FF}]")
static var _word_regex := RegEx.create_from_string("^\\w$")

var edit: CodeEdit
## Enter adds no line break and pasted line breaks become spaces.
var single_line := false
## Places a chip on a line in its timeline: func(line: int) -> DialogicChipContext. Unset gives
## an empty context.
var context_source: Callable

# A provider is registered; the overlay and caret handling exist.
var _enabled := false
# The text came with Private Use Area characters of its own; chips are off until the next text.
var _foreign_placeholders := false
var _raw_by_id: PackedStringArray = []
var _id_by_raw: Dictionary[String, int] = {}
# Chip info by (line, id), dropped when that line is edited.
var _info_cache: Dictionary[Vector2i, DialogicChipInfo] = {}
# Bumped by set_raw_text(), so popups opened on the old text drop their result.
var _generation := 0
var _overlay: Control = null
var _style := StyleBoxFlat.new()
var _last_carets: Array[Vector2i] = []
# Wraps selections in reveal tags; kept here so every chip-editing field has it.
var _reveal_tag_menu: DialogicRevealTagMenu
var _snapping := false
# Whole lines copied without a selection; pasting exactly them inserts above the caret's line.
var _line_copy := ""
var _popup: DialogicChipSearchPopup = null
# Versions of the buffer refit() resized runs on, so undo() and redo() step over the refit with
# the edit it followed.
var _refit_bases: Dictionary[int, bool] = {}
# The buffer without pads as consume_text_change() last saw it.
var _seen_content := ""
# What tie_applied_chip() got, by the version of the buffer before that chip went in.
var _host_undos: Dictionary[int, Callable] = {}
var _applying_host_undo := Callable()


func _init(code_edit: CodeEdit) -> void:
	edit = code_edit
	_reveal_tag_menu = DialogicRevealTagMenu.new(code_edit)
	_enabled = DialogicChipRegistry.has_providers()
	edit.gui_input.connect(_on_gui_input)
	if not _enabled:
		return
	# A dragged selection would carry placeholder runs to places that can't expand them.
	edit.drag_and_drop_selection_enabled = false
	edit.caret_changed.connect(_on_caret_changed)
	edit.lines_edited_from.connect(_on_lines_edited)
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	edit.add_child(_overlay, false, Node.INTERNAL_MODE_BACK)
	_overlay.draw.connect(_draw_chips)
	edit.draw.connect(_overlay.queue_redraw)
	var menu := edit.get_menu()
	menu.add_separator()
	menu.add_item(INSERT_MENU_LABEL, INSERT_MENU_ID)
	menu.id_pressed.connect(_on_menu_id_pressed)
	# Ours runs after TextEdit's own handler, so a menu Undo or Redo has already stepped.
	menu.id_pressed.connect(_on_menu_undo_redo)


#region RAW TEXT
################################################################################

## The buffer as raw text, every chip back to its shortcode. Every reader of the text uses this;
## writers check has_unknown_chips() first.
func get_raw_text() -> String:
	return expand(edit.text)


## Whether the buffer holds a placeholder this helper can't expand (its table was reset by a
## script reload). Writing such text would lose those chips, so hosts refuse to.
func has_unknown_chips() -> bool:
	if _foreign_placeholders:
		return false
	for found in _run_regex.search_all(edit.text):
		var id := edit.text.unicode_at(found.get_start()) - _ID_FIRST
		if id != _PAD - _ID_FIRST and id >= _raw_by_id.size():
			return true
	return false


## Replaces the buffer with raw, its claimed shortcodes as chips. Drops open popups and cached
## chip info.
func set_raw_text(raw: String) -> void:
	_generation += 1
	_info_cache.clear()
	# The versions they name belong to the replaced buffer's history.
	_refit_bases.clear()
	_host_undos.clear()
	if _popup:
		_popup.hide()
	_foreign_placeholders = _placeholder_regex.search(raw) != null
	if _enabled and _foreign_placeholders:
		push_warning("[Dialogic] Text holds Private Use Area characters, which chips use as placeholders; chips are off for this text.")
	edit.text = collapse(raw)


## Describes every chip again, for when what providers know changed (e.g. a created token).
func refresh() -> void:
	_info_cache.clear()
	if _overlay:
		_overlay.queue_redraw()


## Describes every chip again, like refresh(), and resizes the runs whose chip now needs a
## different width (e.g. its label names a speaker that changed). Not an edit: carets and
## selections stay on their text, undo() and redo() pass over it, and consume_text_change()
## ignores it. Costs a describe per chip and changes no text when every run still fits.
func refit() -> void:
	refresh()
	if not _is_active():
		return
	var base := edit.get_version()
	var resized := false
	# Pad counts by chip id and label: shaping dominates the cost, and chips repeat.
	var pad_counts: Dictionary[String, int] = {}
	for line in edit.get_line_count():
		var runs := _get_runs(line)
		# Right to left, so resizing a run leaves the columns of the ones before it valid.
		for index in range(runs.size() - 1, -1, -1):
			var run := runs[index]
			var id := _get_run_id(line, run.x)
			if id < 0:
				continue
			var info := _get_info(id, line)
			var key := "%d %s %d" % [id, info.label, info.icon.get_instance_id() if info.icon else 0]
			if not pad_counts.has(key):
				pad_counts[key] = _get_pad_count(id, info, _font(), _font_size())
			var delta := pad_counts[key] - (run.y - run.x - 1)
			if delta == 0:
				continue
			if not resized:
				edit.begin_complex_operation()
				resized = true
			if delta > 0:
				edit.insert_text(String.chr(_PAD).repeat(delta), line, run.y, true, true)
			else:
				edit.remove_text(line, run.y + delta, line, run.y)
	if resized:
		edit.end_complex_operation()
		_refit_bases[base] = true


## Whether the buffer's text changed since the last call, ignoring runs refit() resized. Hosts ask
## it on text_changed, which TextEdit emits for refits too, and skip the change when it is false.
func consume_text_change() -> bool:
	var content := edit.text.replace(String.chr(_PAD), "")
	var changed := content != _seen_content
	_seen_content = content
	return changed


## Undoes the last edit together with the refits that followed it. Ctrl+Z comes here; code that
## undoes calls this, not the edit's own undo().
func undo() -> void:
	edit.undo()
	_step_over_refits(true)
	_undo_host_step()


## Has undoing the chip being applied also call host_undo, for a host that put changes of its
## own (e.g. events before the chip's) on another history. Call it from a chip_applied handler.
func tie_applied_chip(host_undo: Callable) -> void:
	_applying_host_undo = host_undo


## Redoes the next edit together with the refits that followed it.
func redo() -> void:
	edit.redo()
	_step_over_refits(false)


# A version refit() started from has its refit next on the history; keep going until one that
# doesn't.
func _step_over_refits(undoing: bool) -> void:
	while _refit_bases.has(edit.get_version()) and (edit.has_undo() if undoing else edit.has_redo()):
		if undoing:
			edit.undo()
		else:
			edit.redo()


# Back where a tied chip went in, the host undoes its part. The buffer then starts a new
# history: redoing the chip alone would leave it without the host's part.
func _undo_host_step() -> void:
	if not _host_undos.has(edit.get_version()):
		return
	var host_undo := _host_undos[edit.get_version()]
	host_undo.call()
	var caret := Vector2i(edit.get_caret_column(), edit.get_caret_line())
	set_raw_text(get_raw_text())
	edit.set_caret_line(caret.y)
	edit.set_caret_column(caret.x)


func _on_menu_undo_redo(id: int) -> void:
	if id == TextEdit.MENU_UNDO or id == TextEdit.MENU_REDO:
		_step_over_refits(id == TextEdit.MENU_UNDO)
	if id == TextEdit.MENU_UNDO:
		_undo_host_step()


## raw with each claimed shortcode replaced by its placeholder run. first_line is the buffer line
## raw starts on, which places its chips for their providers.
func collapse(raw: String, first_line := 0) -> String:
	if not _is_active():
		return raw
	var collapsed := ""
	var from := 0
	var line := first_line
	var counted := 0
	for found in DialogicChipRegistry.shortcode_regex.search_all(raw):
		if DialogicChipRegistry.get_provider(found.get_string("command")) == null:
			continue
		var id := _intern(found.get_string())
		if id < 0:
			continue
		if found.get_start() > counted:
			line += raw.count("\n", counted, found.get_start())
			counted = found.get_start()
		collapsed += raw.substr(from, found.get_start() - from) + _make_run(id, _describe(id, line))
		from = found.get_end()
	return collapsed + raw.substr(from)


## buffer with every placeholder run back to its raw shortcode. An unknown id is an error and
## expands to nothing; see has_unknown_chips().
func expand(buffer: String) -> String:
	if _foreign_placeholders:
		return buffer
	var raw := ""
	var from := 0
	for found in _run_regex.search_all(buffer):
		raw += buffer.substr(from, found.get_start() - from)
		var id := buffer.unicode_at(found.get_start()) - _ID_FIRST
		if id < _raw_by_id.size():
			raw += _raw_by_id[id]
		elif id != _PAD - _ID_FIRST:
			push_error("[Dialogic] A chip placeholder (id %d) has no shortcode; its chip is lost from this text." % id)
		from = found.get_end()
	return raw + buffer.substr(from)


## The buffer column of raw_column on line, where raw_column counts chips at their raw length.
## A column inside a chip's shortcode lands after the chip.
func get_buffer_column(line: int, raw_column: int) -> int:
	var raw_length := 0
	var column := 0
	for run in _get_runs(line):
		if raw_length + run.x - column >= raw_column:
			break
		raw_length += run.x - column
		var id := _get_run_id(line, run.x)
		raw_length += _raw_by_id[id].length() if id >= 0 else 0
		column = run.y
		if raw_length >= raw_column:
			return column
	return mini(column + raw_column - raw_length, edit.get_line(line).length())


## text without Private Use Area characters, e.g. a selection copied straight from the buffer.
static func strip_placeholders(text: String) -> String:
	return _placeholder_regex.sub(text, "", true)


func _is_active() -> bool:
	return _enabled and not _foreign_placeholders


func _intern(shortcode: String) -> int:
	if _id_by_raw.has(shortcode):
		return _id_by_raw[shortcode]
	if _raw_by_id.size() > _ID_LAST - _ID_FIRST:
		push_error("[Dialogic] Over %d distinct chip shortcodes in one editor; later ones stay plain text." % _raw_by_id.size())
		return -1
	_raw_by_id.append(shortcode)
	_id_by_raw[shortcode] = _raw_by_id.size() - 1
	return _raw_by_id.size() - 1


# The run is measured by its exact glyph advances. TextEdit places characters at whole pixels and
# _get_run_rect() reads those, so a run draws as floor(advances) wide at worst; it gets pads until
# that still holds the chip.
func _make_run(id: int, info: DialogicChipInfo) -> String:
	return String.chr(_ID_FIRST + id) + String.chr(_PAD).repeat(_get_pad_count(id, info, _font(), _font_size()))


## raw with each claimed shortcode replaced by a placeholder run as wide as its chip in font, as
## the buffer of an editor of property would hold it: for laying out a line no editor shows.
## context places the chips, as the editor's context source would. Raw where chips are off.
static func collapse_for_layout(raw: String, context: DialogicChipContext, property: String, font: Font,
		font_size: int) -> String:
	if not DialogicChipRegistry.has_providers() or _placeholder_regex.search(raw) != null:
		return raw
	context.property = property
	var collapsed := ""
	var from := 0
	var ids: Dictionary[String, int] = {}
	for found in DialogicChipRegistry.shortcode_regex.search_all(raw):
		var shortcode := found.get_string()
		var command := found.get_string("command")
		var provider := DialogicChipRegistry.get_provider(command)
		if provider == null:
			continue
		if not ids.has(shortcode):
			ids[shortcode] = ids.size()
		var info := provider.describe(command, shortcode, context)
		if info == null:
			info = DialogicChipInfo.new()
		if info.label.is_empty():
			info.label = shortcode
		var id: int = ids[shortcode]
		collapsed += raw.substr(from, found.get_start() - from) + String.chr(_ID_FIRST + id) \
				+ String.chr(_PAD).repeat(_get_pad_count(id, info, font, font_size))
		from = found.get_end()
	return collapsed + raw.substr(from)


func _font() -> Font:
	return edit.get_theme_font("font")


func _font_size() -> int:
	return edit.get_theme_font_size("font_size")


# Pads after id's character that make its run hold the chip.
static func _get_pad_count(id: int, info: DialogicChipInfo, font: Font, font_size: int) -> int:
	var pad_width := maxf(_get_advance(String.chr(_PAD), font, font_size), 1.0)
	var needed := ceilf(_get_chip_width(info, font, font_size)) - _get_advance(String.chr(_ID_FIRST + id), font, font_size)
	return maxi(ceili(needed / pad_width), 0)


# text's width in font, summed from its glyphs: every whole-text width the text server reports is
# rounded up.
static func _get_advance(text: String, font: Font, font_size: int) -> float:
	var line := TextLine.new()
	line.add_string(text, font, font_size)
	var advance := 0.0
	for glyph in TextServerManager.get_primary_interface().shaped_text_get_glyphs(line.get_rid()):
		advance += glyph["advance"] * glyph["repeat"]
	return advance


# The chip's content, which _get_chip_width() measures and _draw_chip() draws: the label shaped
# in the edit's font, and the icon's side (0 without one). Both read the label's rounded-up size.
static func _shape_label(info: DialogicChipInfo, font: Font, font_size: int) -> TextLine:
	var label := TextLine.new()
	label.add_string(info.label, font, font_size)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label


static func _get_icon_side(info: DialogicChipInfo, font: Font, font_size: int) -> float:
	return font.get_height(font_size) if info.icon else 0.0


static func _get_content_width(info: DialogicChipInfo, label: TextLine, font: Font, font_size: int) -> float:
	var icon_side := _get_icon_side(info, font, font_size)
	return label.get_size().x + (icon_side + CHIP_PADDING * DialogicUtil.get_editor_scale() if icon_side > 0.0 else 0.0)


static func _get_chip_width(info: DialogicChipInfo, font: Font, font_size: int) -> float:
	return _get_content_width(info, _shape_label(info, font, font_size), font, font_size) + 2.0 * CHIP_PADDING * DialogicUtil.get_editor_scale()

#endregion


#region CONTEXT & INFO
################################################################################

func _describe(id: int, line: int) -> DialogicChipInfo:
	var info := DialogicChipRegistry.describe(_raw_by_id[id], _get_context(line))
	if info == null:
		info = DialogicChipInfo.new()
	if info.label.is_empty():
		info.label = _raw_by_id[id]
	return info


func _get_info(id: int, line: int) -> DialogicChipInfo:
	var key := Vector2i(line, id)
	if not _info_cache.has(key):
		_info_cache[key] = _describe(id, line)
	return _info_cache[key]


func _get_context(line: int, editing := "") -> DialogicChipContext:
	var context: DialogicChipContext = context_source.call(line) if context_source.is_valid() else DialogicChipContext.new()
	context.editing_shortcode = editing
	return context


func _on_lines_edited(from_line: int, to_line: int) -> void:
	if from_line != to_line:
		_info_cache.clear()
		return
	for key in _info_cache.keys():
		if key.x == from_line:
			_info_cache.erase(key)

#endregion


#region RUNS
################################################################################

func _get_runs(line: int) -> Array[Vector2i]:
	return _get_runs_in(edit.get_line(line))


static func _get_runs_in(text: String) -> Array[Vector2i]:
	var runs: Array[Vector2i] = []
	for found in _run_regex.search_all(text):
		runs.append(Vector2i(found.get_start(), found.get_end()))
	return runs


# The run column falls strictly inside; x is -1 when it falls inside none.
func _get_run_around(line: int, column: int) -> Vector2i:
	for run in _get_runs(line):
		if run.x < column and column < run.y:
			return run
	return Vector2i(-1, -1)


# The chip's rect in edit's coordinates; empty when it isn't fully on screen on one row.
# get_rect_at_line_column() gives the grapheme that ends at the column, so a run's first character
# is at run.x + 1 and its last at run.y.
func _get_run_rect(line: int, run: Vector2i) -> Rect2:
	var first := edit.get_rect_at_line_column(line, run.x + 1)
	var last := edit.get_rect_at_line_column(line, run.y)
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

# Keeps carets out of chips. A caret jumps over a chip in the direction it moved; a selection's
# origin grows to whole chips.
func _on_caret_changed() -> void:
	if _snapping or not _is_active():
		return
	_snapping = true
	for caret in edit.get_caret_count():
		var line := edit.get_caret_line(caret)
		var column := edit.get_caret_column(caret)
		var previous := _last_carets[caret] if caret < _last_carets.size() else Vector2i(-1, -1)
		var forward := true
		if edit.has_selection(caret):
			var origin_line := edit.get_selection_origin_line(caret)
			var origin_column := edit.get_selection_origin_column(caret)
			forward = origin_line < line or (origin_line == line and origin_column <= column)
			var origin_run := _get_run_around(origin_line, origin_column)
			if origin_run.x >= 0:
				edit.set_selection_origin_column(origin_run.x if forward else origin_run.y, caret)
		var run := _get_run_around(line, column)
		if run.x < 0:
			continue
		var to_end := forward if edit.has_selection(caret) else column - run.x > run.y - column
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
		if _is_active() and not key.echo and key.as_text() == INSERT_SHORTCUT:
			edit.accept_event()
			open_insert_popup()
		elif single_line and edit.get_code_completion_options().is_empty() and (key.is_action("ui_text_newline", true) \
				or key.is_action("ui_text_newline_blank", true) or key.is_action("ui_text_newline_above", true)):
			edit.accept_event()
		elif _is_active() and delete_around_chips(_get_delete_kind(key)):
			edit.accept_event()
		elif _is_active() and edit.editable and key.is_action("ui_undo", true):
			edit.accept_event()
			undo()
		elif _is_active() and edit.editable and key.is_action("ui_redo", true):
			edit.accept_event()
			redo()
		elif _is_active() and key.unicode > 0:
			# TextEdit inserts the character after this handler.
			_open_popup_on_typed_command.call_deferred()
		return

	var click := input as InputEventMouseButton
	if _is_active() and click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT \
			and not click.double_click and not click.shift_pressed:
		var hit := _get_chip_at(click.position)
		if hit.x < 0:
			return
		edit.accept_event()
		var id := _get_run_id(hit.x, hit.y)
		if click.is_command_or_control_pressed() and id >= 0 \
				and DialogicChipRegistry.activate(_raw_by_id[id], _get_context(hit.x)):
			return
		edit.grab_focus()
		edit.remove_secondary_carets()
		edit.deselect()
		edit.set_caret_line(hit.x, false)
		edit.set_caret_column(hit.z, false)
		open_edit_popup(hit)


# 1 Backspace, 2 by word, 3 to the line's start; negative for Delete; 0 for other keys.
func _get_delete_kind(key: InputEventKey) -> int:
	for kind in [[1, "ui_text_backspace"], [2, "ui_text_backspace_word"], [3, "ui_text_backspace_all_to_left"],
			[-1, "ui_text_delete"], [-2, "ui_text_delete_word"], [-3, "ui_text_delete_all_to_right"]]:
		if key.is_action(kind[1], true):
			return kind[0]
	return 0


## Does the deletion kind (see _get_delete_kind()) for every caret when any caret's deletion
## touches a chip: whole chips go, never part of one, in one undo step. Returns false, leaving
## the deletion to TextEdit, when no chip is involved.
func delete_around_chips(kind: int) -> bool:
	if kind == 0:
		return false
	var carets := edit.get_sorted_carets()
	var ranges: Array[Vector4i] = []
	var touches := false
	for caret in carets:
		if edit.has_selection(caret):
			ranges.append(Vector4i(-1, -1, -1, -1))
			continue
		var span := _get_delete_range(caret, kind < 0, absi(kind))
		ranges.append(span)
		if span.x == span.z and _placeholder_regex.search(edit.get_line(span.x).substr(span.y, span.w - span.y)):
			touches = true
	if not touches:
		return false
	edit.begin_complex_operation()
	for index in range(carets.size() - 1, -1, -1):
		var span := ranges[index]
		if span.x < 0:
			edit.delete_selection(carets[index])
		elif span.x != span.z or span.y != span.w:
			edit.remove_text(span.x, span.y, span.z, span.w)
	edit.end_complex_operation()
	return true


# From line, from column, to line, to column of what the deletion removes at caret.
func _get_delete_range(caret: int, forward: bool, mode: int) -> Vector4i:
	var line := edit.get_caret_line(caret)
	var column := edit.get_caret_column(caret)
	var text := edit.get_line(line)
	if not forward:
		if column == 0:
			return Vector4i(line - 1, edit.get_line(line - 1).length(), line, 0) if line > 0 else Vector4i(line, 0, line, 0)
		return Vector4i(line, 0 if mode == 3 else _step(text, column, false, mode == 2), line, column)
	if column == text.length():
		return Vector4i(line, column, line + 1, 0) if line < edit.get_line_count() - 1 else Vector4i(line, column, line, column)
	return Vector4i(line, column, line, text.length() if mode == 3 else _step(text, column, true, mode == 2))


# The column one character, or one word, from column. A chip counts as one character and one word.
func _step(text: String, column: int, forward: bool, word: bool) -> int:
	var runs := _get_runs_in(text)
	var at := column
	if word:
		while (at < text.length() if forward else at > 0) and text[at if forward else at - 1] in " \t":
			at += 1 if forward else -1
	for run in runs:
		if (run.x if forward else run.y) == at:
			return run.y if forward else run.x
	if (at >= text.length() if forward else at <= 0):
		return at
	if not word or not _is_word_char(text[at if forward else at - 1]):
		return at + (1 if forward else -1)
	while (at < text.length() if forward else at > 0) and _is_word_char(text[at if forward else at - 1]):
		at += 1 if forward else -1
	return at


static func _is_word_char(character: String) -> bool:
	return _placeholder_regex.search(character) == null and _word_regex.search(character) != null

#endregion


#region CLIPBOARD
################################################################################

## The host's _copy(). Copies raw shortcodes, never placeholder runs.
func copy(caret: int) -> void:
	DisplayServer.clipboard_set(get_copy_text(caret))


## The host's _cut(). Without a selection it cuts the carets' whole lines; carets keep their
## column and merge, as TextEdit's own cut does.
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
		var columns: PackedInt32Array = []
		for index in edit.get_caret_count():
			columns.append(edit.get_caret_column(index))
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
		for index in edit.get_caret_count():
			edit.set_caret_column(mini(columns[index], edit.get_line(edit.get_caret_line(index)).length()), false, index)
		edit.merge_overlapping_carets()
	edit.end_complex_operation()


## The host's _paste(). Pasted shortcodes a provider claims become chips.
func paste(caret: int) -> void:
	paste_text(DisplayServer.clipboard_get(), caret)


## Pastes pasted at caret (-1: every caret, one line each when the counts match), as _paste() does.
## Placeholder characters in pasted are dropped: only this helper may put them in the buffer.
func paste_text(pasted: String, caret: int) -> void:
	if not edit.editable:
		return
	var clipboard := pasted.replace("\r", "")
	if _is_active() and _placeholder_regex.search(clipboard):
		push_warning("[Dialogic] Pasted text held Private Use Area characters, which chips use as placeholders; they were removed.")
		clipboard = strip_placeholders(clipboard)
	if single_line:
		clipboard = clipboard.replace("\n", " ")
	if edit.get_caret_count() == 1 and not edit.has_selection(0) and not _line_copy.is_empty() and _line_copy == clipboard:
		edit.insert_text(collapse(clipboard, edit.get_caret_line()), edit.get_caret_line(), 0)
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
		var text := lines[index] if line_per_caret else clipboard
		edit.insert_text_at_caret(collapse(text, edit.get_caret_line(carets[index])), carets[index])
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

## Opens the search popup to insert a chip at the caret. A command typed before the caret ("[em",
## see DialogicChipRegistry.get_typed_command()) starts the query and is replaced by the chip.
func open_insert_popup() -> void:
	var height := edit.get_line_height()
	var anchor := Rect2(edit.get_caret_draw_pos() - Vector2(0, height), Vector2(1, height))
	var line := edit.get_caret_line()
	var column := edit.get_caret_column()
	var command := DialogicChipRegistry.get_typed_command(edit.get_line(line).left(column))
	var start := column - command.length() - 1
	var target := PopupTarget.new(Vector3i(-1, -1, -1), "", _generation)
	if not command.is_empty() and not edit.has_selection():
		target = PopupTarget.new(Vector3i(line, start, column), edit.get_line(line).substr(start, column - start), _generation)
	_show_popup(anchor, _get_context(line), target, command + " " if target.run.x >= 0 else "")


func _on_menu_id_pressed(id: int) -> void:
	if id == INSERT_MENU_ID:
		open_insert_popup()


func _open_popup_on_typed_command() -> void:
	if edit.get_caret_count() == 1 and not edit.has_selection() and edit.has_focus() \
			and not DialogicChipRegistry.get_typed_command(edit.get_line(edit.get_caret_line()).left(edit.get_caret_column())).is_empty():
		open_insert_popup()


## Opens the search popup on the chip at hit (line, start, end), to replace or edit it.
func open_edit_popup(hit: Vector3i) -> void:
	var id := _get_run_id(hit.x, hit.y)
	if id < 0:
		return
	var target := PopupTarget.new(hit, edit.get_line(hit.x).substr(hit.y, hit.z - hit.y), _generation)
	_show_popup(_get_run_rect(hit.x, Vector2i(hit.y, hit.z)), _get_context(hit.x, _raw_by_id[id]), target)


## The popup, once opened; null before.
func get_popup() -> DialogicChipSearchPopup:
	return _popup


func _show_popup(anchor: Rect2, context: DialogicChipContext, target: PopupTarget, query := "") -> void:
	if _popup == null:
		_popup = DialogicChipSearchPopup.new_from_scene()
		edit.add_child(_popup, false, Node.INTERNAL_MODE_BACK)
		_popup.chosen.connect(apply_chosen)
	_popup.open(Rect2(edit.get_screen_position() + anchor.position, anchor.size), context, target, query)


## Puts shortcode where target says: over the chip or typed command it replaces, else at the caret.
func apply_chosen(shortcode: String, target: PopupTarget) -> void:
	if not DialogicChipRegistry.claims(shortcode):
		push_error("[Dialogic] The chip popup returned '%s', which no chip provider claims." % shortcode)
		return
	if target.generation != _generation:
		push_warning("[Dialogic] The text was reloaded while the chip popup was open; '%s' was not inserted." % shortcode)
		return
	var run := target.run
	# The chip may have moved while a create dialog was open; then it inserts at the caret.
	if run.x >= 0 and (run.x >= edit.get_line_count() or edit.get_line(run.x).substr(run.y, run.z - run.y) != target.text):
		run = Vector3i(-1, -1, -1)
	var version_before := edit.get_version()
	edit.begin_complex_operation()
	if run.x >= 0:
		var chip := collapse(shortcode, run.x)
		edit.remove_text(run.x, run.y, run.x, run.z)
		edit.insert_text(chip, run.x, run.y)
		edit.set_caret_line(run.x, false)
		edit.set_caret_column(run.y + chip.length(), false)
	else:
		if edit.has_selection():
			edit.delete_selection()
		edit.insert_text_at_caret(collapse(shortcode, edit.get_caret_line()))
	chip_applied.emit(shortcode, run.x if run.x >= 0 else edit.get_caret_line())
	edit.end_complex_operation()
	if _applying_host_undo.is_valid():
		_host_undos[version_before] = _applying_host_undo
		_applying_host_undo = Callable()
	edit.grab_focus()

#endregion


#region DRAWING
################################################################################

## The host's _get_tooltip(): a chip's problem, else its tooltip, else its raw shortcode; empty
## off chips.
func get_tooltip(at: Vector2) -> String:
	if not _is_active():
		return ""
	var hit := _get_chip_at(at)
	var id := _get_run_id(hit.x, hit.y) if hit.x >= 0 else -1
	if id < 0:
		return ""
	var info := _get_info(id, hit.x)
	if not info.problem.is_empty():
		return info.problem
	return info.tooltip if not info.tooltip.is_empty() else _raw_by_id[id]


func _draw_chips() -> void:
	if not _is_active() or edit.get_line_count() == 0:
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
	if info.is_planned:
		_draw_planned_outline(rect.grow_individual(-1, 0, -1, 0), scale)

	# Centred in the run, which rounds up to whole pads; a run narrower than the content (a font
	# change since it was made) trims the label rather than spilling over the neighbouring text.
	var label := _shape_label(info, _font(), _font_size())
	var padding := CHIP_PADDING * scale
	var x := rect.position.x + maxf((rect.size.x - _get_content_width(info, label, _font(), _font_size())) / 2.0, padding)
	var text_color := Color(info.text_color, PLANNED_ALPHA if info.is_planned else 0.95)
	var icon_side := _get_icon_side(info, _font(), _font_size())
	if icon_side > 0.0:
		_overlay.draw_texture_rect(info.icon, Rect2(x, rect.get_center().y - icon_side / 2.0, icon_side, icon_side), false, text_color)
		x += icon_side + padding
	# Run by run, so an emoji keeps its own colours whatever the label's colour is; a run that
	# doesn't fit is trimmed and ends the label.
	var baseline := rect.get_center().y - label.get_size().y / 2.0 + label.get_line_ascent()
	for run in _split_emoji_runs(info.label):
		var room := rect.end.x - padding - x
		if room < 1.0:
			break
		var line := TextLine.new()
		line.add_string(run, _font(), _font_size())
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.width = room
		var run_color := Color(Color.WHITE, text_color.a) if _is_emoji(run.unicode_at(0)) else text_color
		line.draw(_overlay.get_canvas_item(), Vector2(x, baseline - line.get_line_ascent()), run_color)
		x += line.get_size().x


## Cancels a colour the edit's modulate puts on its text, so the chips keep their own colours.
func cancel_host_tint(tint: Color) -> void:
	if _overlay == null:
		return
	_overlay.modulate = Color(1.0 / maxf(tint.r, MIN_TINT_CHANNEL), 1.0 / maxf(tint.g, MIN_TINT_CHANNEL), 1.0 / maxf(tint.b, MIN_TINT_CHANNEL))


# label cut where emoji and other text meet, in order.
static func _split_emoji_runs(label: String) -> PackedStringArray:
	var runs := PackedStringArray()
	var start := 0
	for i in range(1, label.length()):
		if _is_emoji(label.unicode_at(i)) != _is_emoji(label.unicode_at(i - 1)):
			runs.append(label.substr(start, i - start))
			start = i
	if start < label.length():
		runs.append(label.substr(start))
	return runs


# Emoji and the joiners that build one from several (variation selector, zero-width joiner).
static func _is_emoji(code: int) -> bool:
	return code >= 0x1F000 or (code >= 0x2600 and code <= 0x27BF) or code == 0xFE0F or code == 0x200D


# A thin dashed outline on the straight parts of rect's edges; the corners stay open.
func _draw_planned_outline(rect: Rect2, scale: float) -> void:
	var color := Color(1, 1, 1, PLANNED_OUTLINE_ALPHA)
	var dash := PLANNED_DASH * scale
	var corner := rect.size.y * 0.35
	var top := rect.position.y + 0.5
	var bottom := rect.end.y - 0.5
	var left := rect.position.x + 0.5
	var right := rect.end.x - 0.5
	_overlay.draw_dashed_line(Vector2(left + corner, top), Vector2(right - corner, top), color, 1.0, dash)
	_overlay.draw_dashed_line(Vector2(left + corner, bottom), Vector2(right - corner, bottom), color, 1.0, dash)
	_overlay.draw_dashed_line(Vector2(left, top + corner), Vector2(left, bottom - corner), color, 1.0, dash)
	_overlay.draw_dashed_line(Vector2(right, top + corner), Vector2(right, bottom - corner), color, 1.0, dash)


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
		var columns := colors.keys()
		columns.sort()
		var previous: Color = Color.WHITE
		var after := Color.WHITE
		for column in columns:
			if column <= found.get_start():
				previous = colors[column].color
		after = previous
		for column in columns:
			if column > found.get_start() and column <= found.get_end():
				after = colors[column].color
				colors.erase(column)
		colors[found.get_start()] = {"color": Color(previous, 0.0)}
		colors[found.get_end()] = {"color": after}
	return colors

#endregion
