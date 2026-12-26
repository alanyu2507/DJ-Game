// The dial: thick, lightly smoked glass. A look into it is bent at the front, meets the
// music at its depth, and is bent again at the back before it reaches the world.
// Every light of the world shines on its edges and leaves a caustic inside.
//
// Dial space: radius 1, y up, z towards the player. On each half the rim position s runs
// from 0 at the bottom (bass) to 1 at the top (air), 35 to 145 degrees from straight down.
shader_type spatial;
render_mode cull_back, depth_draw_never, shadows_disabled;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D studio : hint_default_black, repeat_enable, filter_linear_mipmap;
instance uniform int piece = 0; // 0 left half, 1 right half, 2 bar

uniform float clock = 0.0;
uniform float cloud = 0.0; // 0 clear, 1 milky: grows with mistakes
uniform float play_alpha = 1.0;

uniform vec3 tint : source_color = vec3(0.62, 0.60, 0.72); // what the glass lets through
uniform vec3 milk : source_color = vec3(0.3);
uniform vec3 edge_light : source_color = vec3(1.0);
uniform vec3 block_inner : source_color;
uniform vec3 block_middle : source_color;
uniform vec3 block_outer : source_color;
uniform vec3 line_color : source_color = vec3(1.0);
uniform vec3 accent : source_color;
uniform vec3 strike_color : source_color;
uniform vec3 laser : source_color = vec3(0.25, 0.95, 1.0);
uniform vec3 laser_loose : source_color = vec3(1.0, 0.32, 0.20);
uniform vec4 stem_hues[4] : source_color;

// The game, filled in by play_dial.gd every frame.
const int MAX_BLOCKS = 16;
const int MAX_MARKS = 40;
const int MAX_LINES = 32;
uniform int segments = 8; // equal parts of each half's rim, see play/chart/segments.gd
uniform float beat = 0.0;
uniform float beats_shown = 8.0;
uniform vec4 blocks[MAX_BLOCKS]; // from, to (plus 2 on the right deck), inner radius, outer radius
uniform int block_count = 0;
uniform vec4 strikes[MAX_MARKS]; // from, to (plus 2 on the right deck), radius, opacity
uniform int strike_count = 0;
uniform vec4 falling[MAX_LINES]; // x, y, width, brightness (negative = missed, fading)
uniform int falling_count = 0;
uniform vec4 nexts[2]; // per deck where the port goes next: from, to, brightness, how far it has filled
uniform vec4 aims[2]; // per deck, during a move, where the coming lasers will land: from, to, how far they are, brightness
uniform vec4 held = vec4(1.0); // how firmly the port's ends hold their lasers: left from, to, right from, to
uniform vec2 sheared = vec2(0.0); // 1 when a deck cuts both lasers on the beat
uniform vec4 boxes[2]; // per deck, where a strike bar must be hit: from, to, brightness, how near the next bar is
uniform vec2 catchers = vec2(0.12); // widths set by the knobs
uniform vec2 caught = vec2(0.0);
uniform vec2 sparks = vec2(0.0);
uniform float energy[8];

const float HALF_THICK = 0.13;
const float BEVEL = 0.07;
const float GAP_X = 0.235;
const vec2 BAR = vec2(0.185, 0.965);
const float IOR = 1.46;
const float WORLD_AWAY = 1.3; // how far behind the glass the world is bent as if it were
const float GOLDEN = 2.39996323;
const float INNER = 0.30;
const float OUTER = 0.86;
const float RIM_FROM = 0.6108652;
const float RIM_SPAN = 1.9198622;
const float LAND = -0.70;
const int TAPS = 18;

varying vec3 at;
varying vec3 facing;
varying flat vec3 eye;
// For light(): the far edge's normal, the notes' edges, and how much of each there is
varying vec3 far_normal;
varying vec3 note_normal;
varying vec4 parts; // edge, far edge, note edge, note
varying vec2 inside_at;

