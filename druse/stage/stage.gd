class_name Stage
extends Node3D
## The parts every world shares: studio light, paper backdrop, camera and glass dial.

@onready var camera: Camera3D = $Camera
@onready var dial: Dial = $Dial

var _eye := Vector3.ZERO

@onready var _surroundings: WorldEnvironment = $WorldEnvironment
@onready var _studio := _surroundings.environment


## Fits the dial to a wide (game) or tall (poster) picture.
func frame(tall: bool) -> void:
	var half_height := 1.737 if tall else 1.17
	var distance := half_height / tan(deg_to_rad(camera.fov * 0.5))
	_eye = Vector3(0.0, -0.18 if tall else 0.0, distance)
	camera.position = _eye
	camera.rotation = Vector3.ZERO


## Swaps the studio's light, sky and backdrop for a world's own, or brings them back (null).
func surround(environment: Environment) -> void:
	_surroundings.environment = environment if environment else _studio
	for part: Node3D in [$Backdrop, $Key, $Kicker]:
		part.visible = environment == null


func pose(time: float) -> void:
	dial.pose(time)
	# A hand's width of sway gives the glass and rocks parallax.
	camera.position = _eye + Vector3(sin(time * 0.23) * 0.16, sin(time * 0.31 + 1.0) * 0.08, 0.0)
	camera.look_at(Vector3(0.0, _eye.y, 0.0))
