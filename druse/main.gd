extends Node3D
## Look test: one world behind the glass dial, no gameplay.
##
## Tab hides the readout, Esc quits. 1 to 4 fix how large the scene is drawn
## (1x, 1.25x, 1.5x, 2x the window); 0 goes back to choosing automatically.
## For renders:  godot --path druse -- --shot=out.png [--at=seconds] [--size=1080x1920] [--scale=2]
##               add --frames=N to write out_0000.png ... at 30 per second

const FRAME_RATE := 30.0

@onready var _stage: Stage = $Stage
@onready var _world: CrystalWorld = $CrystalWorld
@onready var _annotations: Annotations = $Overlay/Annotations
@onready var _sharpness: Sharpness = $Sharpness
@onready var _readout: Label = $Overlay/Readout

var _time := 0.0
var _shot := ""
var _frames := 1
var _tall := false
var _size: PackedStringArray = ["1920", "1080"]


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=")
		match pair[0]:
			"shot": _shot = pair[1]
			"at": _time = float(pair[1])
			"size": _size = pair[1].split("x")
			"scale": get_viewport().scaling_3d_scale = float(pair[1])
			"frames": _frames = int(pair[1])
	if _shot:
		get_window().mode = Window.MODE_WINDOWED
		_sharpness.automatic = false
		get_window().size = Vector2i(int(_size[0]), int(_size[1]))
		await get_tree().process_frame
	get_viewport().size_changed.connect(_fit)
	_fit()
	if _shot:
		_readout.hide()
		set_process(false)
		_render_shots()


func _fit() -> void:
	var size := get_viewport().get_visible_rect().size
	_tall = size.y > size.x
	_readout.add_theme_font_size_override("font_size", int(maxf(size.y / 60.0, 14.0)))
	_stage.frame(_tall)
	_world.arrange(_stage.camera, _tall)
	_annotations.camera = _stage.camera
	_pose()


func _pose() -> void:
	_stage.pose(_time)
	_world.pose(_time)
	_annotations.tags = _world.tags()
	_annotations.queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	_pose()
	var window := get_window().size
	var drawn := _sharpness.render_size()
	_readout.text = "%d fps   %s\nwindow %d x %d   3D drawn at %d x %d (%s)\ngraphics card %.1f ms per frame   processor %.1f ms" % [
		Engine.get_frames_per_second(), RenderingServer.get_video_adapter_name(), window.x, window.y, drawn.x, drawn.y,
		"auto" if _sharpness.automatic else "fixed", _sharpness.gpu_ms, _sharpness.cpu_ms]


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit()
	elif event.is_action_pressed("ui_focus_next"):
		_readout.visible = not _readout.visible
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_0:
			_sharpness.choose_automatically()
		elif event.keycode >= KEY_1 and event.keycode <= KEY_4:
			_sharpness.automatic = false
			_sharpness.pick(event.keycode - KEY_1)


func _render_shots() -> void:
	for i in 3: # let the sky light settle
		await RenderingServer.frame_post_draw
	for i in _frames:
		_pose()
		await RenderingServer.frame_post_draw
		var path := _shot if _frames == 1 else "%s_%04d.%s" % [_shot.get_basename(), i, _shot.get_extension()]
		var image := get_viewport().get_texture().get_image()
		if path.ends_with("jpg"):
			image.save_jpg(path, 0.95)
		else:
			image.save_png(path)
		_time += 1.0 / FRAME_RATE
	get_tree().quit()