void vertex() {
	at = VERTEX;
	facing = NORMAL;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float piece_distance(vec2 p) {
	if (piece == 2) {
		vec2 q = abs(p) - BAR + BEVEL;
		return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - BEVEL;
	}
	float x = piece == 1 ? p.x : -p.x;
	float y = abs(p.y);
	float flat_side = GAP_X + BEVEL;
	float round_side = 1.0 - BEVEL;
	float corner = sqrt(round_side * round_side - flat_side * flat_side);
	float r = length(p);
	if ((x < flat_side && y > corner) || (x / r * round_side < flat_side && r > round_side)) {
		return length(vec2(x - flat_side, y - corner)) - BEVEL;
	}
	return max(flat_side - x, r - round_side) - BEVEL;
}

vec2 outward(vec2 p) {
	const float e = 0.002;
	vec2 g = vec2(piece_distance(p + vec2(e, 0.0)) - piece_distance(p - vec2(e, 0.0)),
		piece_distance(p + vec2(0.0, e)) - piece_distance(p - vec2(0.0, e)));
	return g / max(length(g), 1e-5);
}

float fill(float d, float pixel) {
	return smoothstep(pixel * 0.7, -pixel * 0.7, d);
}

float box(vec2 p, vec2 middle, vec2 size) {
	vec2 q = abs(p - middle) - size * 0.5;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
}

vec2 on_rim(float side, float s, float r) {
	float a = RIM_FROM + RIM_SPAN * s;
	return vec2(side * sin(a), -cos(a)) * r;
}

vec3 studio_at(vec3 d, float lod) {
	return textureLod(studio, vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI), lod).rgb;
}

// Distance to a wedge of the half disc and the direction out of its nearest edge.
float wedge(float r, float angle, vec4 b, out vec2 out_) {
	float code = b.x > 1.5 ? 2.0 : 0.0;
	if ((code > 1.0) != (piece == 1)) {
		return 1e3;
	}
	float before = sin(clamp(RIM_FROM + RIM_SPAN * (b.x - code) - angle, -1.57, 1.57)) * r;
	float after = sin(clamp(angle - RIM_FROM - RIM_SPAN * (b.y - code), -1.57, 1.57)) * r;
	float sides = max(before, after);
	float ends = max(b.z - r, r - b.w);
	out_ = sides > ends ? vec2(0.0, before > after ? -1.0 : 1.0) : vec2(b.z - r > r - b.w ? -1.0 : 1.0, 0.0);
	return max(sides, ends);
}

vec3 block_light(float r) {
	vec3 c = mix(block_inner, block_middle, smoothstep(INNER, 0.60, r));
	return mix(c, block_outer, smoothstep(0.62, OUTER, r) * 0.45);
}

// Distance to a straight line out from the dial's middle at rim position s.
float ray(float r, float angle, float s) {
	float off = angle - RIM_FROM - RIM_SPAN * s;
	return abs(sin(clamp(off, -1.57, 1.57))) * r;
}

