class_name GlassShape
extends RefCounted
## Builds the solid pieces of the dial: two half discs, a tall bar between them, and the
## cuffs that ride on the rim. glass_body.gdshader repeats piece_distance() and the sizes.

const HALF_THICK := 0.13
const BEVEL := 0.07
const GAP_X := 0.235
const BAR := Vector2(0.185, 0.965)

enum Piece { LEFT, RIGHT, BAR }


## Distance to the outline of a piece in dial space, negative inside.
static func piece_distance(piece: Piece, p: Vector2) -> float:
	if piece == Piece.BAR:
		var q := p.abs() - BAR + Vector2.ONE * BEVEL
		return minf(maxf(q.x, q.y), 0.0) + q.max(Vector2.ZERO).length() - BEVEL
	# A half disc drawn BEVEL smaller, then grown by BEVEL, which rounds its corners.
	var x := p.x if piece == Piece.RIGHT else -p.x
	var y := absf(p.y)
	var flat_side := GAP_X + BEVEL
	var round_side := 1.0 - BEVEL
	var corner := sqrt(round_side * round_side - flat_side * flat_side)
	var r := p.length()
	if x < flat_side and y > corner or x / r * round_side < flat_side and r > round_side:
		return Vector2(x - flat_side, y - corner).length() - BEVEL
	return maxf(flat_side - x, r - round_side) - BEVEL


## A slab with that outline and round edges.
static func slab(piece: Piece) -> ArrayMesh:
	const AROUND := 720
	const ROUND := 7
	var middle := Vector2.ZERO if piece == Piece.BAR else Vector2(0.6 if piece == Piece.RIGHT else -0.6, 0.0)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := (ROUND + 1) * 2
	for i in AROUND:
		var way := Vector2.from_angle(TAU * i / AROUND)
		var near := 0.0
		var far := 2.0
		for step in 24:
			var half := (near + far) * 0.5
			if piece_distance(piece, middle + way * half) < 0.0:
				near = half
			else:
				far = half
		var edge := middle + way * near
		const E := 0.0005
		var out := Vector2(piece_distance(piece, edge + Vector2(E, 0)) - piece_distance(piece, edge - Vector2(E, 0)),
			piece_distance(piece, edge + Vector2(0, E)) - piece_distance(piece, edge - Vector2(0, E))).normalized()
		for ring in rings:
			var front := ring <= ROUND
			var turn := (float(ring) if front else float(rings - 1 - ring)) / ROUND * PI * 0.5
			var side := 1.0 if front else -1.0
			var at := edge - out * BEVEL * (1.0 - sin(turn))
			tool.set_normal(Vector3(out.x * sin(turn), out.y * sin(turn), side * cos(turn)))
			tool.add_vertex(Vector3(at.x, at.y, side * (HALF_THICK - BEVEL + BEVEL * cos(turn))))
	for side in [1.0, -1.0]:
		tool.set_normal(Vector3(0, 0, side))
		tool.add_vertex(Vector3(middle.x, middle.y, side * HALF_THICK))
	for i in AROUND:
		var a := i * rings
		var b := (i + 1) % AROUND * rings
		for ring in rings - 1:
			_quad(tool, a + ring, b + ring, b + ring + 1, a + ring + 1)
		_triangle(tool, AROUND * rings, b, a)
		_triangle(tool, AROUND * rings + 1, a + rings - 1, b + rings - 1)
	return tool.commit()


## A sleeve around the rim. x runs along it (0 to 1), y and z are its cross-section, and
## rim_cuff.gdshader bends it into place.
static func cuff() -> ArrayMesh:
	const ALONG := 48
	const AROUND := 32
	const SIZE := Vector2(0.034, HALF_THICK + 0.026)
	const ROUND := 0.026
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in ALONG + 1:
		for j in AROUND:
			var way := Vector2.from_angle(TAU * (j + 0.5) / AROUND)
			var corner := (way * 10.0).clamp(-SIZE + Vector2.ONE * ROUND, SIZE - Vector2.ONE * ROUND)
			var at := corner + way * ROUND
			tool.set_normal(Vector3(0, way.x, way.y))
			tool.add_vertex(Vector3(float(i) / ALONG, at.x, at.y))
	for end in 2:
		for j in AROUND:
			var way := Vector2.from_angle(TAU * (j + 0.5) / AROUND)
			var at := (way * 10.0).clamp(-SIZE + Vector2.ONE * ROUND, SIZE - Vector2.ONE * ROUND) + way * ROUND
			tool.set_normal(Vector3(end * 2.0 - 1.0, 0, 0))
			tool.add_vertex(Vector3(end, at.x, at.y))
		tool.set_normal(Vector3(end * 2.0 - 1.0, 0, 0))
		tool.add_vertex(Vector3(end, 0, 0))
	for i in ALONG:
		for j in AROUND:
			var k := (j + 1) % AROUND
			_quad(tool, i * AROUND + j, i * AROUND + k, (i + 1) * AROUND + k, (i + 1) * AROUND + j)
	for end in 2:
		var first := (ALONG + 1) * AROUND + end * (AROUND + 1)
		for j in AROUND:
			_triangle(tool, first + AROUND, first + j, first + (j + 1) % AROUND)
	return tool.commit()


static func _triangle(tool: SurfaceTool, a: int, b: int, c: int) -> void:
	for i in [a, b, c]:
		tool.add_index(i)


static func _quad(tool: SurfaceTool, a: int, b: int, c: int, d: int) -> void:
	_triangle(tool, a, b, c)
	_triangle(tool, a, c, d)
