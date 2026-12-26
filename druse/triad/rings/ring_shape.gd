class_name RingShape
extends RefCounted
## A round slab of glass with round edges. ring_glass.gdshader repeats the sizes.

const HALF_THICK := 0.075
const BEVEL := 0.045


static func disc() -> ArrayMesh:
	const AROUND := 160
	const ROUND := 8
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := (ROUND + 1) * 2
	for i in AROUND:
		var out := Vector2.from_angle(TAU * i / AROUND)
		for ring in rings:
			var front := ring <= ROUND
			var turn := (float(ring) if front else float(rings - 1 - ring)) / ROUND * PI * 0.5
			var way := 1.0 if front else -1.0
			var at := out * (RingPlace.RADIUS - BEVEL * (1.0 - sin(turn)))
			tool.set_normal(Vector3(out.x * sin(turn), out.y * sin(turn), way * cos(turn)))
			tool.add_vertex(Vector3(at.x, at.y, way * (HALF_THICK - BEVEL + BEVEL * cos(turn))))
	for way in [1.0, -1.0]:
		tool.set_normal(Vector3(0, 0, way))
		tool.add_vertex(Vector3(0, 0, way * HALF_THICK))
	for i in AROUND:
		var a := i * rings
		var b := (i + 1) % AROUND * rings
		for ring in rings - 1:
			for corner: int in [a + ring, b + ring, b + ring + 1, a + ring, b + ring + 1, a + ring + 1]:
				tool.add_index(corner)
		for corner: int in [AROUND * rings, b, a, AROUND * rings + 1, a + rings - 1, b + rings - 1]:
			tool.add_index(corner)
	return tool.commit()
