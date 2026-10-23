@tool
extends DialogicVisualEditorField


var file_path: String


func _ready() -> void:
	# The root must stay a DialogicVisualEditorField, so it takes the flat look rather than the class.
	DialogicFlatButton.apply_style((self as Control) as Button)
	self.pressed.connect(_on_pressed)
	%AudioStreamPlayer.finished.connect(_on_finished)


#region OVERWRITES
################################################################################


## To be overwritten
func _set_value(value:Variant) -> void:
	file_path = value
	self.disabled = file_path.is_empty()
	_stop()

#endregion


#region SIGNAL METHODS
################################################################################

func _on_pressed() -> void:
	if %AudioStreamPlayer.playing:
		_stop()
	elif not file_path.is_empty():
		_play()


func _on_finished() -> void:
	_stop()

#endregion


func _stop() -> void:
	%AudioStreamPlayer.stop()
	%AudioStreamPlayer.stream = null
	self.icon = get_theme_icon("Play", "EditorIcons")


func _play() -> void:
	if ResourceLoader.exists(file_path):
		%AudioStreamPlayer.stream = load(file_path)
		%AudioStreamPlayer.play()
		self.icon = get_theme_icon("Stop", "EditorIcons")