// The coming mix: bars of colored light in the glass. glow is added, veil dims what is behind.
void draw_half(vec2 p, float pixel, inout vec3 glow, inout float veil, inout vec3 cut_normal, inout vec2 notes) {
	float side = piece == 0 ? -1.0 : 1.0;
	int deck = piece;
	float r = length(p);
	float angle = atan(p.x * side, -p.y);
	vec2 radial = p / max(r, 1e-4);
	vec2 tangent = vec2(-radial.y, radial.x) * side;
	float kick = exp(-fract(beat) * 4.0) * step(0.0, beat);
	vec2 hold = deck == 0 ? held.xy : held.zw;
	float whole_hold = min(hold.x, hold.y);

	for (int i = 0; i < block_count; i++) {
		vec2 out_;
		float d = wedge(r, angle, blocks[i], out_);
		if (d > 0.22) {
			continue;
		}
		vec3 c = block_light(r);
		// Light that nobody cuts goes to waste: it is gray until the port is in place
		float arrived = smoothstep(OUTER - 0.02, OUTER - 0.002, blocks[i].w);
		c = mix(c, vec3(dot(c, vec3(0.3, 0.5, 0.2))) * 0.42, (1.0 - whole_hold) * arrived);
		float born = smoothstep(INNER - 0.01, INNER + 0.20, r); // it lights up on its way out
		float lit = fill(d, pixel);
		float near_rim = smoothstep(0.55, OUTER, r);
		// Light is strongest at the cut edges and hangs as haze between them
		float edge = smoothstep(0.030, 0.0, -d);
		float streaks = 0.90 + 0.10 * sin(angle * 9.0 + r * 7.0 - clock * 0.9);
		float body = (0.24 + 0.24 * near_rim + 0.16 * kick * near_rim) * streaks * (0.45 + 0.75 * exp(d * 15.0));
		glow += c * lit * born * (body + edge * edge * 1.05);
		glow += c * (1.0 - lit) * born * exp(-max(d, 0.0) * 26.0) * 0.20;
		veil *= 1.0 - 0.58 * lit * born;
		// A fine cut across it on each bar
		float when = beat + (OUTER - r) / (OUTER - INNER) * beats_shown;
		float cut = abs(when - floor(when / 4.0 + 0.5) * 4.0) * (OUTER - INNER) / beats_shown;
		glow *= 1.0 - 0.55 * fill(cut - 0.0028, pixel) * lit;
		float rounded = smoothstep(0.022, 0.004, -d) * lit * born;
		if (rounded > notes.x) {
			notes.x = rounded;
			vec2 n = radial * out_.x + tangent * out_.y;
			cut_normal = normalize(vec3(n * 1.2, 1.0));
		}
		notes.y = max(notes.y, lit * born);
	}

	// The box a bar has to be in when the button is pressed. It fills as the bar comes in.
	vec4 slot = boxes[deck];
	if (slot.z > 0.001) {
		float code = float(deck) * 2.0;
		vec2 out_;
		float d = wedge(r, angle, vec4(slot.x + code, slot.y + code, OUTER - 0.040, OUTER + 0.040), out_);
		float frame = fill(abs(d) - mix(0.0050, 0.0075, slot.w), pixel) * slot.z;
		float body = fill(d, pixel) * slot.z;
		vec3 c = mix(strike_color, vec3(1.0), 0.85);
		veil *= 1.0 - max(frame, body * 0.45);
		glow = mix(glow, glow * 0.35 + strike_color * 0.40 * slot.w * slot.w, body);
		float struck = deck == 0 ? sparks.x : sparks.y; // the blow itself, gone in a few frames
		glow += (strike_color + 0.35) * body * pow(struck, 5.0) * 1.5;
		glow = mix(glow, c * (0.95 + 0.9 * slot.w), frame);
		glow += strike_color * exp(-abs(d) * 60.0) * (0.12 + 0.40 * slot.w) * slot.z;
	}

	for (int i = 0; i < strike_count; i++) {
		vec2 out_;
		float d = wedge(r, angle, vec4(strikes[i].xy, strikes[i].z - 0.013, strikes[i].z + 0.013), out_);
		if (d > 0.4) {
			continue;
		}
		float close = smoothstep(INNER, OUTER, strikes[i].z);
		float core = fill(d, pixel) * strikes[i].w;
		veil *= 1.0 - core;
		glow = mix(glow, strike_color * 1.7 + 0.25, core);
		glow += strike_color * exp(-max(d, 0.0) * 30.0) * (1.0 - core) * strikes[i].w * (0.30 + 0.45 * close);
	}

	// Each edge of the light is a laser. It ends at the rim if the port's end is there to cut it.
	for (int i = 0; i < block_count; i++) {
		if ((blocks[i].x > 1.5) != (deck == 1)) {
			continue;
		}
		float arrived = smoothstep(OUTER - 0.10, OUTER, blocks[i].w);
		float head = blocks[i].w + arrived * 0.15;
		float reach = smoothstep(blocks[i].z - 0.01, blocks[i].z + 0.01, r) * smoothstep(head + 0.006, head - 0.006, r);
		float born = smoothstep(INNER - 0.01, INNER + 0.16, r);
		for (int end = 0; end < 2; end++) {
			float s = (end == 0 ? blocks[i].x : blocks[i].y) - float(deck) * 2.0;
			float d = ray(r, angle, s);
			float loose = (1.0 - (end == 0 ? hold.x : hold.y)) * arrived;
			vec3 c = mix(laser, laser_loose, loose * smoothstep(0.45, 0.80, r));
			float core = fill(d - 0.0042, pixel) * reach * born;
			veil *= 1.0 - core;
			glow = mix(glow, mix(c, vec3(1.0), 0.5) * 1.75, core);
			glow += c * (exp(-d * 85.0) * 0.75 + exp(-d * 24.0) * 0.16) * (1.0 - core) * reach * born;
			// The front of a coming laser is its brightest point
			float tip = length(vec2(d, r - blocks[i].w));
			glow += mix(c, vec3(1.0), 0.6) * exp(-tip * 60.0) * 1.2 * (1.0 - arrived) * born;
			// and where it is cut it burns
			vec2 burn = vec2(d, r - 0.945);
			glow += mix(laser, vec3(1.0), 0.7) * exp(-length(burn) * 42.0) * arrived * (1.0 - loose) * (0.8 + 1.4 * (deck == 0 ? sheared.x : sheared.y));
		}
	}

	// During a move two fine sights run ahead of the coming lasers to the places they will hit
	vec4 aim = aims[deck];
	if (aim.w > 0.001) {
		float d = min(ray(r, angle, aim.x), ray(r, angle, aim.y));
		float reach = smoothstep(aim.z, aim.z + 0.02, r) * smoothstep(0.955, 0.94, r);
		glow += laser * (fill(d - 0.0016, pixel) * 0.95 + exp(-d * 90.0) * 0.22) * reach * aim.w;
	}

	// Where the port goes next: light gathers on the rim there, and is full when it is time
	vec4 next = nexts[deck];
	if (next.z > 0.001) {
		float middle = (next.x + next.y) * 0.5;
		float half_ = (next.y - next.x) * 0.5;
		float code = float(deck) * 2.0;
		vec2 out_;
		float d = wedge(r, angle, vec4(next.x + code, next.y + code, 0.905, 0.930), out_);
		float whole = fill(d, pixel);
		float e = wedge(r, angle, vec4(middle - half_ * next.w + code, middle + half_ * next.w + code, 0.905, 0.930), out_);
		float full = fill(e, pixel);
		glow = mix(glow, accent * 1.1 + 0.05, whole * next.z * 0.45);
		glow = mix(glow, accent * 1.8 + 0.25, full * next.z);
		glow += accent * next.z * (exp(-max(e, 0.0) * 22.0) * 0.55 * next.w + exp(-max(d, 0.0) * 30.0) * 0.18);
		veil *= 1.0 - max(whole * 0.4, full) * next.z;
		notes.y = max(notes.y, whole * next.z); // keeps caustics from drowning it
	}

	// The segments: fine cuts from the middle to the rim, clearest where the port moves
	float share = (angle - RIM_FROM) / RIM_SPAN;
	if (share > -0.02 && share < 1.02) {
		float cut = ray(r, angle, floor(share * float(segments) + 0.5) / float(segments));
		float near_rim = smoothstep(0.55, 0.88, r);
		float line = fill(cut - mix(0.0010, 0.0022, near_rim), pixel) * smoothstep(INNER, INNER + 0.1, r) * smoothstep(0.985, 0.975, r);
		glow *= 1.0 - 0.60 * line * notes.y;
		glow += edge_light * line * mix(0.06, 0.34, near_rim) * (1.0 - 0.8 * notes.y);
	}

	// A strike floods the whole piece
	float spark = deck == 0 ? sparks.x : sparks.y;
	glow += strike_color * spark * (0.03 + 0.20 * smoothstep(0.5, 1.0, r));
}

