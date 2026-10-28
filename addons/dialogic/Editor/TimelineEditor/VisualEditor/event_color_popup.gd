@tool
class_name DialogicEventColorPopup
extends PopupPanel

## Picks the user's color for an event, opened by right-clicking its palette button. Each pick is
## saved as the event's override (DialogicUtil.set_event_color_override()) as it changes.

## event's color changed: what redraws cheaply follows at once.
signal color_changed(event: DialogicEvent)
## The popup closed after event's color changed: what colored itself when built rebuilds.
signal color_settled(event: DialogicEvent)

const SCENE_PATH := "res://addons/dialogic/Editor/TimelineEditor/VisualEditor/event_color_popup.tscn"

var _event: DialogicEvent = null
var _changed := false

@onready var _title: Label = %Title
@onready var _picker: ColorPicker = %Picker
@onready var _reset: Button = %Reset


static func new_from_scene() -> DialogicEventColorPopup:
	return load(SCENE_PATH).instantiate()


func _ready() -> void:
	_picker.color_changed.connect(_on_picker_color_changed)
	_reset.pressed.connect(_on_reset_pressed)
	popup_hide.connect(_on_popup_hide)


## Shows event's color beside anchor, in screen coordinates.
func open(event: DialogicEvent, anchor: Rect2) -> void:
	_event = event
	_changed = false
	_title.text = event.event_name
	_picker.color = event.event_color
	_reset.disabled = not DialogicUtil.has_event_color_override(event)
	popup(Rect2i(Vector2i(anchor.position + Vector2(anchor.size.x, 0)), Vector2i.ZERO))


func _on_picker_color_changed(color: Color) -> void:
	DialogicUtil.set_event_color_override(_event, color)
	_changed = true
	_reset.disabled = false
	color_changed.emit(_event)


# Back to the color the event's script gives it, own or palette.
func _on_reset_pressed() -> void:
	DialogicUtil.clear_event_color_override(_event)
	_changed = true
	_reset.disabled = true
	_picker.color = _event.event_color
	color_changed.emit(_event)


func _on_popup_hide() -> void:
	if _changed:
		color_settled.emit(_event)
	_event = null
