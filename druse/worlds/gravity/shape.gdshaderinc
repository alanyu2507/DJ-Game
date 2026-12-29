// Three rings of metal and light around a dark sun, one inside the other like a gyroscope. They turn
// to a new place on every beat. `wild` (0 to 1, a chorus) bends them into waves of three that wind
// through each other, and throws spikes off them.
// UV is the way around a ring and around its band, UV2.x the ring, 3 for the sun.

uniform float beat = 0.0;
uniform float clock = 0.0;
uniform float kick = 0.0;
uniform float bass = 0.0;
uniform float voice = 0.0;
uniform float wild = 0.0;
uniform float build = 0.0; // before a drop it draws together
uniform float shine = 1.0;
uniform vec3 deep : source_color = vec3(0.34, 0.10, 0.42);
uniform vec3 warm : source_color = vec3(1.0, 0.45, 0.36);
uniform vec3 hot : source_color = vec3(1.0, 0.74, 0.38);
uniform vec3 cold : source_color = vec3(0.24, 0.62, 0.66);
instance uniform float echo = 0.0; // 0 the form itself, more for the copies of light behind it

varying float height;
varying float sun;
varying float facing_out;
varying vec3 seen_at;

float hash_at(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise_at(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash_at(i), hash_at(i + vec3(1, 0, 0)), f.x), mix(hash_at(i + vec3(0, 1, 0)), hash_at(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash_at(i + vec3(0, 0, 1)), hash_at(i + vec3(1, 0, 1)), f.x), mix(hash_at(i + vec3(0, 1, 1)), hash_at(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

mat2 turn_(float a) {
	return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
}

// Counts beats, but jumps ahead at each one and then settles, so every pose lands on its beat.
float pose_at(float b) {
	return floor(b) + 1.0 - exp(-5.0 * fract(b));
}

vec3 formed(vec2 uv, float ring, out float tall, out float outer) {
	float pose = pose_at(beat - echo * 0.30);
	float a = uv.x * TAU;
	float b = uv.y * TAU;
	if (ring > 2.5) {
		float y = uv.y * PI;
		vec3 n = vec3(sin(y) * cos(a), cos(y), sin(y) * sin(a));
		tall = 0.0;
		outer = 1.0;
		return n * 0.36 * (1.0 + 0.10 * kick - 0.25 * build + 0.10 * wild * (noise_at(n * 4.0 + pose) - 0.5));
	}
	float way = ring == 1.0 ? -1.0 : 1.0;
	float wave = a * 3.0 + ring * TAU / 3.0;
	float r = (0.66 + 0.21 * ring) * (1.0 + 0.07 * kick - 0.38 * build + 0.05 * echo);
	r *= 1.0 + wild * 0.20 * cos(wave + pose * 0.7 * way) + bass * 0.03 * sin(a * 9.0 + pose * 2.0);
	float side = wild * (0.34 + 0.10 * kick) * sin(wave + clock * 0.6 * way) + voice * 0.05 * sin(a * 14.0 - clock * 3.0);
	float spike = pow(noise_at(vec3(cos(a) * 3.2, sin(a) * 3.2, ring * 7.0 + pose * 0.8)), 4.0);
	outer = cos(b);
	float thick = 0.022 + 0.014 * bass + 0.012 * wild;
	float band = 0.075 + 0.035 * bass + 0.03 * wild;
	r += outer * thick + max(outer, 0.0) * wild * spike * (1.0 + 0.8 * kick);
	tall = wild * spike * 2.0 + 0.25 * sin(a + pose * 0.5);
	vec3 p = vec3(cos(a) * r, side + sin(b) * band, sin(a) * r);
	// Each ring has its own axis, and turns about it
	p.yz = turn_(1.15 + ring * 1.05 + way * pose * 0.24) * p.yz;
	p.xy = turn_(ring * 0.9 + way * (pose * 0.13 + clock * 0.10)) * p.xy;
	return p;
}

float line_at(float at, float px) {
	float wide = max(fwidth(at), 1e-4);
	return (1.0 - smoothstep(0.0, px * wide, abs(fract(at) - 0.5) - 0.02)) * clamp(0.40 / wide, 0.0, 1.0);
}

// Marks around each band like on an instrument, bright edges, and light that runs around it.
vec3 painted(vec2 uv, vec3 normal, vec3 view) {
	float outline = pow(1.0 - abs(dot(normal, view)), 2.2);
	if (sun > 2.5) {
		return mix(warm, hot, outline) * (pow(outline, 2.0) * 1.1 + 0.004);
	}
	float marks = line_at(uv.x * 72.0, 1.4) + 0.8 * line_at(uv.x * 12.0, 1.4);
	float edges = line_at(uv.y * 2.0, 1.8);
	float run = pow(0.5 + 0.5 * cos((uv.x - beat * 0.25 * (sun == 1.0 ? -1.0 : 1.0)) * TAU + sun * 2.1), 8.0);
	float tone = clamp(0.5 + height, 0.0, 1.5);
	vec3 color = mix(mix(deep, warm, smoothstep(0.1, 0.65, tone)), hot, smoothstep(0.7, 1.3, tone));
	color = mix(color, cold, 0.75 * smoothstep(0.35, 0.95, sin(uv.x * TAU * 2.0 + sun * 2.0 + clock * 0.4)) * (1.0 - 0.5 * wild));
	float level = 0.05 + (0.60 + 0.5 * wild) * outline + (0.50 + 0.5 * wild) * marks * step(0.0, facing_out) + (0.55 + 0.4 * wild) * edges + run * (0.35 + 0.35 * voice);
	return color * level * (0.60 + 0.40 * bass);
}

void vertex() {
	sun = UV2.x;
	float tall;
	float outer;
	VERTEX = formed(UV, UV2.x, tall, outer);
	height = tall;
	facing_out = outer;
	seen_at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
