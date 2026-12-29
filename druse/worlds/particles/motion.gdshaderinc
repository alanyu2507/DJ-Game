// Where a point of the cloth is. Threads and dots share this, so one can turn into the other.
//
// The cloth has two directions: u (0..1, along) and v (-1..1, across). It takes four forms,
// blended by `forms`. Each world has its own in a forms.gdshaderinc, included after this.

uniform float beat = 0.0;
uniform float clock = 0.0;
uniform float energy[8];
uniform vec4 forms = vec4(1.0, 0.0, 0.0, 0.0);
uniform float flow = 0.0; // how far the cloth has travelled, in beats
uniform float loosen = 0.0; // 0 whole cloth, 1 all dust
uniform float burst = 0.0; // how far dust is thrown by the drop
uniform float swirl = 0.0; // tightness of the twist, rises towards a drop
uniform float tear = 0.0; // jitter after mistakes
uniform vec2 waves = vec2(0.0); // per deck, beats since the last strike that hit
uniform vec2 wave_power = vec2(0.0);

float hash1(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

float hash2(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

float folds(vec2 p, float t) {
	return sin(p.x * 1.7 + 1.3 * sin(p.y * 1.1 + t)) * 0.5
		+ sin(p.y * 2.3 - 0.8 * t + 1.7 * sin(p.x * 1.9 - 0.6 * t)) * 0.33
		+ sin(p.x * 4.1 + p.y * 3.3 + t * 1.3) * 0.17;
}

// Loudness on the side of the picture a point is on: x bass, y drums, z chords, w air
vec4 heard(float x) {
	float right = smoothstep(-0.7, 0.7, x);
	return mix(vec4(energy[0], energy[1], energy[2], energy[3]), vec4(energy[4], energy[5], energy[6], energy[7]), right);
}

// A ring that leaves the dial on every beat, gone after three
float kick_ring(float away, float side_x) {
	float ring = 0.0;
	for (int i = 0; i < 3; i++) {
		float age = fract(max(beat, 0.0)) + float(i);
		float off = (away - age * 1.9 - 0.5) / (0.26 + 0.08 * age);
		ring += exp(-off * off) * exp(-age * 0.7);
	}
	return ring * heard(side_x).y;
}

float strike_ring(vec3 p) {
	float ring = 0.0;
	for (int deck = 0; deck < 2; deck++) {
		vec2 from = vec2(deck == 0 ? -0.9 : 0.9, 0.0);
		float off = (distance(p.xy, from) - waves[deck] * 1.7) / 0.30;
		ring += exp(-off * off) * wave_power[deck];
	}
	return ring;
}

// Whether a spot has turned to dust, 0..1. Tears run through the cloth, not evenly over it.
float dusty(float u, float v, float seed) {
	float tears = 0.5 + 0.5 * folds(vec2(v * 4.0 + 7.0, u * 9.0), clock * 0.12);
	float low = smoothstep(0.55, 1.0, u) * forms.x * 0.35;
	float at = tears * 0.62 + seed * 0.38;
	return smoothstep(at - 0.10, at + 0.10, loosen * 1.2 - 0.10 + low);
}

// Pushes a point the way the music does.
vec3 shaken(vec3 p, out float light) {
	vec4 h = heard(p.x);
	float away = length(p.xy * vec2(0.85, 1.0)) - 0.10 * p.z;
	float ring = kick_ring(away, p.x);
	float struck = strike_ring(p);
	vec2 out_ = p.xy / max(length(p.xy), 0.3);
	vec3 way = mix(vec3(out_, 0.25), vec3(0.0, p.y > 0.0 ? -1.0 : 1.0, 0.0), forms.z);
	p += way * (ring * 0.20 + struck * 0.32);
	p += way * h.x * 0.10 * sin(away * 5.0 - beat * PI * 0.5);
	// Slow steps, so that a long mistake looks broken without flickering
	p.x += tear * 0.9 * (hash1(floor(p.y * 7.0) + floor(clock * 5.0) * 17.0) - 0.5) * step(0.5, hash1(floor(p.y * 7.0) + floor(clock * 5.0) * 5.0 + 3.0));
	light = ring * 0.6 + struck * 1.3;
	return p;
}
