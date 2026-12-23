// Where a point of the cloth is. Threads and dots share this, so one can turn into the other.
//
// The cloth has two directions: u (0..1, along) and v (-1..1, across). It takes four forms,
// blended by `forms`: a hanging sheet that twists and flares, a tunnel around the view, a
// floor and ceiling of waves, and a slow spiral around the dial.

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

vec3 sheet(float u, float v) {
	float t = clock * 0.22;
	float waist = smoothstep(0.0, 0.52, u) * (1.0 - smoothstep(0.52, 0.86, u));
	float width = mix(3.3, 0.85, waist) + 0.9 * smoothstep(0.75, 1.0, u);
	float turn = 0.5 + u * (2.3 + 2.6 * swirl) + 0.35 * sin(t) + 0.10 * flow;
	float lay = smoothstep(0.62, 0.92, u); // the lower part lies down as a wave
	float across = v * width * (1.0 + 0.16 * folds(vec2(v * 2.0, u * 5.0 - flow * 0.12), t));
	vec3 hang = vec3(across * cos(turn), mix(2.7, -1.6, u), across * sin(turn) * 0.8);
	hang.x += 0.55 * sin(u * 3.4 + t * 1.7) - 0.2;
	hang.z += 0.5 * folds(vec2(v * 2.6 + 3.0, u * 4.0), t * 1.4);
	vec3 flat_ = vec3(v * 4.6, -1.0 - 0.25 * (u - 0.8), 2.6 - (u - 0.62) * 13.0);
	flat_.y += 0.30 * folds(vec2(v * 3.0, u * 14.0 - flow * 0.3), t * 2.0);
	return mix(hang, flat_, lay) + vec3(0.0, 0.0, -3.6);
}

vec3 tunnel(float u, float v) {
	float depth = u * 17.0;
	float t = clock * 0.3;
	float angle = v * PI + depth * (0.10 + 0.12 * swirl) + 0.12 * flow;
	float wrap = v * PI;
	float fold = sin(wrap * 3.0 + depth * 0.5 - flow * 0.35) * 0.5 + sin(wrap * 5.0 - depth * 0.8 - flow * 0.2 + t) * 0.3
		+ sin(wrap * 2.0 + depth * 1.3 - flow * 0.7) * 0.2;
	float r = 2.45 * (1.0 + 0.30 * fold);
	return vec3(cos(angle) * r * 1.25, sin(angle) * r, 0.6 - depth);
}

vec3 sea(float u, float v) {
	float up = fract(u * 2.0) ; // two sheets: floor, then ceiling
	float roof = step(0.5, u);
	float t = clock * 0.5;
	vec3 p = vec3(v * 8.5, 0.0, 1.2 - up * 17.0);
	float swell = folds(vec2(p.x * 0.55, p.z * 0.6 + flow * 0.45), t);
	p.y = -1.25 + 0.42 * swell;
	p.y *= 1.0 - 2.15 * roof;
	return p;
}

vec3 spiral(float u, float v) {
	float r = 1.25 + 2.7 * pow(u, 0.8);
	float arm = floor((v * 0.5 + 0.5) * 3.0);
	float along = fract((v * 0.5 + 0.5) * 3.0) - 0.5;
	float angle = arm * TAU / 3.0 + r * 1.15 + along * abs(along) * 5.6 - 0.10 * flow * 3.0 / r;
	float lift = 0.45 * folds(vec2(angle * 2.0, r * 2.0), clock * 0.5);
	return vec3(cos(angle) * r * 1.2, sin(angle) * r * 0.92 + lift * 0.4, -2.0 + lift * 1.6 - 0.5 * r);
}

// Whether a spot has turned to dust, 0..1. Tears run through the cloth, not evenly over it.
float dusty(float u, float v, float seed) {
	float tears = 0.5 + 0.5 * folds(vec2(v * 4.0 + 7.0, u * 9.0), clock * 0.12);
	float low = smoothstep(0.55, 1.0, u) * forms.x * 0.35;
	float at = tears * 0.62 + seed * 0.38;
	return smoothstep(at - 0.10, at + 0.10, loosen * 1.2 - 0.10 + low);
}

vec3 cloth(float u, float v) {
	vec3 p = vec3(0.0);
	if (forms.x > 0.001) p += sheet(u, v) * forms.x;
	if (forms.y > 0.001) p += tunnel(u, v) * forms.y;
	if (forms.z > 0.001) p += sea(u, v) * forms.z;
	if (forms.w > 0.001) p += spiral(u, v) * forms.w;
	return p;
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
