class_name RingSparks
extends MultiMeshInstance3D
## Sparks that fly off the player's bar while it holds a long one, as from a grinding wheel.

const SPARKS := 140
const STEADY := 95.0

var color := Color.WHITE
var _sparks: Array[LaserEnds.Spark] = []
var _due := 0.0
var _next := 0
var _random := RandomNumberGenerator.new()


func _init() -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = SPARKS
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-3, -3, -2), Vector3(6, 6, 4))
	material_override = ShaderMaterial.new()
	material_override.shader = preload("res://play/dial/laser_spark.gdshader")
	for i in SPARKS:
		_sparks.append(LaserEnds.Spark.new())


func clear() -> void:
	for spark in _sparks:
		spark.age = spark.life
	follow(0.0)


## While it is held: from anywhere along the bar, and most from its two ends.
func grind(middle: Vector2, angle: float, delta: float) -> void:
	_due += delta * STEADY
	while _due >= 1.0:
		_due -= 1.0
		var share := _random.randf_range(-1.0, 1.0)
		if _random.randf() < 0.65:
			share = signf(share)
		_throw(middle, angle, share, 0.8)


func throw_all(middle: Vector2, angle: float, count := 60) -> void:
	for i in count:
		_throw(middle, angle, signf(_random.randf() - 0.5) if i % 2 else _random.randf_range(-1.0, 1.0), 1.25)


func _throw(middle: Vector2, angle: float, share: float, force: float) -> void:
	var spark := _sparks[_next]
	_next = (_next + 1) % SPARKS
	var out := Vector2.from_angle(angle + share * RingPlace.HALF_ANGLE)
	var along := Vector2(-out.y, out.x) * share
	var way := (along * _random.randf_range(0.2, 1.0) + out * _random.randf_range(0.15, 0.9)).normalized()
	var foot := middle + out * (RingPlace.LAND - 0.03)
	spark.at = Vector3(foot.x, foot.y, 0.10)
	spark.speed = Vector3(way.x, way.y, _random.randf_range(-0.1, 0.45)) * _random.randf_range(0.4, 1.7) * force
	spark.age = 0.0
	spark.life = _random.randf_range(0.18, 0.55)


func follow(delta: float) -> void:
	for i in SPARKS:
		var spark := _sparks[i]
		spark.age += delta
		var left := 1.0 - spark.age / spark.life
		if left <= 0.0:
			multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 1e-4), Vector3.ZERO))
			multimesh.set_instance_color(i, Color.BLACK)
			continue
		spark.speed *= exp(-2.2 * delta)
		spark.speed.y -= 1.1 * delta
		spark.at += spark.speed * delta
		var flat_ := Vector2(spark.speed.x, spark.speed.y)
		var way := flat_.normalized() if flat_.length() > 1e-3 else Vector2.UP
		var long := maxf(flat_.length() * 0.055, 0.010)
		multimesh.set_instance_transform(i, Transform3D(Basis(Vector3(way.y, -way.x, 0.0) * 0.009, Vector3(way.x, way.y, 0.0) * long, Vector3.BACK), spark.at))
		var hot := color.lerp(Color.WHITE, 0.75 * left * left)
		multimesh.set_instance_color(i, Color(hot.r, hot.g, hot.b) * minf(left * 1.6, 1.0))
