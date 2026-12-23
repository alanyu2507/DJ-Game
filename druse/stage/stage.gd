class_name Stage
extends Node3D
## The parts every world shares: studio light, paper backdrop, camera and glass dial.

## The lens while playing, in degrees: at rest, how much it narrows while a drop builds, and
## how much it opens at the drop. The camera moves to keep the dial the same size, so only
## the depth of the world behind it stretches.
const LENS := 30.0
const LENS_BUILD := 6.0
const LENS_DROP := 9.0
## Half the height of the dial's plane that a wide picture shows.
const HALF_HEIGHT := 1.17
## What is left of the studio at night, and the color of its paper then.
const NIGHT_LIGHT := 0.05
const NIGHT_PAPER := Color(0.055, 0.032, 0.14)

@onready var camera: Camera3D = $Camera
@onready var dial: Dial = $Dial

var _eye := Vector3.ZERO
var _half_height := HALF_HEIGHT
var _lean := 0.0

@onready var _surroundings: WorldEnvironment = $WorldEnvironment
@onready var _studio := _surroundings.environment
@onready var _paper := ($Backdrop as MeshInstance3D).material_override as ShaderMaterial
@onready var _day := {key = ($Key as Light3D).light_energy, kicker = ($Kicker as Light3D).light_energy,
	sky = _studio.background_energy_multiplier, glow = _studio.glow_intensity}


## Fits the dial to a wide (game) or tall (poster) picture.
func frame(tall: bool) -> void:
	_half_height = 1.737 if tall else HALF_HEIGHT
	_eye = Vector3(0.0, -0.18 if tall else 0.0, distance_for(camera.fov, _half_height))
	camera.position = _eye
	camera.rotation = Vector3.ZERO


## How far the camera stands from the dial to see it at its usual size.
static func distance_for(lens := LENS, half_height := HALF_HEIGHT) -> float:
	return half_height / tan(deg_to_rad(lens * 0.5))


## Lets the camera follow the music, and turns the studio's lights down as night (0..1) falls.
func follow(live: Live, night: float, delta: float) -> void:
	var lens := LENS - LENS_BUILD * live.build + LENS_DROP * live.drop
	camera.fov = lerpf(camera.fov, lens, 1.0 - exp(-delta * (3.0 if live.drop > 0.5 else 1.2)))
	_eye.z = distance_for(camera.fov, _half_height)
	# Lean towards the deck that is heard more.
	var pull := 0.0
	for stem in 4:
		pull += (live.energy[4 + stem] - live.energy[stem]) * 0.12
	_lean = lerpf(_lean, clampf(pull, -0.22, 0.22), 1.0 - exp(-delta * 0.8))
	if _surroundings.environment != _studio:
		return
	var left := lerpf(1.0, NIGHT_LIGHT, night)
	($Key as Light3D).light_energy = _day.key * left
	($Kicker as Light3D).light_energy = _day.kicker * left
	_studio.background_energy_multiplier = _day.sky * left
	_studio.glow_intensity = lerpf(_day.glow, 0.7, night)
	_paper.set_shader_parameter("shade", Color.WHITE.lerp(NIGHT_PAPER, night))


## The paper backdrop, for a world that lights it.
func paper() -> ShaderMaterial:
	return _paper


## Swaps the studio's light, sky and backdrop for a world's own, or brings them back (null).
func surround(environment: Environment) -> void:
	_surroundings.environment = environment if environment else _studio
	for part: Node3D in [$Backdrop, $Key, $Kicker]:
		part.visible = environment == null


func pose(time: float) -> void:
	dial.pose(time)
	# A hand's width of sway gives the glass and rocks parallax.
	camera.position = _eye + Vector3(sin(time * 0.23) * 0.16 + _lean, sin(time * 0.31 + 1.0) * 0.08, 0.0)
	camera.look_at(Vector3(0.0, _eye.y, 0.0))
