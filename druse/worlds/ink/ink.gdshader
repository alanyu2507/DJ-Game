// The finished ink world: paper, ink, scan windows, tracking marks and glitches, shown on
// one opaque sheet that always fills the view behind the dial.
//
// Brightness of large areas only ever changes slowly. Everything that snaps is small or
// moves sideways. See tests/check_flashes.py.
shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled;

#include "../../stage/light_rig.gdshaderinc"

uniform sampler2D figures : repeat_disable, filter_linear;
uniform sampler2D soft : repeat_disable, filter_linear;
uniform sampler2D bleed : repeat_disable, filter_linear;
uniform sampler2D marks : repeat_disable, filter_linear;

uniform float aspect = 1.778;
uniform float clock = 0.0;
uniform float glitch = 0.0; // 0..1
uniform float glitch_seed = 0.0; // changes on the beat
uniform float focus = 0.5; // 0 all blurred, 1 all sharp
uniform float dusk = 0.0; // 0 white paper, 1 the deeper blue of the breakdown
uniform float stretch = 0.0; // rows of smeared pixels
uniform float cells = 0.0; // blocks of pixel dust

// Scan windows: middle xy and half size, in dial radii. Kind: 0 tint, 1 negative, 2 dots, 3 sharp and enlarged
const int MAX_WINDOWS = 6;
uniform vec4 windows[MAX_WINDOWS];
uniform vec2 window_kind[MAX_WINDOWS]; // kind, opacity

uniform vec3 paper : source_color = vec3(0.925, 0.945, 0.955);
uniform vec3 paper_low : source_color = vec3(0.80, 0.86, 0.895);
uniform vec3 paper_dusk : source_color = vec3(0.60, 0.70, 0.765);
uniform vec3 black : source_color = vec3(0.030, 0.034, 0.050);
uniform vec3 thin_ink : source_color = vec3(0.36, 0.43, 0.49);
uniform vec3 blue : source_color = vec3(0.07, 0.18, 0.96);
uniform vec3 magenta : source_color = vec3(0.90, 0.26, 0.74);
uniform vec3 acid : source_color = vec3(0.85, 1.0, 0.22);

uniform float dark = 0.0; // the room's light turned down, 0..1

// Where things are, for the shadows: the paper's depth and the depth of the hands before it
const float PAPER = -1.5;
const float HANDS = -0.55;

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.00001, 1.0);
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

vec2 to_uv(vec2 p) {
	return p / 2.34 * vec2(1.0 / aspect, -1.0) + 0.5;
}

// How much ink lies at p. `sharp` is 0 in the blur and 1 in focus.
vec3 ink_at(vec2 p, float sharp) {
	vec2 uv = to_uv(p);
	vec3 crisp = texture(figures, uv).rgb;
	vec3 hazy = texture(soft, uv).rgb;
	return mix(hazy * vec3(1.0, 1.6, 0.6), crisp, sharp);
}

// Lamps in front of the paper. Every hand, wing and the glass dial throws a shadow in each
// lamp's own direction, so where one lamp is blocked the others' colors show.
vec3 lamps_on_paper(vec2 p) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < HEADS; i++) {
		vec3 lamp = head_at[i].xyz;
		vec3 to = vec3(p, PAPER) - lamp;
		float s = dot(to, head_way[i].xyz);
		if (s <= 0.0 || lamp.z < 0.1) {
			continue;
		}
		float r = LENS + s * head_at[i].w * 2.6;
		float q = length(to - head_way[i].xyz * s) / r;
		float pool = smoothstep(1.15, 0.65, q) + 0.25 * exp(-q * q * 0.30);
		float rise = lamp.z - PAPER;
		vec2 at_hands = p + (lamp.xy - p) * ((HANDS - PAPER) / rise);
		vec2 uv = to_uv(at_hands);
		vec2 apart = vec2(0.010 / aspect, 0.010);
		float block = max(texture(soft, uv).r, 0.5 * (texture(soft, uv + apart).r + texture(soft, uv - apart).r));
		block = smoothstep(0.10, 0.75, block);
		// Glass throws a paler shadow with a bright rim, where it gathers light.
		float dial = length(p + (lamp.xy - p) * (-PAPER / rise));
		float glass = smoothstep(1.03, 0.97, dial) * 0.45;
		float gathered = exp(-pow((dial - 0.985) / 0.018, 2.0)) * 0.9;
		sum += head_light[i].rgb * pool * (1.0 - 0.94 * block) * (1.0 - glass + gathered) * (rise / length(to));
	}
	return sum;
}

