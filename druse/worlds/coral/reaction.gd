class_name Reaction
extends RefCounted
## Runs reaction.glsl on the graphics card and offers the result as a texture: the living
## pattern behind the coral. Without a RenderingDevice (headless) it does nothing.

const SIZE := Vector2i(704, 396)

## Red and green are the two chemicals; green draws the stripes.
var texture := Texture2DRD.new()
## See the push constants in reaction.glsl.
var reach := PackedFloat32Array([1.4, 1.4, 1.4, 1.4, 1.4, 1.4, 1.4, 1.4])
var seeds := Vector4.ZERO
var seed_power := Vector2.ZERO
var ripple := 0.0
var ripple_power := 0.0
var half_size := Vector2(2.08, 1.17)
var feed := 0.046

var _device: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _images: Array[RID] = []
## [binding, image]: read from set 0, write to set 1, for both directions
var _sets: Array = []
var _fresh := true


func _init() -> void:
	_device = RenderingServer.get_rendering_device()
	if _device:
		RenderingServer.call_on_render_thread(_build)


func _build() -> void:
	_shader = _device.shader_create_from_spirv((load("res://worlds/coral/reaction.glsl") as RDShaderFile).get_spirv())
	_pipeline = _device.compute_pipeline_create(_shader)
	var format := RDTextureFormat.new()
	format.width = SIZE.x
	format.height = SIZE.y
	format.format = RenderingDevice.DATA_FORMAT_R16G16_SFLOAT
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	for i in 2:
		_images.append(_device.texture_create(format, RDTextureView.new()))
	for i in 2:
		_sets.append([_bind_to(_images[i], 0), _bind_to(_images[1 - i], 1)])
	texture.texture_rd_rid = _images[0]


func _bind_to(image: RID, index: int) -> RID:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniform.binding = 0
	uniform.add_id(image)
	return _device.uniform_set_create([uniform], _shader, index)


## Advances by pairs of steps, so the result always ends up in the shown image.
func run(pairs: int) -> void:
	if _device == null or pairs <= 0:
		return
	var now := reach.duplicate()
	now.append_array([seeds.x, seeds.y, seeds.z, seeds.w, seed_power.x, seed_power.y, ripple, ripple_power,
		half_size.x, half_size.y, feed, 0.0])
	RenderingServer.call_on_render_thread(_dispatch.bind(now, pairs * 2))


func _dispatch(now: PackedFloat32Array, steps: int) -> void:
	if _fresh:
		_fresh = false
		now[-1] = 1.0
		_steps(now, 2)
		now[-1] = 0.0
	_steps(now, steps)


func _steps(now: PackedFloat32Array, count: int) -> void:
	var bytes := now.to_byte_array()
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipeline)
	_device.compute_list_set_push_constant(list, bytes, bytes.size())
	for i in count:
		_device.compute_list_bind_uniform_set(list, _sets[i % 2][0], 0)
		_device.compute_list_bind_uniform_set(list, _sets[i % 2][1], 1)
		_device.compute_list_dispatch(list, ceili(SIZE.x / 8.0), ceili(SIZE.y / 8.0), 1)
		_device.compute_list_add_barrier(list)
	_device.compute_list_end()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _device:
		texture.texture_rd_rid = RID()
		RenderingServer.call_on_render_thread(_free_all.bind(_device, _images, _shader))


## Static, because the object is already gone when the render thread gets to it. The sets
## and the pipeline go with the images and the shader they were made from.
static func _free_all(device: RenderingDevice, images: Array[RID], shader: RID) -> void:
	for rid: RID in images + [shader]:
		if rid.is_valid():
			device.free_rid(rid)
