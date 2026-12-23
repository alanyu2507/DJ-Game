// The dial you play on. Frosted panes like the look test's glass (stage/glass.gdshader),
// laid out in mirrored halves, with the coming mix, the ports and the falling lines
// drawn in the glass itself so they stay sharp at any resolution.
//
// Dial space: radius 1, y up. On each half the rim position s runs from 0 at the bottom
// (bass) to 1 at the top (air), from 35 to 145 degrees counted from straight down.
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, cull_disabled;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D ink : source_color, hint_default_transparent, repeat_disable, filter_linear_mipmap_anisotropic;
uniform sampler2D studio : hint_default_black, repeat_enable, filter_linear_mipmap;

uniform float clock = 0.0;
uniform float blur = 0.08;
uniform float bevel = 0.017;
uniform float bend = 0.045;
uniform vec3 milk : source_color = vec3(0.86, 0.855, 0.885);
uniform vec3 ink_color : source_color = vec3(0.08, 0.07, 0.11);
uniform vec3 orange : source_color = vec3(0.94, 0.44, 0.10);
uniform vec3 lime : source_color = vec3(0.79, 0.93, 0.20);
// The rest of a world's colors, all set from its Palette
uniform vec3 strike_ink : source_color;
uniform vec3 milk_amount;
uniform vec3 edge_light : source_color;
uniform vec3 block_inner : source_color;
uniform vec3 block_middle : source_color;
uniform vec3 block_outer : source_color;
uniform vec3 block_ink : source_color;
uniform vec3 lane_color : source_color;
uniform float lane_amount;
uniform vec3 port_off : source_color;
uniform vec3 port_on : source_color;
uniform vec3 port_beat : source_color;
uniform vec4 stem_hues[4] : source_color;
uniform vec4 plate_glows[4] : source_color; // alpha is strength

// The game, filled in by play_dial.gd every frame.
const int MAX_BLOCKS = 16;
const int MAX_MARKS = 16;
const int MAX_LINES = 32;
uniform float beat = 0.0;
uniform float beats_shown = 8.0;
uniform vec4 blocks[MAX_BLOCKS]; // from, to (plus 2 on the right deck), inner radius, outer radius
uniform vec2 block_caps[MAX_BLOCKS]; // 1 where the inner / outer end is in view
uniform int block_count = 0;
uniform vec4 strikes[MAX_MARKS]; // from, to (plus 2 on the right deck), radius, opacity
uniform int strike_count = 0;
uniform vec4 arrows[MAX_MARKS]; // from xy, to xy
uniform float arrow_alpha[MAX_MARKS];
uniform int arrow_count = 0;
uniform vec4 guides[MAX_MARKS]; // from xy, to xy: where a block's edges go when only the slider moves
uniform float guide_alpha[MAX_MARKS];
uniform int guide_count = 0;
uniform vec4 falling[MAX_LINES]; // x, y, width, thickness (negative = missed, fading)
uniform int falling_count = 0;
uniform vec4 ports = vec4(0.0); // left from, to, right from, to
uniform vec2 port_match = vec2(1.0); // 1 when the port sits on its block
uniform vec2 catchers = vec2(0.12); // widths set by the knobs
uniform vec2 caught = vec2(0.0); // flash when a line is caught
uniform vec2 sparks = vec2(0.0); // flash after a strike
uniform float energy[8]; // what you hear of each stem: left bass to air, right bass to air
uniform float play_alpha = 1.0;

const float SPAN = 1.06;
const float GOLDEN = 2.39996323;
const float INNER = 0.27;
const float OUTER = 0.84;
const float RIM_FROM = 0.6108652;
const float RIM_SPAN = 1.9198622;
const vec2 LANE = vec2(0.20, 0.40); // half size of the middle pane
const float LAND = -0.29;

varying vec3 local_eye;

void vertex() {
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float to_segment(vec2 p, vec2 a, vec2 b) {
	vec2 along = b - a;
	return length(p - a - along * clamp(dot(p - a, along) / dot(along, along), 0.0, 1.0));
}

float soft_min(float a, float b, float k) {
	float h = max(k - abs(a - b), 0.0) / k;
	return min(a, b) - h * h * k * 0.25;
}

// Distance to the nearest pane edge, positive in the glass.
float edge_at(vec2 p) {
	vec2 q = abs(p);
	float seam = min(to_segment(q, vec2(LANE.x, 0.0), LANE), to_segment(q, LANE, vec2(0.32, 0.60)));
	seam = min(seam, to_segment(q, vec2(0.32, 0.60), vec2(0.44, 0.60)));
	seam = min(seam, to_segment(q, vec2(0.44, 0.60), vec2(0.63, 1.056)));
	seam = min(seam, to_segment(q, vec2(0.0, LANE.y), LANE));
	return soft_min(seam - 0.008, 1.0 - length(p), 0.03);
}

// 0 = play wing, 1 = middle lane, 2 = top and bottom plates
int pane_at(vec2 p) {
	vec2 q = abs(p);
	if (q.y < LANE.y) {
		return q.x < LANE.x ? 1 : 0;
	}
	float border = q.y < 0.60 ? mix(0.20, 0.32, (q.y - 0.40) / 0.20) : 0.44 + (q.y - 0.60) * 0.4167;
	return q.x < border ? 2 : 0;
}

vec3 studio_at(vec3 d, float lod) {
	return textureLod(studio, vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI), lod).rgb;
}