// Falling lines: rungs of light in the bar, as wide as the knob should be set.
void draw_bar(vec2 p, float pixel, inout vec3 glow, inout float veil) {
	int deck = p.x < 0.0 ? 0 : 1;
	float x = p.x < 0.0 ? -0.088 : 0.088;
	float width = deck == 0 ? catchers.x : catchers.y;
	float hot = deck == 0 ? caught.x : caught.y;
	// Two threads show the knob's width all the way up
	float thread = abs(abs(p.x - x) - width * 0.5);
	float reach = step(LAND, p.y) * smoothstep(0.93, 0.2, p.y);
	glow += line_color * fill(thread - 0.0011, pixel) * reach * 0.30;
	float inside = fill(abs(p.x - x) - width * 0.5, pixel);
	glow += accent * inside * hot * exp(-(p.y - LAND) * 3.0) * step(LAND, p.y) * 0.8;
	for (int i = 0; i < falling_count; i++) {
		vec4 f = falling[i];
		if ((f.x < 0.0) != (p.x < 0.0) || abs(p.y - f.y) > 0.16) {
			continue;
		}
		float d = box(p, f.xy, vec2(f.z, 0.015));
		float show = smoothstep(0.93, 0.70, f.y);
		if (f.w < 0.0) {
			glow += line_color * fill(d, pixel) * -f.w * 0.22;
			continue;
		}
		float core = fill(d, pixel) * show;
		veil *= 1.0 - core;
		glow = mix(glow, (line_color * 1.15 + 0.1) * f.w, core);
		glow += line_color * exp(-max(d, 0.0) * 42.0) * (1.0 - core) * 0.22 * f.w * show;
	}
	// The slit that catches them
	float d = box(p, vec2(x, LAND), vec2(width, 0.026));
	float core = fill(d, pixel);
	vec3 slit = mix(line_color * 0.55, accent * 1.7 + 0.5, clamp(hot, 0.0, 1.0));
	float rim = fill(abs(d) - 0.0032, pixel);
	veil *= 1.0 - max(core * hot, rim);
	glow = mix(glow, slit, max(rim, core * (0.12 + 0.88 * clamp(hot, 0.0, 1.0))));
	glow += slit * exp(-max(d, 0.0) * 24.0) * (0.10 + 0.6 * hot);
}

