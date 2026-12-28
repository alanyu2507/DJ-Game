// Ink bleeding into water. Two viewports run this and read each other, so every frame the
// ink drifts on from where it was and the figures add more.
// red = black ink, green = blue, blue = magenta, alpha = acid yellow.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D before : repeat_disable, filter_linear;
uniform sampler2D soft : repeat_disable, filter_linear;
uniform float aspect = 1.778;
uniform float clock = 0.0;
uniform float step_time = 0.008;
uniform float flow = 1.0; // speed of the water
uniform float soak = 1.0; // how fast figures give off ink
uniform float dry = 0.7; // share of ink lost per second
uniform float push = 0.0; // outward shove of a kick
uniform vec4 drops[4]; // xy in dial radii, size, amount
uniform vec4 drop_ink[4];

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float swirl(vec2 p) {
	return noise(p * 1.3 + vec2(0.0, -clock * 0.10)) + 0.5 * noise(p * 2.9 + vec2(clock * 0.17, 4.0)) + 0.22 * noise(p * 6.7 - clock * 0.21);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, -1.0) * 2.34;
	const float e = 0.02;
	vec2 way = vec2(swirl(p + vec2(0.0, e)) - swirl(p - vec2(0.0, e)), swirl(p - vec2(e, 0.0)) - swirl(p + vec2(e, 0.0))) / (2.0 * e);
	way = way * 0.30 * flow + vec2(sign(p.x) * 0.05, 0.07) * flow;
	way += normalize(p + 1e-4) * push * 1.4 * smoothstep(0.6, 1.2, length(p));
	vec2 back = (p - way * step_time) / 2.34 * vec2(1.0 / aspect, -1.0) + 0.5;
	vec4 ink = texture(before, back);
	ink *= exp(-step_time * vec4(1.0, 1.5, 1.5, 1.9) * dry);
	float source = texture(soft, UV).r;
	ink.r = max(ink.r, ink.r + (source - ink.r) * (1.0 - exp(-step_time * 5.0 * soak)));
	for (int i = 0; i < 4; i++) {
		vec2 off = (p - drops[i].xy) / max(drops[i].z, 0.001);
		off *= 1.0 + 0.5 * (noise(p * 7.0 + clock) - 0.5);
		ink += drop_ink[i] * drops[i].w * exp(-dot(off, off) * 2.0) * step_time * 60.0;
	}
	COLOR = clamp(ink, 0.0, 1.0);
}
