@tool
class_name DialogicFlatButton
extends Button

## The editor's one small-button look: no background until hovered or pressed, then a rounded one
## in tint (neutral while tint is transparent). Icon and text keep the editor font color and only
## change opacity. A button that must extend another class gets the same look from apply_style().

## Opacity of the icon and text at rest; hover and pressed show them fully.
const IDLE_OPACITY := 0.5
## Opacity of the icon and text while disabled.
const DISABLED_OPACITY := 0.2
## Opacity of the hover background drawn in tint.
const TINT_BACKGROUND_ALPHA := 0.3
## Opacity of the hover background without a tint, in the editor font color.
const NEUTRAL_BACKGROUND_ALPHA := 0.1
## Space between the background's edge and the icon or text, in unscaled pixels.
const CONTENT_MARGIN := 4.0

## Hover and pressed background color, usually the owning event's color. Transparent gives a
## neutral background.
@export var tint := Color.TRANSPARENT:
	set(value):
		# A rebound event block sets its event's color again, most often the same one.
		if value == tint:
			return
		tint = value
		if is_node_ready():
			apply_style(self, tint)

## A toggle that stays lit while pressed, for a state worth seeing at a glance (open properties).
## Off, a pressed toggle looks like rest and only hovering lights it.
@export var lit_while_pressed := false:
	set(value):
		lit_while_pressed = value
		if is_node_ready():
			apply_style(self, tint)


func _ready() -> void:
	apply_style(self, tint)


## Gives button the flat look. Needs button inside the editor tree, for the editor theme's colors.
static func apply_style(button: Button, background_tint := Color.TRANSPARENT) -> void:
	var editor_scale := DialogicUtil.get_editor_scale()
	# Opaque: the editor font color carries its own alpha, and hover should show content fully.
	var content := Color(button.get_theme_color("font_color", "Editor"), 1.0)
	var idle := StyleBoxEmpty.new()
	idle.set_content_margin_all(CONTENT_MARGIN * editor_scale)
	var active := StyleBoxFlat.new()
	active.set_content_margin_all(CONTENT_MARGIN * editor_scale)
	active.set_corner_radius_all(int(DialogicUtil.FIELD_CORNER_RADIUS * editor_scale))
	if background_tint.a > 0.0:
		active.bg_color = Color(background_tint, TINT_BACKGROUND_ALPHA)
	else:
		active.bg_color = Color(content, NEUTRAL_BACKGROUND_ALPHA)

	# flat skips every state's stylebox, so the look comes from the overrides instead.
	button.flat = false
	# A toggle stays pressed while on (an expanded body, a collapsed branch), so for toggles pressed
	# looks like rest and only hovering lights up.
	var quiet_pressed := button.toggle_mode and not (button is DialogicFlatButton and (button as DialogicFlatButton).lit_while_pressed)
	var pressed_style: StyleBox = idle if quiet_pressed else active
	var pressed_color := Color(content, IDLE_OPACITY) if quiet_pressed else content
	for state: String in ["normal", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, idle)
	button.add_theme_stylebox_override("pressed", pressed_style)
	for state: String in ["hover", "hover_pressed"]:
		button.add_theme_stylebox_override(state, active)

	var colors: Dictionary[String, Color] = {
		"normal": Color(content, IDLE_OPACITY),
		"focus": Color(content, IDLE_OPACITY),
		"disabled": Color(content, DISABLED_OPACITY),
		"hover": content,
		"pressed": pressed_color,
		"hover_pressed": content,
	}
	for state: String in colors:
		button.add_theme_color_override("icon_%s_color" % state, colors[state])
		# The font's resting color is plain font_color, not font_normal_color.
		var font_name := "font_color" if state == "normal" else "font_%s_color" % state
		button.add_theme_color_override(font_name, colors[state])
