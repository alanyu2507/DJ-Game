// One circle: a thick, lightly smoked glass disc, seen through as in play/dial/glass_body.gdshader.
// It is bent at the front, meets the light inside at its depth, and is bent again at the back.
// The third under the player's bar glows; a caught bar floods the disc.
shader_type spatial;
render_mode cull_back, depth_draw_never, shadows_disabled;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D studio : hint_default_black, repeat_enable, filter_linear_mipmap;

uniform float clock = 0.0;
uniform float cloud = 0.0; // 0 clear, 1 milky: grows with mistakes
uniform float play_alpha = 1.0; // 0 in the menu, where only words are on the glass
uniform float first_angle = 0.0; // middle of the first third
uniform float bar_angle = 0.0; // middle of the player's bar
uniform float fits = 0.0; // the circle stands where its next bar comes in
uniform float near = 0.0; // how near that bar is, 0 to 1
uniform float spark = 0.0; // a bar was caught
uniform float held = 0.0; // a bar is being held
uniform float held_share = 0.0; // how much of it is over
uniform float kick = 0.0;
uniform float heard = 0.0; // how loud the circle's part of the song is

uniform vec3 tint : source_color = vec3(0.62, 0.60, 0.72);
uniform vec3 milk : source_color = vec3(0.3);
uniform vec3 edge_light : source_color = vec3(1.0);
uniform vec3 accent : source_color;
uniform vec3 strike_color : source_color;
uniform vec3 block_inner : source_color;
uniform vec3 block_outer : source_color;
uniform vec3 laser : source_color;
uniform vec3 hue : source_color = vec3(1.0);

const float RADIUS = 0.29;
const float HALF_THICK = 0.075;
const float BEVEL = 0.045;
const float IOR = 1.46;
const float WORLD_AWAY = 1.1;
const float GOLDEN = 2.39996323;
const int TAPS = 16;
const float THIRD = 2.0943951;

varying vec3 at;
varying vec3 facing;
varying flat vec3 eye;
varying vec3 far_normal;
varying vec2 parts; // edge, far edge
varying vec2 inside_at;

void vertex() {
	at = VERTEX;
	facing = NORMAL;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float fill(float d, float pixel) {
	return smoothstep(pixel * 0.7, -pixel * 0.7, d);
}

vec3 studio_at(vec3 d, float lod) {
	return textureLod(studio, vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI), lod).rgb;
}

float apart(float a, float b) {
	return abs(mod(a - b + PI, TAU) - PI);
}

vec3 draw(vec2 p, float pixel, inout float veil) {
	vec3 glow = vec3(0.0);
	float r = length(p) / RADIUS;
	float angle = atan(p.y, p.x);
	// The cuts between the thirds
	float cut = apart(mod(angle - first_angle, THIRD), THIRD * 0.5);
	float line = fill(sin(min(cut, 1.5)) * length(p) - 0.0016, pixel) * smoothstep(0.16, 0.24, r) * smoothstep(0.93, 0.90, r);
	// The third under the bar
	float off = apart(angle, bar_angle);
	float within = smoothstep(THIRD * 0.5 + 0.02, THIRD * 0.5 - 0.05, off);
	vec3 light = mix(hue, laser, 0.35 + 0.55 * fits);
	glow += light * within * smoothstep(0.10, 1.0, r) * (0.34 + 0.34 * fits + 0.26 * near * fits + 0.18 * kick * heard);
	veil *= 1.0 - 0.35 * within * smoothstep(0.1, 1.0, r);
	// A bar that is held pours its light in, and a ring counts it down
	vec3 poured = mix(block_outer, block_inner, r);
	glow += poured * held * (0.20 + 0.75 * within * smoothstep(0.0, 0.9, r));
	float ring = fill(abs(length(p) - RADIUS * 0.40) - 0.006, pixel);
	float turned = mod(bar_angle + PI - angle, TAU) / TAU;
	glow += mix(edge_light * 0.10, strike_color * 1.8 + 0.2, step(turned, held_share)) * ring * held;
	glow += edge_light * line * 0.55;
	// The hub
	float hub = abs(length(p) - RADIUS * 0.14) - 0.0014;
	glow += edge_light * fill(hub, pixel) * 0.55;
	glow += light * exp(-r * 9.0) * (0.25 + 0.6 * kick * heard);
	glow += strike_color * spark * (0.06 + 0.44 * smoothstep(0.1, 1.0, r) * (0.35 + 0.65 * within));
	return glow;
}