void fragment() {
	vec3 n = normalize(facing);
	// A trace of curvature, so reflections glide over the face
	vec2 heart = piece == 2 ? vec2(0.0) : vec2(piece == 0 ? -0.6 : 0.6, 0.0);
	n = normalize(n + vec3((at.xy - heart) * vec2(0.10, 0.07), 0.0) * step(0.5, n.z));
	vec3 look = normalize(at - eye);
	float pixel = max(length(fwidth(at.xy)) * 0.7, 1e-5);
	vec3 in_ = refract(look, n, 1.0 / IOR);
	vec2 slope = in_.xy / max(-in_.z, 0.15);

	// Out through the back
	vec2 back = at.xy + slope * (at.z + HALF_THICK);
	float d_back = piece_distance(back);
	vec2 out_back = outward(back);
	float k = clamp(1.0 + d_back / BEVEL, 0.0, 1.0);
	float bent = sin(k * 1.35);
	vec3 n_back = normalize(vec3(out_back * bent * step(0.001, k), -sqrt(max(1.0 - bent * bent, 0.02))));
	vec3 out_ = refract(in_, -n_back, IOR);
	float trapped = step(dot(out_, out_), 0.01); // total reflection: the edge shows its own light
	out_ = trapped > 0.5 ? reflect(in_, -n_back) : out_;
	out_.z = min(out_.z, -0.35);
	float edge = 1.0 - smoothstep(0.0, 0.9, abs(n.z));
	float far_edge = k * k * (1.0 - edge);

	// The world, bent; red and blue part ways where the bend is strong
	vec3 bent_to = vec3(back, -HALF_THICK) + out_ / -out_.z * WORLD_AWAY;
	vec3 straight = at + look / -look.z * (WORLD_AWAY + HALF_THICK + at.z);
	vec4 clip = PROJECTION_MATRIX * VIEW_MATRIX * MODEL_MATRIX * vec4(bent_to, 1.0);
	vec4 clip0 = PROJECTION_MATRIX * VIEW_MATRIX * MODEL_MATRIX * vec4(straight, 1.0);
	vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
	vec2 uv0 = clip0.xy / clip0.w * 0.5 + 0.5;
	float haze = 0.002 + 0.006 * (1.0 - edge) + 0.05 * cloud;
	vec2 aspect = vec2(VIEWPORT_SIZE.y / VIEWPORT_SIZE.x, 1.0);
	float lod = max(log2(haze * VIEWPORT_SIZE.y * 0.55), 0.0);
	float turn = hash(floor(FRAGCOORD.xy)) * 0.6;
	vec3 world = vec3(0.0);
	vec3 total = vec3(1e-3);
	for (int i = 0; i < TAPS; i++) {
		float t = (float(i) + 0.5) / float(TAPS);
		float a = float(i) * GOLDEN + turn;
		vec3 band = clamp(vec3(1.5 - 3.0 * t, 1.5 - abs(t - 0.5) * 4.0, 3.0 * t - 1.5), 0.0, 1.0) + 0.02;
		vec2 to = mix(uv0, uv, 0.88 + 0.24 * t) + vec2(cos(a), sin(a)) * aspect * haze * sqrt(fract(t * 7.0));
		to = 1.0 - abs(1.0 - abs(to)); // mirror at the picture's border
		vec3 seen = textureLod(screen, to, lod).rgb;
		if (any(isnan(seen)) || any(isinf(seen))) {
			continue;
		}
		world += clamp(seen, vec3(0.0), vec3(3.0)) * band;
		total += band;
	}
	world /= total;
	float path = clamp((at.z + HALF_THICK) * length(in_) / max(-in_.z, 0.3) / (2.0 * HALF_THICK), 0.0, 1.6);
	// Where the bend is strong the eye looks sideways, into the dark room and its lamps
	vec3 aside = normalize((MODEL_MATRIX * vec4(out_, 0.0)).xyz);
	float sideways = smoothstep(0.30, 0.85, length(out_.xy) / max(length(out_), 1e-3)) * max(edge, step(0.001, k));
	world = mix(world, world * 0.12 + pow(studio_at(aside, 2.0), vec3(1.4)) * edge_light * 0.75, sideways * 0.85);
	// The tint drifts from warm to cool through the piece, as in poured glass
	float drift = clamp(0.5 + 0.5 * at.y + 0.22 * sin(at.x * 2.6 + at.y * 1.7 + clock * 0.13), 0.0, 1.0);
	vec3 poured = tint * mix(mix(vec3(1.0), stem_hues[0].rgb * 1.5, 0.45), mix(vec3(1.0), stem_hues[2].rgb * 1.5, 0.45), drift);
	vec3 color = world * pow(clamp(poured, 0.02, 1.0), vec3(path * (1.0 - 0.75 * edge)));
	color = mix(color, milk, 0.55 * cloud * (1.0 - edge));

	// What plays in the glass lies deep in the middle and rises towards the rim
	vec2 notes = vec2(0.0);
	vec3 cut_normal = vec3(0.0, 0.0, 1.0);
	vec2 p = at.xy;
	for (int i = 0; i < 2; i++) {
		float depth = piece == 2 ? 0.02 : mix(-0.10, 0.07, smoothstep(INNER, OUTER, length(p)));
		p = at.xy + slope * max(at.z - depth, 0.0);
	}
	inside_at = p;
	vec3 glow = vec3(0.0);
	float veil = 1.0;
	if (play_alpha > 0.0) {
		if (piece == 2) {
			draw_bar(p, pixel, glow, veil);
		} else {
			draw_half(p, pixel, glow, veil, cut_normal, notes);
		}
		glow *= play_alpha;
		veil = mix(1.0, veil, play_alpha);
	}
	color = color * veil + glow;

	// Edges carry the light of the stems you hear
	vec3 carried = vec3(0.0);
	if (piece < 2) {
		for (int i = 0; i < 4; i++) {
			float e = energy[piece * 4 + i];
			vec2 q = at.xy - on_rim(piece == 0 ? -1.0 : 1.0, (float(i) + 0.5) * 0.25, 1.0);
			carried += stem_hues[i].rgb * e * exp(-dot(q, q) * 5.0);
			color += stem_hues[i].rgb * e * exp(-dot(q, q) * 11.0) * 0.20 * veil;
		}
	} else {
		for (int i = 0; i < 8; i++) {
			carried += stem_hues[i % 4].rgb * energy[i] * 0.10;
		}
	}
	float thin = pow(clamp(1.0 - abs(dot(n, look)), 0.0, 1.0), 2.0);
	color += carried * (edge * 0.75 + far_edge * 0.55);
	color += edge_light * (thin * 0.10 + trapped * 0.05);

	// Reflections: the studio's soft boxes, and the world itself where the glass turns away
	vec3 world_n = normalize((MODEL_MATRIX * vec4(n, 0.0)).xyz);
	vec3 world_look = normalize((MODEL_MATRIX * vec4(look, 0.0)).xyz);
	float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(n, -look), 0.0, 1.0), 5.0);
	vec3 mirrored = reflect(world_look, world_n);
	color += studio_at(mirrored, 2.5) * edge_light * (fresnel * 0.9 + 0.012);
	// A thin film on the front splits what it mirrors into colors that wander with the light
	float film = dot(n, -look) * 9.0 + at.y * 1.6 + at.x * 1.1 + clock * 0.11;
	vec3 split = 0.5 + 0.5 * cos(film + vec3(0.0, 2.1, 4.2));
	color += (split - 0.35) * world * studio_at(mirrored, 4.5) * 0.45 * veil;
	vec3 back_mirror = reflect(world_look, normalize((MODEL_MATRIX * vec4(n_back, 0.0)).xyz));
	color += studio_at(back_mirror, 3.0) * tint * far_edge * 0.10;
	color += (hash(floor(FRAGCOORD.xy) + 7.0) - 0.5) * 0.003;

	parts = vec4(edge, far_edge, notes * play_alpha);
	far_normal = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(-n_back, 0.0)).xyz);
	note_normal = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(cut_normal, 0.0)).xyz);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = vec3(0.0);
	SPECULAR = 0.5;
	ROUGHNESS = 0.12;
	EMISSION = max(color, vec3(0.0));
	ALPHA = 1.0;
}

