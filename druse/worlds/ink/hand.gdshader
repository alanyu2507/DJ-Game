// One of the ink hands. It writes data, not color: ink.gdshader turns it into ink on paper.
// red = how much ink, green = wet highlights, blue = acid color between them.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform float clock = 0.0;
uniform float wet = 0.0; // how strongly the liquid lines show, follows the chords
uniform float presence = 1.0;
uniform float side = 0.0;

varying vec3 rest;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	rest = VERTEX;
}

void fragment() {
	float facing = abs(dot(NORMAL, VIEW));
	// Skin lets light through where it turns away, like an x-ray in reverse.
	float ink = mix(0.62, 0.985, smoothstep(0.05, 0.75, facing));
	ink -= 0.10 * noise(rest * vec3(9.0, 4.0, 9.0) + side * 7.0) * smoothstep(1.0, 0.4, facing);
	// The arm dissolves towards the edge of the picture.
	ink *= smoothstep(-2.3, -0.3, rest.y) * 0.35 + 0.65;

	// Liquid metal: thin lines where a warped noise crosses a level, thicker in the crossings.
	vec3 q = rest * vec3(3.4, 1.5, 3.4) + vec3(side * 5.0, -clock * 0.12, clock * 0.05);
	q += 0.55 * vec3(noise(q * 1.7 + 3.0), noise(q * 1.7 + 11.0), noise(q * 1.7 + 23.0));
	float field = noise(q * 1.25);
	float slope = max(length(vec2(dFdx(field), dFdy(field))), 1e-5);
	float band = smoothstep(-0.2, 0.5, rest.y) * smoothstep(2.0, 1.2, rest.y);
	float line = smoothstep(1.7, 0.4, abs(field - 0.5) / slope) + 0.7 * smoothstep(0.030, 0.012, abs(field - 0.5));
	float shine = pow(noise(q * 4.0 + clock * 0.3), 1.5) * 1.6;
	float glint = clamp(line, 0.0, 1.0) * band * wet * clamp(shine, 0.0, 1.0);
	float cell = smoothstep(0.745, 0.765, field) * band * smoothstep(0.35, 0.6, wet);
	ALBEDO = vec3(ink * presence, glint * presence, cell * presence);
}