void fragment() {
	vec3 n = normalize(facing);
	n = normalize(n + vec3(at.xy * vec2(0.34, 0.26), 0.0) * step(0.5, n.z)); // a trace of curvature
	vec3 look = normalize(at - eye);
	float pixel = max(length(fwidth(at.xy)) * 0.7, 1e-5);
	vec3 in_ = refract(look, n, 1.0 / IOR);
	vec2 slope = in_.xy / max(-in_.z, 0.15);

	// Out through the back
	vec2 back = at.xy + slope * (at.z + HALF_THICK);
	float d_back = length(back) - RADIUS;
	vec2 out_back = back / max(length(back), 1e-4);
	float k = clamp(1.0 + d_back / BEVEL, 0.0, 1.0);
	float bent = sin(k * 1.35);
	vec3 n_back = normalize(vec3(out_back * bent * step(0.001, k), -sqrt(max(1.0 - bent * bent, 0.02))));
	vec3 out_ = refract(in_, -n_back, IOR);
	float trapped = step(dot(out_, out_), 0.01);
	out_ = trapped > 0.5 ? reflect(in_, -n_back) : out_;
	out_.z = min(out_.z, -0.35);
	float edge = 1.0 - smoothstep(0.0, 0.9, abs(n.z));
	float far_edge = k * k * (1.0 - edge);

	// The world, bent; red and blue part ways where the bend is strong
	vec3 bent_to = vec3(back, -HALF_THICK) + out_ / -out_.z * WORLD_AWAY;
	vec3 straight = at + look / -look.z * (WORLD_AWAY + HALF_THICK + at.z);
	mat4 to_clip = PROJECTION_MATRIX * VIEW_MATRIX * MODEL_MATRIX;
	vec4 clip = to_clip * vec4(bent_to, 1.0);
	vec4 clip0 = to_clip * vec4(straight, 1.0);
	vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
	vec2 uv0 = clip0.xy / clip0.w * 0.5 + 0.5;
	float haze = 0.002 + 0.005 * (1.0 - edge) + 0.04 * cloud;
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
		to = 1.0 - abs(1.0 - abs(to));
		vec3 seen = textureLod(screen, to, lod).rgb;
		if (any(isnan(seen)) || any(isinf(seen))) {
			continue;
		}
		world += clamp(seen, vec3(0.0), vec3(3.0)) * band;
		total += band;
	}
	world /= total;
	float path = clamp((at.z + HALF_THICK) * length(in_) / max(-in_.z, 0.3) / (2.0 * HALF_THICK), 0.0, 1.6);
	vec3 aside = normalize((MODEL_MATRIX * vec4(out_, 0.0)).xyz);
	float sideways = smoothstep(0.30, 0.85, length(out_.xy) / max(length(out_), 1e-3)) * max(edge, step(0.001, k));
	world = mix(world, world * 0.12 + pow(studio_at(aside, 2.0), vec3(1.4)) * edge_light * 0.75, sideways * 0.85);
	vec3 color = world * pow(clamp(tint, 0.02, 1.0), vec3(path * (1.0 - 0.75 * edge)));
	color = mix(color, milk, 0.5 * cloud * (1.0 - edge));

	// The light inside lies a little behind the face
	vec2 p = at.xy + slope * max(at.z + 0.01, 0.0);
	inside_at = p;
	float veil = 1.0;
	vec3 glow = draw(p, pixel, veil) * play_alpha;
	color = color * mix(1.0, veil, play_alpha) + glow;

	// Edges carry the light
	vec3 carried = hue * (0.15 + 0.85 * heard) + strike_color * spark * 1.2 + block_inner * held;
	float thin = pow(clamp(1.0 - abs(dot(n, look)), 0.0, 1.0), 2.0);
	color += carried * (edge * 0.55 + far_edge * 0.40);
	color += edge_light * (thin * 0.10 + trapped * 0.05);

	vec3 world_n = normalize((MODEL_MATRIX * vec4(n, 0.0)).xyz);
	vec3 world_look = normalize((MODEL_MATRIX * vec4(look, 0.0)).xyz);
	float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(n, -look), 0.0, 1.0), 5.0);
	vec3 mirrored = reflect(world_look, world_n);
	color += studio_at(mirrored, 2.5) * edge_light * (fresnel * 0.9 + 0.012);
	float film = dot(n, -look) * 9.0 + at.y * 5.0 + at.x * 3.5 + clock * 0.11;
	vec3 split = 0.5 + 0.5 * cos(film + vec3(0.0, 2.1, 4.2));
	color += (split - 0.35) * world * studio_at(mirrored, 4.5) * 0.45 * veil;
	color += (hash(floor(FRAGCOORD.xy) + 7.0) - 0.5) * 0.003;

	parts = vec2(edge, far_edge);
	far_normal = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(-n_back, 0.0)).xyz);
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
	float spec = shine(NORMAL, h, 900.0) * 2.6 + shine(NORMAL, h, 60.0) * 0.10;
	spec += parts.y * (shine(far_normal, h, 120.0) * 0.9 + shine(far_normal, h, 14.0) * 0.07);
	// Light caught in the edges, from any side
	vec2 flat_light = LIGHT.xy / max(length(LIGHT.xy), 1e-3);
	float grazing = length(LIGHT.xy);
	float through = clamp(0.5 - 0.5 * LIGHT.z, 0.0, 1.0);
	float faced = dot(NORMAL.xy / max(length(NORMAL.xy), 1e-3), flat_light);
	spec += parts.x * (0.10 + 0.55 * pow(clamp(faced, 0.0, 1.0), 3.0) + 0.75 * pow(clamp(-faced, 0.0, 1.0), 2.0)) * (0.35 + 0.65 * through) * grazing;
	// and focused into a crescent on the side away from it
	float r = length(inside_at) / RADIUS;
	float away = clamp(-dot(inside_at / max(length(inside_at), 1e-3), flat_light), 0.0, 1.0);
	float bow = smoothstep(0.14, 0.0, abs(r - mix(0.66, 0.90, away))) * pow(away, 5.0);
	spec += bow * 0.38 * grazing;
	vec3 split = 0.75 + 0.45 * cos(dot(NORMAL, h) * 22.0 + inside_at.y * 7.0 + vec3(0.0, 2.1, 4.2));
	SPECULAR_LIGHT += lit * split * shine(NORMAL, h, 9.0) * 0.035;
	SPECULAR_LIGHT += lit * mix(vec3(1.0), vec3(0.9, 0.95, 1.0), parts.y) * spec;
}
