@tool
class_name DialogicTimelineBackground
extends TextureRect

## The user's background image behind the timeline, under a reverse vignette: its opacity runs from
## background_center_opacity at the middle to background_edge_opacity at the corners, so it can
## frame the rows without sitting under the text.

const SHADER_CODE := """
shader_type canvas_item;

uniform vec2 rect_size = vec2(1.0);
uniform float center_opacity = 0.0;
uniform float edge_opacity = 1.0;
uniform float falloff = 2.0;

varying vec2 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	// 0 at the center, 1 at the corners; the ellipse follows the rect's aspect.
	float distance_out = length(local_position / rect_size - 0.5) * sqrt(2.0);
	COLOR.a *= mix(center_opacity, edge_opacity, pow(distance_out, falloff));
}
"""

var _settings: DialogicVisualEditorSettings
var _material := ShaderMaterial.new()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	expand_mode = EXPAND_IGNORE_SIZE
	stretch_mode = STRETCH_KEEP_ASPECT_COVERED
	_material.shader = Shader.new()
	_material.shader.code = SHADER_CODE
	material = _material
	resized.connect(func() -> void: _material.set_shader_parameter(&"rect_size", size))


func set_settings(visual_settings: DialogicVisualEditorSettings) -> void:
	_settings = visual_settings
	_settings.changed.connect(_on_settings_changed)
	_load_image()
	_apply_vignette()


func _on_settings_changed(key: StringName) -> void:
	if key == &"background_image":
		_load_image()
	elif key in [&"background_center_opacity", &"background_edge_opacity", &"background_falloff"]:
		_apply_vignette()


func _load_image() -> void:
	texture = null
	var path := _settings.background_image
	if not path.is_empty():
		# Read the raw file rather than load(): the path may be outside the project, unimported.
		var image := Image.load_from_file(path) if FileAccess.file_exists(path) else null
		if image:
			texture = ImageTexture.create_from_image(image)
		else:
			push_warning("[Dialogic] Timeline background image '%s' is missing or not an image." % path)
	visible = texture != null


func _apply_vignette() -> void:
	_material.set_shader_parameter(&"center_opacity", _settings.background_center_opacity)
	_material.set_shader_parameter(&"edge_opacity", _settings.background_edge_opacity)
	_material.set_shader_parameter(&"falloff", _settings.background_falloff)
