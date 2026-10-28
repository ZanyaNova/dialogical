@tool
class_name DialogicAddEventButton
extends Button

## Right-clicked: the user asks to pick this event's color.
signal color_menu_requested

@export var visible_name := ""
@export var event_id := ""
@export var event_icon: Texture:
	get:
		return event_icon
	set(texture):
		event_icon = texture
		icon = event_icon
@export var event_sorting_index: int = 0
@export var resource: DialogicEvent
@export var dialogic_color_name := ""
## Injected by the visual editor; previews keep the defaults.
var settings := DialogicVisualEditorSettings.new()


func _ready() -> void:
	if get_parent() is SubViewport:
		return

	custom_minimum_size = Vector2(get_theme_font("font", "Label").get_string_size(text).x+35,30) * DialogicUtil.get_editor_scale()

	add_theme_color_override("font_color", get_theme_color("font_color", "Editor"))
	add_theme_color_override("font_color_hover", get_theme_color("accent_color", "Editor"))


	var tooltip_box := StyleBoxFlat.new()
	tooltip_box.bg_color = get_theme_color("background", "Editor")
	tooltip_box.set_border_width_all(1)
	tooltip_box.border_width_left = 5 * int(DialogicUtil.get_editor_scale())
	theme.set_stylebox("panel", "TooltipPanel", tooltip_box)

	apply_base_button_style()
	settings.changed.connect(_on_settings_changed.unbind(1))


func apply_base_button_style() -> void:
	var nstyle: StyleBoxFlat = get_parent().get_theme_stylebox("normal", "Button").duplicate()
	nstyle.border_width_left = 5 * int(DialogicUtil.get_editor_scale())
	add_theme_stylebox_override("normal", nstyle)
	var hstyle: StyleBoxFlat = get_parent().get_theme_stylebox("hover", "Button").duplicate()
	hstyle.border_width_left = 5 * int(DialogicUtil.get_editor_scale())
	add_theme_stylebox_override("hover", hstyle)
	set_color(resource.event_color)


func set_color(color:Color) -> void:
	var style := get_theme_stylebox("normal", "Button")
	style.border_color = color
	add_theme_stylebox_override("normal", style)
	style = get_theme_stylebox("hover", "Button")
	style.border_color = color
	add_theme_stylebox_override("hover", style)

	var tooltip_box : StyleBoxFlat = theme.get_stylebox("panel", "TooltipPanel")
	tooltip_box.border_color = color
	theme.set_stylebox("panel", "TooltipPanel", tooltip_box)


func toggle_name(on:= false) -> void:
	%IconTexture.visible = not on
	if not on:
		# The icon fills a block the size of a timeline icon, as %IconTexture fills %IconPanel there.
		text = ""
		icon = null
		custom_minimum_size = Vector2.ONE * DialogicUtil.EVENT_ICON_SIZE * DialogicUtil.get_editor_scale()
		%IconTexture.texture = event_icon
		_apply_icon_block_style()
	else:
		text = visible_name
		icon = event_icon
		custom_minimum_size = Vector2(get_theme_font("font", "Label").get_string_size(text).x+35,30) * DialogicUtil.get_editor_scale()
		remove_theme_stylebox_override("pressed")
		apply_base_button_style()


## The collapsed look: a block of the event's color behind the icon, or, without icon
## backgrounds (DialogicVisualEditorSettings.icon_backgrounds), the icon itself in that color.
func _apply_icon_block_style() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = resource.event_color if settings.icon_backgrounds else Color.TRANSPARENT
	style.set_corner_radius_all(int(5 * DialogicUtil.get_editor_scale()))
	add_theme_stylebox_override("normal", style)
	var hover_style: StyleBoxFlat = style.duplicate()
	hover_style.bg_color = resource.event_color.lightened(0.2)
	if not settings.icon_backgrounds:
		hover_style.bg_color.a = 0.2
	add_theme_stylebox_override("hover", hover_style)
	add_theme_stylebox_override("pressed", hover_style)
	%IconTexture.modulate = DialogicUtil.get_event_icon_tint(resource, Color.WHITE if settings.icon_backgrounds else resource.event_color)


func _on_settings_changed() -> void:
	if %IconTexture.visible:
		_apply_icon_block_style()


## Shows resource's color again, after the user changed it.
func refresh_color() -> void:
	set_color(resource.event_color)
	if %IconTexture.visible:
		_apply_icon_block_style()


func _gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouseButton
	if mouse and mouse.button_index == MOUSE_BUTTON_RIGHT and mouse.pressed:
		accept_event()
		color_menu_requested.emit()


func _on_button_down() -> void:
	find_parent("VisualEditor").get_node("%TimelineArea").start_dragging(1, resource)


func _make_custom_tooltip(for_text: String) -> Object:
	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.text = "[b]{0}[/b]\n{1}".format(Array(for_text.split("\n", false, 2)))
	rtl.fit_content = true
	rtl.custom_minimum_size.x = 300*DialogicUtil.get_editor_scale()
	return rtl
