@tool
class_name DialogicTimelineBackground
extends TextureRect

## The user's background image behind the timeline, under a reverse vignette: its opacity runs from
## background_center_opacity at the middle to background_edge_opacity at the corners, so it can
## frame the rows without sitting under the text. background_blur softens it once, when the image
## or the blur changes, and the blurred texture is kept: drawing it costs no more than a sharp one.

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

## Seconds a blur change waits for the next, so dragging the slider blurs once it rests.
const BLUR_SETTLE_SECONDS := 0.15

var _settings: DialogicVisualEditorSettings
var _material := ShaderMaterial.new()
# The image as read from disk, kept so a blur change doesn't read the file again.
var _source: Image
var _blur_timer := Timer.new()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	expand_mode = EXPAND_IGNORE_SIZE
	stretch_mode = STRETCH_KEEP_ASPECT_COVERED
	_material.shader = Shader.new()
	_material.shader.code = SHADER_CODE
	material = _material
	resized.connect(func() -> void: _material.set_shader_parameter(&"rect_size", size))
	_blur_timer.one_shot = true
	_blur_timer.wait_time = BLUR_SETTLE_SECONDS
	_blur_timer.timeout.connect(_apply_blur)
	add_child(_blur_timer)


func set_settings(visual_settings: DialogicVisualEditorSettings) -> void:
	_settings = visual_settings
	_settings.changed.connect(_on_settings_changed)
	_load_image()
	_apply_vignette()


func _on_settings_changed(key: StringName) -> void:
	if key == &"background_image":
		_load_image()
	elif key == &"background_blur":
		if _blur_timer.is_inside_tree():
			_blur_timer.start()
		else:
			_apply_blur()
	elif key in [&"background_center_opacity", &"background_edge_opacity", &"background_falloff"]:
		_apply_vignette()


func _load_image() -> void:
	_source = null
	var path := _settings.background_image
	if not path.is_empty():
		# Read the raw file rather than load(): the path may be outside the project, unimported.
		_source = Image.load_from_file(path) if FileAccess.file_exists(path) else null
		if not _source:
			push_warning("[Dialogic] Timeline background image '%s' is missing or not an image." % path)
	_apply_blur()


## Shrinks the image by the blur's reach and scales it back up, which spreads each pixel over about
## that many: a soft blur for the cost of two resizes, run only when the image or blur changes.
func _apply_blur() -> void:
	_blur_timer.stop()
	texture = null
	visible = _source != null
	if not _source:
		return
	var blur := _settings.background_blur
	if blur < 1.0:
		texture = ImageTexture.create_from_image(_source)
		return
	var image := _source.duplicate() as Image
	if image.is_compressed():
		image.decompress()
	var full_size := image.get_size()
	var small_size := Vector2i((Vector2(full_size) / (blur + 1.0)).ceil()).max(Vector2i.ONE)
	image.resize(small_size.x, small_size.y, Image.INTERPOLATE_LANCZOS)
	image.resize(full_size.x, full_size.y, Image.INTERPOLATE_CUBIC)
	texture = ImageTexture.create_from_image(image)


func _apply_vignette() -> void:
	_material.set_shader_parameter(&"center_opacity", _settings.background_center_opacity)
	_material.set_shader_parameter(&"edge_opacity", _settings.background_edge_opacity)
	_material.set_shader_parameter(&"falloff", _settings.background_falloff)
