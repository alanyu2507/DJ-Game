class_name Palette
extends Resource
## The colors one world gives the dial, the notes on it and the words around it.
## The defaults are the crystal world's: dark ink on milky glass.
##
## On a dark world, make `ink` light, `pale` and `on_ink` dark, and pick milk, lane and
## block colors that the ink stands out from.

@export_group("Ink")
## Lines, print, falling notes and words on the dial.
@export var ink := Color(0.08, 0.07, 0.11)
## Song names and ruler, which lie on the world itself.
@export var outside_text := Color(0.08, 0.07, 0.11)
## Plates behind words outside the dial. Ink must be readable on it.
@export var pale := Color(0.93, 0.92, 0.95)
## Words on a plate filled with ink.
@export var on_ink := Color.WHITE
## Where to go next: arrows, guides, the current cue.
@export var accent := Color(0.94, 0.44, 0.10)
## The same for words, a little stronger.
@export var accent_text := Color(0.88, 0.36, 0.04)
## The button's color: strike bars, sparks.
@export var strike := Color(0.79, 0.93, 0.20)
## Words and outlines on the strike color.
@export var on_strike := Color(0.08, 0.07, 0.11)

@export_group("Glass")
@export var milk := Color(0.86, 0.855, 0.885)
## How much milk hides the world behind: play wings, middle lane, top and bottom plates.
@export var milk_amount := Vector3(0.34, 0.66, 0.30)
## Light on the cut edges.
@export var edge_light := Color(0.978, 0.982, 1.0)
## Soft colors in the plates: upper right, upper left, lower left, lower right.
## Their alpha is their strength.
@export var plate_glows: Array[Color] = [Color(0.969, 0.748, 0.584, 0.42), Color(0.936, 0.701, 0.832, 0.36),
	Color(0.809, 0.936, 0.936, 0.36), Color(0.969, 0.854, 0.945, 0.42)]

@export_group("Notes")
## Blocks of the coming mix, from the dial's middle to the rim.
@export var block_inner := Color(0.978, 0.68, 0.381)
@export var block_middle := Color(0.991, 0.735, 0.843)
@export var block_outer := Color(1.017, 1.009, 1.022)
## Beat lines and outlines of the blocks.
@export var block_ink := Color(0.08, 0.07, 0.11)
## The lane the lines fall through, and the bowl that catches them.
@export var lane := Color(1.009, 1.009, 1.009)
@export var lane_amount := 0.62
## The port when it is off its block, on it, and on the beat.
@export var port_off := Color(0.906, 0.901, 0.926)
@export var port_on := Color(1.043, 1.034, 1.043)
@export var port_beat := Color(1.063, 0.809, 0.584)

@export_group("Light")
## Glow in the glass for bass, drums, chords and air.
@export var stems: Array[Color] = [Color(0.969, 0.665, 0.349), Color(0.955, 0.634, 0.748),
	Color(0.809, 0.735, 0.978), Color(0.722, 0.936, 0.926)]
## Light leaving the ports, normally and after a strike.
@export var beam := Color(1.0, 0.936, 0.955)
@export var beam_strike := Color(0.906, 1.0, 0.584)
@export var beam_strength := 1.0


func paint_dial(glass: ShaderMaterial) -> void:
	for pair in [["ink_color", ink], ["orange", accent], ["lime", strike], ["strike_ink", on_strike], ["milk", milk],
			["milk_amount", milk_amount], ["edge_light", edge_light], ["block_inner", block_inner],
			["block_middle", block_middle], ["block_outer", block_outer], ["block_ink", block_ink],
			["lane_color", lane], ["lane_amount", lane_amount], ["port_off", port_off], ["port_on", port_on],
			["port_beat", port_beat], ["stem_hues", PackedColorArray(stems)], ["plate_glows", PackedColorArray(plate_glows)]]:
		glass.set_shader_parameter(pair[0], pair[1])


func paint_beams(light: ShaderMaterial) -> void:
	light.set_shader_parameter("tint", beam)
	light.set_shader_parameter("spark_tint", beam_strike)
	light.set_shader_parameter("brightness", beam_strength)