float blob(vec2 p, vec2 at, float size) {
	vec2 q = (p - at) / size;
	return exp(-dot(q, q));
}

vec2 on_rim(float side, float s, float r) {
	float a = RIM_FROM + RIM_SPAN * s;
	return vec2(side * sin(a), -cos(a)) * r;
}

float fill(float d, float pixel) {
	return smoothstep(pixel * 0.7, -pixel * 0.7, d);
}

float box(vec2 p, vec2 middle, vec2 size) {
	vec2 q = abs(p - middle) - size * 0.5;
	return max(q.x, q.y);
}

// Distance to a wedge of the rim: straight sides, ends that follow the dial.
float wedge(float r, float angle, float side, vec4 b, out float edge_side) {
	float from = RIM_FROM + RIM_SPAN * (b.x - 2.0 * step(1.5, b.x));
	float to = RIM_FROM + RIM_SPAN * (b.y - 2.0 * step(1.5, b.y));
	bool mine = (b.x > 1.5) == (side > 0.0);
	if (!mine) {
		edge_side = 1e3;
		return 1e3;
	}
	edge_side = max(sin(clamp(from - angle, -1.57, 1.57)), sin(clamp(angle - to, -1.57, 1.57))) * r;
	return max(edge_side, max(b.z - r, r - b.w));
}

vec3 light_color(float r) {
	vec3 warm = mix(block_inner, block_middle, smoothstep(0.28, 0.60, r));
	return mix(warm, block_outer, smoothstep(0.52, 0.84, r));
}

vec3 draw_wing(vec3 color, vec2 p, float pixel) {
	float side = p.x < 0.0 ? -1.0 : 1.0;
	int deck = p.x < 0.0 ? 0 : 1;
	float r = length(p);
	float angle = atan(abs(p.x), -p.y);
	float kick = exp(-fract(beat) * 4.0) * step(0.0, beat);

	// Each stem you hear lights its part of the glass.
	for (int i = 0; i < 4; i++) {
		float e = energy[deck * 4 + i];
		color = mix(color, stem_hues[i].rgb, 0.62 * e * blob(p, on_rim(side, (float(i) + 0.5) * 0.25, 0.78), 0.17 + 0.05 * e));
	}

	// Blocks of the coming mix
	for (int i = 0; i < block_count; i++) {
		vec4 b = blocks[i];
		float sides;
		float d = wedge(r, angle, side, b, sides);
		if (d > 0.05) {
			continue;
		}
		color *= 1.0 - 0.18 * smoothstep(0.035, 0.0, d) * step(0.0, d);
		float inside = fill(d, pixel);
		vec3 lit = mix(color, light_color(r), 0.80);
		lit += 0.10 * smoothstep(0.020, 0.008, -d); // light caught inside the cut edge
		// One line a beat, a heavier one on each bar
		float when = beat + (OUTER - r) / (OUTER - INNER) * beats_shown;
		float nearest = floor(when + 0.5);
		float off = abs(when - nearest) * (OUTER - INNER) / beats_shown;
		bool bar = mod(nearest, 4.0) < 0.5;
		float fade = clamp((beat + beats_shown - nearest) * 0.5, 0.0, 1.0);
		lit = mix(lit, block_ink, fill(off - (bar ? 0.0065 : 0.0026), pixel) * fade * (bar ? 0.95 : 0.75));
		color = mix(color, lit, inside);
		float line = fill(abs(sides) - 0.0050, pixel) * step(b.z - 0.008, r) * step(r, b.w + 0.008);
		float reach = fill(sides, pixel);
		line = max(line, fill(abs(r - b.z) - 0.0085, pixel) * reach * block_caps[i].x);
		line = max(line, fill(abs(r - b.w) - 0.0085, pixel) * reach * block_caps[i].y);
		color = mix(color, block_ink, line);
	}

	// Strikes: lime bars exactly as wide as the block they sit on
	for (int i = 0; i < strike_count; i++) {
		float sides;
		float d = wedge(r, angle, side, vec4(strikes[i].xy, strikes[i].z - 0.027, strikes[i].z + 0.027), sides);
		color = mix(color, strike_ink, fill(d, pixel) * strikes[i].w);
		color = mix(color, lime, fill(d + 0.010, pixel) * strikes[i].w);
	}

	// Where to go next: a straight arrow for the wheel, straight edges for the slider
	for (int i = 0; i < guide_count; i++) {
		color = mix(color, orange, fill(to_segment(p, guides[i].xy, guides[i].zw) - 0.0055, pixel) * guide_alpha[i]);
	}
	for (int i = 0; i < arrow_count; i++) {
		vec2 along = arrows[i].zw - arrows[i].xy;
		float far = length(along);
		vec2 way = along / max(far, 1e-4);
		vec2 q = vec2(dot(p - arrows[i].xy, way), dot(p - arrows[i].xy, vec2(-way.y, way.x)));
		float head = min(0.085, far * 0.6);
		float shaft = max(abs(q.y) - 0.0085, max(-q.x, q.x - far + head));
		float tip = max(far - head - q.x, abs(q.y) - (far - q.x) * 0.55);
		float d = min(shaft, tip);
		color = mix(color, lane_color, fill(d - 0.007, pixel) * arrow_alpha[i] * 0.75);
		color = mix(color, orange, fill(d, pixel) * arrow_alpha[i]);
	}

	// Rim track and the player's port
	vec2 port = p.x < 0.0 ? ports.xy : ports.zw;
	float hit = deck == 0 ? port_match.x : port_match.y;
	float spark = deck == 0 ? sparks.x : sparks.y;
	float sides;
	float code = deck == 0 ? 0.0 : 2.0;
	float track = wedge(r, angle, side, vec4(code, code + 1.0, 0.885, 0.915), sides);
	color = mix(color, ink_color, fill(track, pixel) * 0.28);
	if (port.y - port.x > 0.004) {
		float d = wedge(r, angle, side, vec4(port.x + code, port.y + code, 0.862, 0.938), sides);
		vec3 glass = mix(port_off, port_on, hit);
		glass = mix(glass, port_beat, hit * kick * 0.65);
		glass = mix(glass, lime * 1.25, spark);
		color = mix(color, ink_color, fill(d, pixel));
		color = mix(color, glass, fill(d + 0.010, pixel));
		float pin = max(abs(sides + 0.002) - 0.0095, max(0.828 - r, r - 1.0));
		color = mix(color, ink_color, fill(pin, pixel));
		color = mix(color, mix(ink_color, orange, hit), fill(pin + 0.0045, pixel));
	}
	return color;
}

