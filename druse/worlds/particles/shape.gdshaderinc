// A form of glass and light in the middle of the space. It takes a new pose on every beat, breathes
// with the bass and bristles with the voice. `wild` (0 to 1, a chorus) makes it lose its shape: it
// throws spikes, twists, and comes apart in slices that turn against each other.

uniform float beat = 0.0;
uniform float clock = 0.0;
uniform float kick = 0.0;
uniform float bass = 0.0;
uniform float voice = 0.0;
uniform float wild = 0.0;
uniform float build = 0.0; // before a drop it draws together
uniform float shine = 1.0;
instance uniform float echo = 0.0; // 0 the form itself, more for the shells around it

varying float height;
varying vec3 seen_at;
varying vec3 from;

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

vec3 formed(vec3 n, out float tall) {
	float pose = pose_at(beat - echo * 0.35);
	vec3 q = n;
	q.xz = turn_(clock * 0.15 + pose * 0.30) * q.xz;
	q.xy = turn_(pose * 0.17) * q.xy;
	// Large folds, bent by smaller ones
	vec3 bent = q * 1.25 + vec3(0.0, pose * 0.42, clock * 0.10);
	float slow = noise_at(bent);
	float folds_ = noise_at(q * 2.3 + slow * 2.4 + vec3(pose * 0.35, 0.0, -clock * 0.13));
	tall = (slow - 0.5) * (0.75 + 0.6 * bass) + (folds_ - 0.5) * (0.65 + 0.7 * wild);
	tall += kick * 0.16 * sin(q.y * 9.0 + pose * 2.0) * (1.0 + wild);
	float fine = noise_at(q * 5.0 + vec3(clock * 0.9, pose, 0.0));
	tall += voice * 0.16 * (fine - 0.4);
	// Spikes
	float spike = pow(noise_at(q * 3.4 + vec3(pose * 0.9, 3.0, clock * 0.4)), 4.0);
	tall += wild * spike * (1.5 + 1.1 * kick);
	tall *= 1.0 - 0.75 * build;
	vec3 p = n * (0.92 + tall + 0.12 * wild + 0.10 * kick - 0.25 * build + 0.17 * echo);
	// Slices that turn against each other
	float slice = floor(p.y * 3.2 + pose * 0.5);
	float own = hash_at(vec3(slice, floor(beat) , 5.0)) - 0.5;
	float before = hash_at(vec3(slice, floor(beat) - 1.0, 5.0)) - 0.5;
	float turned = mix(before, own, 1.0 - exp(-6.0 * fract(beat)));
	p.xz = turn_(turned * 1.1 * wild + p.y * (0.4 + 0.35 * wild) * sin(clock * 0.31)) * p.xz;
	p.x += turned * 0.30 * wild;
	return p;
}

// Lines of equal height over a dark body, brighter towards the outline.
vec3 painted(vec3 normal, vec3 view) {
	float facing_ = abs(dot(normal, view));
	float outline = pow(1.0 - facing_, 2.2);
	float lines = height * (11.0 - 3.0 * wild) - clock * 0.35;
	float wide = max(fwidth(lines), 1e-4);
	float line = 1.0 - smoothstep(0.0, 1.4 * wide, abs(fract(lines) - 0.5) - 0.02);
	line *= clamp(0.42 / wide, 0.0, 1.0); // where they get too close they fade into one tone
	float rows = from.y * 30.0;
	float row_wide = max(fwidth(rows), 1e-4);
	float row = (1.0 - smoothstep(0.0, 1.3 * row_wide, abs(fract(rows) - 0.5) - 0.02)) * clamp(0.35 / row_wide, 0.0, 1.0);
	// Violet in the hollows, blue, then pink on the peaks; thin films of color on the turn
	vec3 low = vec3(0.22, 0.03, 0.85);
	vec3 mid = vec3(0.10, 0.42, 0.95);
	vec3 high = vec3(1.0, 0.24, 0.50);
	float tone = clamp(height * 1.1 + 0.45, 0.0, 1.4);
	vec3 color = mix(mix(low, mid, smoothstep(0.0, 0.5, tone)), high, smoothstep(0.55, 1.05, tone));
	vec3 film = 0.5 + 0.5 * cos(6.0 * facing_ + height * 7.0 + clock * 0.3 + vec3(0.0, 2.1, 4.2));
	color = mix(color, color * 0.4 + film * film * vec3(0.9, 0.55, 1.1), 0.25 + 0.15 * wild);
	return color * (0.06 + 0.10 * tone + (0.95 + 0.7 * wild) * outline + (0.85 + 0.8 * wild) * line + 0.16 * row) * (0.55 + 0.35 * bass);
}

void vertex() {
	float tall;
	from = normalize(VERTEX);
	VERTEX = formed(from, tall);
	height = tall;
	seen_at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
