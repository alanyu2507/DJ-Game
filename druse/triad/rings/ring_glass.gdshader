// One circle: a thick, lightly smoked glass disc, seen through as in play/dial/glass_body.gdshader.
// It is bent at the front, meets the light inside at its depth, and is bent again at the back.
// The third under the player's bar glows; a caught bar floods the disc and sends ripples through it.
// Threads of light drift inside, and three fine rings swing with the parts of the song. A bar that
// got away cracks the glass from the side it came from. The cracks close again.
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
uniform vec4 voices = vec4(0.0); // the same for bass, drums, chords and voice
uniform float heat = 0.0; // grows with every bar caught in a row
uniform vec2 swirl = vec2(0.0); // how far the light inside has turned, and its middle ahead of its rim
uniform vec3 ripple = vec3(0.0, 9.0, 0.0); // the last hit: angle, seconds since, force
const int CRACKS = 3;
uniform vec4 cracks[CRACKS]; // angle, how far they reach (0 to 1), seed, how fresh they are
uniform float shock = 0.0; // 1 when a bar was missed, falling to 0

uniform vec3 tint : source_color = vec3(0.62, 0.60, 0.72);
uniform vec3 milk : source_color = vec3(0.3);
uniform vec3 edge_light : source_color = vec3(1.0);
uniform vec3 accent : source_color;
uniform vec3 strike_color : source_color;
uniform vec3 block_inner : source_color;
uniform vec3 block_outer : source_color;
uniform vec3 laser : source_color;
uniform vec3 hue : source_color = vec3(1.0);
uniform vec3 wound : source_color = vec3(0.9, 0.1, 0.08); // light of a miss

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

float noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1, 0)), f.x), mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1, 1)), f.x), f.y);
}

vec2 turn_by(vec2 p, float a) {
	return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * p;
}

// Threads of light that curl around each other, brightest where two layers of noise agree.
float threads(vec2 q, float seed) {
	float r = length(q);
	q = turn_by(q, swirl.x + swirl.y * (1.1 - r) + seed);
	q += 0.55 * vec2(noise(q * 2.1 + vec2(clock * 0.16, seed)), noise(q * 2.1 - vec2(seed, clock * 0.13))) - 0.27;
	float line = 1.0 - abs(2.0 * noise(q * 3.4 + seed * 7.0 + clock * 0.10) - 1.0);
	float fine = 1.0 - abs(2.0 * noise(q * 7.5 - clock * 0.17) - 1.0);
	return pow(line, 9.0) * (0.45 + 0.9 * fine * fine) + 0.35 * pow(fine, 14.0);
}

// Distance to the edge of the shard of broken glass this is in, in disc radii, and the shard's
// luck. Shards are small where the bar hit the rim and large far from there.
vec2 crack_at(vec2 q, vec4 crack) {
	vec2 to = q - vec2(cos(crack.x), sin(crack.x));
	float dense = 2.6 * pow(length(to) + 0.06, -0.42);
	to = to * dense + crack.z;
	vec2 cell = floor(to);
	float first = 9.0;
	float second = 9.0;
	vec2 first_at = vec2(0.0);
	vec2 second_at = vec2(0.0);
	for (int i = 0; i < 9; i++) {
		vec2 spot = cell + vec2(float(i % 3), float(i / 3)) - 1.0;
		spot += 0.08 + 0.84 * vec2(hash(spot), hash(spot + 17.3));
		float d = dot(spot - to, spot - to);
		if (d < first) {
			second = first;
			second_at = first_at;
			first = d;
			first_at = spot;
		} else if (d < second) {
			second = d;
			second_at = spot;
		}
	}
	float edge = dot(0.5 * (first_at + second_at) - to, normalize(second_at - first_at + 1e-4));
	return vec2(edge / dense, hash(first_at));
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
	// A ring leaves the hub on each kick
	float beat_ring = sqrt(clamp(1.0 - kick, 0.0, 1.0)) * 1.15;
	glow += light * exp(-abs(r - beat_ring) * 26.0) * kick * 0.26 * smoothstep(1.0, 0.85, r);
	// The song itself: three rings that swing with its parts
	float swing = 0.055 * voices.x * sin(angle * 3.0 + clock * 2.1) + 0.040 * voices.z * sin(angle * 7.0 - clock * 3.3);
	float shiver = 0.032 * voices.w * sin(angle * 19.0 + clock * 9.0) * sin(angle * 2.0 - clock * 1.7) + 0.030 * voices.y * kick * sin(angle * 12.0);
	for (int i = 0; i < 3; i++) {
		float at_r = 0.66 + 0.075 * float(i) + swing * (1.0 - 0.75 * float(i)) + shiver * (0.4 + 0.5 * float(i));
		float d = abs(r - at_r) * RADIUS;
		float loud = 0.16 + 0.75 * heard;
		glow += mix(hue, edge_light, 0.35 * float(i)) * (fill(d - 0.0011, pixel) * 0.75 + exp(-d * 130.0) * 0.22) * loud * (1.0 - 0.22 * float(i)) * (1.0 + 0.6 * heat);
	}
	glow += strike_color * spark * (0.06 + 0.44 * smoothstep(0.1, 1.0, r) * (0.35 + 0.65 * within));
	return glow;
}

