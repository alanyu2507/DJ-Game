// The frosted dial: thick panes with rounded edges that blur, bend and tint the world
// behind them, plus the ink printed on them.
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, cull_disabled;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D shape : hint_default_black, repeat_disable, filter_linear; // see build_textures.py glass()
uniform sampler2D ink : source_color, hint_default_transparent, repeat_disable, filter_linear_mipmap_anisotropic;
uniform sampler2D studio : hint_default_black, repeat_enable, filter_linear_mipmap;

uniform float clock = 0.0;
uniform float blur = 0.07; // frosting, in dial radii
uniform float bevel = 0.017;
uniform float bend = 0.045;
uniform vec3 milk : source_color = vec3(0.86, 0.855, 0.885);
uniform float spectrum : hint_range(0.0, 2.0) = 1.0; // strength of the rainbow in the left pane
uniform vec2 slider = vec2(0.505, -0.451);
uniform float beads : hint_range(0.0, 1.0) = 0.5;

const float SPAN = 1.06;
const float GOLDEN = 2.39996323;

varying vec3 local_eye;

void vertex() {
	local_eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec2 to_uv(vec2 p) {
	return vec2(p.x, -p.y) / SPAN * 0.5 + 0.5;
}

float edge_at(vec2 p) {
	return texture(shape, to_uv(p)).r;
}

vec3 studio_at(vec3 d, float lod) {
	return textureLod(studio, vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI), lod).rgb;
}

float blob(vec2 p, vec2 at, vec2 size) {
	vec2 q = (p - at) / size;
	return exp(-dot(q, q));
}