// The same lamps as highlights on wet ink. The ink swells where it is thick.
vec3 lamps_on_ink(vec2 p, float swell) {
	vec2 uv = to_uv(p);
	vec2 e = vec2(0.006 / aspect, 0.006);
	vec2 tilt = vec2(texture(soft, uv + vec2(e.x, 0.0)).r - texture(soft, uv - vec2(e.x, 0.0)).r,
		texture(soft, uv - vec2(0.0, e.y)).r - texture(soft, uv + vec2(0.0, e.y)).r);
	tilt += 0.28 * vec2(texture(figures, uv + vec2(e.x, 0.0)).r - texture(figures, uv - vec2(e.x, 0.0)).r,
		texture(figures, uv - vec2(0.0, e.y)).r - texture(figures, uv + vec2(0.0, e.y)).r);
	tilt += (vec2(noise(p * 5.0 + clock * 0.1), noise(p * 5.0 + 40.0)) - 0.5) * 0.22 * swell;
	vec3 normal = normalize(vec3(-tilt * 3.2, 1.0));
	vec3 sum = vec3(0.0);
	for (int i = 0; i < HEADS; i++) {
		vec3 to = head_at[i].xyz - vec3(p, HANDS);
		vec3 way = normalize(to);
		float glint = pow(max(dot(normal, normalize(way + vec3(0.0, 0.0, 1.0))), 0.0), 24.0);
		float broad = max(dot(normal, way), 0.0) * 0.035;
		sum += head_light[i].rgb * (glint * 0.34 + broad) / (0.7 + 0.12 * dot(to, to));
	}
	return sum;
}

