class_name RingShatter
extends Shatter
## A caught bar breaks into splinters around its circle, and a wave runs out from there.
## It stays where the bar was caught, also when the circle moves on.

const COUNT := 34


func setup(deck: int, studio: Texture2D) -> void:
	super(deck, studio)
	_wave.material_override = _material(preload("res://triad/rings/ring_wave.gdshader"))


## `middle`: of the circle. A clean hit breaks it harder, the end of a long bar less.
func burst_at(middle: Vector2, angle: float, force: float) -> void:
	_wave_age = 0.0
	_wave.position = Vector3(middle.x, middle.y, 0.02)
	_wave.material_override.set_shader_parameter("angle", angle)
	_wave.material_override.set_shader_parameter("force", force)
	for i in int(COUNT * force):
		var piece := _pieces[_next]
		_next = (_next + 1) % PIECES
		var share := (i + _random.randf()) / (COUNT * force) * 2.0 - 1.0
		var out := Vector2.from_angle(angle + share * RingPlace.HALF_ANGLE)
		var along := Vector2(-out.y, out.x) * share * 0.35
		var way := (out * _random.randf_range(0.3, 1.35) + along + Vector2(_random.randf_range(-0.2, 0.2), _random.randf_range(-0.1, 0.35))) * force
		piece.at = Vector3(middle.x + out.x * RingPlace.LAND, middle.y + out.y * RingPlace.LAND, 0.10)
		piece.speed = Vector3(way.x, way.y, _random.randf_range(0.3, 1.5) * force)
		piece.axis = Vector3(_random.randfn(), _random.randfn(), _random.randfn() + 0.01).normalized()
		piece.turn = _random.randf() * TAU
		piece.spin = _random.randf_range(-8.0, 8.0)
		var size := 0.026 + 0.080 * pow(_random.randf(), 2.2)
		piece.size = Vector3(size * 0.42, size * _random.randf_range(1.0, 1.7), size * 0.34)
		piece.age = 0.0
		piece.life = _random.randf_range(0.5, 1.1)