// Light split by the glass: soft pools that slide over each other.
vec4 rainbow(vec2 p, float t) {
	p += 0.05 * vec2(sin(p.y * 5.0 + t * 0.35), sin(p.x * 6.0 - t * 0.28));
	vec4 c = vec4(0.0);
	c = mix(c, vec4(0.72, 0.26, 0.50, 1.0), 0.92 * blob(p, vec2(-0.90, 0.13 + 0.03 * sin(t * 0.4)), vec2(0.27, 0.24)));
	c = mix(c, vec4(0.74, 0.29, 0.30, 1.0), 0.8 * blob(p, vec2(-0.93, -0.08), vec2(0.25, 0.15)));
	c = mix(c, vec4(0.66, 0.22, 0.015, 1.0), 0.95 * blob(p, vec2(-0.71 + 0.02 * sin(t * 0.3), -0.13), vec2(0.17, 0.12)));
	c = mix(c, vec4(0.40, 0.80, 0.72, 1.0), 0.75 * blob(p, vec2(-0.64, 0.13), vec2(0.11, 0.12)));
	c = mix(c, vec4(0.78, 0.80, 0.42, 1.0), 0.55 * blob(p, vec2(-0.57, 0.06), vec2(0.09, 0.05)));
	c = mix(c, vec4(0.70, 0.86, 0.95, 1.0), 0.7 * blob(p, vec2(-0.76, 0.37), vec2(0.12, 0.09)));
	c = mix(c, vec4(1.05, 1.05, 1.05, 1.0), 0.97 * blob(p, vec2(-0.49, 0.24 + 0.03 * sin(t * 0.5 + 1.0)), vec2(0.17, 0.20)));
	return c;
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(2.0, -2.0) * SPAN;
	vec3 look = normalize(vec3(p, 0.0) - local_eye);
	vec4 s = texture(shape, UV);
	float d = s.r;
	int pane = int(s.g * 8.0 + 0.5);
	float pixel = max(fwidth(p.x), 1e-5);
	float cover = smoothstep(-0.75, 0.75, d / pixel);

	// Rounded edge
	float e = 0.0025;
	vec2 slope = vec2(edge_at(p + vec2(e, 0.0)) - edge_at(p - vec2(e, 0.0)), edge_at(p + vec2(0.0, e)) - edge_at(p - vec2(0.0, e)));
	slope /= max(length(slope), 1e-4);
	bool lens = pane == 4;
	float width = lens ? 0.05 : bevel;
	float k = clamp(1.0 - d / width, 0.0, 1.0);
	vec3 n = normalize(vec3(-slope * k * k * 1.6, 1.0));

	// How far one dial radius is on screen here
	vec2 to_screen = vec2(1.0 / max(fwidth(p.x), 1e-5), -1.0 / max(fwidth(p.y), 1e-5)) / VIEWPORT_SIZE;
	vec2 shift = n.xy * bend * (lens ? 2.2 : 1.6);
	vec3 behind = vec3(0.0);

	if (lens) {
		vec2 c = p - vec2(0.47, 0.485);
		vec2 base = SCREEN_UV + (shift - c * 0.12) * to_screen;
		vec2 split = c * 0.018 * to_screen;
		behind = vec3(textureLod(screen, base - split, 0.0).r, textureLod(screen, base, 0.0).g, textureLod(screen, base + split, 0.0).b);
		behind = behind * 0.97 + 0.03;
	} else {
		// A few tiles of the glass are ground differently.
		vec2 grid = vec2(0.13, 0.11);
		vec2 cell = floor((p + vec2(0.02, 0.01)) / grid);
		float odd = step(0.72, hash(cell + 3.0)) * step(0.0, max(-p.x - 0.42, p.y - 0.60)) * step(-0.18, p.y) * float(pane < 2);
		vec2 jump = (vec2(hash(cell + 11.0), hash(cell + 19.0)) - 0.5) * 0.10 * odd;
		float px_radius = blur * to_screen.y * VIEWPORT_SIZE.y;
		float lod = max(log2(abs(px_radius) * 0.42), 0.0);
		float total = 0.0;
		for (int i = 0; i < 28; i++) {
			float r = sqrt((float(i) + 0.5) / 28.0);
			float a = float(i) * GOLDEN;
			float weight = exp(-r * r * 1.6);
			vec2 o = vec2(cos(a), sin(a)) * r * blur * 1.7;
			behind += min(textureLod(screen, SCREEN_UV + (o + shift + jump) * to_screen, lod).rgb, vec3(1.6)) * weight;
			total += weight;
		}
		behind /= total;
		float veil = pane == 3 ? 0.42 : (pane == 0 ? 0.06 : 0.12);
		behind = mix(behind, milk, veil);
		if (pane == 1) {
			vec4 light = rainbow(p + jump * 0.8, clock);
			behind = mix(behind, light.rgb, light.a * spectrum * (1.0 - smoothstep(-0.15, -0.62, p.y) * 0.8));
		} else if (pane == 0) {
			behind = mix(behind, vec3(0.55, 0.20, 0.16), 0.55 * blob(p + jump, vec2(0.12, 0.90), vec2(0.17, 0.10)));
			behind = mix(behind, vec3(0.92, 0.42, 0.15), 0.6 * blob(p + jump, vec2(0.16, 0.93), vec2(0.035, 0.08)));
		} else if (pane == 2) {
			behind = mix(behind, vec3(0.88, 0.42, 0.30), 0.6 * blob(p, vec2(0.56, 0.72), vec2(0.10, 0.06)));
			behind = mix(behind, vec3(0.55, 0.30, 0.42), 0.5 * blob(p, vec2(0.60, 0.27), vec2(0.15, 0.12)));
		} else {
			behind = mix(behind, vec3(0.93, 0.74, 0.90), 0.55 * blob(p, vec2(0.52 + 0.03 * sin(clock * 0.3), -0.53), vec2(0.16, 0.14)));
			behind = mix(behind, vec3(0.80, 0.90, 0.95), 0.5 * blob(p, vec2(0.50, -0.70), vec2(0.20, 0.10)));
		}
		behind += (hash(floor(FRAGCOORD.xy)) - 0.5) * 0.012;
	}

	// Ink sits on the back face; its shadow falls a little further in.
	vec2 parallax = look.xy / -look.z;
	vec4 print_ = texture(ink, to_uv(p + shift * 0.25 - parallax * 0.012), -0.5);
	float shade = textureLod(ink, to_uv(p - parallax * 0.05 + vec2(0.004, 0.010)), 4.5).a;
	behind *= 1.0 - shade * 0.10;
	vec3 color = mix(behind, print_.rgb, print_.a * (lens ? 0.95 : 1.0));

	// Lime bead in its slot, and two beads on the centre bar
	float bead = length(p - slider - vec2(0.06 * sin(clock * 0.4), 0.0));
	color = mix(color, vec3(0.13, 0.17, 0.05), smoothstep(pixel, -pixel, bead - 0.024) * 0.8);
	color = mix(color, vec3(0.60, 0.83, 0.06), smoothstep(pixel, -pixel, bead - 0.019));
	for (int i = 0; i < 2; i++) {
		float side = float(i) * 2.0 - 1.0;
		vec2 at = vec2(0.035, 0.211 + side * (0.05 + 0.09 * beads) + 0.012 * sin(clock * 0.7));
		float b = length(p - at);
		color = mix(color, vec3(0.02, 0.018, 0.03), smoothstep(pixel, -pixel, b - 0.0085));
	}
	// Live waveform
	if (abs(p.x) < 0.21 && pane == 2) {
		float x = p.x;
		float envelope = exp(-x * x * 110.0) * 0.042;
		for (int i = 0; i < 3; i++) {
			float f = float(i);
			float y = -0.184 + envelope * sin(x * (26.0 + f * 9.0) + clock * (1.1 + f * 0.4) + f);
			float line = smoothstep(1.5, 0.3, abs(p.y - y) / max(pixel, 0.0011));
			color = mix(color, vec3(0.02), line * (0.65 - 0.2 * f) * step(-0.2, x));
		}
	}

	// Surface: studio lights on the rounded edge, a faint sheen on the face
	vec3 world_n = normalize((MODEL_MATRIX * vec4(n, 0.0)).xyz);
	vec3 world_look = normalize((MODEL_MATRIX * vec4(look, 0.0)).xyz);
	float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(n, -look), 0.0, 1.0), 5.0);
	vec3 mirror = studio_at(reflect(world_look, world_n), lens ? 2.0 : 3.0);
	color += mirror * (lens ? 0.5 : 0.8) * fresnel;

	float rim = smoothstep(pixel * 1.8, 0.0, abs(d - max(0.0016, pixel * 0.8)));
	float inner = smoothstep(pixel * 1.6, 0.0, abs(d - width)) * (lens ? 0.35 : 0.5);
	float lit = 0.58 + 0.42 * dot(-slope, normalize(vec2(-0.45, 0.9)));
	float core = smoothstep(0.15, 0.6, k) * smoothstep(1.0, 0.7, k);
	color *= 1.0 - 0.20 * core * (1.0 - lit);
	lit *= lit;
	color += vec3(0.95, 0.96, 1.0) * (rim * (0.12 + 0.75 * lit) + inner * lit * 0.5 + core * lit * 0.20);

	ALBEDO = color;
	ALPHA = cover;
}
