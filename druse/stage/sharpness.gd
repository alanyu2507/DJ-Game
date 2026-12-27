class_name Sharpness
extends Node
## Draws the 3D scene larger than the window when the graphics card has time to spare,
## then shrinks it. That sharpens print and fine rock detail and calms shimmer.
## Every change stops the picture for a moment, so while a level is played it only goes down,
## and only if the picture would stutter anyway.

const STEPS: Array[float] = [1.0, 1.25, 1.5, 2.0]
const MAX_HEIGHT := 3240.0
const SETTLE := 1.5 # seconds of measuring before each change
## Shares of the time for one frame: above BUSY it goes down, and it goes up only if it will
## stay below SPARE. The difference is what a level needs more than the menu.
const BUSY := 0.9
const SPARE := 0.5

var automatic := true
var playing := false
var gpu_ms := 0.0
var cpu_ms := 0.0

var _wait := SETTLE
var _ceiling := STEPS.size() - 1
var _step := 0


func _ready() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


func pick(step: int) -> void:
	_step = clampi(step, 0, STEPS.size() - 1)
	get_viewport().scaling_3d_scale = STEPS[_step]
	_wait = SETTLE


func choose_automatically() -> void:
	automatic = true
	_ceiling = STEPS.size() - 1
	pick(0)


func render_size() -> Vector2i:
	return Vector2i(Vector2(get_window().size) * get_viewport().scaling_3d_scale)


func _process(delta: float) -> void:
	var view := get_viewport().get_viewport_rid()
	gpu_ms = lerpf(gpu_ms, RenderingServer.viewport_get_measured_render_time_gpu(view), 0.1)
	cpu_ms = lerpf(cpu_ms, RenderingServer.viewport_get_measured_render_time_cpu(view), 0.1)
	_wait -= delta
	if not automatic or _wait > 0.0 or gpu_ms <= 0.0:
		return
	_wait = SETTLE
	var refresh := maxf(DisplayServer.screen_get_refresh_rate(), 60.0)
	var budget := 1000.0 / minf(refresh, 120.0)
	if gpu_ms > budget * BUSY and _step > 0:
		_ceiling = _step - 1 # tried it, too slow
		pick(_ceiling)
	elif _step < _ceiling and not playing:
		var growth := pow(STEPS[_step + 1] / STEPS[_step], 2.0)
		if gpu_ms * growth < budget * SPARE and get_window().size.y * STEPS[_step + 1] <= MAX_HEIGHT:
			pick(_step + 1)