float shine(vec3 n, vec3 h, float tight) {
	return pow(clamp(dot(n, h), 0.0, 1.0), tight);
}

void light() {
	vec3 lit = LIGHT_COLOR * ATTENUATION / PI;
	vec3 h = normalize(LIGHT + VIEW);
	// On the face and its round edge
	float spec = shine(NORMAL, h, 900.0) * 2.6 + shine(NORMAL, h, 60.0) * 0.10;
	// Off the far edge and the notes, seen through the glass
	spec += parts.y * (shine(far_normal, h, 120.0) * 0.9 + shine(far_normal, h, 14.0) * 0.07);
	spec += parts.z * shine(note_normal, h, 40.0) * 0.8 + parts.w * shine(note_normal, h, 260.0) * 0.4;
	// Light caught in the edges, from any side
	vec2 flat_light = LIGHT.xy / max(length(LIGHT.xy), 1e-3);
	float grazing = length(LIGHT.xy);
	float through = clamp(0.5 - 0.5 * LIGHT.z, 0.0, 1.0);
	float faced = dot(NORMAL.xy / max(length(NORMAL.xy), 1e-3), flat_light);
	spec += parts.x * (0.10 + 0.55 * pow(clamp(faced, 0.0, 1.0), 3.0) + 0.75 * pow(clamp(-faced, 0.0, 1.0), 2.0)) * (0.35 + 0.65 * through) * grazing;
	// and focused into a crescent on the side away from it
	float r = length(inside_at);
	float away = clamp(-dot(inside_at / max(r, 1e-3), flat_light), 0.0, 1.0);
	float bow = smoothstep(0.10, 0.0, abs(r - mix(0.72, 0.95, away))) * pow(away, 6.0);
	spec += (bow * 0.38 + pow(away, 3.0) * smoothstep(0.55, 1.0, r) * 0.05) * grazing * (1.0 - parts.w * 0.8);
	vec3 split = 0.75 + 0.45 * cos(dot(NORMAL, h) * 22.0 + inside_at.y * 2.0 + vec3(0.0, 2.1, 4.2));
	SPECULAR_LIGHT += lit * split * shine(NORMAL, h, 9.0) * 0.035;
	SPECULAR_LIGHT += lit * mix(vec3(1.0), vec3(0.9, 0.95, 1.0), parts.y) * spec;
}