vec3 draw_lane(vec3 color, vec2 p, float pixel) {
	int deck = p.x < 0.0 ? 0 : 1;
	float x = p.x < 0.0 ? -0.1 : 0.1;
	float width = deck == 0 ? catchers.x : catchers.y;
	float hot = deck == 0 ? caught.x : caught.y;
	color = mix(color, ink_color, fill(abs(p.x) - 0.0014, pixel) * 0.35);
	// The lane is as wide as the catcher, so a wrong line sticks out or falls short.
	float lane = box(p, vec2(x, 0.05), vec2(width, 0.68));
	color = mix(color, lane_color, fill(lane, pixel) * lane_amount);
	color = mix(color, ink_color, fill(abs(abs(p.x - x) - width * 0.5) - 0.0012, pixel) * step(LAND, p.y) * 0.45);
	for (int i = 0; i < falling_count; i++) {
		vec4 f = falling[i];
		if (abs(p.x - f.x) > 0.1) {
			continue;
		}
		float d = box(p, f.xy, vec2(f.z, 0.022 * (f.w < 0.0 ? 1.0 : f.w)));
		float shape = f.w < 0.0 ? fill(abs(d) - 0.0025, pixel) * -f.w : fill(d, pixel);
		color = mix(color, ink_color, shape * step(p.y, 0.385));
	}
	float bowl = box(p, vec2(x, LAND - 0.045), vec2(width + 0.018, 0.058));
	color = mix(color, ink_color, fill(bowl, pixel));
	color = mix(color, mix(lane_color * 1.03, orange * 1.15, clamp(hot, 0.0, 1.0)), fill(bowl + 0.009, pixel));
	float posts = box(vec2(abs(p.x - x), p.y), vec2(width * 0.5 + 0.0055, LAND + 0.004), vec2(0.007, 0.062));
	color = mix(color, ink_color, fill(posts, pixel));
	for (int i = 0; i < 3; i++) {
		float w = 0.06 + 0.06 * float(i);
		bool set = abs(w - width) < 0.02;
		float tick = box(vec2(abs(p.x - x), p.y), vec2(w * 0.5, LAND - 0.088), vec2(0.006, set ? 0.018 : 0.012));
		color = mix(color, set ? orange : ink_color, fill(tick, pixel) * (set ? 1.0 : 0.45));
	}
	return color;
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(2.0, -2.0) * SPAN;
	vec3 look = normalize(vec3(p, 0.0) - local_eye);
	float d = edge_at(p);
	int pane = pane_at(p);
	float pixel = max(fwidth(p.x), 1e-5);
	float cover = smoothstep(-0.75, 0.75, d / pixel);

	// Rounded edge
	float e = 0.0025;
	vec2 slope = vec2(edge_at(p + vec2(e, 0.0)) - edge_at(p - vec2(e, 0.0)), edge_at(p + vec2(0.0, e)) - edge_at(p - vec2(0.0, e)));
	slope /= max(length(slope), 1e-4);
	float k = clamp(1.0 - d / bevel, 0.0, 1.0);
	vec3 n = normalize(vec3(-slope * k * k * 1.6, 1.0));

	// The frosted world behind
	vec2 to_screen = vec2(1.0 / pixel, -1.0 / max(fwidth(p.y), 1e-5)) / VIEWPORT_SIZE;
	vec2 shift = n.xy * bend * 1.6;
	float px_radius = blur * to_screen.y * VIEWPORT_SIZE.y;
	float lod = max(log2(abs(px_radius) * 0.42), 0.0);
	vec3 color = vec3(0.0);
	float total = 0.0;
	for (int i = 0; i < 28; i++) {
		float r = sqrt((float(i) + 0.5) / 28.0);
		float a = float(i) * GOLDEN;
		float weight = exp(-r * r * 1.6);
		vec2 o = vec2(cos(a), sin(a)) * r * blur * 1.7;
		vec3 seen = textureLod(screen, SCREEN_UV + (o + shift) * to_screen, lod).rgb;
		if (any(isnan(seen)) || any(isinf(seen))) {
			continue; // one broken pixel in a world would blot the whole glass
		}
		color += clamp(seen, vec3(0.0), vec3(1.6)) * weight;
		total += weight;
	}
	color = mix(color / max(total, 0.001), milk, milk_amount[pane]);
	color += (hash(floor(FRAGCOORD.xy)) - 0.5) * 0.012;
	if (pane == 2) {
		float up = step(0.0, p.y);
		float t = clock * 0.3;
		color = mix(color, plate_glows[0].rgb, plate_glows[0].a * blob(p, vec2(0.34 + 0.04 * sin(t), 0.90), 0.17) * up);
		color = mix(color, plate_glows[1].rgb, plate_glows[1].a * blob(p, vec2(-0.36, 0.72 + 0.03 * cos(t)), 0.20) * up);
		color = mix(color, plate_glows[2].rgb, plate_glows[2].a * blob(p, vec2(-0.30 + 0.04 * cos(t), -0.62), 0.18) * (1.0 - up));
		color = mix(color, plate_glows[3].rgb, plate_glows[3].a * blob(p, vec2(0.34, -0.72), 0.20) * (1.0 - up));
	}

	// Print on the back face, with its shadow a little further in
	vec2 parallax = look.xy / -look.z;
	vec2 uv = (p + shift * 0.25 - parallax * 0.012) * vec2(1.0, -1.0) / SPAN * 0.5 + 0.5;
	float print_ = texture(ink, uv, -0.5).a;
	color *= 1.0 - 0.10 * textureLod(ink, uv + vec2(0.002, -0.005), 4.5).a;
	color = mix(color, ink_color, print_);

	vec3 played = pane == 0 ? draw_wing(color, p, pixel) : (pane == 1 ? draw_lane(color, p, pixel) : color);
	color = mix(color, played, play_alpha);

	// Studio lights on the rounded edge, a faint sheen on the face
	vec3 world_n = normalize((MODEL_MATRIX * vec4(n, 0.0)).xyz);
	vec3 world_look = normalize((MODEL_MATRIX * vec4(look, 0.0)).xyz);
	float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(n, -look), 0.0, 1.0), 5.0);
	color += studio_at(reflect(world_look, world_n), 3.0) * 0.8 * fresnel;
	float rim = smoothstep(pixel * 1.8, 0.0, abs(d - max(0.0016, pixel * 0.8)));
	float inner = smoothstep(pixel * 1.6, 0.0, abs(d - bevel)) * 0.5;
	float lit = 0.58 + 0.42 * dot(-slope, normalize(vec2(-0.45, 0.9)));
	float core = smoothstep(0.15, 0.6, k) * smoothstep(1.0, 0.7, k);
	color *= 1.0 - 0.20 * core * (1.0 - lit);
	lit *= lit;
	color += edge_light * (rim * (0.12 + 0.75 * lit) + inner * lit * 0.5 + core * lit * 0.20);

	ALBEDO = color;
	ALPHA = cover;
}
