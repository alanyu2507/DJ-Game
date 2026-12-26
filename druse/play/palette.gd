class_name Palette
extends Resource
## The colors one world gives the dial, the notes on it and the words around it.
## The defaults are the crystal world's.
##
## The glass is always dark enough for light to glow in it, so notes and words on it are
## bright in every world. Only words outside it depend on the world.

@export_group("Words and signs")
## Song names and other words that lie on the world itself.
@export var outside_text := Color(0.08, 0.07, 0.11)
## The halo behind those words.
@export var pale := Color(0.93, 0.92, 0.95)
## The light on the rim where the port goes next.
@export var accent := Color(0.94, 0.44, 0.10)
## Strike bars, and the flash when one is hit.
@export var strike := Color(0.79, 0.93, 0.20)

@export_group("Lasers")
## The edges of the coming light, and the sparks when the port's ends cut them.
@export var laser := Color(0.25, 0.95, 1.0)
## A laser that missed its end and runs on past the glass.
@export var laser_loose := Color(1.0, 0.32, 0.20)

@export_group("Glass")
## What the glass lets through at its full thickness. Dark enough for the notes to glow.
@export var glass_tint := Color(0.56, 0.52, 0.68)
## Words on the glass.
@export var glass_text := Color(0.97, 0.97, 1.0)
## The clouds that mistakes leave in the glass.
@export var milk := Color(0.86, 0.855, 0.885)
## Light on the cut edges.
@export var edge_light := Color(0.978, 0.982, 1.0)

@export_group("Notes")
## Falling lines and the slit that catches them.
@export var line := Color(1.0, 1.0, 1.0)
## Blocks of the coming mix, from the dial's middle to the rim.
@export var block_inner := Color(1.0, 0.52, 0.16)
@export var block_middle := Color(1.0, 0.42, 0.62)
@export var block_outer := Color(1.0, 0.86, 0.95)

@export_group("Light")
## Glow in the glass for bass, drums, chords and air.
@export var stems: Array[Color] = [Color(0.969, 0.665, 0.349), Color(0.955, 0.634, 0.748),
	Color(0.809, 0.735, 0.978), Color(0.722, 0.936, 0.926)]
## Light leaving the ports, normally and after a strike.
@export var beam := Color(1.0, 0.936, 0.955)
@export var beam_strike := Color(0.906, 1.0, 0.584)
@export var beam_strength := 1.0


func paint_dial(glass: ShaderMaterial) -> void:
	for pair in [["tint", glass_tint], ["milk", milk], ["edge_light", edge_light], ["accent", accent], ["strike_color", strike],
			["line_color", line], ["block_inner", block_inner], ["block_middle", block_middle],
			["block_outer", block_outer], ["laser", laser], ["laser_loose", laser_loose], ["stem_hues", PackedColorArray(stems)]]:
		glass.set_shader_parameter(pair[0], pair[1])


func paint_cuff(metal: ShaderMaterial) -> void:
	metal.set_shader_parameter("light", beam)
	metal.set_shader_parameter("spark_light", beam_strike)


## The accent, light enough to read on dark glass.
func accent_on_glass() -> Color:
	return accent.lerp(Color.WHITE, 0.25)