void fragment() {
	vec2 p = (SCREEN_UV - 0.5) * vec2(aspect, -1.0) * 2.34;
	vec2 flat_p = p;

	// Torn rows and slipped blocks
	float row = floor(p.y * 9.0 + 40.0);
	float tear = step(1.0 - 0.30 * glitch, hash(vec2(row, glitch_seed)));
	p.x += tear * (hash(vec2(row, glitch_seed + 7.0)) - 0.5) * 0.42 * glitch;
	vec2 block = floor(p * vec2(3.2, 6.4) + 50.0);
	float slip = step(1.0 - 0.16 * glitch, hash(block + glitch_seed * 3.1));
	p += slip * (vec2(hash(block + 3.0 + glitch_seed), hash(block + 9.0 + glitch_seed)) - 0.5) * vec2(0.36, 0.10) * glitch;
	float smear = step(1.0 - 0.34 * stretch, hash(vec2(floor(p.y * 5.0 + 60.0), glitch_seed + 21.0)));
	float column = (floor(p.x * 2.2) + 0.5) / 2.2;
	smear *= step(1.02, abs(p.x));

	// Scan windows
	float tint = 0.0;
	float negative = 0.0;
	float dots = 0.0;
	float lens = 0.0;
	for (int i = 0; i < MAX_WINDOWS; i++) {
		vec2 q = abs(flat_p - windows[i].xy) - windows[i].zw;
		float inside = step(max(q.x, q.y), 0.0) * window_kind[i].y;
		if (inside <= 0.0) {
			continue;
		}
		int kind = int(window_kind[i].x + 0.5);
		if (kind == 0) {
			tint = max(tint, inside);
		} else if (kind == 1) {
			negative = max(negative, inside);
		} else if (kind == 2) {
			dots = max(dots, inside);
		} else {
			lens = max(lens, inside);
			p = windows[i].xy + (p - windows[i].xy) * 0.72;
		}
	}

	// Parts of the picture drift in and out of focus
	float blurry = noise(flat_p * 0.75 + vec2(clock * 0.06, -clock * 0.045)) * 0.75 + noise(flat_p * 1.9 - clock * 0.05) * 0.25;
	float sharp = smoothstep(0.62, 0.42, blurry - focus * 0.32 + 0.10);
	sharp = max(sharp, max(lens, max(dots, tint * 0.6)));

	vec3 figure = ink_at(p, sharp);
	if (smear > 0.0) {
		figure = mix(figure, texture(figures, to_uv(vec2(column, floor(p.y * 90.0) / 90.0))).rgb, smear);
	}
	vec4 cloud = texture(bleed, to_uv(p));
	float grain = hash(floor(FRAGCOORD.xy) + floor(clock * 24.0) * 17.0) - 0.5;
	float rough = noise(flat_p * 34.0 + grain * 0.8) - 0.5;

	float ink = max(figure.r, smoothstep(0.02, 1.0, cloud.r) * 0.80);
	float unsure = ink * (1.0 - ink) * 4.0; // edges, where film is grainiest
	ink = clamp(ink + (grain * 0.24 + rough * 0.16) * unsure, 0.0, 1.0);

	// Paper
	float fall = smoothstep(-1.3, 1.3, flat_p.y + 0.35 * noise(flat_p * 0.6 + clock * 0.03));
	vec3 sheet = mix(paper_low, paper, fall);
	sheet = mix(sheet, paper_dusk, dusk);
	sheet *= 1.0 - 0.09 * smoothstep(1.2, 2.4, length(flat_p * vec2(0.9, 1.1)));
	sheet += (noise(flat_p * vec2(260.0, 60.0)) - 0.5) * 0.018 + grain * 0.020;
	sheet = mix(sheet, sheet * vec3(0.80, 0.87, 0.91), tint * 0.75);
	vec3 wash = rig_wash(flat_p);
	float on_ = clamp(rig_house(flat_p), 0.0, 1.0);
	vec3 room = mix(vec3(0.006, 0.007, 0.018), vec3(1.0), on_ * on_) + wash * 0.62;
	vec3 shone = lamps_on_paper(flat_p) * mix(0.22, 1.0, dark);
	sheet *= room + (1.0 - exp(-shone * 1.15)) * mix(0.25, 1.0, dark);

	// Dot screen
	if (dots > 0.0) {
		vec2 g = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819)) * flat_p * 46.0;
		float spot = length(fract(g) - 0.5);
		ink = mix(ink, smoothstep(0.08, -0.08, spot - sqrt(clamp(ink, 0.0, 1.0)) * 0.72 + 0.06), dots);
	}

	vec3 color = mix(sheet, thin_ink * mix(vec3(1.0), room + shone * 0.4, dark), smoothstep(0.0, 0.55, ink) * 0.85);
	color = mix(color, black, smoothstep(0.22, 0.92, ink));
	// Colored ink shows on paper and sinks into black.
	float clear = 1.0 - 0.72 * smoothstep(0.2, 0.9, ink);
	float seen = clamp(on_ + dot(wash, vec3(0.45)), 0.10, 1.0);
	color = mix(color, blue * seen, clamp(cloud.g * 1.3, 0.0, 0.92) * clear);
	color = mix(color, magenta * seen, clamp(cloud.b * 1.3, 0.0, 0.92) * clear);
	color = mix(color, acid * seen, clamp(cloud.a * 1.3, 0.0, 0.92) * clear * clear * clear);
	color = mix(color, acid, smoothstep(0.35, 0.6, figure.b) * smoothstep(0.3, 0.7, sharp));
	color = mix(color, vec3(0.93, 0.97, 1.0) * mix(0.25, 1.0, seen), clamp(figure.g, 0.0, 1.0));
	color += lamps_on_ink(p, ink) * smoothstep(0.35, 0.95, ink) * mix(0.07, 1.0, dark);

	// Negative windows keep their distance from pure white and black
	color = mix(color, mix(vec3(0.75, 0.83, 0.88) * seen, vec3(0.035, 0.045, 0.075), clamp(dot(color, vec3(0.3, 0.5, 0.2)) * 1.25, 0.0, 1.0)), negative);

	// Pixel dust along the ink's edge
	if (cells > 0.0) {
		vec2 cell = floor(flat_p * 30.0);
		vec2 in_cell = abs(fract(flat_p * 30.0) - 0.5);
		float patch_ = step(0.76, noise(cell * 0.11 + floor(glitch_seed) * 5.3));
		float near = texture(soft, to_uv((cell + 0.5) / 30.0)).r;
		float on = patch_ * step(1.0 - cells * 0.55, hash(cell + floor(glitch_seed) * 1.7)) * smoothstep(0.04, 0.3, near) * step(1.04, length(flat_p));
		float size = 0.18 + 0.30 * hash(cell + 5.0);
		vec3 dust = near > 0.6 ? vec3(0.80, 0.87, 0.91) : black;
		dust = (hash(cell + 31.0) > 0.93 ? blue : dust) * mix(0.2, 1.0, seen);
		color = mix(color, dust, on * step(max(in_cell.x, in_cell.y), size));
	}

	// A torn row shows its color layers apart
	vec4 mark = texture(marks, SCREEN_UV + vec2(tear * (hash(vec2(row, glitch_seed + 3.0)) - 0.5) * 0.03 * glitch, 0.0));
	if (tear + slip > 0.5) {
		float a = texture(soft, to_uv(p + vec2(0.05, 0.0))).r;
		float b = texture(soft, to_uv(p - vec2(0.05, 0.0))).r;
		color = mix(color, blue, clamp(a - b, 0.0, 1.0) * 0.8 * glitch);
		color = mix(color, magenta, clamp(b - a, 0.0, 1.0) * 0.8 * glitch);
	}
	if (mark.a > 0.003) {
		vec3 c = clamp(mark.rgb / mark.a, 0.0, 1.0);
		c = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
		color = mix(color, c * mix(0.3, 1.0, seen), mark.a);
	}

	// Lasers cross the room in front of the paper.
	vec3 ray = rig_ray(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	color = with_air(color, rig_air(CAMERA_POSITION_WORLD, ray, 12.0, 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)) * mix(0.2, 0.9, dark));

	// Clear paper under the song names
	vec2 corner = vec2(aspect * 1.17 - abs(flat_p.x), flat_p.y + 1.17);
	float plate = step(corner.x, 0.86) * step(corner.y, 0.235);
	color = mix(color, mix(paper, paper_low, 0.35) * room, plate * 0.86);

	ALBEDO = color;
}