void fragment() {
	vec3 n = normalize(facing);
	n = normalize(n + vec3(at.xy * vec2(0.34, 0.26), 0.0) * step(0.5, n.z)); // a trace of curvature
	vec3 look = normalize(at - eye);
	float pixel = max(length(fwidth(at.xy)) * 0.7, 1e-5);
	// Where a hit's ripple passes, and in each shard of cracked glass, light is bent another way
	vec2 q = at.xy / RADIUS;
	float front = step(0.5, facing.z);
	vec2 hit_at = vec2(cos(ripple.x), sin(ripple.x));
	float from_hit = length(q - hit_at);
	float wave = (from_hit - ripple.y * 4.2) * 5.5;
	float swell = exp(-wave * wave) * ripple.z * exp(-ripple.y * 2.6) * front;
	n = normalize(n + vec3((q - hit_at) / max(from_hit, 0.05) * -wave * swell * 0.55, 0.0));
	float crack = 0.0;
	float fresh = 0.0;
	for (int i = 0; i < CRACKS; i++) {
		if (cracks[i].y < 0.01) {
			continue;
		}
		vec2 found = crack_at(q, cracks[i]);
		float reach = cracks[i].y * 1.7 * (0.7 + 0.6 * found.y);
		float there = smoothstep(reach, reach - 0.06, length(q - vec2(cos(cracks[i].x), sin(cracks[i].x)))) * front;
		float wide = 0.0011 + 0.0026 * cracks[i].w;
		float line = fill(found.x * RADIUS - wide, pixel) + 0.30 * exp(-found.x * RADIUS * 190.0);
		crack = max(crack, line * there);
		fresh = max(fresh, line * there * cracks[i].w);
		n = normalize(n + vec3(cos(found.y * 40.0), sin(found.y * 40.0), 0.0) * 0.16 * there);
	}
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
	// A miss tears the picture inside into strips for a moment
	float strip = floor(p.y * 46.0) + floor(clock * 24.0) * 7.0;
	float torn = shock * shock * step(0.45, hash(vec2(strip, 3.0)));
	p.x += (hash(vec2(strip, 1.0)) - 0.5) * 0.10 * torn;
	float veil = 1.0;
	vec3 glow = draw(p, pixel, veil) * play_alpha;
	if (play_alpha > 0.0) {
		// Threads at two depths, which move apart as the disc leans
		vec2 near_q = p / RADIUS;
		vec2 deep_q = (at.xy + slope * max(at.z + 0.055, 0.0)) / RADIUS;
		float body = smoothstep(1.02, 0.80, length(near_q)) * front;
		float alive = (0.16 + 0.62 * heard + 0.12 * kick * heard) * (1.0 + 0.9 * heat) + 0.35 * spark;
		vec3 warm = mix(hue, laser, 0.25 + 0.5 * heat);
		glow += (warm * threads(near_q, 1.7) * 0.80 + mix(hue, block_outer, 0.55) * threads(deep_q * 1.25, 4.1) * 0.55) * alive * body * play_alpha;
		glow += mix(strike_color, vec3(1.0), 0.4) * swell * 0.55 * body;
	}
	color = color * mix(1.0, veil, play_alpha) + glow;
	// Shaken glass loses its color, and light escapes along the cracks
	color = mix(color, vec3(dot(color, vec3(0.3, 0.55, 0.15))) * 0.62, 0.85 * shock);
	color = mix(color, mix(edge_light * 0.55, mix(wound, vec3(1.0), 0.25) * 1.5, fresh), crack * (0.55 + 0.35 * fresh));
	color += wound * 0.30 * fresh;

	// Edges carry the light
	vec3 carried = hue * (0.15 + 0.85 * heard) * (1.0 + 0.7 * heat) + strike_color * spark * 1.2 + block_inner * held;
	carried = mix(carried, wound * 0.9, 0.8 * shock);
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
